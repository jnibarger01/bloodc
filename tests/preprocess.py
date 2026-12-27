#!/usr/bin/env python3
"""Compares BloodC's own preprocessor with `clang -E`.

usage: tests/preprocess.py [--bloodc PATH] [--headers [--most N]] [--make-log LOG] [FILE [OPTION...]]

Two outputs match when their tokens are the same, whatever the white space. With --headers it
checks the headers in /usr/include that Clang accepts on their own, or an evenly spaced N of them; with --make-log, every C file
compiled in a make log, with that file's options. For files BloodC can compile, the LLVM IR from
both preprocessors must be identical too.
"""
import argparse, concurrent.futures as cf, os, pathlib, re, shlex, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
TOK = re.compile(rb'''(?:u8|[LuU])?"(?:\\.|[^"\\\n])*"|(?:u8|[LuU])?'(?:\\.|[^'\\\n])*'|\.?\d(?:[eEpP][+-]|[\w.$])*|[\w$\x80-\xff]+|\.\.\.|<<=|>>=|->|\+\+|--|<<|>>|[<>=!]=|&&|\|\||[*/%+\-&^|]=|##?|\S''')
def run(a, cwd): return subprocess.run(a, capture_output=True, cwd=cwd, timeout=300)
def tokens(o):
    """Tokens, each with the source line it is on. System-header markers and pragmas are dropped."""
    r, line, name = [], 0, b""
    for l in o.split(b"\n"):
        m = re.match(rb'# (\d+) "(.*?)"', l)
        if m: line, name = int(m[1]), m[2]; continue
        if not re.match(rb"\s*#pragma (GCC|clang|STDC)\b", l): r += [(t, name, line) for t in TOK.findall(l)]
        line += 1
    return r
def same_answers():
    """Options that make Clang answer `__has_builtin` and the like as BloodC does.

    BloodC answers for itself, so a header that asks takes another path than with Clang. That is
    intended, and not what this test is about.
    """
    src = lambda n: (ROOT / "src" / n).read_text()
    strs = lambda s: re.findall(r'"(\w+)"', s)
    part = lambda s, a, b: s[s.index(a) + len(a):].split(b)[0]
    has = {"__has_builtin": strs(part(src("expr.blood"), "pub const BUILTINS", "\n]"))}
    d = src("decl.blood"); at = strs(part(d, "pub fn attributes()", "\n")) + strs(part(d, "priv const ATTRS", "\n]"))
    has["__has_attribute"] = at + [f"__{x}__" for x in at]
    ft = strs(part(src("main.blood"), "features: [", "]")); ft += [f"__{x}__" for x in ft]; has["__has_feature"] = has["__has_extension"] = ft
    # Clang defines this one to say what it is built on.
    o = ["-U", "__llvm__"]
    for q, names in has.items():
        o += ["-D", f"{q}(x)=BLOODC_{q}_##x"] + [y for n in names for y in ("-D", f"BLOODC_{q}_{n}=1")]
    return o + [y for q in ("__has_c_attribute", "__has_cpp_attribute", "__has_declspec_attribute", "__has_warning") for y in ("-D", f"{q}(x)=0")]
def compare(cc, f, opts, cwd, ir=True):
    a, b = (run([cc, f"-fpreprocessor={x}", "-E", *(ANSWERS if x == "clang" else []), *opts, f], cwd) for x in ("clang", "own"))
    if a.returncode: return "both refuse" if b.returncode else "FAIL", "" if b.returncode else "only clang refuses: " + a.stderr.decode()[:300]
    if b.returncode: return "FAIL", b.stderr.decode()[:300]
    x, y = tokens(a.stdout), tokens(b.stdout)
    for p, q in zip(x, y):
        if p[0] != q[0]: return "FAIL", f"{p[1].decode()}:{p[2]}: clang gives {p[0].decode()!r}, BloodC {q[0].decode()!r}"
    if len(x) != len(y): return "FAIL", f"clang gives {len(x)} tokens, BloodC {len(y)}"
    if not ir: return "same tokens", ""
    with tempfile.TemporaryDirectory() as d:
        s = [run([cc, f"-fpreprocessor={k}", "-S", *(ANSWERS if k == "clang" else []), *opts, f, "-o", f"{d}/{k}"], cwd) for k in ("clang", "own")]
        if s[0].returncode != s[1].returncode or s[0].stderr != s[1].stderr: return "FAIL", "diagnostics differ:\n" + s[0].stderr.decode()[:200] + s[1].stderr.decode()[:200]
        if s[0].returncode: return "same tokens and error", ""
        if open(f"{d}/clang", "rb").read() != open(f"{d}/own", "rb").read(): return "FAIL", "the LLVM IR differs"
    return "same tokens and IR", ""
ANSWERS = same_answers()
def main():
    p = argparse.ArgumentParser(); p.add_argument("--bloodc", default=str(ROOT / "build/bloodc")); p.add_argument("--headers", action="store_true"); p.add_argument("--most", type=int); p.add_argument("--make-log"); p.add_argument("--cwd", default=".")
    a, rest = p.parse_known_args(); cc = os.path.abspath(a.bloodc); jobs = []
    with tempfile.TemporaryDirectory() as d:
        if a.headers:
            hs = sorted(pathlib.Path("/usr/include").rglob("*.h"))
            if a.most and len(hs) > a.most: hs = [hs[i * len(hs) // a.most] for i in range(a.most)]
            for h in hs:
                n = str(h.relative_to("/usr/include")); n = n.removeprefix("x86_64-linux-gnu/")
                if n.startswith(("c++", "php", "node", "llvm", "clang", "boost", "eigen")): continue
                s = f"{d}/{len(jobs)}.c"; open(s, "w").write(f"#include <{n}>\n"); jobs.append((n, s, [], d, False))
        elif a.make_log:
            seen = set()
            for l in open(a.make_log, errors="replace"):
                try: w = shlex.split(l)
                except ValueError: continue
                if "-c" not in w and not any(x.endswith(".c") for x in w): continue
                c = [x for x in w if x.endswith(".c")]
                if len(c) != 1 or c[0] in seen or not w[0].endswith(("bloodc", "clang", "gcc")) and "bloodc" not in w[0]: continue
                seen.add(c[0]); o = []; it = iter(w[1:])
                for x in it:
                    if x in ("-I", "-D", "-U", "-include", "-isystem", "-iquote"): o += [x, next(it)]
                    elif x[:2] in ("-I", "-D", "-U") or x.startswith("-std=") or x in ("-fPIC", "-fvisibility=hidden"): o.append(x)
                jobs.append((c[0], c[0], o, a.cwd, True))
        elif rest: jobs.append((rest[0], os.path.abspath(rest[0]), rest[1:], a.cwd, True))
        tally = {}
        with cf.ThreadPoolExecutor(os.cpu_count()) as ex:
            for j, (k, why) in zip(jobs, ex.map(lambda j: compare(cc, *j[1:]), jobs)):
                tally[k] = tally.get(k, 0) + 1
                if k == "FAIL": print(f"FAIL {j[0]}: {why}")
    print(f"preprocess: {len(jobs)} files: " + ", ".join(f"{v} {k}" for k, v in sorted(tally.items())))
    return "FAIL" in tally or not jobs
if __name__ == "__main__": sys.exit(main())
