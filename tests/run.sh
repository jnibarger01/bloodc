#!/bin/sh
# Differential tests: every program must behave exactly as it does when clang builds it.
# usage: tests/run.sh path/to/bloodc
set -u
B=$1; D=$(cd "$(dirname "$0")/c" && pwd); T=$(mktemp -d); pass=0; fail=0
trap 'rm -rf "$T"' EXIT
check() { # name, expected-exe, actual-exe
  "$2" >"$T/want" 2>&1; w=$?; "$3" >"$T/got" 2>&1; g=$?
  if [ $w = $g ] && cmp -s "$T/want" "$T/got"; then pass=$((pass+1)); echo "PASS $1"; else fail=$((fail+1)); echo "FAIL $1 (exit $w vs $g)"; diff "$T/want" "$T/got" | head -8; fi
}
for f in "$D"/*.c; do
  n=$(basename "$f" .c); case $n in abi_*|bad_*) continue;; esac
  clang -w -O0 -fwrapv "$f" -o "$T/$n.ref" -lm || exit 2
  for o in -O0 -O2; do
    if "$B" $o "$f" -o "$T/$n.out" -lm 2>"$T/err"; then check "$n $o" "$T/$n.ref" "$T/$n.out"; else fail=$((fail+1)); echo "FAIL $n $o (compile)"; head -5 "$T/err"; fi
  done
done
# Struct passing must agree with clang in both directions across an object boundary.
for o in -O0 -O2; do
  clang -w -c $o "$D/abi_lib.c" -o "$T/lib.ref.o"; clang -w -c $o "$D/abi_main.c" -o "$T/main.ref.o"
  "$B" -c $o "$D/abi_lib.c" -o "$T/lib.o" && "$B" -c $o "$D/abi_main.c" -o "$T/main.o" || { fail=$((fail+1)); continue; }
  clang "$T/lib.ref.o" "$T/main.ref.o" -o "$T/rr"; clang "$T/lib.o" "$T/main.ref.o" -o "$T/br"; clang "$T/lib.ref.o" "$T/main.o" -o "$T/rb"
  check "abi: bloodc callee $o" "$T/rr" "$T/br"; check "abi: bloodc caller $o" "$T/rr" "$T/rb"
done
# The same, for the cases where GCC is the reference.
gcc -w -c "$D/abi_gcc_lib.c" -o "$T/glib.ref.o"; gcc -w -c "$D/abi_gcc_main.c" -o "$T/gmain.ref.o"; gcc "$T/glib.ref.o" "$T/gmain.ref.o" -o "$T/grr"
for o in -O0 -O2; do
  "$B" -c $o "$D/abi_gcc_lib.c" -o "$T/glib.o" && "$B" -c $o "$D/abi_gcc_main.c" -o "$T/gmain.o" || { fail=$((fail+1)); continue; }
  gcc "$T/glib.o" "$T/gmain.ref.o" -o "$T/gbr"; gcc "$T/glib.ref.o" "$T/gmain.o" -o "$T/grb"
  check "abi, gcc: bloodc callee $o" "$T/grr" "$T/gbr"; check "abi, gcc: bloodc caller $o" "$T/grr" "$T/grb"
done
# Symbol visibility: same exports as clang, and the same symbols can be replaced by the program.
for v in hidden default; do
  clang -w -fPIC -fvisibility=$v -shared "$D/vis/lib.c" -o "$T/libref.so"; clang -w "$D/vis/main.c" "$T/libref.so" -Wl,-rpath,"$T" -rdynamic -o "$T/vref"
  "$B" -fPIC -fvisibility=$v -shared "$D/vis/lib.c" -o "$T/libgot.so" && clang -w "$D/vis/main.c" "$T/libgot.so" -Wl,-rpath,"$T" -rdynamic -o "$T/vgot"
  check "visibility $v: behavior" "$T/vref" "$T/vgot"
  for l in ref got; do printf '#!/bin/sh\nnm -D --defined-only "%s" | cut -d" " -f2- | sort\n' "$T/lib$l.so" >"$T/nm$l"; chmod +x "$T/nm$l"; done
  check "visibility $v: exports" "$T/nmref" "$T/nmgot"
done
# Unsupported or invalid code must be refused with a diagnostic, never miscompiled.
for f in "$D"/bad_*.c; do
  n=$(basename "$f" .c); want=$(sed -n '1s,^// expect: ,,p' "$f")
  if "$B" -c "$f" -o "$T/x.o" 2>"$T/err"; then fail=$((fail+1)); echo "FAIL $n (accepted)"; elif grep -qF "$want" "$T/err"; then pass=$((pass+1)); echo "PASS $n"; else fail=$((fail+1)); echo "FAIL $n"; cat "$T/err"; fi
done
echo "$pass passed, $fail failed"; [ $fail = 0 ]
