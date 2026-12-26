#!/usr/bin/env python3
"""Compares BloodC with Clang and GCC: compile time, peak memory, code size and run time.

usage: bench/bench.py [--bloodc PATH] [--runs N] [--python BLOODC_PY CLANG_PY [--only-python]] [--out FILE]

Each time is the least CPU time over N runs, compilers interleaved so that drift hits them all. The
spread says how far the median run was above that, so differences smaller than it mean nothing.
Instruction counts come from valgrind and barely vary. Peak memory is the largest single process. Clang and GCC
get -fwrapv because BloodC defines signed overflow; without it they may assume more.
"""
import argparse, os, pathlib, platform, statistics as st, re, shutil, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
p = argparse.ArgumentParser(); p.add_argument("--bloodc", default=str(ROOT / "build/bloodc")); p.add_argument("--runs", type=int, default=5)
p.add_argument("--python", nargs=2); p.add_argument("--only-python", action="store_true"); p.add_argument("--out"); a = p.parse_args(); a.bloodc = os.path.abspath(a.bloodc)
SQ = ROOT / ".ext/sqlite-3-51-3/sqlite3"; DEF = ["-DSQLITE_THREADSAFE=0", "-DSQLITE_OMIT_LOAD_EXTENSION", f"-I{SQ}"]
CC = {"bloodc": [a.bloodc], "clang": ["clang", "-w", "-fwrapv"], "gcc": ["gcc", "-w", "-fwrapv"]}

def spawn(argv):
    q = subprocess.Popen([str(x) for x in argv], stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    _, s, ru = os.wait4(q.pid, 0)
    if s: sys.exit(f"bench: {' '.join(map(str, argv))[:200]} failed: {q.stderr.read().decode()[:400]}")
    q.returncode = 0; q.stderr.close()
    return ru.ru_utime + ru.ru_stime, ru.ru_maxrss / 1024

def series(jobs):
    r = {k: [] for k in jobs}
    for _ in range(a.runs):
        for k, j in jobs.items(): r[k].append(spawn(j))
    def one(v):
        t = [x[0] for x in v]; m = min(t)
        return m, st.median(t) / m - 1, max(x[1] for x in v)
    return {k: one(v) for k, v in r.items()}

def text(f): return int(subprocess.run(["size", f], capture_output=True, text=True, check=True).stdout.splitlines()[1].split()[0])
def instructions(argv):
    """Millions of instructions executed, or None without valgrind."""
    if not shutil.which("valgrind"): return None
    q = subprocess.run(["valgrind", "--tool=cachegrind", "--cache-sim=no", "--cachegrind-out-file=/dev/null", *map(str, argv)], capture_output=True, text=True, env={**os.environ, "PYTHONHASHSEED": "0"})
    m = re.search(r"I\s+refs:\s+([\d,]+)", q.stderr); return int(m[1].replace(",", "")) / 1e6 if m else None
def rel(x, b): return f"{x / b:.2f}x"
out = []
def table(title, head, rows): out.append(f"### {title}\n\n| {' | '.join(head)} |\n|{'---|' * len(head)}\n" + "\n".join(f"| {' | '.join(r)} |" for r in rows) + "\n")

if not a.only_python:
  with tempfile.TemporaryDirectory() as d:
      rows = []
      for o in ("-O0", "-O2"):
          r = series({c: [*x, o, *DEF, "-c", SQ / "sqlite3.c", "-o", f"{d}/{c}{o}.o"] for c, x in CC.items()})
          for c in CC:
              sz, ref = text(f"{d}/{c}{o}.o"), text(f"{d}/clang{o}.o")
              rows.append([o, c, f"{r[c][0]:.2f} s", f"+{r[c][1] * 100:.0f}%", rel(r[c][0], r["clang"][0]), f"{r[c][2]:.0f} MB", f"{sz / 1024:.0f} KB", rel(sz, ref)])
      table("Compiling SQLite 3.51.3 (one 9 MB file)", ["Level", "Compiler", "Time", "Spread", "vs Clang", "Peak memory", "Code size", "vs Clang"], rows)
      r = series({"front": [a.bloodc, "-S", *DEF, SQ / "sqlite3.c", "-o", f"{d}/s.ll"], "pre": ["clang", "-E", *DEF, SQ / "sqlite3.c", "-o", f"{d}/s.i"]})
      n = sum(1 for _ in open(SQ / "sqlite3.c", "rb")); own = r["front"][0] - r["pre"][0]
      out.append(f"BloodC's own stages (tokens to LLVM IR text) take about {own:.2f} s of that and peak at {r['front'][2]:.0f} MB: {n / own / 1e3:.0f} thousand source lines per second. The rest is Clang preprocessing, optimizing and assembling.\n")
      rows = []
      for o in ("-O0", "-O2"):
          for c, x in CC.items(): subprocess.run([*x, o, *DEF, ROOT / ".ext/sqlite-src/test/speedtest1.c", f"{d}/{c}{o}.o", "-o", f"{d}/st{c}{o}", "-lm"], check=True)
          r = series({c: [f"{d}/st{c}{o}", "--size", "60" if o == "-O0" else "150", "--memdb"] for c in CC})
          n = {c: instructions([f"{d}/st{c}{o}", "--size", "5", "--memdb"]) for c in CC}
          for c in CC: rows.append([o, c, f"{r[c][0]:.2f} s", f"+{r[c][1] * 100:.0f}%", rel(r[c][0], r["clang"][0]), f"{n[c]:.0f} M" if n[c] else "-", rel(n[c], n["clang"]) if n[c] else "-"])
      table("Running SQLite's speedtest1", ["Level", "Compiler", "Time", "Spread", "vs Clang", "Instructions (size 5)", "vs Clang"], rows)
      rows = []
      for k in sorted((ROOT / "bench/kernels").glob("*.c")):
          for c, x in CC.items(): subprocess.run([*x, "-O2", k, "-o", f"{d}/k{c}", "-lm"], check=True)
          want = {subprocess.run([f"{d}/k{c}"], capture_output=True).stdout for c in CC}
          if len(want) != 1: sys.exit(f"bench: {k.name}: outputs differ: {want}")
          r = series({c: [f"{d}/k{c}"] for c in CC})
          rows.append([k.stem, *[f"{r[c][0]:.2f} s" for c in CC], rel(r["bloodc"][0], r["clang"][0]), rel(r["bloodc"][0], r["gcc"][0]), f"+{max(r[c][1] for c in CC) * 100:.0f}%"])
      table("Kernels at -O2", ["Kernel", "BloodC", "Clang", "GCC", "vs Clang", "vs GCC", "Worst spread"], rows)
if a.python:
    # Instructions only: on a shared machine these differences are smaller than the noise in time.
    PY = {"bloodc": a.python[0], "clang": a.python[1]}; base = {c: instructions([x, "-c", "pass"]) for c, x in PY.items()}
    J = {"function calls": "def f(n): return n if n<2 else f(n-1)+f(n-2)\nf(22)", "dict and str": "d={}\nfor i in range(60000): d[str(i)]=i\nsum(d.values())",
         "float loop": "x=0.0\nfor i in range(300000): x+=i*0.5/(i+1)", "sort": "import random\nrandom.seed(1)\na=[random.random() for _ in range(60000)]\na.sort()",
         "json": "import json\ns=json.dumps([{'a':i,'b':[1.5,'x']} for i in range(6000)])\nfor _ in range(3): json.loads(s)", "big int": "x=3**60000\nfor _ in range(6): y=x*x%(7**18000)"}
    rows = [["start-up", *[f"{v:.0f} M" for v in base.values()], rel(*base.values())]]
    for n, s in J.items():
        v = [instructions([x, "-c", s]) - base[c] for c, x in PY.items()]; rows.append([n, *[f"{k:.0f} M" for k in v], rel(*v)])
    rows.append(["interpreter code size", *[f"{text(x) / 1e6:.2f} MB" for x in PY.values()], rel(text(PY["bloodc"]), text(PY["clang"]))])
    table("CPython 3.15.3 built by each compiler at its default -O3, instructions net of start-up", ["Workload", "BloodC", "Clang", "vs Clang"], rows)
cpu = next((l.split(":")[1].strip() for l in open("/proc/cpuinfo") if l.startswith("model name")), platform.machine())
ver = lambda c: subprocess.run([c, "--version"], capture_output=True, text=True).stdout.splitlines()[0]
doc = f"Least CPU time of {a.runs} runs on {cpu}, {os.cpu_count()} CPUs.\n{ver(a.bloodc)}; {ver('clang')}; {ver('gcc')}.\n\n" + "\n".join(out)
print(doc)
if a.out: open(a.out, "w").write(doc)
