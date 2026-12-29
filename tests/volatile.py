#!/usr/bin/env python3
"""Copies of volatile aggregates must survive optimization.

BloodC's IR for tests/c/volatile_copy.c (-S) is optimized at -O2, and the volatile accesses left in each function
are counted.

usage: volatile.py BLOODC
"""
import os, pathlib, re, subprocess, sys, tempfile

# Function: the fewest volatile accesses (copies, zero fills, loads, stores) its source performs.
WANT = {
    "assign_twice": 2, "read_init": 1, "read_assign": 2, "through_pointer": 2, "zero_through": 2, "union_copy": 2,
    "member_copy": 2, "nested_member": 2, "local_init": 2, "local_elements": 2, "by_value": 2, "by_return": 1,
    "pick": 1, "element": 2,
}
ACCESS = re.compile(r"\b(?:load|store) volatile\b|@llvm\.mem(?:cpy|set|move)\.[^(]*\(.*i1 (?:immarg )?true\)")


def main():
    bloodc = os.path.abspath(sys.argv[1])
    src = pathlib.Path(__file__).resolve().parent / "c" / "volatile_copy.c"
    with tempfile.TemporaryDirectory() as tmp:
        ll = os.path.join(tmp, "out.ll")
        subprocess.run([bloodc, "-S", str(src), "-o", ll], check=True, timeout=120)
        opt = subprocess.run(["clang", "-O2", "-S", "-emit-llvm", "-Wno-override-module", "-x", "ir", ll, "-o", "-"],
                             capture_output=True, text=True, check=True, timeout=120).stdout
    found = {}
    name = None
    for line in opt.splitlines():
        m = re.match(r"define .*?@(\w+)\(", line)
        if m:
            name = m.group(1)
            found[name] = 0
        elif line == "}":
            name = None
        elif name and ACCESS.search(line):
            found[name] += 1
    bad = [f"FAIL volatile {f}: {found.get(f, 'missing')} accesses, at least {n} wanted"
           for f, n in WANT.items() if found.get(f, -1) < n]
    print("\n".join(bad) if bad else f"volatile: {len(WANT)} functions keep every access")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
