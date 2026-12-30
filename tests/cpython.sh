#!/bin/sh
# CPython gate: build the pinned release, unmodified, with BloodC and with Clang; run its own test
# suite on both; and compare the failing test files. Takes about 40 minutes on two cores.
# usage: tests/cpython.sh path/to/bloodc
# Work is kept under .ext/cpython-gate, one directory per compiler binary. Every run is fresh: earlier
# logs are archived under that directory's archive/ and never reused.
set -eu
B=$(realpath "$1"); R=$(cd "$(dirname "$0")/.." && pwd); W=$R/.ext/cpython-gate
SRC=$("$R/tools/pins.py" path cpython); J=$(nproc)
[ -z "$(git -C "$SRC" status --porcelain --untracked-files=no)" ] || { echo "FAIL: CPython source is modified"; exit 1; }
one() { # directory, compiler
  # Every run is fresh. A previous run's logs are archived, never reused and never deleted.
  mkdir -p "$W/$1"; cd "$W/$1" || exit 1
  if [ -e test.log ] || [ -e make.log ]; then
    a="archive/$(date -u +%Y%m%dT%H%M%S.%NZ)"; mkdir -p "$a" || exit 1
    for f in test.log make.log junit.xml failed.section failed failed.all failed.names; do [ -e "$f" ] && mv "$f" "$a/"; done
  fi
  [ -f Makefile ] || CC=$2 "$SRC/configure" --without-ensurepip >configure.log 2>&1
  make -j"$J" >make.log 2>&1 || { echo "FAIL: $1 build"; tail -5 make.log; exit 1; }
  ./python -m test -j"$J" --timeout 300 --junit-xml "$PWD/junit.xml" >test.log 2>&1 || true
  # A run that crashed has no failure list to compare, so it must not count as one without failures.
  grep -q '^Total tests: run=' test.log || { echo "FAIL: $1 test suite did not finish"; tail -5 test.log; exit 1; }
  grep -E '^Checked [0-9]+ modules' make.log | sed "s/^/$1: /"
  # The failure list is taken from the section the summary names, and must agree with its count.
  # Any read or parse error stops the gate: an empty list is not the same as no failures.
  sed -n '/tests\{0,1\} failed:/,/^$/p' test.log >failed.section || { echo "FAIL: $1 failure list unreadable"; exit 1; }
  grep -oE 'test[a-z_0-9.]+' failed.section >failed.all || true
  grep -v '^tests\{0,1\}$' failed.all | sort -u >failed.names || { echo "FAIL: $1 failure names unreadable"; exit 1; }
  mv failed.names failed
  # The summary line itself is required: without it there is no count to check the list against.
  grep -q '^Total test files: ' test.log || { echo "FAIL: $1 summary has no test-file line"; exit 1; }
  want=$(grep -oE 'Total test files: .* failed=[0-9]+' test.log | tail -1 | grep -oE 'failed=[0-9]+' | cut -d= -f2)
  want=${want:-0}; got=$(wc -l <failed | tr -d ' ')
  [ "$want" = "$got" ] || { echo "FAIL: $1 summary reports $want failing files but $got were listed"; exit 1; }
  grep -E '^Total test' test.log | tail -2 | sed "s/^/$1: /"
}
# The kernel can lose the first RDS datagram of a network namespace when its sender closes at once, as CPython's
# RDSTest does. In a fresh container that fell on whichever build was tested first, and hung test_socket there.
# Send one before either build is tested, so both start alike. Without RDS this does nothing.
python3 - <<'PY'
import socket
try:
    a, b = (socket.socket(socket.PF_RDS, socket.SOCK_SEQPACKET, 0) for _ in "ab")
    a.bind(("127.0.0.1", 0)); b.bind(("127.0.0.1", 0)); a.settimeout(10)
    b.sendto(b"x", a.getsockname()); a.recv(1)
except (AttributeError, OSError):
    pass
PY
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
