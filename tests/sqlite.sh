#!/bin/sh
# SQLite gate: build the amalgamation with BloodC and with clang, then compare every result.
# usage: tests/sqlite.sh path/to/bloodc dir-with-sqlite3.c-and-h [speedtest1.c]
set -eu
B=$1; SQ=$2; ST=${3:-}; W=$(cd "$(dirname "$0")" && pwd)/sqlite/work.c; T=$(mktemp -d); trap 'rm -r "$T"' EXIT
F="-DSQLITE_THREADSAFE=0 -DSQLITE_OMIT_LOAD_EXTENSION -I$SQ"
clang -w -O1 -fwrapv $F "$SQ/sqlite3.c" "$W" -o "$T/ref" -lm; "$T/ref" >"$T/want"
[ -z "$ST" ] || { clang -w -O1 -fwrapv $F "$SQ/sqlite3.c" "$ST" -o "$T/sref" -lm; "$T/sref" --size 25 --verify --memdb | grep -i verification >"$T/swant"; }
for o in -O0 -O2; do
  "$B" $o $F "$SQ/sqlite3.c" "$W" -o "$T/b" -lm; "$T/b" >"$T/got"
  cmp "$T/want" "$T/got" && echo "PASS sqlite workload $o: $(tail -1 "$T/got")" || { diff "$T/want" "$T/got" | head; exit 1; }
  [ -z "$ST" ] || { "$B" $o $F "$SQ/sqlite3.c" "$ST" -o "$T/s" -lm; "$T/s" --size 25 --verify --memdb | grep -i verification >"$T/sgot"; cmp "$T/swant" "$T/sgot" && echo "PASS speedtest1 $o: $(cat "$T/sgot")"; }
done
