#!/bin/sh
# The merge gate. Every step is deterministic: pinned tools, pinned inputs, fixed fuzz seeds.
# usage: ./ci.sh [gate | sqlite | cpython | --full]
#   gate     the default: everything below except the long suites
#   sqlite   SQLite's TCL suite and fuzz corpus
#   cpython  CPython's test suite, against a Clang build of the same source (about an hour)
#   --full   all three. A change may be merged only when all three pass
set -eu
cd "$(dirname "$0")"
PART=${1:-gate}; case $PART in gate|sqlite|cpython|--full) ;; *) echo "ci: unknown part '$PART'"; exit 2;; esac
step() { printf '\n== %s\n' "$*"; }
step "toolchain matches toolchain.toml"; tools/pins.py doctor
step "pinned suites"; tools/pins.py fetch c-testsuite sqlite-src sqlite-3-46-0 sqlite-3-51-3
step "generated files are current"
K=$(mktemp); cp src/kw.blood "$K"; python3 tools/gen_kw.py; cmp src/kw.blood "$K"; rm "$K"; echo ok
step "blood check, lint, test, build"
blood check; blood lint; blood test; mkdir -p build; blood build -o build/bloodc
if [ "$PART" = gate ] || [ "$PART" = --full ]; then
step "output is deterministic"
S=.ext/sqlite-3-51-3/sqlite3/sqlite3.c; D=$(mktemp -d)
build/bloodc -S -DSQLITE_THREADSAFE=0 $S -o "$D/1.ll"; build/bloodc -S -DSQLITE_THREADSAFE=0 $S -o "$D/2.ll"; cmp "$D/1.ll" "$D/2.ll"; echo "ok   same input, same LLVM IR"
step "SQLite gate: a difference in any of its comparisons fails it"; tests/sqlite_selftest.sh
step "regression tests"; tests/run.sh build/bloodc
step "volatile aggregates: every access survives -O2"; python3 tests/volatile.py build/bloodc
step "bit-field stores: no byte of another memory location"; python3 tests/bitfield_access.py build/bloodc
step "packed _Atomic and overflow alignment, interaction screening"; python3 tests/packed_atomic_align.py build/bloodc
step "compiler driver: file ownership, output paths, cleanup, fault injection"; tests/driver_all.sh build/bloodc
step "feature interactions: widths, packing, bit-fields, static objects, anonymous members, seeds 1..400"; tests/interactions.py --start 1 --count 400
step "nesting limits: each construct at its documented depth, at -O0 and -O2"; python3 tests/nesting_limits.py build/bloodc
step "installation: install, upgrade, rollback, uninstall"; tests/install_test.sh build/bloodc
step "c-testsuite"; tests/conformance.py
step "conformance record: state transitions"; python3 tests/conformance_test.py
step "regression tests: symbol visibility cannot pass on failed extraction"; tests/run_selftest.sh build/bloodc
step "regression tests: faulty run.sh, compilers and nm are rejected"; tests/run_selftest_faults.sh build/bloodc
step "warnings on the same lines as Clang"; tests/diagnostics.py; tests/diagnostics.py .ext/sqlite-3-51-3/sqlite3/sqlite3.c
step "differential fuzzing, seeds 1..400"; tests/fuzz.py --start 1 --count 400
step "layout and ABI fuzzing, seeds 1..200"; tests/fuzz_layout.py --start 1 --count 200
step "jumps around variable-length arrays, 400 programs"; tests/fuzz_jumps.py --start 1 --count 400
step "Microsoft layout fuzzing, 8000 structs"; tests/fuzz_ms.py --start 1 --count 200
step "dependency files"; tests/deps.py
step "own preprocessor: system headers, SQLite, 1500 macro fuzz seeds"
tests/preprocess.py --headers --most 5000
for f in .ext/sqlite-3-46-0 .ext/sqlite-3-51-3; do tests/preprocess.py $f/sqlite3/sqlite3.c -DSQLITE_THREADSAFE=0; done
tests/fuzz_macros.py --start 1 --count 1500
tests/preprocess.py --predefined
step "include fuzzing, 600 trees of headers"; tests/fuzz_includes.py --start 1 --count 600
step "regression tests with Clang's preprocessor"
W=$(mktemp); printf '#!/bin/sh\nexec "%s" -fpreprocessor=clang "$@"\n' "$PWD/build/bloodc" >"$W"; chmod +x "$W"
L=$(mktemp); s=0; tests/run.sh "$W" >"$L" 2>&1 || s=$?; grep -v '^PASS' "$L" || true; rm -f "$L"; [ "$s" = 0 ]
step "SQLite"
tests/sqlite.sh build/bloodc .ext/sqlite-3-46-0/sqlite3 .ext/sqlite-src/test/speedtest1.c
tests/sqlite.sh build/bloodc .ext/sqlite-3-51-3/sqlite3 .ext/sqlite-src/test/speedtest1.c
fi
if [ "$PART" = sqlite ] || [ "$PART" = --full ]; then
  step "SQLite, long"; tests/sqlite_full.sh build/bloodc
fi
if [ "$PART" = cpython ] || [ "$PART" = --full ]; then
  step "CPython"; tools/pins.py fetch cpython; tests/cpython.sh build/bloodc
  step "own preprocessor: every C file CPython compiles"
  N=.ext/cpython-gate/bloodc-$(sha256sum build/bloodc | cut -c1-12); tests/preprocess.py --make-log "$N/make.log" --cwd "$N"
  step "no false alarms in CPython"; tests/diagnostics.py --make-log "$N/make.log" --cwd "$N"
fi
printf '\nCI PASS (%s)\n' "$PART"
