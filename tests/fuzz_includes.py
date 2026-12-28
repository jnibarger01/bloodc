#!/usr/bin/env python3
"""Differential fuzzing of #include against Clang and GCC.

usage: tests/fuzz_includes.py [--bloodc PATH] [--start N] [--count N] [--keep DIR]

Each seed is a tree of headers with include guards, #pragma once, #include_next, __has_include,
symbolic and hard links, and several spellings of the same path, searched through -I, -isystem,
-iquote and -include. The tokens must be those of Clang and GCC, and the dependency file must list the
files that Clang's does. A seed counts when Clang and GCC agree on the tokens.

One exception: when a file is reached by two paths, Clang looks for its includes next to the first, GCC
and BloodC next to the one that was used. In a tree with links, the list may therefore differ from
Clang's, but it must have every file that GCC lists.
"""
import argparse, concurrent.futures as cf, os, pathlib, random, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tests")); sys.dont_write_bytecode = True
from preprocess import tokens
DIRS = [".", "inc", "sub", "inc/linux", "sys"]
# GCC includes this one by itself.
PREDEF = {os.stat(p).st_ino for p in ["/usr/include/stdc-predef.h"] if os.path.exists(p)}
def plant(seed, d):
    """Writes the tree and returns the options."""
    r = random.Random(seed); names = ["a.h", "b.h", "c.h", "unix.h"]; n = [0]
    def ref():
        x = r.choice(names); w = r.random()
        if w < .4: x = r.choice(["", "./", "inc/", "sub/", "linux/", "../", "inc/../", ".//"]) + x
        return x
    def quoted(): x = ref(); return f'"{x}"' if r.random() < .55 else f"<{x}>"
    def line(main):
        n[0] += 1; w = r.random(); h = quoted()
        if w < .35: return [f"#if __has_include({h})", f"#include {h}", "#else", f"none{n[0]}", "#endif"]
        if w < .45: return [f"#if __has_include_next({h})", f"#include_next {h}", "#endif"] if not main else [f"m{n[0]}"]
        if w < .55: return [f"#if __has_include({h}) {r.choice(['&&', '||'])} __has_include( {quoted()} )", f"yes{n[0]}", "#endif"]
        if w < .62: return [f"#define H{n[0]} {h}", f"#if __has_include(H{n[0]})", f"#include H{n[0]}", "#endif"]
        if w < .7: return ["N(__COUNTER__) __INCLUDE_LEVEL__"]
        if w < .76: return ["__FILE__ __LINE__"]
        return [f"t{n[0]} unix linux"]
    def header():
        b = [f"h{n[0]}"] + [l for _ in range(r.randint(0, 3)) for l in line(False)]; n[0] += 1; k = r.random()
        if k < .35: return ["#pragma once", *b]
        if k < .7: return [f"#ifndef G{n[0]}", f"#define G{n[0]}", *b, "#endif"]
        # Without a guard, a depth limit keeps recursion finite.
        return ["#if __INCLUDE_LEVEL__ < 4", *b, "#endif"]
    for x in DIRS: (d / x).mkdir(parents=True, exist_ok=True)
    made = []
    for x in DIRS:
        for h in names:
            p = d / x / h; w = r.random()
            if w < .5: p.write_text("\n".join(header()) + "\n"); made.append(p)
            elif w < .62 and made: p.symlink_to(os.path.relpath(r.choice(made), p.parent))
            elif w < .7 and made: os.link(r.choice(made), p)
    (d / "m.c").write_text("#define N(x) x x\n" + "\n".join(l for _ in range(r.randint(3, 7)) for l in line(True)) + "\n")
    o = []
    for x in ("inc", "sub", "sys"):
        if r.random() < .75: o += [r.choice(["-I", "-I", "-isystem", "-iquote", "-idirafter"]), x]
    for _ in range(r.choice([0, 0, 1, 2])): o += ["-include", r.choice(["", "./", "sub/"]) + r.choice(names)]
    return o + ["-std=" + r.choice(["gnu11", "c11"])]
def one(seed, cc, keep):
    with tempfile.TemporaryDirectory() as t:
        d = pathlib.Path(keep or t) / str(seed); d.mkdir(parents=True); o = plant(seed, d); r, deps = [], []
        for c in ("clang", "gcc", cc):
            q = subprocess.run([c, "-w", "-E", *o, "-MD", "-MF", "d", "m.c"], cwd=d, capture_output=True, timeout=60)
            if c == cc and q.returncode not in (0, 1): return seed, "FAIL", f"compiler crash, exit {q.returncode}: {q.stderr.decode()[:200]}"
            # They spell __FILE__ differently for a header next to its includer.
            r.append(None if q.returncode else [b'"' + os.path.normpath(x[0][1:-1]) + b'"' if x[0][:1] == b'"' else x[0] for x in tokens(q.stdout)]); deps.append({os.stat(d / x).st_ino for x in (d / "d").read_text().split(":", 1)[1].replace("\\\n", " ").split()} if (d / "d").exists() and not q.returncode else None)
            if (d / "d").exists(): (d / "d").unlink()
        hs = [os.stat(p).st_ino for p in d.rglob("*.h") if p.exists()]; linked = len(hs) != len(set(hs))
    if r[0] != r[1]: return seed, "references differ", ""
    if r[0] is None: return seed, ("both refuse" if r[2] is None else "FAIL"), "accepted what Clang and GCC refuse"
    if r[2] is None: return seed, "FAIL", "refused: " + q.stderr.decode()[:200]
    if r[2] != r[0]:
        k = next((i for i, (a, b) in enumerate(zip(r[0], r[2])) if a != b), min(len(r[0]), len(r[2])))
        return seed, "FAIL", f"token {k}: want {b' '.join(r[0][max(k - 4, 0):k + 6]).decode()!r}, got {b' '.join(r[2][max(k - 4, 0):k + 6]).decode()!r}"
    if deps[2] != deps[0] and not (linked and deps[1] - PREDEF <= deps[2]): return seed, "FAIL", f"lists other files than Clang: {len(deps[0])} and {len(deps[2])}"
    return seed, "agree", ""
if __name__ == "__main__":
    p = argparse.ArgumentParser(); p.add_argument("--bloodc", default=str(ROOT / "build/bloodc")); p.add_argument("--start", type=int, default=1); p.add_argument("--count", type=int, default=300); p.add_argument("--keep"); a = p.parse_args()
    tally = {}; shown = 0
    with cf.ThreadPoolExecutor(os.cpu_count()) as ex:
        for s, k, why in ex.map(lambda s: one(s, os.path.abspath(a.bloodc), a.keep), range(a.start, a.start + a.count)):
            tally[k] = tally.get(k, 0) + 1
            if k == "FAIL" and shown < 8: shown += 1; print(f"FAIL seed {s}: {why}")
    print("include fuzz: " + ", ".join(f"{v} {k}" for k, v in sorted(tally.items())))
    sys.exit("FAIL" in tally or "agree" not in tally)
