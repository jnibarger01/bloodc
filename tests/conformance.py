#!/usr/bin/env python3
"""Runs c-testsuite against BloodC, Clang and GCC and compares with the recorded expectations.

usage: tests/conformance.py [--bloodc PATH] [--update]

A test passes when it compiles, exits 0 and prints exactly its .expected file. The gate fails on
any change from tests/conformance/c-testsuite.tsv, including a test that starts passing, so the
record cannot go stale. The exception is a test classed as undefined behavior, which may do
anything when run but must still compile. Every BloodC failure needs a class and a reason in that file.
"""
import argparse, concurrent.futures as cf, os, pathlib, re, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
SUITE = ROOT / ".ext/c-testsuite/tests/single-exec"
RECORD = ROOT / "tests/conformance/c-testsuite.tsv"
CLASSES = {"defect", "unsupported", "undefined-behavior", "platform", "infrastructure"}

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

def main():
    p = argparse.ArgumentParser()
    p.add_argument("--bloodc", default=str(ROOT / "build/bloodc"))
    p.add_argument("--update", action="store_true")
    a = p.parse_args()
    a.bloodc = os.path.abspath(a.bloodc)
    tests = sorted(SUITE.glob("*.c"))
    if len(tests) != 220:
        sys.exit("conformance: expected 220 tests; run tools/pins.py fetch c-testsuite")
    std = ["-std=gnu11", "-w"]
    ccs = [("clang", ["clang"], std), ("gcc", ["gcc"], std), ("bloodc", [a.bloodc], [])]
    jobs = [(t, n, o, cc, f) for t in tests for n, cc, f in ccs for o in ("-O0", "-O2")]
    with cf.ThreadPoolExecutor(os.cpu_count()) as ex:
        res = dict(zip([(t.stem, n, o) for t, n, o, _, _ in jobs], ex.map(lambda j: attempt(j[3], j[4], j[0], j[2]), jobs)))
    old = {}
    if RECORD.exists():
        for l in RECORD.read_text().splitlines()[1:]:
            f = l.split("\t")
            old[f[0]] = f[1:]
    rows, bad = [], []
    for t in tests:
        k = t.stem
        cell = [f"{res[k, n, '-O0'][0]}" if res[k, n, "-O0"][0] == res[k, n, "-O2"][0] else f"{res[k, n, '-O0'][0]}/{res[k, n, '-O2'][0]}" for n, _, _ in ccs]
        cls, why = (old[k][3], old[k][4]) if k in old else ("", "")
        diag = res[k, "bloodc", "-O0"][1]
        if cell[2] == "pass": cls = why = ""
        elif cls not in CLASSES:
            bad.append(f"{k}: unclassified: {cell[2]} {diag}")
            cls = cls or "?"; why = why or diag
        if k in old and old[k][3] == "undefined-behavior" and old[k][:2] == cell[:2] and all(re.fullmatch(r"pass|exit--?\d+|wrong-output|run-timeout", x) for x in cell[2].split("/")):
            # The program may do anything when it runs, and what it does depends on the LLVM version.
            # Failing to compile it is still a change.
            if cell[2] != old[k][2]: print(f"note: {k} has undefined behavior: recorded {old[k][2]}, got {cell[2]}")
            rows.append("\t".join([k, *(cell if a.update else old[k][:3]), old[k][3], old[k][4]]))
            continue
        if k in old and old[k][:3] != cell and not a.update: bad.append(f"{k}: recorded {old[k][:3]}, got {cell} {diag}")
        rows.append("\t".join([k, *cell, cls, why]))
    if a.update:
        RECORD.write_text("test\tclang\tgcc\tbloodc\tclass\treason\n" + "\n".join(rows) + "\n")
    for i, (n, _, _) in enumerate(ccs):
        print(f"{n}: {sum(res[t.stem, n, '-O0'][0] == res[t.stem, n, '-O2'][0] == 'pass' for t in tests)}/{len(tests)} pass at -O0 and -O2")
    for b in bad: print("FAIL", b)
    print("conformance:", "FAIL" if bad else "matches the record")
    return 1 if bad else 0

sys.exit(main())
