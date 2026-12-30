#!/usr/bin/env python3
"""Regression checks for packed _Atomic / overflow alignment and interaction harness screening.

1. Packed _Atomic accesses (direct and builtins) must emit `align 1` in LLVM IR (not natural alignment,
   which lowers to unlocked `mov` on x86-64 and tears across cache lines), while naturally aligned
   _Atomic accesses keep their natural alignment and remain lock-free without -latomic.
2. `__builtin_{add,sub,mul}_overflow` into a packed __int128 must emit `align 1` (not `align 16`).
3. `tests/interactions.py` must never silently pass when `--count 0` or when screening rejects all
   generated programs, and must report accepted, rejected, skipped and failed counts separately.
"""
import os, pathlib, re, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
BLOODC = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else str(ROOT / "build/bloodc"))

IR_SRC = r"""
#include <stdint.h>
#include <stdatomic.h>

struct __attribute__((packed)) Packed {
    char c;
    _Atomic uint64_t x;
    _Atomic uint32_t y;
    __int128 z;
};

struct Aligned {
    _Atomic uint64_t x;
    _Atomic uint32_t y;
};

uint64_t p_rd(struct Packed *p) { return p->x; }
void p_wr(struct Packed *p, uint64_t v) { p->x = v; }
uint64_t p_inc(struct Packed *p) { return p->x += 1; }
uint64_t p_bload(struct Packed *p) { return atomic_load_explicit(&p->x, memory_order_relaxed); }
void p_bstore(struct Packed *p, uint64_t v) { atomic_store_explicit(&p->x, v, memory_order_release); }
uint64_t p_rmw(struct Packed *p, uint64_t v) { return atomic_fetch_add(&p->x, v); }
int p_cas(struct Packed *p, uint64_t *exp, uint64_t des) { return atomic_compare_exchange_strong(&p->x, exp, des); }
int p_ovf(struct Packed *p, __int128 a, __int128 b) { return __builtin_add_overflow(a, b, &p->z); }

uint64_t a_rd(struct Aligned *p) { return p->x; }
void a_wr(struct Aligned *p, uint64_t v) { p->x = v; }
uint64_t a_rmw(struct Aligned *p, uint64_t v) { return atomic_fetch_add(&p->x, v); }
int a_cas(struct Aligned *p, uint64_t *exp, uint64_t des) { return atomic_compare_exchange_strong(&p->x, exp, des); }
"""

RUN_SRC = r"""
#include <stdio.h>
#include <stdint.h>
#include <stdatomic.h>

struct __attribute__((packed)) Packed {
    char c;
    __int128 z;
};

struct Aligned {
    _Atomic uint64_t x;
};

__attribute__((noinline))
int do_ovf(struct Packed *p, __int128 a, __int128 b) {
    return __builtin_add_overflow(a, b, &p->z);
}

int main(void) {
    _Alignas(16) unsigned char buf[64] = {0};
    struct Packed *p = (struct Packed *)buf;
    int ov = do_ovf(p, 100, 23);
    struct Aligned a = { 40 };
    atomic_fetch_add(&a.x, 2);
    printf("%d %d %lu\n", ov, (int)p->z, (unsigned long)a.x);
    return 0;
}
"""


def parse_funcs(ir):
    funcs, cur = {}, None
    for line in ir.splitlines():
        m = re.match(r'^define .*@"([^"]+)"\(', line)
        if m:
            cur = m[1]
            funcs[cur] = []
        elif line.startswith("}"):
            cur = None
        elif cur is not None:
            funcs[cur].append(line)
    return funcs


def check_ir(d):
    src = d / "ir.c"
    ll = d / "ir.ll"
    src.write_text(IR_SRC)
    r = subprocess.run([BLOODC, "-S", str(src), "-o", str(ll)], capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(f"FAIL compile ir.c: {r.stderr}")
    funcs = parse_funcs(ll.read_text())

    packed_checks = {
        "p_rd": ("load atomic i64", "align 1"),
        "p_wr": ("store atomic i64", "align 1"),
        "p_inc": ("cmpxchg ", "align 1"),
        "p_bload": ("load atomic i64", "align 1"),
        "p_bstore": ("store atomic i64", "align 1"),
        "p_rmw": ("atomicrmw add ", "align 1"),
        "p_cas": ("cmpxchg ", "align 1"),
        "p_ovf": ("store i128 ", "align 1"),
    }
    aligned_checks = {
        "a_rd": ("load atomic i64", "align 8"),
        "a_wr": ("store atomic i64", "align 8"),
        "a_rmw": ("atomicrmw add ", "align 8"),
        "a_cas": ("cmpxchg ", "align 8"),
    }
    bad = []
    for name, (needle, want_align) in {**packed_checks, **aligned_checks}.items():
        lines = [l for l in funcs.get(name, []) if needle in l]
        if not lines:
            bad.append(f"{name}: missing {needle!r}")
            continue
        # For p_ovf, ignore stack slot stores (%sN) and check the pointer store to %vN
        if name == "p_ovf":
            lines = [l for l in lines if "ptr %v" in l]
            if not lines:
                bad.append(f"{name}: missing store i128 to ptr %v")
                continue
        for l in lines:
            if not l.rstrip().endswith(f", {want_align}"):
                bad.append(f"{name}: expected {want_align}, got: {l.strip()}")
    if bad:
        sys.exit("FAIL packed/aligned atomic IR:\n  " + "\n  ".join(bad))
    print("PASS packed/aligned atomic & overflow IR alignment (12/12 functions)")


def check_run(d):
    src = d / "run.c"
    src.write_text(RUN_SRC)
    for opt in ("-O0", "-O2"):
        exe = d / f"run{opt}"
        r = subprocess.run([BLOODC, opt, str(src), "-o", str(exe)], capture_output=True, text=True)
        if r.returncode != 0:
            sys.exit(f"FAIL compile run.c {opt}: {r.stderr}")
        rr = subprocess.run([str(exe)], capture_output=True, text=True, timeout=30)
        if rr.returncode != 0 or rr.stdout.strip() != "0 123 42":
            sys.exit(f"FAIL run.c {opt}: rc={rr.returncode} out={rr.stdout!r}")
    print("PASS packed overflow & aligned lock-free atomic execution (-O0, -O2)")


def check_interactions_screening(d):
    inter = str(ROOT / "tests/interactions.py")
    # 1. --count 0 must fail (cannot silently pass with 0 accepted seeds).
    r0 = subprocess.run([sys.executable, inter, "--bloodc", BLOODC, "--count", "0"], capture_output=True, text=True)
    if r0.returncode == 0:
        sys.exit(f"FAIL interactions.py --count 0 exited 0: {r0.stdout}")
    # 2. When screening rejects every generated program (broken reference clang), must exit non-zero
    #    and print accepted=0 rejected=3 skipped=0 failed=0.
    fakebin = d / "fakebin"
    fakebin.mkdir()
    fake_clang = fakebin / "clang"
    fake_clang.write_text("#!/bin/sh\nexit 1\n")
    fake_clang.chmod(0o755)
    env = dict(os.environ, PATH=f"{fakebin}:{os.environ.get('PATH', '')}")
    r1 = subprocess.run([sys.executable, inter, "--bloodc", BLOODC, "--start", "1", "--count", "3"],
                        capture_output=True, text=True, env=env)
    if r1.returncode == 0:
        sys.exit(f"FAIL interactions.py passed when screening rejected all seeds: {r1.stdout}")
    want = "interactions: accepted=0 rejected=3 skipped=0 failed=0"
    if want not in r1.stdout:
        sys.exit(f"FAIL interactions.py summary missing {want!r}, got: {r1.stdout!r}")
    print("PASS interactions.py rejects --count 0 and all-rejected screening with separate counts")


with tempfile.TemporaryDirectory() as tmp:
    td = pathlib.Path(tmp)
    check_ir(td)
    check_run(td)
    check_interactions_screening(td)
