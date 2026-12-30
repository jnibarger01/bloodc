#!/usr/bin/env python3
"""Differential fuzzing of Microsoft struct layout: `ms_struct` with packing and bit-fields.

usage: tests/fuzz_ms.py [--bloodc PATH] [--start N] [--count N] [--emit SEED]

GCC and Clang lay many of these out differently, so tests/fuzz_layout.py cannot use them. Here,
BloodC must match both where they agree. Where they do not, it must match one of them or refuse.
A layout that neither compiler produces is a failure. BloodC cannot always tell where they agree, so
it may refuse up to 2% of those structs too. Each seed is a file of 40 structs.
"""
import argparse, concurrent.futures as cf, os, pathlib, random, re, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
N = 40
def gen(seed):
    """One (definition, use) pair for each struct; a definition is a single line."""
    r = random.Random(seed); out = []
    for k in range(N):
        fs, ini = [], []
        for i in range(r.randint(2, 6)):
            t, w = r.choice([("char", 8), ("short", 16), ("int", 32), ("long", 64)]); a = " __attribute__((packed))" if r.random() < .35 else ""
            if r.random() > .65: fs.append(f"unsigned {t} f{i}{a};"); ini.append((i, r.getrandbits(w))); continue
            if r.random() < .12: fs.append(f"unsigned {t} : 0{a};"); continue
            b = r.randint(1, w); fs.append(f"unsigned {t} f{i} : {b}{a};"); ini.append((i, r.getrandbits(b)))
        pk = r.choice(["", "", "", "1", "2", "4", "8"]); whole = ", packed" if r.random() < .1 else ""
        out.append((f'_Pragma("pack({pk})") struct __attribute__((ms_struct{whole})) S{k} {{ {" ".join(fs)} }}; struct A{k} {{ char c; struct S{k} s; }}; _Pragma("pack()")',
                    f"{{ struct S{k} s; memset(&s, 0, sizeof s); {' '.join(f's.f{i} = {v}ul;' for i, v in ini)} show({k}, &s, sizeof s, _Alignof(struct S{k}), sizeof(struct A{k})); }}"))
    return out
HEAD = '#include <stdio.h>\n#include <string.h>\nstatic void show(int k, void *p, unsigned long s, unsigned long a, unsigned long in) { unsigned char *b = p; printf("%d size %lu align %lu nested %lu bytes ", k, s, a, in); for (unsigned long i = 0; i < s; i++) printf("%02x", b[i]); puts(""); }\n'
def program(items, skip=()):
    # A skipped struct leaves an empty line, so that line numbers still give the struct.
    return HEAD + "\n".join("" if k in skip else d for k, (d, _) in enumerate(items)) + "\nint main(void) {\n" + "\n".join("" if k in skip else u for k, (_, u) in enumerate(items)) + "\nreturn 0; }\n"
def results(exe):
    q = subprocess.run([exe], capture_output=True, text=True, timeout=20)
    return None if q.returncode else {int(l.split()[0]): l for l in q.stdout.splitlines()}
def one(seed, cc, d):
    items, src, exe = gen(seed), f"{d}/{seed}.c", f"{d}/{seed}.x"; tally, bad, ref = {}, [], []
    for c in ("gcc", "clang"):
        pathlib.Path(src).write_text(program(items))
        got = results(exe) if subprocess.run([c, "-w", src, "-o", exe], capture_output=True).returncode == 0 else None
        if not got or len(got) != N: return {"unusable": N}, []
        ref.append(got)
    refused = set()
    while True:
        pathlib.Path(src).write_text(program(items, refused)); q = subprocess.run([cc, "-w", src, "-o", exe], capture_output=True, text=True)
        if q.returncode == 0: break
        m = re.search(r"\.c:(\d+): error: .*GCC and Clang disagree", q.stderr); k = int(m[1]) - 1 - HEAD.count("\n") if m else -1
        if not 0 <= k < N or k in refused: return {"FAIL": 1}, [f"seed {seed}: unexpected refusal: {q.stderr[:200]}"]
        refused.add(k)
    got = results(exe) or {}
    for k in range(N):
        g, c, b = ref[0][k], ref[1][k], got.get(k)
        what = ("agree, refused" if g == c else "differ, refused") if k in refused else "agree, same" if g == c == b else "differ, as gcc" if b == g and g != c else "differ, as clang" if b == c and g != c else "FAIL"
        tally[what] = tally.get(what, 0) + 1
        if what == "FAIL": bad.append(f"seed {seed}: {items[k][0]}\n  gcc    {g}\n  clang  {c}\n  bloodc {b}")
    return tally, bad
if __name__ == "__main__":
    p = argparse.ArgumentParser(); p.add_argument("--bloodc", default=str(ROOT / "build/bloodc")); p.add_argument("--start", type=int, default=1); p.add_argument("--count", type=int, default=100); p.add_argument("--emit", type=int); a = p.parse_args()
    if a.emit is not None: print(program(gen(a.emit))); sys.exit()
    total, shown = {}, 0
    with tempfile.TemporaryDirectory() as d, cf.ThreadPoolExecutor(os.cpu_count()) as ex:
        for t, bad in ex.map(lambda s: one(s, os.path.abspath(a.bloodc), d), range(a.start, a.start + a.count)):
            for k, v in t.items(): total[k] = total.get(k, 0) + v
            for b in bad:
                if shown < 8: print("FAIL", b)
                shown += 1
    print("Microsoft layout fuzz: " + ", ".join(f"{v} {k}" for k, v in sorted(total.items())))
    if total.get("agree, refused", 0) > .02 * total.get("agree, same", 0): print("FAIL too many refusals where the references agree"); sys.exit(1)
    sys.exit("FAIL" in total or not total.get("agree, same"))
