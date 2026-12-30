#!/bin/sh
# Fault-injection checks for tests/run.sh's own comparisons. Each case runs the real run.sh with a stand-in BloodC,
# clang, gcc or nm that misbehaves for one input, and requires the exit status and message that check promises.
# The control case runs with a stand-in that does nothing wrong, so a harness that always fails is also caught.
# A comparison that no fault can trip is not a check.
# usage: tests/run_faults.sh path/to/bloodc
set -u
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
B=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1${2:+: $2}"; }

CLANG=$(command -v clang) || { echo "FAIL: clang is not installed"; exit 2; }
GCC=$(command -v gcc) || { echo "FAIL: gcc is not installed"; exit 2; }
REAL_NM=$(command -v nm) || { echo "FAIL: nm is not installed"; exit 2; }
# The first ordinary program of the main loop, so every fault is aimed at a real input.
TARGET=$(cd "$HERE/c" && ls *.c | grep -v -e '^abi' -e '^bad_' | head -n 1 | sed 's/\.c$//')
[ -n "$TARGET" ] || { echo "FAIL: no ordinary test program found"; exit 2; }
# The visibility library with `shown` no longer given default visibility: in the hidden build it is missing from
# the export list of both the reference and the BloodC build.
MODVIS=$T/vis-lib-missing.c
sed 's/__attribute__((visibility("default"))) int shown(void)/int shown(void)/' "$ROOT/tests/c/vis/lib.c" > "$MODVIS"
EXTRA=$T/extra.c
printf '%s\n' '__attribute__((visibility("default"))) int bogus_extra(void) { return 0; }' > "$EXTRA"

# The stand-in BloodC. It passes every call to the real compiler except the one input that FAULT names.
STUB=$T/stub-bloodc
cat > "$STUB" <<'STUB_EOF'
#!/bin/sh
src=""; out=""; prev=""
for a in "$@"; do
    case $a in *.c) [ -z "$src" ] && src=$a ;; esac
    [ "$prev" = -o ] && out=$a
    prev=$a
done
base=$(basename "$src" .c)
lvl=$1
wrap() { printf '#!/bin/sh\n"%s" "$@"\n%s\n' "$1" "$2" > "$3" && chmod +x "$3"; }
case "$FAULT" in
exit)
    if [ "$base" = "$TARGET" ] && [ "$lvl" = -O0 ]; then
        "$REAL" "$@" || exit $?; mv "$out" "$out.real"; wrap "$out.real" 'exit $(( $? + 1 ))' "$out"; exit 0
    fi ;;
output)
    if [ "$base" = "$TARGET" ]; then
        "$REAL" "$@" || exit $?; mv "$out" "$out.real"; wrap "$out.real" 's=$?; echo "stand-in: extra output"; exit $s' "$out"; exit 0
    fi ;;
o0|o2)
    if [ "$base" = "$TARGET" ] && [ "$lvl" = "-O${FAULT#o}" ]; then echo "stand-in: refused at $lvl" >&2; exit 1; fi ;;
noout)
    if [ "$base" = "$TARGET" ]; then exit 0; fi ;;
bad-accepted)
    case $base in bad_*) : > "$out"; exit 0 ;; esac ;;
bad-wrong)
    case $base in bad_*) echo "stand-in: refused" >&2; exit 1 ;; esac ;;
abi-lib)
    if [ "$base" = abi_lib ] && [ "$1" = -c ]; then exec "$CLANG" -w -fpack-struct=1 "$@"; fi ;;
abi-gcc-lib)
    if [ "$base" = abi_gcc_lib ] && [ "$1" = -c ]; then
        sed 's/x\.a += k \* z + x\.b;/x.a += k * z + x.b + 1;/' "$src" > "$MODSRC"
        exec "$GCC" -w -I"$(dirname "$src")" -c "$2" "$MODSRC" -o "$out"
    fi ;;
vis-extra)
    case "$src" in */vis/lib.c) case " $* " in *" -shared "*) exec "$CLANG" -w "$@" "$EXTRA";; esac;; esac ;;
vis-missing)
    case "$src" in */vis/lib.c) case " $* " in *" -shared "*) exec "$CLANG" -w "$1" "$2" -shared "$MODVIS" -o "$6";; esac;; esac ;;
esac
exec "$REAL" "$@"
STUB_EOF
chmod +x "$STUB"

# The stand-in reference clang: builds the same modified visibility library as the BloodC stand-in does.
mkdir -p "$T/refbin"
cat > "$T/refbin/clang" <<CLANG_EOF
#!/bin/sh
case "\$*" in *"/vis/lib.c"*) exec "$CLANG" -w "\$2" "\$3" -shared "$MODVIS" -o "\$7" ;; esac
exec "$CLANG" "\$@"
CLANG_EOF
chmod +x "$T/refbin/clang"

# The stand-in nm: the real nm, except that it fails after listing the library built by the stand-in (libgot).
mkdir -p "$T/nmbin"
cat > "$T/nmbin/nm" <<NM_EOF
#!/bin/sh
out=\$("$REAL_NM" "\$@"); s=\$?
case "\$*" in *libgot*) s=3 ;; esac
printf '%s\n' "\$out"; exit \$s
NM_EOF
chmod +x "$T/nmbin/nm"

# run_case NAME FAULT WANT_STATUS WANT_TEXT [SOURCE_TREE]: runs the real run.sh and records status and output.
run_case() {
    name=$1; fault=$2; want=$3; text=$4; tree=${5:-$ROOT}
    d=$T/case-$name; mkdir -p "$d"; cp "$STUB" "$d/bloodc"
    case $name in
        nm-exit) path=$T/nmbin:$PATH ;;
        vis-missing) path=$T/refbin:$PATH ;;
        *) path=$PATH ;;
    esac
    env FAULT="$fault" TARGET="$TARGET" REAL="$B" CLANG="$CLANG" GCC="$GCC" EXTRA="$EXTRA" MODSRC="$T/abi_gcc_lib_fault.c" MODVIS="$MODVIS" PATH="$path" \
        sh "$tree/tests/run.sh" "$d/bloodc" >"$d/out" 2>&1; echo $? >"$d/status"
    printf '%s\n%s\n' "$want" "$text" >"$d/expect"
}

# Every case runs in the background: each one is a full regression run.
run_case control none 0 "" &
run_case exit exit 1 "FAIL $TARGET -O0" &
run_case output output 1 "FAIL $TARGET -O0" &
run_case o0 o0 1 "FAIL $TARGET -O0" &
run_case o2 o2 1 "FAIL $TARGET -O2" &
run_case noout noout 2 "infrastructure failures" &
wait
run_case bad-accepted bad-accepted 1 "(accepted)" &
run_case bad-wrong bad-wrong 1 "FAIL bad_" &
run_case abi-lib abi-lib 1 "abi: bloodc callee" &
run_case abi-gcc-lib abi-gcc-lib 1 "abi, gcc: bloodc callee" &
run_case nm-exit none 2 "INFRA visibility hidden" &
run_case vis-extra vis-extra 1 "FAIL visibility hidden: exports" &
run_case vis-missing vis-missing 2 "INFRA visibility hidden" &
wait

# A bad_* fixture without its expect line must be reported as infrastructure, not passed. It is added to a copy.
mkdir -p "$T/tree"; cp -a "$ROOT/tests" "$T/tree/"
printf 'int main(void) { return 0; }\n' > "$T/tree/tests/c/bad_zz_no_expect.c"
run_case no-expect none 2 "no '// expect:' line" "$T/tree" &
wait

for name in control exit output o0 o2 noout bad-accepted bad-wrong abi-lib abi-gcc-lib nm-exit vis-extra vis-missing no-expect; do
    got=$(cat "$T/case-$name/status"); want=$(sed -n 1p "$T/case-$name/expect"); text=$(sed -n 2p "$T/case-$name/expect")
    if [ "$got" = "$want" ] && grep -qF -- "$text" "$T/case-$name/out"; then
        ok "run.sh $name: status $got"
    else
        bad "run.sh $name: status $got, expected $want" "$(grep -F -- "$text" "$T/case-$name/out" | head -n 1 || true)"
        tail -n 4 "$T/case-$name/out"
    fi
done

echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
