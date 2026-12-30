#!/bin/sh
# Differential tests: every program must behave exactly as it does when clang builds it.
# usage: tests/run.sh path/to/bloodc
#
# Exit status: 0 only when every check passed. 1 when BloodC failed a check (a regression).
# 2 when a reference build or infrastructure step failed, which is never evidence of a pass.
# A build that is not checked cannot pass: every compiler and linker invocation below is checked,
# each test and optimization level has its own artifact directory, and a missing executable is
# reported as an infrastructure failure rather than compared.
set -u
B=$1; D=$(cd "$(dirname "$0")/c" && pwd); T=$(mktemp -d); pass=0; fail=0; infra=0
trap 'rm -rf "$T"' EXIT

# A build step. Its failure is infrastructure, so it never becomes a pass.
must() {
  what=$1; shift
  if "$@" 2>"$T/step.err"; then return 0; fi
  infra=$((infra+1)); echo "INFRA $what failed: $*"; head -5 "$T/step.err"; return 1
}

# Compares a program's output and exit status with the reference's. A missing executable is
# infrastructure: an absent binary must never match another absent binary.
check() { # name, expected-exe, actual-exe
  if [ ! -x "$2" ] || [ ! -x "$3" ]; then infra=$((infra+1)); echo "INFRA $1: executable missing"; return; fi
  "$2" >"$T/want" 2>&1; w=$?; "$3" >"$T/got" 2>&1; g=$?
  if [ $w = $g ] && cmp -s "$T/want" "$T/got"; then pass=$((pass+1)); echo "PASS $1"; else fail=$((fail+1)); echo "FAIL $1 (exit $w vs $g)"; diff "$T/want" "$T/got" | head -8; fi
}

for f in "$D"/*.c; do
  n=$(basename "$f" .c); case $n in abi_*|bad_*) continue;; esac
  mkdir -p "$T/$n"
  must "reference build $n" clang -w -O0 -fwrapv "$f" -o "$T/$n/ref" -lm || continue
  for o in -O0 -O2; do
    mkdir -p "$T/$n/$o"
    # A compile that hangs is a regression, not a stall: the limit is generous and is reported as a failure.
    if timeout 120 "$B" $o "$f" -o "$T/$n/$o/out" -lm 2>"$T/err"; then check "$n $o" "$T/$n/ref" "$T/$n/$o/out"; else fail=$((fail+1)); echo "FAIL $n $o (compile)"; head -5 "$T/err"; fi
  done
done

# Struct passing must agree with clang in both directions across an object boundary.
for o in -O0 -O2; do
  d="$T/abi$o"; mkdir -p "$d"
  must "reference object abi_lib $o" clang -w -c $o "$D/abi_lib.c" -o "$d/lib.ref.o" || continue
  must "reference object abi_main $o" clang -w -c $o "$D/abi_main.c" -o "$d/main.ref.o" || continue
  "$B" -c $o "$D/abi_lib.c" -o "$d/lib.o" && "$B" -c $o "$D/abi_main.c" -o "$d/main.o" || { fail=$((fail+1)); echo "FAIL abi $o (compile)"; continue; }
  must "reference link rr $o" clang "$d/lib.ref.o" "$d/main.ref.o" -o "$d/rr" || continue
  must "mixed link br $o" clang "$d/lib.o" "$d/main.ref.o" -o "$d/br" || continue
  must "mixed link rb $o" clang "$d/lib.ref.o" "$d/main.o" -o "$d/rb" || continue
  check "abi: bloodc callee $o" "$d/rr" "$d/br"; check "abi: bloodc caller $o" "$d/rr" "$d/rb"
done

# A structure returned in memory: the caller may use the address the function returns in %rax.
for o in -O0 -O2; do
  d="$T/sret$o"; mkdir -p "$d"
  must "reference object abi_sret_main $o" clang -w -c $o "$D/abi_sret_main.c" -o "$d/main.o" || continue
  must "reference program abi_sret $o" clang -w $o "$D/abi_sret_lib.c" "$d/main.o" -o "$d/ref" || continue
  "$B" -c $o "$D/abi_sret_lib.c" -o "$d/lib.o" || { fail=$((fail+1)); echo "FAIL abi sret $o (compile)"; continue; }
  must "mixed link sret $o" clang "$d/lib.o" "$d/main.o" -o "$d/got" || continue
  check "abi: result address in rax $o" "$d/ref" "$d/got"
done

# The same, for the cases where GCC is the reference.
gd="$T/abigcc"; mkdir -p "$gd"
must "gcc reference object abi_gcc_lib" gcc -w -c "$D/abi_gcc_lib.c" -o "$gd/glib.ref.o"
must "gcc reference object abi_gcc_main" gcc -w -c "$D/abi_gcc_main.c" -o "$gd/gmain.ref.o"
must "gcc reference link grr" gcc "$gd/glib.ref.o" "$gd/gmain.ref.o" -o "$gd/grr"
for o in -O0 -O2; do
  d="$gd/$o"; mkdir -p "$d"
  "$B" -c $o "$D/abi_gcc_lib.c" -o "$d/glib.o" && "$B" -c $o "$D/abi_gcc_main.c" -o "$d/gmain.o" || { fail=$((fail+1)); echo "FAIL abi, gcc $o (compile)"; continue; }
  must "gcc mixed link gbr $o" gcc "$d/glib.o" "$gd/gmain.ref.o" -o "$d/gbr" || continue
  must "gcc mixed link grb $o" gcc "$gd/glib.ref.o" "$d/gmain.o" -o "$d/grb" || continue
  check "abi, gcc: bloodc callee $o" "$gd/grr" "$d/gbr"; check "abi, gcc: bloodc caller $o" "$gd/grr" "$d/grb"
done

# The defined dynamic symbols of a shared object, one per line, sorted. Two independent readers
# (nm and readelf) must agree, the list must contain every name in $3, and every step is checked:
# any failure is infrastructure, so an unreadable or truncated extraction can never compare equal.
names() { # shared object, file to write, names that must be present
  w=$2
  nm -D --defined-only "$1" >"$w.nm" 2>"$w.err" || return 1
  readelf -W --dyn-syms "$1" >"$w.re" 2>>"$w.err" || return 1
  awk '{ print $NF }' "$w.nm" >"$w.n0" || return 1
  awk '$1 ~ /^[0-9]+:$/ && $7 != "UND" && $8 != "" { print $8 }' "$w.re" >"$w.r0" || return 1
  sort "$w.n0" >"$w.a" && sort "$w.r0" >"$w.b" || return 1
  cmp -s "$w.a" "$w.b" && [ -s "$w.a" ] || return 1
  for n in $3; do grep -qx "$n" "$w.a" || return 1; done
  mv "$w.a" "$w"
}

# Symbol visibility: same exports as clang, and the same symbols can be replaced by the program.
for v in hidden default; do
  vd="$T/vis$v"; mkdir -p "$vd"
  must "reference shared object vis $v" clang -w -fPIC -fvisibility=$v -shared "$D/vis/lib.c" -o "$vd/libref.so" || continue
  must "reference program vis $v" clang -w "$D/vis/main.c" "$vd/libref.so" -Wl,-rpath,"$vd" -rdynamic -o "$vd/vref" || continue
  if "$B" -fPIC -fvisibility=$v -shared "$D/vis/lib.c" -o "$vd/libgot.so" && clang -w "$D/vis/main.c" "$vd/libgot.so" -Wl,-rpath,"$vd" -rdynamic -o "$vd/vgot"; then
    check "visibility $v: behavior" "$vd/vref" "$vd/vgot"
  else fail=$((fail+1)); echo "FAIL visibility $v (compile)"; continue; fi
  need=$([ $v = hidden ] && echo "shown total" || echo "by_flag var total")  # what each build must export
  if names "$vd/libref.so" "$vd/ref.names" "$need" && names "$vd/libgot.so" "$vd/got.names" "$need"; then
    if cmp -s "$vd/ref.names" "$vd/got.names"; then pass=$((pass+1)); echo "PASS visibility $v: exports"
    else fail=$((fail+1)); echo "FAIL visibility $v: exports"; diff "$vd/ref.names" "$vd/got.names" | head -8; fi
  else infra=$((infra+1)); echo "INFRA visibility $v: symbol extraction failed, disagreed or was incomplete"; head -3 "$vd"/*.err 2>/dev/null; fi
done

# Unsupported or invalid code must be refused with a diagnostic, never miscompiled.
for f in "$D"/bad_*.c; do
  n=$(basename "$f" .c); want=$(sed -n '1s,^// expect: ,,p' "$f")
  if [ -z "$want" ]; then infra=$((infra+1)); echo "INFRA $n: no '// expect:' line"; continue; fi
  # The macro budget belongs to the built-in preprocessor. Clang's expands these inputs until it runs out of memory,
  # so they keep the built-in one in the pass that otherwise uses Clang's.
  own=; case $n in bad_macro_expansion*) own=-fpreprocessor=own;; esac
  if timeout 120 "$B" -c "$f" $own -o "$T/x.o" 2>"$T/err"; then fail=$((fail+1)); echo "FAIL $n (accepted)"; elif grep -qF "$want" "$T/err"; then pass=$((pass+1)); echo "PASS $n"; else fail=$((fail+1)); echo "FAIL $n"; cat "$T/err"; fi
done

echo "$pass passed, $fail failed"
[ $infra = 0 ] || echo "$infra infrastructure failures"
[ $fail = 0 ] || exit 1
[ $infra = 0 ] || exit 2
exit 0
