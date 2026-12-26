#!/bin/sh
# CPython gate: build the pinned release, unmodified, with BloodC and with Clang; run its own test
# suite on both; and compare the failing test files. Takes about 40 minutes on two cores.
# usage: tests/cpython.sh path/to/bloodc [work-dir]
set -eu
B=$(realpath "$1"); R=$(cd "$(dirname "$0")/.." && pwd); W=${2:-$R/.ext/cpython-gate}
SRC=$("$R/tools/pins.py" path cpython); J=$(nproc)
[ -z "$(git -C "$SRC" status --porcelain --untracked-files=no)" ] || { echo "FAIL: CPython source is modified"; exit 1; }
mkdir -p "$W/bloodc" "$W/clang"
for c in bloodc clang; do
  [ $c = bloodc ] && CC=$B || CC=clang
  (cd "$W/$c" && { [ -f Makefile ] || CC=$CC "$SRC/configure" --without-ensurepip >configure.log 2>&1; } && make -j"$J" >make.log 2>&1) || { echo "FAIL: $c build"; tail -5 "$W/$c/make.log"; exit 1; }
  grep -E '^Checked [0-9]+ modules' "$W/$c/make.log" | sed "s/^/$c: /"
  (cd "$W/$c" && ./python -m test -j"$J" --timeout 300 >test.log 2>&1) || true
  sed -n '/tests\{0,1\} failed:/,/^$/p' "$W/$c/test.log" | grep -oE 'test[a-z_0-9.]+' | grep -v '^tests\{0,1\}$' | sort -u >"$W/$c.failed"
  grep -E '^Total tests' "$W/$c/test.log" | tail -1 | sed "s/^/$c: /"
done
comm -23 "$W/bloodc.failed" "$W/clang.failed" >"$W/only-bloodc"
echo "fail under both:        $(comm -12 "$W/bloodc.failed" "$W/clang.failed" | tr '\n' ' ')"
echo "fail only under BloodC: $(tr '\n' ' ' <"$W/only-bloodc")"
# test_gdb reads debug info, which BloodC does not emit.
grep -vxE 'test_gdb.*|test\.test_gdb.*' "$W/only-bloodc" && { echo "FAIL cpython"; exit 1; } || echo "PASS cpython"
