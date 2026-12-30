#!/bin/sh
# SQLite gate: build the amalgamation with BloodC and with clang, then compare every result.
# usage: tests/sqlite.sh path/to/bloodc dir-with-sqlite3.c-and-h [speedtest1.c]
set -eu
B=$1; SQ=$2; ST=${3:-}; W=$(cd "$(dirname "$0")" && pwd)/sqlite/work.c; T=$(mktemp -d); trap 'rm -r "$T"' EXIT
F="-DSQLITE_THREADSAFE=0 -DSQLITE_OMIT_LOAD_EXTENSION -I$SQ"
clang -w -O1 -fwrapv $F "$SQ/sqlite3.c" "$W" -o "$T/ref" -lm; "$T/ref" >"$T/want"
# A run's own exit status is checked before its output is filtered, and the filtered result must be non-empty.
st() { # program, expected-output file
  "$1" --size 25 --verify --memdb >"$T/sout" 2>&1 || { echo "FAIL: $1 exited with an error"; tail -3 "$T/sout"; exit 1; }
  grep -i verification "$T/sout" >"$2" && [ -s "$2" ] || { echo "FAIL: $1 printed no verification line"; exit 1; }
}
[ -z "$ST" ] || { clang -w -O1 -fwrapv $F "$SQ/sqlite3.c" "$ST" -o "$T/sref" -lm; st "$T/sref" "$T/swant"; }
for o in -O0 -O2; do
  "$B" $o $F "$SQ/sqlite3.c" "$W" -o "$T/b" -lm; "$T/b" >"$T/got"
  cmp "$T/want" "$T/got" && echo "PASS sqlite workload $o: $(tail -1 "$T/got")" || { diff "$T/want" "$T/got" | head; exit 1; }
  [ -z "$ST" ] || { "$B" $o $F "$SQ/sqlite3.c" "$ST" -o "$T/s" -lm; st "$T/s" "$T/sgot"; cmp "$T/swant" "$T/sgot" || { echo "FAIL: speedtest1 $o differs from clang"; exit 1; }; echo "PASS speedtest1 $o: $(cat "$T/sgot")"; }
done
