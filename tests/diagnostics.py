#!/usr/bin/env python3
"""Checks that BloodC warns on the same source lines as Clang, for the constraints both diagnose.

usage: tests/diagnostics.py [--bloodc PATH] [--make-log LOG --cwd DIR] [FILE...]

Without arguments it checks tests/c/diag/*.c. With --make-log it checks every C file in the log,
which looks for false alarms in real code. A warning on a line where Clang has none, or a missing
one, fails. So does a file that only one of them compiles. Then it checks that -W options in every order do what
they do in Clang and GCC.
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
    a, ref = lines([*CLANG, *o, f], cwd); a = {k: v for k, v in a.items() if "non-void function does not return" not in v}
    b, code = lines([cc, "-S", *o, f, "-o", "/dev/null"], cwd)
    return ([] if (ref == 0) == (code == 0) else [f"exit {code}, Clang {ref}"]) + [f"{k[0]}:{k[1]}: BloodC alone: {v}" for k, v in sorted(b.items()) if k not in a] + [f"{k[0]}:{k[1]}: Clang alone: {v}" for k, v in sorted(a.items()) if k not in b], len(b)
def options(cc):
    """Exit code and number of warnings and errors, for sequences of -W options."""
    import itertools, tempfile
    W = "discarded-qualifiers"; ws = [f"-W{W}", f"-Wno-{W}", f"-Werror={W}", f"-Wno-error={W}", "-Werror", "-Wno-error", "-w"]; bad = n = 0
    with tempfile.TemporaryDirectory() as d:
        pathlib.Path(d, "p.c").write_text("int *p; const int *q; void f(void) { p = q; }\n"); pathlib.Path(d, "w.c").write_text("#warning hello\nint x;\n")
        # Not incompatible-pointer-types: newer compilers make that one an error from the start.
        def go(c, o, f): q = subprocess.run([c, *(x.replace(W, "incompatible-pointer-types-discards-qualifiers") if c == "clang" else x for x in o), "-c", f, "-o", f"{abs(hash((c, tuple(o), f)))}.o"], cwd=d, capture_output=True, text=True); return q.returncode != 0, len(re.findall(r"^\S+:\d+(?::\d+)?: warning:", q.stderr, re.M)), len(re.findall(r"^\S+:\d+(?::\d+)?: error:", q.stderr, re.M))
        jobs = [(o, f) for k in range(4) for o in itertools.product(ws, repeat=k) for f in ("p.c",)] + [(o, "w.c") for o in ([], ["-w"], ["-Werror"], ["-Werror", "-Wno-error=cpp"], ["-Werror=cpp"], ["-Wno-cpp"], ["-Wno-cpp", "-Werror"])]
        with cf.ThreadPoolExecutor(os.cpu_count()) as ex:
            for (o, f), a, b, c in ex.map(lambda j: (j, go("clang", *j), go("gcc", *j), go(cc, *j)), jobs):
                if a != b: continue
                n += 1
                if c != a: bad += 1; print(f"FAIL {f} {' '.join(o)}: references {a}, BloodC {c}")
    print(f"warning options: {n} sequences on which Clang and GCC agree, {bad} differ"); return bad or not n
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
    print(f"diagnostics: {len(jobs)} files, {n} warnings, {bad} files differ from Clang"); return bad or not jobs or (options(cc) if not a.make_log and not a.files else 0)
if __name__ == "__main__": sys.exit(1 if main() else 0)
