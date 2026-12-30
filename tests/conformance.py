#!/usr/bin/env python3
"""Runs c-testsuite against BloodC, Clang and GCC and compares with the recorded expectations.

usage: tests/conformance.py [--bloodc PATH] [--update [--accept-regressions]]

A test passes when it compiles, exits 0 and prints exactly its .expected file. The gate fails on
any change from tests/conformance/c-testsuite.tsv, including a test that starts passing. The one
exception is the runtime outcome of an undefined-behavior test (see below), which is reported as a note.

Each compiler and each optimization level (-O0, -O2) is judged on its own:

* A program that compiled in the record and no longer compiles (refused, compile timeout, or
  compiler crash) is a compile regression. It fails the check, and --update never writes over it,
  not even with --accept-regressions.
* A BloodC test that passed in the record and now fails is a runtime regression. --update writes
  over it only with --accept-regressions.
* An undefined-behavior test may do anything when it runs, and what it does depends on the LLVM
  version, so a change between two runtime outcomes is reported as a note and the record keeps its
  value. Such a test must still compile as recorded. Only a test approved in ub-allowlist.tsv, next
  to the record, gets this treatment. The record's class column alone grants nothing: a hand-edited
  class fails the check, and a regression under an unapproved class is a regression.
* A BloodC failure needs a class and a reason in the record. An unclassified failure fails the check
  and stops --update.

The record must describe exactly the tests on disk: every test once, no other identifiers, and
every row well formed. Any violation fails the run, even when no outcome changed.

--update rewrites the record from this run, atomically, and prints every change.
"""
import argparse, concurrent.futures as cf, os, pathlib, re, signal, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
SUITE = ROOT / ".ext/c-testsuite/tests/single-exec"
RECORD = ROOT / "tests/conformance/c-testsuite.tsv"
CLASSES = {"defect", "unsupported", "undefined-behavior", "platform", "infrastructure"}
HEADER = ["test", "clang", "gcc", "bloodc", "class", "reason"]
ALLOW_HEADER = ["test", "justification"]
ALLOW_NAME = "ub-allowlist.tsv"
OUTCOME = r"(?:pass|refused|compile-timeout|run-timeout|wrong-output|compiler-crash-\d+|exit--?\d+)"
CELL = re.compile(rf"{OUTCOME}(?:/{OUTCOME})?")
NOT_COMPILED = re.compile(r"refused|compile-timeout|compiler-crash-\d+")
LEVELS = ("-O0", "-O2")
TESTS = 220
# Tests may shorten this to exercise a compile timeout without waiting a minute.
COMPILE_TIMEOUT = float(os.environ.get("BLOODC_CONFORMANCE_COMPILE_TIMEOUT", 60))
# Likewise for a program that runs too long: 20 seconds in the gate.
RUN_TIMEOUT = float(os.environ.get("BLOODC_CONFORMANCE_RUN_TIMEOUT", 20))

def run_group(args, timeout, **kw):
    """Runs a command in its own process group, so a timeout kills the compiler's children too (clang's linker, say)."""
    p = subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True, **kw)
    try:
        out, err = p.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        os.killpg(p.pid, signal.SIGKILL)
        p.communicate()
        raise
    return subprocess.CompletedProcess(args, p.returncode, out, err)

def attempt(cc, flags, src, opt):
    with tempfile.TemporaryDirectory() as d:
        exe = os.path.join(d, "t")
        try:
            c = run_group([*cc, opt, *flags, str(src), "-o", exe, "-lm"], COMPILE_TIMEOUT, text=True, cwd=d)
        except subprocess.TimeoutExpired:
            return "compile-timeout", ""
        if c.returncode:
            err = [l for l in c.stderr.splitlines() if "error" in l] or c.stderr.splitlines() or [""]
            # A compiler killed by a signal has a negative status: report it as 128 + signal, the shell's convention.
            code = c.returncode if c.returncode > 0 else 128 - c.returncode
            return "refused" if code == 1 else f"compiler-crash-{code}", err[0].replace(str(src), src.name)
        if not os.path.exists(exe):
            # A compiler that reports success without producing a program: a compile loss, not a crash of this script.
            return "refused", "no executable produced"
        try:
            r = run_group([exe], RUN_TIMEOUT, text=False, cwd=d)
        except subprocess.TimeoutExpired:
            return "run-timeout", ""
        if r.returncode:
            return f"exit-{r.returncode}", ""
        want = src.with_name(src.name + ".expected").read_bytes()
        return ("pass", "") if r.stdout + r.stderr == want else ("wrong-output", "")

def read_record(path):
    """The well-formed rows by identifier, the problems found while reading, and the duplicated identifiers."""
    if not path.exists():
        return {}, [f"{path.name}: record is missing"], set()
    lines = path.read_text().splitlines()
    errors, rows, duplicated = [], {}, set()
    if not lines or lines[0].split("\t") != HEADER:
        errors.append("record header is not " + "\t".join(HEADER))
    for n, line in enumerate(lines[1:], 2):
        f = line.split("\t")
        if len(f) != len(HEADER):
            errors.append(f"line {n}: malformed row with {len(f)} fields, expected {len(HEADER)}")
        elif f[0] in rows:
            errors.append(f"line {n}: duplicate identifier {f[0]}")
            duplicated.add(f[0])
        else:
            rows[f[0]] = f
    return rows, errors, duplicated

def read_allowlist(path):
    """The approved undefined-behavior tests with their justifications, and the problems found while reading."""
    if not path.exists():
        return {}, [f"{ALLOW_NAME} is missing: every undefined-behavior test needs an approval there"]
    lines = path.read_text().splitlines()
    errors, allow = [], {}
    if not lines or lines[0].split("\t") != ALLOW_HEADER:
        errors.append(f"{ALLOW_NAME}: header is not {chr(9).join(ALLOW_HEADER)}")
    for n, line in enumerate(lines[1:], 2):
        f = line.split("\t")
        if len(f) != len(ALLOW_HEADER):
            errors.append(f"{ALLOW_NAME} line {n}: malformed entry with {len(f)} fields, expected {len(ALLOW_HEADER)}")
        elif f[0] in allow:
            errors.append(f"{ALLOW_NAME}: duplicate entry for {f[0]}")
        elif not f[1].strip():
            errors.append(f"{ALLOW_NAME}: entry for {f[0]} gives no justification")
        else:
            allow[f[0]] = f[1]
    return allow, errors

def check_allowlist(rows, allow):
    """Every undefined-behavior row is approved, and every approval names an undefined-behavior row."""
    errors = [f"{k}: undefined-behavior class is not approved in {ALLOW_NAME}"
              for k in sorted(rows) if rows[k][4] == "undefined-behavior" and k not in allow]
    for k in sorted(allow):
        if k not in rows:
            errors.append(f"{ALLOW_NAME}: entry for {k}: no such test")
        elif rows[k][4] != "undefined-behavior":
            errors.append(f"{ALLOW_NAME}: entry for {k}: its record row is not undefined-behavior")
    return errors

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
        if f[3] != "pass" and not f[5]:
            errors.append(f"{k}: BloodC does not pass ({f[3]}) and the record gives no reason")
    return errors

def compiled(outcome):
    """Whether the program compiled, whatever it did when it ran."""
    return not NOT_COMPILED.fullmatch(outcome)

def levels(cell):
    """The outcome at -O0 and at -O2. A single outcome in a record applies to both levels."""
    a, _, b = cell.partition("/")
    return a, (b or a)

def cell_of(o0, o2):
    return o0 if o0 == o2 else f"{o0}/{o2}"

def assess(name, prev, new, tolerated, bloodc):
    """Compares one compiler's outcome for one test with its record, at each level separately.

    prev is the recorded cell or None; new is the cell from this run; tolerated is whether the test is an
    approved undefined-behavior test.
    Returns (cell to record, changes, compile regressions, runtime regressions, notes).
    """
    recorded, changes, compile_regs, runtime_regs, notes = [], [], [], [], []
    new_l = levels(new)
    prev_l = levels(prev) if prev else None
    for i, lvl in enumerate(LEVELS):
        n = new_l[i]
        if prev_l is None:
            # No usable recorded outcome: a missing, dropped or malformed cell. Such a program has no
            # recorded history to excuse a refusal, so --update must not write it.
            recorded.append(n)
            if not compiled(n):
                compile_regs.append(f"{name} {lvl}: no usable recorded outcome, now {n}")
            elif bloodc and n != "pass":
                runtime_regs.append(f"{name} {lvl}: no usable recorded outcome, now {n}")
            continue
        if prev_l[i] == n:
            recorded.append(n)
            continue
        p = prev_l[i]
        if tolerated and compiled(p) and compiled(n):
            recorded.append(p)
            notes.append(f"{name} {lvl}: undefined behavior, recorded {p}, got {n}")
            continue
        recorded.append(n)
        msg = f"{name} {lvl}: recorded {p}, got {n}"
        changes.append(msg)
        if compiled(p) and not compiled(n):
            compile_regs.append(msg)
        elif bloodc and n != "pass":
            # Any change of BloodC's outcome that is not a fix needs an explicit acceptance, whatever it was before.
            runtime_regs.append(msg)
    return cell_of(*recorded), changes, compile_regs, runtime_regs, notes

def write_record(path, rows):
    tmp = path.with_suffix(".tsv.tmp")
    tmp.write_text("\t".join(HEADER) + "\n" + "\n".join("\t".join(r) for _, r in sorted(rows.items())) + "\n")
    os.replace(tmp, path)

def main():
    p = argparse.ArgumentParser()
    p.add_argument("--bloodc", default=str(ROOT / "build/bloodc"))
    p.add_argument("--suite", help="a directory of tests to use instead of c-testsuite (for this script's own tests)")
    p.add_argument("--record", default=str(RECORD), help="the record to check or update, instead of the canonical one")
    p.add_argument("--update", action="store_true")
    p.add_argument("--accept-regressions", action="store_true")
    a = p.parse_args()
    if a.update and a.suite and pathlib.Path(a.record).resolve() == RECORD.resolve():
        sys.exit("conformance: --update with --suite needs --record; the canonical record is for the canonical suite only")
    a.bloodc = os.path.abspath(a.bloodc)
    suite, record = pathlib.Path(a.suite or SUITE).resolve(), pathlib.Path(a.record).resolve()
    tests = sorted(suite.glob("*.c"))
    if not a.suite and len(tests) != TESTS:
        sys.exit(f"conformance: expected {TESTS} tests; run tools/pins.py fetch c-testsuite")
    expected = {t.stem for t in tests}
    std = ["-std=gnu11", "-w"]
    ccs = [("clang", ["clang"], std), ("gcc", ["gcc"], std), ("bloodc", [a.bloodc], [])]
    jobs = [(t, n, o, cc, f) for t in tests for n, cc, f in ccs for o in LEVELS]
    with cf.ThreadPoolExecutor(os.cpu_count()) as ex:
        res = dict(zip([(t.stem, n, o) for t, n, o, _, _ in jobs], ex.map(lambda j: attempt(j[3], j[4], j[0], j[2]), jobs)))
    old, problems, duplicated = read_record(record)
    problems += check_rows(old, expected)
    allow, allow_problems = read_allowlist(record.with_name(ALLOW_NAME))
    problems += allow_problems + check_allowlist(old, allow)
    rows, bad, changes, compile_regs, runtime_regs, notes = {}, [], [], [], [], []
    for t in tests:
        k = t.stem
        # A duplicated identifier has no single trustworthy history, so it is judged as having none.
        prev_row = None if k in duplicated else old.get(k)
        cls, why = (prev_row[4], prev_row[5]) if prev_row else ("", "")
        tolerated = cls == "undefined-behavior" and k in allow
        recorded = {}
        for ci, (n, _, _) in enumerate(ccs, 1):
            new = cell_of(res[k, n, "-O0"][0], res[k, n, "-O2"][0])
            prev = prev_row[ci] if prev_row and CELL.fullmatch(prev_row[ci]) else None
            cell, ch, cr, rr, nt = assess(f"{k} {n}", prev, new, tolerated, n == "bloodc")
            recorded[n] = cell
            changes += ch; compile_regs += cr; runtime_regs += rr; notes += nt
        diag = res[k, "bloodc", "-O0"][1]
        if recorded["bloodc"] == "pass" and cls != "undefined-behavior":
            # An undefined-behavior row keeps its class: its runtime variation is what the class exists for.
            cls = why = ""
        elif cls not in CLASSES:
            bad.append(f"{k}: unclassified: {recorded['bloodc']} {diag}")
            cls = cls or "?"; why = why or diag
        if recorded["bloodc"] != "pass":
            # A compiler diagnostic is the current reason. Without one, a non-passing outcome is its own reason,
            # so a stale reason is reported. An undefined-behavior row keeps its human-written reason.
            if diag: why = diag
            elif not tolerated: why = recorded["bloodc"]
        rows[k] = [k, recorded["clang"], recorded["gcc"], recorded["bloodc"], cls, why]
        if prev_row and (prev_row[4], prev_row[5]) != (cls, why):
            # The class and reason are part of the record too: a stale reason is a change to report.
            changes.append(f"{k}: class and reason recorded {(prev_row[4], prev_row[5])}, computed {(cls, why)}")
    if a.update:
        for c in changes: print("changed", c)
        for c in notes: print("note:", c)
        if compile_regs:
            print("update refused: a program that compiled in the record no longer compiles; this is never accepted")
            for r in compile_regs: print("COMPILE REGRESSION", r)
            return 1
        if runtime_regs and not a.accept_regressions:
            print("update refused: BloodC regressed on tests it passed; investigate or pass --accept-regressions")
            for r in runtime_regs: print("REGRESSION", r)
            return 1
        if bad:
            print("update refused: unclassified failures; classify them in the record first")
            for b in bad: print("FAIL", b)
            return 1
        left = check_rows(rows, expected) + allow_problems + check_allowlist(rows, allow)
        if left:
            print("update refused: the record would still fail its own check")
            for r in left: print("FAIL record:", r)
            return 1
        for r in problems: print("repaired record:", r)
        write_record(record, rows)
        print(f"record written: {len(rows)} rows")
        print("conformance: matches the record")
        return 0
    for n, _, _ in ccs:
        print(f"{n}: {sum(res[t.stem, n, '-O0'][0] == res[t.stem, n, '-O2'][0] == 'pass' for t in tests)}/{len(tests)} pass at -O0 and -O2")
    for pr in problems: print("FAIL record:", pr)
    for c in compile_regs: print("FAIL compile regression:", c)
    for c in runtime_regs: print("FAIL regression:", c)
    for c in changes:
        if c not in compile_regs and c not in runtime_regs: print("FAIL", c)
    for b in bad: print("FAIL", b)
    for c in notes: print("note:", c)
    failed = bool(problems or changes or bad)
    print("conformance:", "FAIL" if failed else "matches the record")
    return 1 if failed else 0

if __name__ == "__main__":
    sys.exit(main())
