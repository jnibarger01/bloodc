#!/bin/sh
# CPython gate: build the pinned release, unmodified, with BloodC and with Clang; run its own test
# suite on both; and compare the failing test files. Takes about 40 minutes on two cores.
# usage: tests/cpython.sh path/to/bloodc
# Work is kept under .ext/cpython-gate, one directory per compiler binary, and finished runs are reused.
set -eu
B=$(realpath "$1"); R=$(cd "$(dirname "$0")/.." && pwd); W=$R/.ext/cpython-gate
SRC=$("$R/tools/pins.py" path cpython); J=$(nproc)
[ -z "$(git -C "$SRC" status --porcelain --untracked-files=no)" ] || { echo "FAIL: CPython source is modified"; exit 1; }
one() { # directory, compiler
  mkdir -p "$W/$1"; cd "$W/$1"
  if ! grep -qs '^Total tests' test.log; then
    [ -f Makefile ] || CC=$2 "$SRC/configure" --without-ensurepip >configure.log 2>&1
    make -j"$J" >make.log 2>&1 || { echo "FAIL: $1 build"; tail -5 make.log; exit 1; }
    ./python -m test -j"$J" --timeout 300 >test.log 2>&1 || true
  fi
  # A run that crashed has no failure list to compare, so it must not count as one without failures.
  grep -q '^Total tests: run=' test.log || { echo "FAIL: $1 test suite did not finish"; tail -5 test.log; exit 1; }
  grep -E '^Checked [0-9]+ modules' make.log | sed "s/^/$1: /"
  sed -n '/tests\{0,1\} failed:/,/^$/p' test.log | grep -oE 'test[a-z_0-9.]+' | grep -v '^tests\{0,1\}$' | sort -u >failed
  grep -E '^Total test' test.log | tail -2 | sed "s/^/$1: /"
}
N=bloodc-$(sha256sum "$B" | cut -c1-12)
[ "${2:-}" = --reference-only ] || (one "$N" "$B")
(one clang clang)
[ "${2:-}" = --reference-only ] && exit 0
cd "$W"
ran() { grep -oE '^Total test files: run=[0-9]+/[0-9]+' "$1/test.log" | tail -1; }
[ "$(ran "$N")" = "$(ran clang)" ] || { echo "FAIL: the two builds ran different test files: $(ran "$N"), $(ran clang)"; exit 1; }
only=$(comm -23 "$N/failed" clang/failed)
echo "fail under both:        $(comm -12 "$N/failed" clang/failed | tr '\n' ' ')"
echo "fail only under BloodC: $(echo $only)"
# test_gdb reads debug info, which BloodC does not emit.
if printf '%s\n' "$only" | grep -vE '^$|^test_gdb|^test\.test_gdb'; then echo "FAIL cpython"; exit 1; fi
echo "PASS cpython"
