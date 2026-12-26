#!/usr/bin/env python3
"""Differential fuzzing: seeded random C programs, compared across BloodC, Clang and GCC.

usage: tests/fuzz.py [--bloodc PATH] [--start N] [--count N] [--keep DIR] [--emit SEED]

Programs are free of undefined behaviour by construction: shifts are masked, divisors are made
nonzero, indexes are masked, calls are never operands, every variable is initialized, and signed overflow is defined by
-fwrapv for the reference compilers (BloodC always wraps). The same seed always gives the same
program. A failure is real only if Clang and GCC agree with each other; if they do not, the seed
is reported as a reference disagreement instead.
"""
import argparse, concurrent.futures as cf, os, pathlib, random, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
INTS = [("signed char", 8, 1), ("unsigned char", 8, 0), ("short", 16, 1), ("unsigned short", 16, 0), ("int", 32, 1), ("unsigned", 32, 0),
        ("long", 64, 1), ("unsigned long", 64, 0), ("long long", 64, 1), ("_Bool", 1, 0), ("__int128", 128, 1), ("unsigned __int128", 128, 0)]

class Gen:
    def __init__(self, seed):
        self.r = random.Random(seed); self.out = []; self.n = 0
        self.structs = []; self.globs = []; self.funcs = []; self.loops = 0
    def name(self, p): self.n += 1; return f"{p}{self.n}"
    def ty(self): return self.r.choice(INTS[:8] * 3 + INTS)[0]
    def lit(self):
        r = self.r
        v = r.choice([0, 1, 2, 7, 127, 128, 255, 256, 32767, 32768, 65535, 2**31 - 1, 2**31, 2**32 - 1, 2**63 - 1, r.getrandbits(r.choice([4, 8, 16, 31, 63]))])
        s = f"{v}{'L' if v > 2**31 - 1 else r.choice(['', '', 'u', 'L', 'UL'])}"
        return f"(-{s})" if r.random() < .3 else s
    def struct(self):
        r, n, fs = self.r, self.name("S"), []
        for i in range(r.randint(1, 6)):
            k = r.random()
            if k < .35:
                t = r.choice(["int", "unsigned", "short", "unsigned char", "long", "unsigned long", "signed char"])
                # GCC computes in the exact width of bit-fields wider than int; Clang uses the declared type.
                w = r.randint(1, {"short": 16, "unsigned char": 8, "signed char": 8}.get(t, 32))
                fs.append((f"f{i}", t, f"{t} f{i} : {w};", "int"))
            elif k < .5: fs.append((f"f{i}", "a", f"{r.choice(['int', 'char', 'short', 'long'])} f{i}[4];", "arr"))
            elif k < .6: fs.append((f"f{i}", "d", f"{r.choice(['double', 'float'])} f{i};", "flt"))
            elif k < .7 and self.structs:
                s = r.choice(self.structs); fs.append((f"f{i}", s[0], f"struct {s[0]} f{i};", "st"))
            else: t = r.choice(INTS[:9])[0]; fs.append((f"f{i}", t, f"{t} f{i};", "int"))
        self.out.append(f"struct {n} {{ {' '.join(f[2] for f in fs)} }};")
        self.structs.append((n, fs))
    def paths(self, base, s):
        for f, t, _, k in s[1]:
            if k == "int": yield f"{base}.{f}"
            elif k == "arr": yield f"{base}.{f}[{self.r.randint(0, 3)}]"
            elif k == "st": yield from self.paths(f"{base}.{f}", next(x for x in self.structs if x[0] == t))
    def expr(self, vs, d):
        r = self.r
        if d <= 0 or r.random() < .15: return r.choice(vs) if vs and r.random() < .7 else self.lit()
        e = lambda: self.expr(vs, d - 1)
        k = r.random()
        if k < .38: return f"({e()} {r.choice(['+', '-', '*', '&', '|', '^'])} {e()})"
        if k < .46: return f"({e()} {r.choice(['/', '%'])} NZ({e()}))"
        if k < .54: t = r.choice(INTS[4:8]); return f"(({t[0]}){e()} {r.choice(['<<', '>>'])} ({e()} & {t[1] - 1}))"
        if k < .64: return f"({e()} {r.choice(['<', '>', '<=', '>=', '==', '!='])} {e()})"
        if k < .70: return f"({e()} {r.choice(['&&', '||'])} {e()})"
        if k < .77: return f"({e()} ? {e()} : {e()})"
        if k < .86: return f"(({self.ty()}){e()})"
        if k < .92: return f"({r.choice(['-', '~', '!', '+'])}{e()})"
        if k < .95: return f"(long)(((double)(int){e()}) {r.choice(['+', '-', '*'])} (float)(short){e()})"
        return e()
    def stmt(self, vs, lv, d, ind):
        r, p = self.r, "  " * ind
        k = r.random()
        if d <= 0 or k < .5:
            op = r.choice(["=", "=", "+=", "-=", "*=", "^=", "|=", "&="]); self.out.append(f"{p}{r.choice(lv)} {op} {self.expr(vs, 3)};")
        elif k < .56: self.out.append(f"{p}{r.choice(['++', '--'])}{r.choice(lv)};")
        elif k < .60: self.out.append(f"{p}csum({r.choice(lv)}{r.choice(['++', '--'])});")
        elif k < .66 and self.funcs:
            # Calls change globals, so each stands alone: the order inside an expression is unspecified.
            f, t = r.choice(self.funcs), self.name("t")
            args = ", ".join(self.expr(vs, 2) if a == "i" else a[1] for a in f[1])
            self.out.append(f"{p}{{ {self.ty()} {t} = {f[0]}({args}); {r.choice(lv)} {r.choice(['=', '+=', '^='])} {t}; }}")
        elif k < .74:
            self.out.append(f"{p}if ({self.expr(vs, 3)}) {{"); self.block(vs, lv, d - 1, ind + 1)
            if r.random() < .6: self.out.append(f"{p}}} else {{"); self.block(vs, lv, d - 1, ind + 1)
            self.out.append(f"{p}}}")
        elif k < .88 and self.loops < 3:
            i = self.name("i"); self.loops += 1
            self.out.append(f"{p}for (int {i} = 0; {i} < {r.randint(1, 7)}; {i}++) {{")
            self.block(vs + [i], lv, d - 1, ind + 1)
            if r.random() < .4: self.out.append(f"{p}  if ({self.expr(vs + [i], 2)}) {r.choice(['break', 'continue'])};")
            self.block(vs + [i], lv, d - 1, ind + 1); self.out.append(f"{p}}}"); self.loops -= 1
        else:
            self.out.append(f"{p}switch ((int)({self.expr(vs, 2)} & 7)) {{")
            for c in r.sample(range(8), r.randint(1, 5)):
                self.out.append(f"{p}case {c}:"); self.stmt(vs, lv, d - 1, ind + 1)
                if r.random() < .7: self.out.append(f"{p}  break;")
            if r.random() < .6: self.out.append(f"{p}default:"); self.stmt(vs, lv, d - 1, ind + 1)
            self.out.append(f"{p}}}")
    def block(self, vs, lv, d, ind):
        for _ in range(self.r.randint(1, 3)): self.stmt(vs, lv, d, ind)
    def local(self, vs, lv, ind=1):
        t, n = self.ty(), self.name("v"); self.out.append(f"{'  ' * ind}{self.r.choice(['', '', 'volatile '])}{t} {n} = {self.expr(vs, 2)};"); vs.append(n); lv.append(n)
    def func(self):
        r, n = self.r, self.name("fn")
        vs, lv, ps, sig = [], [], [], []
        for _ in range(r.randint(0, 9)):
            if self.structs and r.random() < .3:
                s = r.choice(self.structs); g = next(x[0] for x in self.globs if x[1] == s[0]); a = self.name("s")
                ps.append(f"struct {s[0]} {a}"); q = list(self.paths(a, s)); vs += q; lv += q; sig.append(("s", g))
            else: t, a = self.ty(), self.name("p"); ps.append(f"{t} {a}"); vs.append(a); lv.append(a); sig.append("i")
        self.out.append(f"static {'__attribute__((noinline)) ' if r.random() < .7 else ''}{self.ty()} {n}({', '.join(ps) or 'void'}) {{")
        self.out.append("  if (depth > 40) return 1;\n  depth++;")
        for _ in range(r.randint(1, 4)): self.local(vs, lv)
        if r.random() < .6: a = self.name("a"); self.out.append(f"  int {a}[8] = {{{', '.join(self.lit() if False else str(r.randint(-99, 99)) for _ in range(r.randint(1, 8)))}}};"); q = f"{a}[{r.choice(vs)} & 7]"; vs.append(q); lv.append(q)
        gl = [q for g in self.globs for q in (list(self.paths(g[0], next(x for x in self.structs if x[0] == g[1]))) if g[1] else [g[0]])]
        vs += r.sample(gl, min(4, len(gl))); lv += r.sample(gl, min(3, len(gl)))
        self.block(vs, lv, 3, 1); self.block(vs, lv, 2, 1)
        self.out.append(f"  depth--;\n  return {self.expr(vs, 3)};\n}}"); self.funcs.append((n, sig))
    def program(self):
        r = self.r
        self.out.append('#include <stdio.h>\nstatic int depth; static unsigned long sum = 14695981039346656037ul;\n'
                        'static void csum(unsigned __int128 v) { for (int i = 0; i < 16; i++) { sum = (sum ^ (unsigned char)v) * 1099511628211ul; v >>= 8; } }\n'
                        '#define NZ(x) ({ __typeof__(+(x)) z_ = (x); (z_ == 0 || z_ == (__typeof__(z_))-1) ? (__typeof__(z_))3 : z_; })')
        for _ in range(r.randint(1, 4)): self.struct()
        for s in self.structs: g = self.name("gs"); self.out.append(f"static struct {s[0]} {g};"); self.globs.append((g, s[0]))
        for _ in range(r.randint(2, 6)): g, t = self.name("g"), self.ty(); self.out.append(f"static {t} {g} = {self.lit()};"); self.globs.append((g, None))
        for _ in range(r.randint(2, 5)): self.func()
        self.out.append("int main(void) {")
        for f, sig in self.funcs:
            for _ in range(2): self.out.append(f"  depth = 0; csum({f}({', '.join(self.lit() if a == 'i' else a[1] for a in sig)}));")
        for g, s in self.globs:
            if not s: self.out.append(f"  csum({g});")
            else:
                st = next(x for x in self.structs if x[0] == s)
                for q in self.paths(g, st): self.out.append(f"  csum({q});")
                self.out.append(f"  csum(sizeof(struct {s}));")
        self.out.append('  printf("%016lx\\n", sum);\n  return 0;\n}')
        return "\n".join(self.out) + "\n"

def run(cc, src, d, tag):
    exe = os.path.join(d, tag)
    try: c = subprocess.run([*cc, src, "-o", exe], capture_output=True, text=True, timeout=120)
    except subprocess.TimeoutExpired: return "compile-timeout"
    if c.returncode: return "compile-error: " + (c.stderr.strip().splitlines() or ["?"])[0][-200:]
    try: r = subprocess.run([exe], capture_output=True, text=True, timeout=10)
    except subprocess.TimeoutExpired: return "timeout"
    return f"{r.returncode} {r.stdout.strip()}"

def one(a, seed):
    with tempfile.TemporaryDirectory() as d:
        src = os.path.join(d, "t.c"); text = Gen(seed).program(); open(src, "w").write(text)
        ref = ["-w", "-std=gnu11", "-fwrapv"]
        cl, gc = run(["clang", "-O1", *ref], src, d, "c"), run(["gcc", "-O1", *ref], src, d, "g")
        if cl == "timeout" or gc == "timeout": return seed, "slow", cl
        if cl != gc: return seed, "refs", f"clang {cl} / gcc {gc}"
        for o in ("-O0", "-O2"):
            b = run([a.bloodc, o], src, d, "b" + o)
            if b != cl:
                if a.keep: os.makedirs(a.keep, exist_ok=True); open(os.path.join(a.keep, f"{seed}.c"), "w").write(text)
                return seed, "FAIL", f"{o}: want {cl}, got {b}"
    return seed, "ok", ""

if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--bloodc", default=str(ROOT / "build/bloodc")); p.add_argument("--start", type=int, default=1)
    p.add_argument("--count", type=int, default=200); p.add_argument("--keep"); p.add_argument("--emit", type=int)
    a = p.parse_args(); a.bloodc = os.path.abspath(a.bloodc)
    if a.emit is not None: print(Gen(a.emit).program(), end=""); sys.exit()
    with cf.ThreadPoolExecutor(os.cpu_count()) as ex: res = list(ex.map(lambda s: one(a, s), range(a.start, a.start + a.count)))
    c = {k: [r for r in res if r[1] == k] for k in ("ok", "FAIL", "refs", "slow")}
    sys.stdout.reconfigure(line_buffering=True)
    for r in (c["FAIL"] + c["refs"])[:20]: print(*r)
    print(f"seeds {a.start}..{a.start + a.count - 1}: {len(c['ok'])} agree, {len(c['FAIL'])} BloodC failures, {len(c['refs'])} reference disagreements, {len(c['slow'])} too slow")
    sys.exit(1 if c["FAIL"] or len(c["ok"]) < a.count * 0.8 else 0)
