#!/bin/sh
# Long SQLite gate: SQLite's fuzz corpus and its `veryquick` TCL suite, on a BloodC build of SQLite.
# Needs tcl-dev and libtool's prerequisites. SQLite refuses to run the suite as root, so when run
# as root it switches to `nobody`. usage: tests/sqlite_full.sh path/to/bloodc
set -eu
B=$(realpath "$1"); R=$(cd "$(dirname "$0")/.." && pwd); T=$("$R/tools/pins.py" path sqlite-src); D=$(mktemp -d); chmod 755 "$D"
mkdir "$D/bld" "$D/fz" "$D/tf"; cd "$D/bld"
"$T/configure" --disable-shared >cfg.log 2>&1; make sqlite3.c >mk.log 2>&1; make -n testfixture >tf.mk 2>/dev/null || { echo "FAIL: cannot list the testfixture build"; exit 1; }; make parse.h opcodes.h fts5.c has_tclsh85 sqlite3.h >>mk.log 2>&1
O="-DSQLITE_THREADSAFE=0 -DSQLITE_OMIT_LOAD_EXTENSION -DSQLITE_ENABLE_MEMSYS5 -I. -I$T/test -I$T/ext/recover -DSQLITE_MAX_MEMORY=50000000 -DSQLITE_PRINTF_PRECISION_LIMIT=1000 -DSQLITE_ENABLE_FTS4 -DSQLITE_ENABLE_RTREE -DSQLITE_ENABLE_GEOPOLY -DSQLITE_ENABLE_DBSTAT_VTAB -DSQLITE_ENABLE_BYTECODE_VTAB -DSQLITE_STRICT_SUBTYPE=1 -DSQLITE_STATIC_RANDOMJSON -DSQLITE_OSS_FUZZ"
for f in "$T"/test/fuzzcheck.c "$T"/test/ossfuzz.c "$T"/test/vt02.c "$T"/test/fuzzinvariants.c "$T"/ext/recover/dbdata.c "$T"/ext/recover/sqlite3recover.c "$T"/ext/misc/randomjson.c sqlite3.c; do "$B" -c -O2 $O "$f" -o "$D/fz/$(basename "$f" .c).o"; done
clang "$D"/fz/*.o -o "$D/fuzzcheck" -lm
# Every fuzz database must finish with a result line, and every result line must report zero errors.
for db in "$T"/test/fuzzdata*.db; do
  "$D/fuzzcheck" --limit-mem 1000M "$db" >"$D/fz.out" 2>&1 || { echo "FAIL: fuzzcheck exited with an error on $db"; tail -3 "$D/fz.out"; exit 1; }
  tr '\r' '\n' <"$D/fz.out" >"$D/fz.txt"
  n=$(grep -c 'errors out' "$D/fz.txt" || true); z=$(grep -c '^fuzzcheck: 0 errors out of' "$D/fz.txt" || true)
  [ "$n" -ge 1 ] && [ "$n" = "$z" ] || { echo "FAIL: fuzzcheck reported errors on $db"; grep 'errors out' "$D/fz.txt"; exit 1; }
  grep 'errors out' "$D/fz.txt"
done
python3 - "$D" "$B" <<'P'
import shlex, subprocess, sys, glob
D, B = sys.argv[1:]
t = open("tf.mk").read().replace("\\\n", " ")
a = shlex.split([l for l in t.split("\n") if "testfixture" in l and "--mode=link" in l][-1]); a = a[a.index("gcc") + 1:]
fl = [x for x in a if x[:2] in ("-D", "-I")]; src = [x for x in a if x.endswith(".c")]
for n, f in enumerate(src): subprocess.run([B, "-c", "-O1", *fl, f, "-o", f"{D}/tf/{n}.o"], check=True)
subprocess.run(["clang", *glob.glob(D + "/tf/*.o"), "-o", D + "/tf/testfixture", *[x for x in a if x[:2] in ("-l", "-L")], "-lm"], check=True)
print(f"testfixture: {len(src)} files compiled")
P
cp -r "$T" "$D/src"
if [ "$(id -u)" = 0 ]; then chown -R nobody "$D/tf" "$D/src"; S="setpriv --reuid=nobody --regid=65534 --clear-groups"; else S=; fi
cd "$D/tf"; HOME=$D/tf $S ./testfixture "$D/src/test/veryquick.test" >"$D/veryquick.log" 2>&1 || true
grep -a 'errors out of' "$D/veryquick.log"; echo "logs: $D"
grep -aq '^0 errors out of' "$D/veryquick.log"
