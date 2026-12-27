#!/usr/bin/env python3
"""Checks that BloodC warns on the same source lines as Clang, for the constraints both diagnose.

usage: tests/diagnostics.py [--bloodc PATH] [--make-log LOG --cwd DIR] [FILE...]

Without arguments it checks tests/c/diag/*.c. With --make-log it checks every C file in the log,
which looks for false alarms in real code. A warning on a line where Clang has none, or a missing
one, fails.
"""
import argparse, concurrent.futures as cf, os, pathlib, re, shlex, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CLANG = ["clang", "-fsyntax-only", "-std=gnu11", "-Wno-everything", "-fno-caret-diagnostics", "-ferror-limit=0"] + ["-W" + x for x in
    "incompatible-pointer-types int-conversion return-type return-mismatch pointer-sign pointer-integer-compare compare-distinct-pointer-types pointer-type-mismatch".split()] + [
    "-Wno-error=" + x for x in "int-conversion return-type incompatible-function-pointer-types incompatible-pointer-types return-mismatch".split()]
def lines(a, cwd):
    q = subprocess.run(a, capture_output=True, text=True, cwd=cwd, errors="replace"); r = {}
    for m in re.finditer(r"^(.*?):(\d+)(?::\d+)?: (warning|error): (.*)$", q.stderr, re.M): r.setdefault((os.path.basename(m[1]), int(m[2])), m[4])
    return r, q.returncode
def one(cc, f, o, cwd):
    # `return` without a value, and falling off the end, are not constraint violations.
    a = {k: v for k, v in lines([*CLANG, *o, f], cwd)[0].items() if "non-void function does not return" not in v}
    b, code = lines([cc, "-S", *o, f, "-o", "/dev/null"], cwd)
    return [f"{k[0]}:{k[1]}: BloodC alone: {v}" for k, v in sorted(b.items()) if k not in a] + [f"{k[0]}:{k[1]}: Clang alone: {v}" for k, v in sorted(a.items()) if k not in b], len(b)
def main():
    p = argparse.ArgumentParser(); p.add_argument("--bloodc", default=str(ROOT / "build/bloodc")); p.add_argument("--make-log"); p.add_argument("--cwd", default="."); p.add_argument("files", nargs="*")
    a = p.parse_args(); jobs = []; cc = os.path.abspath(a.bloodc)
    if a.make_log:
        for l in open(a.make_log, errors="replace"):
            try: w = shlex.split(l)
            except ValueError: continue
            c = [x for x in w if x.endswith(".c")]
            if len(c) != 1 or "-c" not in w or "bloodc" not in w[0] or any(j[0] == c[0] for j in jobs): continue
            o = []; it = iter(w[1:])
            for x in it:
                if x in ("-I", "-D", "-U", "-include"): o += [x, next(it)]
                elif x[:2] in ("-I", "-D", "-U") or x == "-fPIC": o.append(x)
            jobs.append((c[0], o))
    else: jobs = [(os.path.abspath(f), []) for f in a.files or sorted(map(str, (ROOT / "tests/c/diag").glob("*.c")))]
    bad = n = 0
    with cf.ThreadPoolExecutor(os.cpu_count()) as ex:
        for j, (d, k) in zip(jobs, ex.map(lambda j: one(cc, *j, a.cwd), jobs)):
            n += k; bad += bool(d)
            if d: print(f"FAIL {j[0]}\n  " + "\n  ".join(d[:12]))
    print(f"diagnostics: {len(jobs)} files, {n} warnings, {bad} files differ from Clang"); return bad or not jobs
if __name__ == "__main__": sys.exit(1 if main() else 0)
