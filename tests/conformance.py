#!/usr/bin/env python3
"""Runs c-testsuite against BloodC, Clang and GCC and compares with the recorded expectations.

usage: tests/conformance.py [--bloodc PATH] [--update [--accept-regressions]]

A test passes when it compiles, exits 0 and prints exactly its .expected file. The gate fails on
any change from tests/conformance/c-testsuite.tsv, including a test that starts passing, so the
record cannot go stale. The exception is a test classed as undefined behavior, which may do
anything when run but must still compile. Every BloodC failure needs a class and a reason in that file.

The record must describe exactly the tests on disk: every test once, no other identifiers, and
every row well formed. Any violation fails the run, even when no outcome changed.

--update rewrites the record from this run. It refuses to write while any BloodC test that passed
in the record now fails (a regression), unless --accept-regressions is also given, and it refuses to
write while a test is unclassified. Every change it makes is printed.
"""
import argparse, concurrent.futures as cf, os, pathlib, re, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
SUITE = ROOT / ".ext/c-testsuite/tests/single-exec"
RECORD = ROOT / "tests/conformance/c-testsuite.tsv"
CLASSES = {"defect", "unsupported", "undefined-behavior", "platform", "infrastructure"}
HEADER = ["test", "clang", "gcc", "bloodc", "class", "reason"]
OUTCOME = r"(?:pass|refused|compile-timeout|run-timeout|wrong-output|compiler-crash-\d+|exit--?\d+)"
CELL = re.compile(rf"{OUTCOME}(?:/{OUTCOME})?")
TESTS = 220

def attempt(cc, flags, src, opt):
    with tempfile.TemporaryDirectory() as d:
        exe = os.path.join(d, "t")
        try:
            c = subprocess.run([*cc, opt, *flags, str(src), "-o", exe, "-lm"], capture_output=True, text=True, timeout=60, cwd=d)
        except subprocess.TimeoutExpired:
            return "compile-timeout", ""
        if c.returncode:
            err = [l for l in c.stderr.splitlines() if "error" in l] or c.stderr.splitlines() or [""]
            return "refused" if c.returncode == 1 else f"compiler-crash-{c.returncode}", err[0].replace(str(src), src.name)
        try:
            r = subprocess.run([exe], capture_output=True, timeout=20, cwd=d)
        except subprocess.TimeoutExpired:
            return "run-timeout", ""
        if r.returncode:
            return f"exit-{r.returncode}", ""
        want = src.with_name(src.name + ".expected").read_bytes()
        return ("pass", "") if r.stdout + r.stderr == want else ("wrong-output", "")

def read_record(path):
    """The well-formed rows by identifier, and every problem found while reading."""
    if not path.exists():
        return {}, [f"{path.name}: record is missing"]
    lines = path.read_text().splitlines()
    errors, rows = [], {}
    if not lines or lines[0].split("\t") != HEADER:
        errors.append("record header is not " + "\t".join(HEADER))
    for n, line in enumerate(lines[1:], 2):
        f = line.split("\t")
        if len(f) != len(HEADER):
            errors.append(f"line {n}: malformed row with {len(f)} fields, expected {len(HEADER)}")
        elif f[0] in rows:
            errors.append(f"line {n}: duplicate identifier {f[0]}")
        else:
            rows[f[0]] = f
    return rows, errors

def check_rows(rows, expected):
    """Problems with the record's contents, judged against the tests on disk."""
    errors = [f"{k}: missing from the record" for k in sorted(expected - rows.keys())]
    errors += [f"{k}: unexpected identifier, no such test" for k in sorted(rows.keys() - expected)]
    for k in sorted(rows.keys() & expected):
        f = rows[k]
        for i in (1, 2, 3):
            if not CELL.fullmatch(f[i]):
                errors.append(f"{k}: malformed {HEADER[i]} outcome {f[i]!r}")
        if f[4] and f[4] not in CLASSES:
            errors.append(f"{k}: unknown class {f[4]!r}")
        if f[3] != "pass" and f[4] not in CLASSES:
            errors.append(f"{k}: BloodC does not pass ({f[3]}) and the failure is unclassified")
    return errors

def write_record(rows):
    tmp = RECORD.with_suffix(".tsv.tmp")
    tmp.write_text("\t".join(HEADER) + "\n" + "\n".join("\t".join(r) for _, r in sorted(rows.items())) + "\n")
    os.replace(tmp, RECORD)

def main():
    p = argparse.ArgumentParser()
    p.add_argument("--bloodc", default=str(ROOT / "build/bloodc"))
    p.add_argument("--update", action="store_true")
    p.add_argument("--accept-regressions", action="store_true")
    a = p.parse_args()
    a.bloodc = os.path.abspath(a.bloodc)
    tests = sorted(SUITE.glob("*.c"))
    if len(tests) != TESTS:
        sys.exit(f"conformance: expected {TESTS} tests; run tools/pins.py fetch c-testsuite")
    expected = {t.stem for t in tests}
    std = ["-std=gnu11", "-w"]
    ccs = [("clang", ["clang"], std), ("gcc", ["gcc"], std), ("bloodc", [a.bloodc], [])]
    jobs = [(t, n, o, cc, f) for t in tests for n, cc, f in ccs for o in ("-O0", "-O2")]
    with cf.ThreadPoolExecutor(os.cpu_count()) as ex:
        res = dict(zip([(t.stem, n, o) for t, n, o, _, _ in jobs], ex.map(lambda j: attempt(j[3], j[4], j[0], j[2]), jobs)))
    old, problems = read_record(RECORD)
    problems += check_rows(old, expected)
    rows, bad, changed, regressions = {}, [], [], []
    for t in tests:
        k = t.stem
        cell = [f"{res[k, n, '-O0'][0]}" if res[k, n, "-O0"][0] == res[k, n, "-O2"][0] else f"{res[k, n, '-O0'][0]}/{res[k, n, '-O2'][0]}" for n, _, _ in ccs]
        prev = old.get(k)
        cls, why = (prev[4], prev[5]) if prev else ("", "")
        diag = res[k, "bloodc", "-O0"][1]
        if cell[2] == "pass": cls = why = ""
        elif cls not in CLASSES:
            bad.append(f"{k}: unclassified: {cell[2]} {diag}")
            cls = cls or "?"; why = why or diag
        if prev and prev[4] == "undefined-behavior" and prev[1:4] and all(re.fullmatch(r"pass|exit--?\d+|wrong-output|run-timeout", x) for x in cell[2].split("/")) and prev[1:3] == cell[:2]:
            # The program may do anything when it runs, and what it does depends on the LLVM version.
            # Failing to compile it is still a change.
            if cell[2] != prev[3]: print(f"note: {k} has undefined behavior: recorded {prev[3]}, got {cell[2]}")
            rows[k] = [k, *(cell if a.update else prev[1:4]), prev[4], prev[5]]
            continue
        if prev and prev[1:4] != cell:
            changed.append(f"{k}: recorded {prev[1:4]}, got {cell} {diag}")
            if prev[3] == "pass" and cell[2] != "pass": regressions.append(changed[-1])
        rows[k] = [k, *cell, cls, why]
    if a.update:
        for c in changed: print("changed", c)
        for r in problems: print("repaired record:", r)
        if regressions and not a.accept_regressions:
            print("update refused: BloodC regressed on tests it passed; investigate or pass --accept-regressions")
            for r in regressions: print("REGRESSION", r)
            return 1
        if bad:
            print("update refused: unclassified failures; classify them in the record first")
            for b in bad: print("FAIL", b)
            return 1
        write_record(rows)
        print(f"record written: {len(rows)} rows")
    else:
        for i, (n, _, _) in enumerate(ccs):
            print(f"{n}: {sum(res[t.stem, n, '-O0'][0] == res[t.stem, n, '-O2'][0] == 'pass' for t in tests)}/{len(tests)} pass at -O0 and -O2")
        for pr in problems: print("FAIL record:", pr)
        for c in changed: print("FAIL", c)
        for b in bad: print("FAIL", b)
    failed = bool(bad or changed or problems)
    print("conformance:", "FAIL" if failed and not a.update else "matches the record")
    return 1 if failed and not a.update else 0

sys.exit(main())
