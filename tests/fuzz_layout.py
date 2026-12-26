#!/usr/bin/env python3
"""Differential fuzzing of struct layout: `packed`, `aligned`, `#pragma pack`, packed enums, unions,
nesting and bit-fields, in every position the attributes can take.

usage: tests/fuzz_layout.py [--bloodc PATH] [--start N] [--count N] [--emit SEED]

Each seed prints the size, alignment, member offsets and raw bytes of initialized objects, plus
values passed by value, also between a caller and a callee from different compilers. Clang and GCC must agree for a seed to count; BloodC must match them.
"""
import argparse, concurrent.futures as cf, os, pathlib, random, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
SCALARS = ["char", "signed char", "unsigned char", "short", "unsigned short", "int", "unsigned", "long", "unsigned long", "float", "double", "_Bool", "A1", "A2", "A16", "enum pe1", "enum pe2", "enum pe4"]

def gen(seed):
    r = random.Random(seed); o = ["#include <stdio.h>", "#include <stddef.h>", "#include <string.h>",
        "typedef int A1 __attribute__((aligned(1)));", "typedef long A2 __attribute__((aligned(2)));", "typedef char A16 __attribute__((aligned(16)));",
        "enum __attribute__((packed)) pe1 { P1a, P1b = 200 };", "enum pe2 { P2a = -1, P2b = 200 } __attribute__((packed));", "enum pe4 { P4a, P4b = 70000 } __attribute__((packed));",
        'static void dump(const char *n, const void *p, size_t k) { printf("%s", n); for (size_t i = 0; i < k; i++) printf(" %02x", ((const unsigned char *)p)[i]); puts(""); }']
    o += ["#include <stdarg.h>", "struct ld { long double x; int y; }; struct two { double a; long b; };",
          "static __int128 big(int v) { return ((__int128)v << 70) + v; }"]
    done, main, val = [], [], [0]
    # Not here: structs that open with an eightbyte of padding, where Clang and GCC are incompatible.
    PASS = {"int": ("7", '"%d "', "{}"), "double": ("2.5", '"%g "', "{}"), "long double": ("3.5L", '"%Lg "', "{}"), "char *": ('"s"', '"%s "', "{}"), "__int128": ("big(9)", '"%lx "', "(long)({} >> 64)"),
            "struct ld": ("(struct ld){1.5L, 4}", '"%d "', "{}.y"), "struct two": ("(struct two){6.5, 8}", '"%ld "', "{}.b")}
    def calls(name):
        """A fixed and a variadic function that take the struct among enough others to spill to the stack."""
        ts = [r.choice(list(PASS)) for _ in range(r.randint(1, 9))]; at = r.randint(0, len(ts)); ts[at:at] = [f"struct {name}"]; b = r.randint(0, len(ts)); ts[b:b] = [f"struct {name}"]
        show = lambda t, v: f'dump("arg", &{v}, 1); printf("%d ", (int)((unsigned long)&{v} % _Alignof({t})));' if t == f"struct {name}" else f"printf({PASS[t][1]}, {PASS[t][2].format(v)});"
        ps = ", ".join(f"{t} a{i}" for i, t in enumerate(ts)); k = r.choice([1, 1, 2])
        o.append(f"struct {name} f_{name}({ps}); void v_{name}({ps.split(', ')[0] if k == 1 else ', '.join(ps.split(', ')[:2])}, ...);\n#ifndef CALLER\nstruct {name} f_{name}({ps}) {{ " + " ".join(show(t, f"a{i}") for i, t in enumerate(ts)) + f' puts("f"); return a{ts.index(f"struct {name}")}; }}')
        o.append(f"void v_{name}({', '.join(ps.split(', ')[:k])}, ...) {{ va_list ap; va_start(ap, a{k - 1}); " + " ".join(f"{{ {t} v = va_arg(ap, {t}); {show(t, 'v')} }}" for t in ts[k:]) + ' va_end(ap); puts("v"); }\n#endif')
        av = ", ".join(f"g_{name}[1]" if t == f"struct {name}" else PASS[t][0] for t in ts)
        return [f"{{ struct {name} q = f_{name}({av}); dump(\"ret\", &q, 1); v_{name}({av}); }}"]
    def attr(a): return f"__attribute__(({a})) " if a else ""
    def al(p=0.15): return f"aligned({r.choice([1, 2, 4, 8, 16, 32])})" if r.random() < p else ""
    def scalar(t):
        val[0] += 1; v = val[0] * 37 % 120 + 1
        return {"_Bool": "1", "float": f"{v}.5f", "double": f"{v}.25", "enum pe1": "P1b", "enum pe2": "P2b", "enum pe4": "P4b"}.get(t, str(v))
    bf, agg = [], set()
    def body(depth, exact, prefix):
        """Returns member declarations, their initializers and the paths that offsetof can name."""
        ds, ini, paths = [], [], []
        for k in range(r.randint(1, 6)):
            n = f"{prefix}{k}"; w = r.random()
            if w < 0.25:
                t = r.choice(["unsigned", "int", "unsigned char", "unsigned short", "unsigned long"]); mx = {"unsigned char": 8, "unsigned short": 16}.get(t, 32)
                if r.random() < 0.15: ds.append(f"{t} : 0;"); continue
                bf.append(n) if not depth else None; ds.append(f"{t} {n} : {r.randint(1, mx)}{' __attribute__((packed))' if r.random() < .15 else ''};"); ini.append("1" if t != "int" else "0"); continue
            la, ta = al(), al(0.1)
            if w > 0.9: la = ",".join(x for x in ("packed", la) if x)
            if w > 0.85 and w <= 0.9: ta = ",".join(x for x in ("packed", ta) if x)
            tail = (" " + attr(ta).strip()) if ta else ""
            if w < 0.4 and depth < 2:
                un = r.random() < 0.35; ex = exact and r.random() < 0.7; pk = not ex and r.random() < 0.5
                d2, i2, p2 = body(depth + 1, ex and not un, n + "_"); sa = ",".join(x for x in ("packed" if pk else "", al()) if x); anon = r.random() < 0.3
                if not i2: continue
                lead = r.random() < 0.5
                ds.append(f"{'union' if un else 'struct'} {attr(sa) if lead else ''}{{ {' '.join(d2)} }}{'' if lead or not sa else ' ' + attr(sa).strip()}{'' if anon else ' ' + n}{'' if anon else tail};")
                ini.append("{" + (i2[0] if un else ", ".join(i2)) + "}"); agg.add(n); paths += [p if anon else f"{n}.{p}" for p in p2] + ([] if anon else [n]); continue
            if w < 0.5 and done:
                s = r.choice(done); ds.append(f"{attr(la)}struct {s} {n}{tail};"); ini.append("{0}"); agg.add(n); paths.append(n); continue
            t = r.choice(SCALARS)
            # An array whose element type is aligned beyond its size is an error in both compilers.
            if r.random() < 0.2 and t != "A16": c = r.randint(1, 4); ds.append(f"{attr(la)}{t} {n}[{c}]{tail};"); ini.append("{" + ", ".join(scalar(t) for _ in range(c)) + "}"); paths.append(n)
            else: ds.append(f"{attr(la)}{t} {n}{tail};"); ini.append(scalar(t)); paths.append(n)
        return ds, ini, paths
    for s in range(6):
        name = f"s{seed}_{s}"; mode = r.choice(["plain", "plain", "packed", "pack", "pack"]); bf.clear(); agg.clear(); ds, ini, paths = body(0, mode == "plain", "m")
        if not ini: continue
        sa = ",".join(x for x in ("packed" if mode == "packed" else "", al(0.3), "ms_struct" if r.random() < .15 else "") if x); lead = r.random() < 0.5
        if mode == "pack": o.append(r.choice([f"#pragma pack(push, {r.choice([1, 2, 4, 8, 16])})", f"#pragma pack(push)\n#pragma pack({r.choice([1, 2, 4, 8, 16])})"]))
        o.append(f"struct {attr(sa) if lead else ''}{name} {{ {' '.join(ds)} }}{'' if lead or not sa else ' ' + attr(sa).strip()};")
        if mode == "pack": o.append("#pragma pack(pop)")
        done.append(name); o.append(f"static struct {name} g_{name}[2] = {{{{{', '.join(ini)}}}, {{{', '.join(ini)}}}}};")
        o.append(f"struct {name} r_{name}(int k, struct {name} x, int z);\n#ifndef CALLER\nstruct {name} r_{name}(int k, struct {name} x, int z) {{ if (k + z != 12) puts(\"bad arguments\"); return x; }}\n#endif")
        main += [f'printf("{name} %d %d\\n", (int)sizeof(struct {name}), (int)_Alignof(struct {name}));', f'dump("bytes", g_{name}, sizeof g_{name});',
                 f'{{ struct {name} l; memset(&l, 0, sizeof l); struct {name} q = r_{name}(5, g_{name}[1], 7); ' + f' printf("%d\\n", (int)((unsigned long)&l % _Alignof(struct {name}))); ' + "".join(f'dump("{p}", &q.{p}, sizeof q.{p}); ' for p in paths if "." not in p and "_" not in p and p not in agg) + "}"]
        main += calls(name)
        for fill in (0, 255):
            if bf: main.append(f"{{ struct {name} w; memset(&w, {fill}, sizeof w); " + " ".join(f'w.{b} = g_{name}[1].{b}; w.{b} += 2; printf("%ld ", (long)w.{b}); dump("{b}", &w, sizeof w);' for b in bf) + " }")
        main += [f'printf("%d", (int)offsetof(struct {name}, {p}));' + ' printf(" ");' for p in paths] + ['puts("");']
    return "\n".join(o) + "\n#ifndef CALLEE\nint main(void) {\n  " + "\n  ".join(main) + "\n  return 0;\n}\n#endif\n"

def one(seed, cc, d):
    src = f"{d}/{seed}.c"; pathlib.Path(src).write_text(gen(seed)); out = {}
    for n, x in (("clang", ["clang", "-w", "-O1"]), ("gcc", ["gcc", "-w", "-O1"]), ("bloodc -O0", [cc, "-O0"]), ("bloodc -O2", [cc, "-O2"])):
        e = f"{d}/{seed}.{n.replace(' ', '')}"; q = subprocess.run([*x, src, "-o", e], capture_output=True, text=True)
        out[n] = subprocess.run([e], capture_output=True, text=True, errors="replace", timeout=20).stdout if q.returncode == 0 else "compile: " + q.stderr[:300]
        if os.path.exists(e): os.unlink(e)
    for n, callee, caller in (("gcc callee", ["gcc", "-w", "-O1"], ["clang", "-w", "-O1"]), ("clang callee", ["clang", "-w", "-O1"], ["gcc", "-w", "-O1"]), ("bloodc callee", [cc, "-O2"], ["clang", "-w", "-O1"]), ("bloodc caller", ["clang", "-w", "-O1"], [cc, "-O2"])):
        a, b, e = f"{d}/{seed}.a.o", f"{d}/{seed}.b.o", f"{d}/{seed}.x"; q = subprocess.run([*callee, "-DCALLEE", "-c", src, "-o", a], capture_output=True, text=True)
        if q.returncode == 0: q = subprocess.run([*caller, "-DCALLER", "-c", src, "-o", b], capture_output=True, text=True)
        if q.returncode == 0: q = subprocess.run(["clang", a, b, "-o", e], capture_output=True, text=True)
        out[n] = subprocess.run([e], capture_output=True, text=True, errors="replace", timeout=20).stdout if q.returncode == 0 else "compile: " + q.stderr[:300]
    if out["clang"].startswith("compile") or out["gcc"].startswith("compile"): return seed, "invalid", out["clang"] if out["clang"].startswith("compile") else out["gcc"]
    if any(out["clang"] != out[n] for n in ("gcc", "gcc callee", "clang callee")): return seed, "references differ", ""
    for n in ("bloodc -O0", "bloodc -O2", "bloodc callee", "bloodc caller"):
        if out[n] != out["clang"]:
            a, b = out["clang"].splitlines(), out[n].splitlines(); k = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), 0)
            return seed, "FAIL", f"{n}, line {k + 1}:\n  want {a[k][:200]}\n  got  {b[k][:300] if k < len(b) else ''}"
    return seed, "agree", ""

if __name__ == "__main__":
    p = argparse.ArgumentParser(); p.add_argument("--bloodc", default=str(ROOT / "build/bloodc")); p.add_argument("--start", type=int, default=1); p.add_argument("--count", type=int, default=200); p.add_argument("--emit", type=int)
    a = p.parse_args()
    if a.emit is not None: print(gen(a.emit)); sys.exit()
    tally = {}
    with tempfile.TemporaryDirectory() as d, cf.ThreadPoolExecutor(os.cpu_count()) as ex:
        for seed, k, why in ex.map(lambda s: one(s, os.path.abspath(a.bloodc), d), range(a.start, a.start + a.count)):
            tally[k] = tally.get(k, 0) + 1
            if k in ("FAIL", "invalid"): print(f"{k} seed {seed}: {why}")
    print("layout fuzz: " + ", ".join(f"{v} {k}" for k, v in sorted(tally.items())))
    sys.exit(any(k in tally for k in ("FAIL", "invalid")))
