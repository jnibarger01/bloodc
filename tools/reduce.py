#!/usr/bin/env python3
"""Shrinks a failing fuzz program by deleting lines while Clang and GCC agree and BloodC differs.

usage: tools/reduce.py FILE.c [--bloodc PATH] [--opt -O0]     prints the reduced program
"""
import argparse, os, pathlib, sys, tempfile
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "tests"))
from fuzz import ROOT, run
p = argparse.ArgumentParser(); p.add_argument("file"); p.add_argument("--opt", default="-O0")
p.add_argument("--bloodc", default=str(ROOT / "build/bloodc")); a = p.parse_args(); a.bloodc = os.path.abspath(a.bloodc)

def bad(lines):
    with tempfile.TemporaryDirectory() as d:
        s = os.path.join(d, "t.c"); open(s, "w").write("\n".join(lines) + "\n")
        c = run(["clang", "-O0", "-w", "-std=gnu11", "-fwrapv", "-Werror=return-type", "-Werror=uninitialized"], s, d, "c")
        if not c.startswith("0 "): return False
        b = run([a.bloodc, a.opt], s, d, "b")
        return b != c and not b.startswith("compile") and run(["gcc", "-O1", "-w", "-std=gnu11", "-fwrapv"], s, d, "g") == c

L = open(a.file).read().splitlines()
if not bad(L): sys.exit("reduce: not a failure")
n = len(L) // 2
while n:
    i, hit = 0, False
    while i < len(L):
        t = L[:i] + L[i + n:]
        if bad(t): L, hit = t, True
        else: i += n
    n = n if hit and n == 1 else n // 2
print("\n".join(L))
