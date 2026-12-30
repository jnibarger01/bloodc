#!/usr/bin/env python3
"""Differential fuzzing of control flow around variable-length arrays.

usage: tests/fuzz_jumps.py [--bloodc PATH] [--start N] [--count N] [--emit SEED]

Programs nest blocks, loops, switches and statement expressions, and jump between them with goto,
break and continue. Arrays are filled when they are declared and checked later, so storage that is
released too early shows. They run many steps on a small stack, so storage that is never released
shows too. A jump into the scope of an array must be refused, as Clang and GCC do.
"""
import argparse, concurrent.futures as cf, os, pathlib, random, resource, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
HEAD = """#include <stdio.h>
#include <string.h>
static long fuel = 30000, sum; static volatile int three = 3; static unsigned rnd = 1;
static int pick(int n) { rnd = rnd * 1103515245 + 12345; return rnd / 65536 % n; }
static void check(const char *p, long k, int id) { for (long i = 0; i < k; i += 97) if (p[i] != id) { printf("array %d is damaged\\n", id); fuel = -1; return; } sum = sum * 31 % 1000003 + id; }
#define STEP if (--fuel < 0) return
"""
def gen(seed):
    r = random.Random(seed); ids = [0]; cnt = []
    def new(): ids[0] += 1; return ids[0]
    def body(d, loop, brk, arrs, labels):
        """`arrs` are the arrays in scope, as (name, size, fill)."""
        o, arrs = [], list(arrs)
        for _ in range(r.randint(1, 5)):
            w = r.random(); i = new()
            if w < .22:
                k = f"n * {r.choice([1, 40, 300, 700])} + {r.randint(1, 9)}"; t = r.random()
                o += [f"char a{i}[{k}]; memset(a{i}, {i % 100}, sizeof a{i});" if t < .7 else f"typedef char T{i}[{k}]; T{i} a{i}; memset(a{i}, {i % 100}, sizeof a{i});"]; arrs.append((f"a{i}", i % 100))
            elif w < .28: o.append(r.choice([f"typedef int U{i}[n + 1];", f"int (*q{i})[n] = 0; sum += q{i} == 0;", f"typedef long (*V{i}(void))[n];"]))
            elif w < .42 and arrs: a, f = r.choice(arrs); o.append(f"check({a}, sizeof {a}, {f});")
            elif w < .5: l = f"L{r.randint(0, 5)}"; labels.append(l) if l not in labels else None; o.append(f"{l}: sum++;" if labels.count(l) == 1 and l not in used else "sum++;"); used.add(l)
            elif w < .6: o.append(f"STEP; if (pick({r.randint(1, 4)}) == 0) goto L{r.randint(0, 5)};")
            elif w < .66 and brk: o.append(f"if (pick({r.randint(1, 3)}) == 0) break;")
            elif w < .72 and loop: o.append(f"if (pick({r.randint(1, 3)}) == 0) continue;")
            elif d == 0: o.append(f"sum += {i};")
            elif w < .78: o.append("{ " + body(d - 1, loop, brk, arrs, labels) + " }")
            elif w < .83: o.append(f"if (pick(2)) {{ {body(d - 1, loop, brk, arrs, labels)} }} else {{ {body(d - 1, loop, brk, arrs, labels)} }}")
            elif w < .88: cnt.append(i); o.append(f"for (i{i} = 0; i{i} < {r.randint(1, 4)}; i{i}++) {{ STEP; {body(d - 1, True, True, arrs, labels)} }}")
            elif w < .9: o.append(f"for (char b{i}[n * 50], *p{i} = b{i}; p{i} < b{i} + {r.randint(1, 3)}; p{i}++) {{ STEP; *p{i} = 1; {body(d - 1, True, True, arrs, labels)} }}")
            elif w < .93: o.append(f"do {{ STEP; {body(d - 1, True, True, arrs, labels)} }} while (pick(3));")
            elif w < .97: o.append(f"switch (pick(4)) {{ " + " ".join(f"case {c}: {{ {body(d - 1, loop, True, arrs, labels)} }}" + r.choice(["", " break;"]) for c in range(r.randint(1, 3))) + f" default: ; {body(d - 1, loop, True, arrs, labels)} }}")
            else: o.append(f"sum += ({{ char s{i}[n * 200]; memset(s{i}, 5, sizeof s{i}); {body(d - 1, False, False, arrs + [(f's{i}', 5)], labels)} s{i}[n]; }});")
        return " ".join(o)
    fs = []
    for f in range(3):
        used = set(); labels = []; cnt.clear(); b = body(3, False, False, [], labels)
        # Set here, because a jump may skip the first part of a loop.
        counters = f"int {', '.join(f'i{i} = 0' for i in cnt)};" if cnt else ""
        # A label nobody placed goes to the end, where no array is in scope.
        fs.append(f"static void f{f}(int n) {{ {counters} {{ {b} }}\n" + " ".join(f"L{k}: ;" for k in range(6) if f"L{k}" not in used) + " sum++; }")
    return HEAD + "\n".join(fs) + "\nint main(void) { for (int i = 0; i < 40 && fuel >= 0; i++) { f0(three); f1(three); f2(three); }\n  printf(\"%ld %ld\\n\", sum, fuel); return 0; }\n"
def small(): resource.setrlimit(resource.RLIMIT_STACK, (1 << 20, 1 << 20))
def one(seed, cc, d):
    f, e = f"{d}/{seed}.c", f"{d}/{seed}.x"; pathlib.Path(f).write_text(gen(seed)); r = []
    for c in (["clang", "-O1"], ["gcc", "-O2"], [cc, "-O0"], [cc, "-O2"]):
        q = subprocess.run([*c, "-w", f, "-o", e], capture_output=True, text=True)
        if c[0] == cc and q.returncode not in (0, 1): return seed, "FAIL", f"compiler crash, exit {q.returncode}: {q.stderr[:200]}"
        if q.returncode: r.append(("refused", q.stderr)); continue
        p = subprocess.run([e], capture_output=True, text=True, timeout=30, preexec_fn=small); r.append((p.returncode, p.stdout))
    a, b = r[0], r[1]
    if (a[0] == "refused") != (b[0] == "refused") or a[0] != "refused" and a != b: return seed, "references differ", ""
    if a[0] == "refused":
        # Other refusals are for tests/run.sh; here only the jump matters.
        return (seed, "both refuse", "") if all(x[0] == "refused" for x in r[2:]) else (seed, "FAIL", "accepted: " + a[1][:300])
    if a[0]: return seed, "references fail", ""
    for x in r[2:]:
        if x != a: return seed, "FAIL", f"want {a}, got {x[0]} {x[1][:300]}"
    return seed, "agree", ""
if __name__ == "__main__":
    p = argparse.ArgumentParser(); p.add_argument("--bloodc", default=str(ROOT / "build/bloodc")); p.add_argument("--start", type=int, default=1); p.add_argument("--count", type=int, default=300); p.add_argument("--emit", type=int); a = p.parse_args()
    if a.emit is not None: print(gen(a.emit)); sys.exit()
    tally, shown = {}, 0
    with tempfile.TemporaryDirectory() as d, cf.ThreadPoolExecutor(os.cpu_count()) as ex:
        for s, k, why in ex.map(lambda s: one(s, os.path.abspath(a.bloodc), d), range(a.start, a.start + a.count)):
            tally[k] = tally.get(k, 0) + 1
            if k == "FAIL" and shown < 8: shown += 1; print(f"FAIL seed {s}: {why}")
    print("jump fuzz: " + ", ".join(f"{v} {k}" for k, v in sorted(tally.items())))
    sys.exit("FAIL" in tally or "agree" not in tally)
