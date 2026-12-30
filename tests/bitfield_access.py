#!/usr/bin/env python3
"""A bit-field store writes no byte of another memory location (C11 3.14).

The threaded test (tests/c/bitfield_neighbours.c) shows the lost updates; this one checks, without depending on
timing, exactly which bytes of the structure each store in BloodC's IR (-S) writes.

usage: bitfield_access.py BLOODC
"""
import os, re, subprocess, sys, tempfile

# Name: (declaration, member stored to, the bytes written). A field that shares its unit with nothing but its own
# run of bit-fields, or with padding, keeps the whole-unit store.
CASES = {
    "same_run": ("struct T { int a : 3, b : 5; };", "a", range(4)),
    "full_run": ("struct T { int a : 24; int b : 8; char c; };", "a", range(4)),
    "padding": ("struct T { int a : 8; int x; };", "a", range(4)),
    "union": ("union T { int a : 8; char c[4]; };", "a", range(4)),
    "member_after": ("struct T { int a : 24; _Atomic unsigned char rc; };", "a", range(3)),
    "member_before": ("struct T { char c; int a : 24; };", "a", range(1, 4)),
    "zero_width_low": ("struct T { int a : 8; char : 0; int b : 8; };", "a", range(1)),
    "zero_width_high": ("struct T { int a : 8; char : 0; int b : 8; };", "b", range(1, 2)),
    "flexible_array": ("struct T { int a : 8; char data[]; };", "a", range(1)),
    "nested_struct": ("struct T { int a : 8; struct { char x; } in; };", "a", range(1)),
    "anonymous_struct": ("struct T { int a : 8; struct { char x; }; };", "a", range(1)),
    "eight_byte_unit": ("struct T { long long a : 40; char c; };", "a", range(5)),
    "packed_between": ("struct __attribute__((packed)) T { char c; int a : 24; char d; };", "a", range(1, 4)),
    "packed_anonymous": ("struct T { char c; struct __attribute__((packed)) { int a : 12; }; char d; };", "a", range(1, 3)),
}


def main():
    bloodc = os.path.abspath(sys.argv[1])
    bad = []
    with tempfile.TemporaryDirectory() as tmp:
        for name, (decl, member, want) in CASES.items():
            tag = decl.split()[0]
            src, ll = os.path.join(tmp, name + ".c"), os.path.join(tmp, name + ".ll")
            with open(src, "w") as f:
                f.write(f"{decl}\nvoid set({tag} T *p, int v) {{ p->{member} = v; }}\n")
            subprocess.run([bloodc, "-S", src, "-o", ll], check=True, timeout=120)
            offset, written = {}, set()
            for line in open(ll):
                gep = re.match(r"\s*(%\w+) = getelementptr i8, ptr (%\w+), i64 (\d+)", line)
                if gep:
                    offset[gep[1]] = offset.get(gep[2], 0) + int(gep[3])
                # Stores to %sN fill the parameter slots; the others go to the structure.
                store = re.match(r"\s*store (?:volatile )?i(\d+) \S+, ptr (%v\d+)", line)
                if store:
                    at = offset.get(store[2], 0)
                    written.update(range(at, at + int(store[1]) // 8))
            if written != set(want):
                bad.append(f"FAIL bit-field {name}: wrote bytes {sorted(written)}, expected {sorted(want)}")
    print("\n".join(bad) if bad else f"bit-field stores: {len(CASES)} layouts write only their own memory location")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
