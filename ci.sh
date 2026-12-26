#!/bin/sh
# The merge gate. Every step is deterministic: pinned tools, pinned inputs, fixed fuzz seeds.
# usage: ./ci.sh [--full]      --full adds the long SQLite and CPython gates (about an hour)
set -eu
cd "$(dirname "$0")"
step() { printf '\n== %s\n' "$*"; }
step "toolchain matches toolchain.toml"; tools/pins.py doctor
step "pinned suites"; tools/pins.py fetch c-testsuite sqlite-src sqlite-3-46-0 sqlite-3-51-3
step "generated files are current"
K=$(mktemp); cp src/kw.blood "$K"; python3 tools/gen_kw.py; cmp src/kw.blood "$K"; rm "$K"; echo ok
step "blood check, lint, test, build"
blood check; blood lint; blood test; mkdir -p build; blood build -o build/bloodc
step "output is deterministic"
S=.ext/sqlite-3-51-3/sqlite3/sqlite3.c; D=$(mktemp -d)
build/bloodc -S -DSQLITE_THREADSAFE=0 $S -o "$D/1.ll"; build/bloodc -S -DSQLITE_THREADSAFE=0 $S -o "$D/2.ll"; cmp "$D/1.ll" "$D/2.ll"; echo "ok   same input, same LLVM IR"
step "regression tests"; tests/run.sh build/bloodc
step "c-testsuite"; tests/conformance.py
step "differential fuzzing, seeds 1..400"; tests/fuzz.py --start 1 --count 400
step "layout and ABI fuzzing, seeds 1..200"; tests/fuzz_layout.py --start 1 --count 200
step "SQLite"
tests/sqlite.sh build/bloodc .ext/sqlite-3-46-0/sqlite3 .ext/sqlite-src/test/speedtest1.c
tests/sqlite.sh build/bloodc .ext/sqlite-3-51-3/sqlite3 .ext/sqlite-src/test/speedtest1.c
if [ "${1:-}" = --full ]; then
  step "SQLite, long"; tests/sqlite_full.sh build/bloodc
  step "CPython"; tools/pins.py fetch cpython; tests/cpython.sh build/bloodc
fi
printf '\nCI PASS\n'
