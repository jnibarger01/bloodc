#!/usr/bin/env python3
"""Differential fuzzing of macro expansion and #if against Clang and GCC.

usage: tests/fuzz_macros.py [--bloodc PATH] [--start N] [--count N] [--emit SEED]

Programs define object-like, function-like, variadic and self-referential macros that use `#` and
`##`, and call them with nested, empty and multi-line arguments. Only the tokens are compared. A
seed counts when Clang and GCC agree.
"""
import argparse, concurrent.futures as cf, os, pathlib, random, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tests")); sys.dont_write_bytecode = True
from preprocess import tokens

def gen(seed):
    r = random.Random(seed); o, ms = [], {}
    names = [f"M{i}" for i in range(9)]
    atom = lambda: r.choice(["a", "b", "1", "2.5e", "+", "-", "x1", '"s\\"t"', "'c'", "->", ".", "0x1f", "__LINE__", "__COUNTER__", "(", "[", ";"])
    def use(d):
        n = r.choice(names)
        if r.random() < .3 or n not in ms: return n
        k = ms[n]
        if k is None: return n
        c = k[0] + (r.randint(-1, 2) if k[1] else 0)
        args = [arg(d - 1) for _ in range(max(c, 0 if k[0] == 0 else 1))]
        return f"{n}{r.choice(['', ' ', chr(10) if d == 3 else ' '])}({r.choice([',', ' , '] + ([','+chr(10)] if d == 3 else [])).join(args)})"
    def arg(d):
        if r.random() < .15: return ""
        return " ".join(use(d) if d > 0 and r.random() < .5 else r.choice(["a", "b", "7", "(p, q)", "x", '"q"', "-", "__LINE__", "__COUNTER__"]) for _ in range(r.randint(1, 3)))
    def define(n):
        kind = r.random()
        if kind < .35: ms[n] = None; o.append(f"#define {n} " + " ".join(r.choice([atom(), r.choice(names)]) if x != "(" else "(" for x in range(r.randint(0, 4)))); return
        np = r.randint(0, 3); va = r.random() < .4; ps = [f"p{i}" for i in range(np)]; vn = "__VA_ARGS__"
        body = []
        for _ in range(r.randint(0, 6)):
            w = r.random(); p = r.choice(ps + ([vn] if va else [])) if ps or va else None
            if p and w < .4: body.append(p)
            elif p and w < .5: body.append("#" + r.choice(["", " "]) + p)
            elif p and w < .65: body.append(f"{r.choice([p, 'k', 'M'])} ## {r.choice([p, '3', 'z', r.choice(ps) if ps else p])}")
            elif va and w < .7: body.append(", ## __VA_ARGS__")
            elif w < .85: n2 = r.choice(names); k = ms.get(n2); body.append(n2 if not k or r.random() < .3 else f"{n2}({', '.join(r.choice(ps + ['e', '']) if ps else 'e' for _ in range(max(k[0], 1)))})")
            else: body.append(atom())
        ms[n] = (np + va, va); o.append(f"#define {n}({', '.join(ps + (['...'] if va else []))}) " + " ".join(body))
    for n in names: define(n)
    def expr(d):
        if d == 0: return r.choice(["0", "1", "-1", "3u", "'a'", "'\\n'", "0x10", "2147483647", "M0x", "defined M1", "defined(M0x)", "18446744073709551615u", "1l", "010"])
        k = r.random()
        if k < .7: return f"({expr(d - 1)} {r.choice(['+', '-', '*', '<', '>', '<=', '>=', '==', '!=', '&', '|', '^', '&&', '||'])} {expr(d - 1)})"
        if k < .8: return f"({expr(d - 1)} {r.choice(['<<', '>>'])} {r.randint(0, 40)})"
        if k < .9: return f"({r.choice(['!', '~', '-', '+'])}{expr(d - 1)})"
        return f"({expr(d - 1)} ? {expr(d - 1)} : {expr(d - 1)})"
    for i in range(12):
        w = r.random()
        if w < .15: n = r.choice(names); o.append(f"#undef {n}"); ms.pop(n, None); define(n)
        elif w < .35: o += [f"#if {expr(3)}", f"T{i} {use(2)}", r.choice([f"#elif {expr(2)}", "#elif 1", "#else"]), f"U{i}", "#endif"]
        else: o.append(f"L{i} {use(3)} ;")
    return "\n".join(o) + "\n"

def one(seed, cc, d):
    f = f"{d}/{seed}.c"; open(f, "w").write(gen(seed)); r = []
    for x in (["clang", "-w", "-E"], ["gcc", "-w", "-E"], [cc, "-E", "-fpreprocessor=own"]):
        q = subprocess.run([*x, f], capture_output=True, timeout=60)
        if x[0] == cc and q.returncode not in (0, 1): return seed, "FAIL", f"compiler crash, exit {q.returncode}: {q.stderr.decode()[:200]}"
        # Pasting two tokens into something that is not one is undefined; GCC goes on, so compare refusals only.
        r.append(None if q.returncode else [t[0] for t in tokens(q.stdout)])
    if r[0] != r[1]: return seed, "references differ" if r[0] and r[1] else "refused by a reference", ""
    if r[0] is None: return seed, ("both refuse" if r[2] is None else "FAIL"), "accepted what Clang and GCC refuse"
    if r[2] == r[0]: return seed, "agree", ""
    if r[2] is None: return seed, "FAIL", "refused: " + q.stderr.decode()[:200]
    k = next((i for i, (a, b) in enumerate(zip(r[0], r[2])) if a != b), min(len(r[0]), len(r[2])))
    return seed, "FAIL", f"token {k}: want {b' '.join(r[0][max(k - 4, 0):k + 4]).decode()!r}, got {b' '.join(r[2][max(k - 4, 0):k + 4]).decode()!r}"

if __name__ == "__main__":
    p = argparse.ArgumentParser(); p.add_argument("--bloodc", default=str(ROOT / "build/bloodc")); p.add_argument("--start", type=int, default=1); p.add_argument("--count", type=int, default=500); p.add_argument("--emit", type=int)
    a = p.parse_args()
    if a.emit is not None: print(gen(a.emit)); sys.exit()
    tally = {}
    with tempfile.TemporaryDirectory() as d, cf.ThreadPoolExecutor(os.cpu_count()) as ex:
        for s, k, why in ex.map(lambda s: one(s, os.path.abspath(a.bloodc), d), range(a.start, a.start + a.count)):
            tally[k] = tally.get(k, 0) + 1
            if k == "FAIL": print(f"FAIL seed {s}: {why}")
    print("macro fuzz: " + ", ".join(f"{v} {k}" for k, v in sorted(tally.items())))
    sys.exit("FAIL" in tally or "agree" not in tally)
