#!/usr/bin/env python3
"""Measures how much of the pinned, unmodified CPython release BloodC can compile.

usage: tools/cpython_scan.py [--bloodc PATH] [--ref DIR] [--obj DIR]

DIR (default .ext/cpy-ref) is a finished out-of-tree CPython build whose make.log lists every
compile command. Each unit is compiled with the same -D, -I and -std flags. Reports the first
diagnostic per unit, grouped, because a header blocker hides whatever comes after it.
"""
import argparse, collections, concurrent.futures as cf, os, pathlib, re, shlex, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
p = argparse.ArgumentParser()
p.add_argument("--bloodc", default=str(ROOT / "build/bloodc"))
p.add_argument("--ref", default=str(ROOT / ".ext/cpy-ref"))
p.add_argument("--obj", default=str(ROOT / ".ext/cpy-obj"))
p.add_argument("--opt", default="-O0")
a = p.parse_args()
units = {}
for line in open(os.path.join(a.ref, "make.log")):
    if re.match(r"(clang|gcc|\S*bloodc) .* -c ", line):
        w = shlex.split(line)
        src = next(x for x in w if x.endswith(".c"))
        out = w[w.index("-o") + 1]
        units[out] = (src, [x for x in w if x[:2] in ("-D", "-I", "-U") or x.startswith("-std=")])

def go(item):
    out, (src, flags) = item
    dst = os.path.join(a.obj, out.replace("../", ""))
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    try:
        r = subprocess.run([a.bloodc, "-c", a.opt, *flags, src, "-o", dst], cwd=a.ref, capture_output=True, text=True, timeout=300)
    except subprocess.TimeoutExpired:
        return src, 124, "timeout"
    return src, r.returncode, next((l for l in r.stderr.splitlines() if "error" in l), r.stderr[:200])

with cf.ThreadPoolExecutor(os.cpu_count()) as ex:
    res = list(ex.map(go, units.items()))
ok = sum(c == 0 for _, c, _ in res)
print(f"{ok}/{len(res)} units compile")
g = collections.defaultdict(list)
for s, c, e in res:
    if c: g[re.sub(r"^\S*?/?([^/ ]+:\d+: )", r"\1", e)].append(os.path.basename(s))
for e, f in sorted(g.items(), key=lambda x: -len(x[1])): print(f"{len(f):4} {e}   [{', '.join(f[:3])}]")
sys.exit(0 if ok == len(res) else 1)
