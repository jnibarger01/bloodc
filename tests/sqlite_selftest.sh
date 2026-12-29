#!/bin/sh
# tests/sqlite.sh must fail when any of its four comparisons differs. Stand-in sources take the place of SQLite, and
# a stand-in compiler builds one of them wrong at one optimization level. usage: tests/sqlite_selftest.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/tests/sqlite" "$T/sq"; cp "$HERE/sqlite.sh" "$T/tests/sqlite.sh"
: >"$T/sq/sqlite3.h"; echo 'int sqlite_stand_in;' >"$T/sq/sqlite3.c"
for n in tests/sqlite/work speed; do
    cat >"$T/$n.c" <<'C'
#include <stdio.h>
#ifdef WRONG
int main(void) { puts("Verification Hash: wrong"); return 0; }
#else
int main(void) { puts("Verification Hash: right"); return 0; }
#endif
C
done
cat >"$T/cc" <<'S'
#!/bin/sh
bad=
case "$*" in *"$BAD_LEVEL "*) case "$*" in *"$BAD_SOURCE"*) bad=-DWRONG ;; esac ;; esac
exec clang -w "$@" $bad
S
chmod +x "$T/cc"
fail=0
check() { # name, level, source, wanted: pass or fail
    if BAD_LEVEL=$2 BAD_SOURCE=$3 sh "$T/tests/sqlite.sh" "$T/cc" "$T/sq" "$T/speed.c" >"$T/out" 2>&1; then got=pass; else got=fail; fi
    if [ "$got" = "$4" ]; then echo "PASS $1"; else echo "FAIL $1: sqlite.sh reported $got"; cat "$T/out"; fail=1; fi
}
check "sqlite.sh passes a correct compiler" -none none pass
check "sqlite.sh fails a wrong workload at -O0" -O0 work.c fail
check "sqlite.sh fails a wrong workload at -O2" -O2 work.c fail
check "sqlite.sh fails a wrong speedtest1 at -O0" -O0 speed.c fail
check "sqlite.sh fails a wrong speedtest1 at -O2" -O2 speed.c fail
exit $fail
