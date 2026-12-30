#!/usr/bin/env python3
"""Dependency files (-MD and the options around it) must be the ones Clang writes, byte for byte.

usage: tests/deps.py [--bloodc PATH]

Runs every combination of the options in the same tree with both compilers, with BloodC's own
preprocessor and with Clang's behind it, and compares the names and contents of all files written.
Then checks that make rebuilds what it should, and nothing else.
"""
import argparse, concurrent.futures as cf, itertools, os, pathlib, shutil, subprocess, sys, tempfile, time

ROOT = pathlib.Path(__file__).resolve().parent.parent
TREE = {
    "a.c": '#include "h.h"\n#include "./h.h"\n#include "sub/deep.h"\n#include <stddef.h>\n#include <sys_a.h>\n#include "odd name.h"\n#include "do$l#r.h"\n#include <next.h>\n'
           '#if __has_include("maybe.h") && __has_include(<sys_maybe.h>) && !__has_include("none.h")\nint yes;\n#endif\n#include "is_sys.h"\n#include "once.h"\n#include "once.h"\n#include "sub/../h.h"\nint main(void) { return 0; }\n',
    "h.h": "#ifndef H\n#define H\nint h;\n#endif\n", "sub/deep.h": '#include "deeper.h"\n#include "../h.h"\n', "sub/deeper.h": "int deeper;\n",
    "odd name.h": "int odd;\n", "do$l#r.h": "int dollar;\n", "maybe.h": "#error never read\n", "pre.h": "int pre;\n", "once.h": "#pragma once\nint once;\n",
    "is_sys.h": '#pragma GCC system_header\n#include "from_sys.h"\n', "from_sys.h": "int from_sys;\n",
    "inc/next.h": "#include_next <next.h>\nint next1;\n", "sysd/next.h": "int next2;\n", "sysd/sys_a.h": '#include "sys_b.h"\n#include <via.h>\n', "sysd/sys_b.h": "int sys_b;\n",
    "inc/via.h": "int via;\n", "sysd/sys_maybe.h": "", "s.c": '#include <next.h>\n#include <via.h>\n#include <sys_a.h>\n#include <limits.h>\n#include <stdio.h>\n#include "next.h"\n', "sub/b.c": '#include "deep.h"\nint b;\n',
}
BASE = ["-Iinc", "-isystem", "sysd", "-include", "pre.h"]
MODES = [["-MD"], ["-MMD"], ["-MD", "-MMD"], ["-Wp,-MD,w p.d"], ["-Wp,-MMD,w.d"], ["-M"], ["-MM"]]
OUTS = [[], ["-o", "o/x.o"], ["-o", "o.d1/noext"], ["-o", "two.dots.o"]]
FILES = [[], ["-MF", "o/m.d"], ["-MFjoined.d"], ["-MFjoined.o"]]
TARGETS = [[], ["-MT", "t 1$"], ["-MQ", "q 1$ #\\ x"], ["-MT", "one", "-MQ", "a$b", "-MTthree", "-MP"], ["-MP"], ["-MTobj/joined.o", "-MQlib.a"]]
STAGES = [["-c"], ["-S"], ["-E"]]
def plant(d):
    for n, s in TREE.items(): p = d / n; p.parent.mkdir(parents=True, exist_ok=True); p.write_text(s)
    for n in ("o", "o.d1"): (d / n).mkdir()
    (d / "link").symlink_to("inc")
def outcome(cc, args, env):
    with tempfile.TemporaryDirectory() as t:
        d = pathlib.Path(t) / "w"; d.mkdir(); plant(d)
        r = subprocess.run([*cc, *args], cwd=d, capture_output=True, env={**os.environ, **env})
        files = {str(p.relative_to(d)): p.read_bytes() for p in d.rglob("*") if p.is_file() and str(p.relative_to(d)) not in TREE}
        # Objects, assembly and LLVM IR differ between compilers; which files exist must not.
        only = any(a in ("-M", "-MM") for a in args)
        return r.returncode, {k: v if b": a.c" in v or b": sub/b.c" in v or b": s.c" in v or b" \\\n" in v[:400] else b"" for k, v in files.items()}, r.stdout if only else b"", r.stderr
def cases():
    for m, o, f, t, s in itertools.product(MODES, OUTS, FILES, TARGETS, STAGES):
        only = m[0] in ("-M", "-MM")
        if m[0].startswith("-Wp") and f: continue
        if only and s != ["-c"]: continue
        if s == ["-E"] and o: continue
        yield [*BASE, *m, *o, *f, *t, *([] if only else s), "a.c"]
    for m in MODES: yield [*BASE, *m, "-c", "sub/b.c"]
    yield ["-MD", "-nostdinc", "-c", "sub/b.c"]
# Which header is found, through the list of files. Repeated, missing and linked directories count.
SEARCH = [["-Iinc", "-Isysd"], ["-Isysd", "-Iinc"], ["-Iinc", "-isystem", "sysd", "-Isysd"], ["-Isysd", "-Iinc", "-isystem", "sysd"], ["-Ilink", "-isystem", "inc", "-isystem", "sysd"], ["-Iinc", "-Ilink", "-Isysd"],
          ["-iquote", "inc", "-isystem", "sysd", "-Iinc"], ["-idirafter", "sysd", "-Iinc"], ["-idirafter", "inc", "-isystem", "sysd", "-idirafter", "sysd"], ["-Igone", "-Iinc", "-isystem", "gone", "-isystem", "sysd"], ["-I/usr/include", "-Iinc", "-Isysd"], ["-Isysd/", "-I./inc", "-Iinc/../sysd"]]
ENVS = [{}, {"CPATH": "inc:sysd"}, {"CPATH": "sysd:inc"}, {"C_INCLUDE_PATH": "inc:sysd"}, {"C_INCLUDE_PATH": "sysd:inc"}, {"CPATH": "link::gone", "C_INCLUDE_PATH": "sysd:"}, {"CPATH": ""}]
def searches():
    for d in SEARCH:
        for e in ENVS:
            for m in ("-MD", "-MMD"): yield [*d, m, "-c", "s.c"], e
    for e in ENVS[1:6]: yield ["-MD", "-c", "s.c"], e
def fix(args):
    """`-S` names its output differently: Clang writes assembly, BloodC LLVM IR."""
    return [*args, "-o", "a.s"] if "-S" in args and "-o" not in args and "-E" not in args else args
def by_make(cc):
    """Returns what went wrong, or None. Touches a file and looks at what make then rebuilds."""
    if not shutil.which("make"): return "make is not installed"
    with tempfile.TemporaryDirectory() as t:
        d = pathlib.Path(t); (d / "m").mkdir()
        (d / "x.c").write_text('#include "x.h"\n#include "both.h"\nint x(void) { return X; }\n'); (d / "y.c").write_text('#include "both.h"\nint x(void);\nint main(void) { return x() - 3; }\n')
        (d / "x.h").write_text("#define X 3\n"); (d / "both.h").write_text("")
        (d / "Makefile").write_text(f"p: m/x.o m/y.o\n\t{cc} $^ -o $@\nm/%.o: %.c\n\t{cc} -c $< -o $@ -MMD -MP\n-include m/x.d m/y.d\n")
        def make(): r = subprocess.run(["make", "-j2"], cwd=d, capture_output=True, text=True); return r.returncode, sorted(n for n in "xy" if f"-c {n}.c" in r.stdout), r.stderr
        old = time.time() - 100
        def settle():
            for i, n in enumerate(["x.c", "y.c", "x.h", "both.h", "m/x.d", "m/y.d", "m/x.o", "m/y.o", "p"]):
                if (d / n).exists(): os.utime(d / n, (old + i, old + i))
        for what, change, want in [("first build", lambda: None, ["x", "y"]), ("no change", lambda: None, []), ("x.h", lambda: (d / "x.h").touch(), ["x"]), ("both.h", lambda: (d / "both.h").touch(), ["x", "y"]),
                                   ("deleted header", lambda: ((d / "both.h").unlink(), (d / "x.c").write_text('#include "x.h"\nint x(void) { return X; }\n'), (d / "y.c").write_text("int x(void);\nint main(void) { return x() - 3; }\n")), ["x", "y"])]:
            settle(); change(); code, got, err = make()
            if code or got != want: return f"{what}: rebuilt {got}, expected {want}, exit {code} {err[:300]}"
        return None if subprocess.run([d / "p"]).returncode == 0 else "the program is wrong"
def main():
    p = argparse.ArgumentParser(); p.add_argument("--bloodc", default=str(ROOT / "build/bloodc")); b = os.path.abspath(p.parse_args().bloodc)
    todo = [(fix(c), {}) for c in cases()] + list(searches()); bad = 0
    def one(j):
        args, env = j; want = outcome(["clang", "-w"], args, env)
        return j, want, [(n, outcome([b, "-w", *x], args, env)) for n, x in (("own", []), ("clang behind", ["-fpreprocessor=clang"]))]
    with cf.ThreadPoolExecutor(os.cpu_count()) as ex:
        for args, want, gots in ex.map(one, todo):
            if want[0]: bad += 1; print("FAIL: clang refuses", args, want[3].decode()[:200])
            for n, g in gots:
                if g[:3] == want[:3]: continue
                bad += 1
                if bad > 6: continue
                print(f"FAIL {n}: {args}\n  exit {want[0]} vs {g[0]} {g[3].decode()[:200]}")
                for k in sorted({*want[1], *g[1]}):
                    if want[1].get(k) != g[1].get(k): print(f"  {k}\n    clang : {want[1].get(k)}\n    bloodc: {g[1].get(k)}")
                if want[2] != g[2]: print("  stdout\n    clang : ", want[2], "\n    bloodc:", g[2])
    for z in ("0", "86399", "1766793600", "4102444799"):
        with tempfile.TemporaryDirectory() as t:
            pathlib.Path(t, "d.c").write_text("__DATE__ __TIME__\n")
            x, y = (subprocess.run([c, "-E", "d.c"], cwd=t, capture_output=True, text=True, env={**os.environ, "SOURCE_DATE_EPOCH": z}).stdout.split("\n") for c in ("clang", b))
            if [l for l in x if l[:1] == '"'] != [l for l in y if l[:1] == '"']: bad += 1; print("FAIL SOURCE_DATE_EPOCH", z, x, y)
    with tempfile.TemporaryDirectory() as t:
        # A device must be written to, not replaced. As root, replacing it would work.
        dev = os.stat("/dev/null"); pathlib.Path(t, "n.c").write_text("int x;\n")
        for a in (["-S", "-o", "/dev/null"], ["-c", "-o", "/dev/null"], ["-E", "-o", "/dev/null"], ["-c", "-MD", "-MF", "/dev/null"]):
            q = subprocess.run([b, *a, "n.c"], cwd=t, capture_output=True, text=True, env={**os.environ, "TMPDIR": t}); now = os.stat("/dev/null")
            if q.returncode or (now.st_ino, now.st_rdev, now.st_mode) != (dev.st_ino, dev.st_rdev, dev.st_mode): bad += 1; print("FAIL", a, q.returncode, q.stderr[:200])
        if list(pathlib.Path(t).glob("*.ll")): bad += 1; print("FAIL a temporary file is left")
    e = by_make(b)
    if e: bad += 1; print("FAIL make:", e)
    print(f"dependency files: {len(todo)} option sets, {bad} failed" + ("" if e else "; make rebuilds the right files"))
    return bad != 0
if __name__ == "__main__": sys.exit(main())
