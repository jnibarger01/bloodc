#!/bin/sh
# Driver regression tests: intermediate file ownership, output paths and cleanup.
# usage: tests/driver.sh path/to/bloodc
#
# Every case works in its own fresh directory, so no case can depend on another's leftovers.
# A case passes only when its own check passes; a crash, a missing output or an unexpected file fails it.
set -u
B=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
T=$(mktemp -d); pass=0; fail=0
trap 'rm -rf "$T"' EXIT

ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1${2:+: $2}"; }
fresh() { d="$T/$1"; rm -rf "$d"; mkdir -p "$d"; cd "$d" || exit 2; }

# BC-01: an existing object file the user owns survives a link-mode compile byte for byte.
fresh existing_object
printf 'int main(void){return 0;}\n' > inc.c
printf 'SENTINEL-DATA' > inc.o
cp inc.o "$T/keep.inc.o"
if "$B" inc.c >out.txt 2>&1 && [ -x a.out ] && cmp -s "$T/keep.inc.o" inc.o; then ok "BC-01 existing inc.o is untouched"; else bad "BC-01 existing inc.o is untouched" "$(cat out.txt)"; fi

# BC-01: the same for an explicitly named output.
fresh existing_object_named
printf 'int main(void){return 0;}\n' > inc.c
printf 'SENTINEL-DATA' > inc.o
cp inc.o "$T/keep.inc.o"
if "$B" inc.c -o prog >out.txt 2>&1 && [ -x prog ] && cmp -s "$T/keep.inc.o" inc.o; then ok "BC-01 existing inc.o with -o is untouched"; else bad "BC-01 existing inc.o with -o is untouched" "$(cat out.txt)"; fi

# BC-01: an existing user file named like our temporary LLVM IR is untouched.
fresh existing_tmp_ll
printf 'int main(void){return 0;}\n' > inc.c
printf 'USER-FILE' > inc.tmp.ll
cp inc.tmp.ll "$T/keep.inc.tmp.ll"
if "$B" inc.c -o prog >out.txt 2>&1 && [ -x prog ] && cmp -s "$T/keep.inc.tmp.ll" inc.tmp.ll; then ok "BC-01 existing inc.tmp.ll is untouched"; else bad "BC-01 existing inc.tmp.ll is untouched" "$(cat out.txt)"; fi

# BC-01: an existing assembly object is not touched by assembly input.
fresh existing_asm_object
printf '.globl main\nmain:\n xor %%eax, %%eax\n ret\n' > m.s
printf 'SENTINEL-DATA' > m.o
cp m.o "$T/keep.m.o"
if "$B" m.s >out.txt 2>&1 && [ -x a.out ] && cmp -s "$T/keep.m.o" m.o; then ok "BC-01 existing m.o is untouched by assembly input"; else bad "BC-01 existing m.o is untouched by assembly input" "$(cat out.txt)"; fi

# BC-03: identical source basenames in different directories both compile and link.
fresh same_basename
mkdir a b
printf 'int f(void){return 1;}\n' > a/foo.c
printf 'int f(void);\nint main(void){return f()-1;}\n' > b/foo.c
if "$B" a/foo.c b/foo.c -o prog >out.txt 2>&1 && [ -x prog ]; then ok "BC-03 identical basenames link"; else bad "BC-03 identical basenames link" "$(cat out.txt)"; fi

# BC-03: the program's result is correct, so the two units are not confused with each other.
if [ -x prog ]; then ./prog; r=$?; if [ $r = 0 ]; then ok "BC-03 the two units are used correctly"; else bad "BC-03 the two units are used correctly" "exit $r, want 0"; fi; fi

# Scratch files go to a dedicated TMPDIR and none is left behind, on success or failure.
fresh tmpdir_clean
mkdir tmpd; printf 'int main(void){return 0;}\n' > ok.c; printf 'int main(void){ return ; +; }\n' > bad.c
TMPDIR="$PWD/tmpd" "$B" ok.c -o okp >/dev/null 2>&1; a=$?
TMPDIR="$PWD/tmpd" "$B" bad.c -o badp >/dev/null 2>&1; b=$?
TMPDIR="$PWD/tmpd" "$B" ok.c -lno_such_library_xyz -o lf >/dev/null 2>&1; c=$?
if [ $a = 0 ] && [ $b != 0 ] && [ $c != 0 ] && [ -z "$(ls -A tmpd)" ]; then ok "TMPDIR is empty after success, compile failure and link failure"; else bad "TMPDIR is empty after success, compile failure and link failure" "statuses $a $b $c, left: $(ls -A tmpd)"; fi

# -E and -S do not need a scratch directory, so an unusable TMPDIR must not stop them.
fresh preprocess_without_tmpdir
printf 'int x = 42;\n' > pp.c
if TMPDIR="$PWD/missing" "$B" -E pp.c >pp.txt 2>err.txt && grep -q 'int x = 42' pp.txt; then ok "-E works with an unusable TMPDIR"; else bad "-E works with an unusable TMPDIR" "$(cat err.txt)"; fi

# An object cannot be written to stdout by this compiler, so -c -o - is refused rather than silently dropped.
fresh object_to_stdout
printf 'int main(void){return 0;}\n' > s.c
if "$B" -c s.c -o - >out.bin 2>err.txt; then bad "-c -o - is refused" "exit 0, wrote $(wc -c < out.bin) bytes"; elif grep -q 'not supported' err.txt; then ok "-c -o - is refused"; else bad "-c -o - is refused" "$(cat err.txt)"; fi

# -M on assembly input needs no scratch directory, so an unusable TMPDIR must not stop it.
fresh dash_m_assembly
printf '.globl f\nf: ret\n' > a.s
if TMPDIR="$PWD/missing" "$B" -M a.s >out.txt 2>err.txt; then ok "-M on assembly input works with an unusable TMPDIR"; else bad "-M on assembly input works with an unusable TMPDIR" "$(cat err.txt)"; fi

# Without a usable TMPDIR, the modes that need intermediates fail with a diagnostic and leave no output;
# the modes that need none still succeed.
fresh unusable_tmpdir
printf 'int main(void){return 0;}\n' > m.c
TMPDIR="$PWD/missing" "$B" -c m.c -o m.o >out.txt 2>err.txt; r=$?
if [ $r != 0 ] && [ ! -e m.o ] && grep -q 'cannot create a temporary directory' err.txt; then ok "-c fails cleanly with an unusable TMPDIR"; else bad "-c fails cleanly with an unusable TMPDIR" "exit $r"; fi
TMPDIR="$PWD/missing" "$B" m.c -o mprog >out.txt 2>err.txt; r=$?
if [ $r != 0 ] && [ ! -e mprog ] && grep -q 'cannot create a temporary directory' err.txt; then ok "link fails cleanly with an unusable TMPDIR"; else bad "link fails cleanly with an unusable TMPDIR" "exit $r"; fi
if TMPDIR="$PWD/missing" "$B" -S m.c -o m.s >out.txt 2>err.txt && [ -s m.s ]; then ok "-S works with an unusable TMPDIR"; else bad "-S works with an unusable TMPDIR" "$(cat err.txt)"; fi
if TMPDIR="$PWD/missing" "$B" -M m.c >out.txt 2>err.txt && grep -q 'm.o' out.txt; then ok "-M on C works with an unusable TMPDIR"; else bad "-M on C works with an unusable TMPDIR" "$(cat err.txt)"; fi

# -M on assembly input must not touch a user's object of the same name.
fresh dash_m_keeps_user_object
printf '.globl f\nf: ret\n' > a.s
printf SENTINEL > a.o
"$B" -M a.s >out.txt 2>err.txt
"$B" -M a.s >out.txt 2>err.txt; r=$?
if [ $r = 0 ] && [ "$(cat a.o)" = SENTINEL ]; then ok "-M on assembly input keeps a user's a.o"; else bad "-M on assembly input keeps a user's a.o" "exit $r, a.o is now $(wc -c < a.o) bytes"; fi

# A rejected invocation must not overwrite a pre-existing output, even when the collision is found after
# an earlier input has been compiled. The outputs are named before any input is compiled.
fresh rejected_collision_keeps_outputs
mkdir a b
printf 'int f(void){return 1;}\n' > a/x.c
printf 'int f(void){return 2;}\n' > b/x.c
printf SENTINEL > x.o
printf SENTINEL > x.ll
if "$B" -c a/x.c b/x.c >out.txt 2>&1; then bad "rejected -c keeps x.o" "accepted two inputs for x.o"
elif [ "$(cat x.o)" = SENTINEL ] && grep -q "several inputs would write 'x.o'" out.txt; then ok "rejected -c keeps x.o"
else bad "rejected -c keeps x.o" "x.o is now $(wc -c < x.o) bytes: $(cat out.txt)"; fi
if "$B" -S a/x.c b/x.c >out.txt 2>&1; then bad "rejected -S keeps x.ll" "accepted two inputs for x.ll"
elif [ "$(cat x.ll)" = SENTINEL ]; then ok "rejected -S keeps x.ll"
else bad "rejected -S keeps x.ll" "x.ll is now $(wc -c < x.ll) bytes"; fi

# BC-06: a failed compile leaves no intermediate behind, and the user's files are left alone.
fresh failed_compile
printf 'int main(void){return 0;}\n' > inc.c
printf 'int main(void){ return ; +; }\n' > broken.c
"$B" inc.c broken.c -o demo >out.txt 2>&1
if [ ! -e demo.inc.o ] && [ ! -e inc.tmp.ll ] && [ ! -e demo.inc.tmp.ll ] && [ -e inc.c ] && [ -e broken.c ]; then ok "BC-06 failed compile leaves no intermediate"; else bad "BC-06 failed compile leaves no intermediate" "$(ls)"; fi

# BC-06: a linker failure cleans up too.
fresh failed_link
printf 'int missing(void);\nint main(void){return missing();}\n' > inc.c
"$B" inc.c -o demo >out.txt 2>&1
if [ ! -e demo ] && [ -z "$(ls | grep -v -e inc.c -e out.txt)" ]; then ok "BC-06 failed link leaves no intermediate"; else bad "BC-06 failed link leaves no intermediate" "$(ls)"; fi

# BC-05: -E with -o writes the file, and nothing goes to stdout.
fresh preprocess_output
printf '#define X 42\nint x = X;\n' > inc.c
"$B" -E inc.c -o pp.i >stdout.txt 2>err.txt
if [ -s pp.i ] && grep -q 'int x = 42' pp.i && [ ! -s stdout.txt ]; then ok "BC-05 -E -o writes the requested file"; else bad "BC-05 -E -o writes the requested file" "stdout=$(cat stdout.txt) err=$(cat err.txt)"; fi

# BC-05: -E with -o - and without -o both write to stdout.
fresh preprocess_stdout
printf '#define X 42\nint x = X;\n' > inc.c
if "$B" -E inc.c -o - >stdout1.txt && "$B" -E inc.c >stdout2.txt && grep -q 'int x = 42' stdout1.txt && grep -q 'int x = 42' stdout2.txt && [ ! -e ./- ]; then ok "BC-05 -E -o - and -E write stdout"; else bad "BC-05 -E -o - and -E write stdout"; fi

# BC-01 and BC-03 together: concurrent invocations in one directory do not interfere.
fresh concurrent
printf 'int f(void){return 1;}\n' > a.c
printf 'int f(void);\nint main(void){return f()-1;}\n' > main.c
i=0; while [ $i -lt 8 ]; do ( "$B" a.c main.c -o "prog$i" >"log$i" 2>&1; echo $? > "status$i" ) & i=$((i+1)); done; wait
all=1; i=0; while [ $i -lt 8 ]; do if [ "$(cat status$i)" != 0 ] || [ ! -x "prog$i" ] || ! "./prog$i"; then all=0; fi; i=$((i+1)); done
if [ $all = 1 ]; then ok "BC-01 eight concurrent links succeed"; else bad "BC-01 eight concurrent links succeed" "$(cat log0 log1 2>/dev/null)"; fi

# IR goes to clang through a pipe. A clang that exits without reading must fail the compile, report its
# stderr, and leave no output behind, even though the IR is far larger than the pipe buffer.
fresh clang_stops_reading
mkdir -p bin
printf '#!/bin/sh\necho stub-clang-refused >&2\nexit 3\n' > bin/clang && chmod +x bin/clang
i=0; printf 'int main(void){return 0;}\n' > big.c
while [ $i -lt 4000 ]; do printf 'int f%d(int x){return x+%d;}\n' $i $i >> big.c; i=$((i+1)); done
if PATH="$PWD/bin:$PATH" "$B" -c big.c -o big.o >out.txt 2>&1; then bad "clang that stops reading fails the compile" "exit 0"; elif [ -e big.o ]; then bad "clang that stops reading leaves no output" "$(ls)"; elif ! grep -q 'stub-clang-refused' out.txt; then bad "clang stderr is reported" "$(cat out.txt)"; else ok "clang that stops reading fails with its stderr and no output"; fi

# An interrupted -c compile must not leave an object in the user's directory, even if clang outlives the driver.
fresh interrupted_compile
i=0; printf 'int main(void){return 0;}\n' > big.c
while [ $i -lt 20000 ]; do printf 'int f%d(int x){return x+%d;}\n' $i $i >> big.c; i=$((i+1)); done
"$B" -c big.c -o out.o >/dev/null 2>&1 &
pid=$!; sleep 0.2
# The interrupt only means something if the compile is still running. A compiler that already exited (or a
# missing /proc entry) would pass for the wrong reason, so the test requires a running state first.
state=$(awk '{print $3}' "/proc/$pid/stat" 2>/dev/null)
case "$state" in R|S|D) ;; *) bad "interrupted -c: compile was still running when the interrupt was sent" "state was '$state'"; state=gone ;; esac
if [ "$state" != gone ]; then
    kill -TERM $pid 2>/dev/null; wait $pid 2>/dev/null
    sleep 3
    if [ -e out.o ] || [ -n "$(ls | grep -v -e big.c)" ]; then bad "interrupted -c leaves no output in the user's directory" "$(ls)"; else ok "interrupted -c leaves no output in the user's directory"; fi
fi

# An output that is not a regular file is written where it is. Renaming over it would replace the node:
# as root, `-c -o /dev/null` would turn the device into a regular file.
fresh special_outputs
printf 'int x = 1;\n' > o.c
ln -s /dev/null to_null
if "$B" -c o.c -o to_null >out.txt 2>&1 && [ -L to_null ] && [ -c to_null ]; then ok "-c -o a link to /dev/null keeps the link"; else bad "-c -o a link to /dev/null keeps the link" "$(cat out.txt; ls -l)"; fi
if "$B" -c o.c -o /dev/null >out.txt 2>&1 && [ -c /dev/null ]; then ok "-c -o /dev/null succeeds"; else bad "-c -o /dev/null succeeds" "$(cat out.txt)"; fi
if "$B" -S o.c -o /dev/null >out.txt 2>&1 && "$B" -E o.c -o /dev/null >>out.txt 2>&1 && [ -c /dev/null ]; then ok "-S and -E -o /dev/null succeed"; else bad "-S and -E -o /dev/null succeed" "$(cat out.txt)"; fi
if "$B" -c -MD -MF /dev/null o.c -o dep.o >out.txt 2>&1 && [ -s dep.o ]; then ok "-MF /dev/null succeeds"; else bad "-MF /dev/null succeeds" "$(cat out.txt)"; fi
for mode in -c -S -E; do
    rm -f pipe got; mkfifo pipe
    timeout 60 cat pipe > got & reader=$!
    timeout 60 "$B" $mode o.c -o pipe >out.txt 2>&1; rc=$?
    [ -p pipe ] || { kill $reader 2>/dev/null; rc=not-a-fifo; }
    wait $reader 2>/dev/null
    if [ "$rc" = 0 ] && [ -s got ]; then ok "$mode -o a FIFO writes through it"; else bad "$mode -o a FIFO writes through it" "rc=$rc $(cat out.txt)"; fi
done
printf 'USER-FILE' > target; ln -s target to_file
if "$B" -c o.c -o to_file >out.txt 2>&1 && [ "$(cat target)" = USER-FILE ] && [ ! -L to_file ]; then ok "-c -o a link to a file replaces the link, not the file"; else bad "-c -o a link to a file replaces the link, not the file" "$(cat out.txt; ls -l)"; fi

# A value joined to its option is that option's value, whatever suffix it has: it is never a linker input, and the
# default output it would otherwise be replaced by stays untouched.
fresh joined_values
printf 'int main(void){return 0;}\n' > x.c
printf 'SENTINEL-OBJ' > x.o; printf 'SENTINEL-EXE' > a.out; printf 'SENTINEL-OBJ' > other.o
kept() { [ "$(cat x.o)" = SENTINEL-OBJ ] && [ "$(cat a.out)" = SENTINEL-EXE ] && [ "$(cat other.o)" = SENTINEL-OBJ ]; }
if "$B" -c x.c -ofoo.o >out.txt 2>&1 && [ -s foo.o ] && kept; then ok "-ofoo.o with -c writes foo.o only"; else bad "-ofoo.o with -c writes foo.o only" "$(cat out.txt; ls)"; fi
if "$B" -shared -fPIC x.c -oprog.so >out.txt 2>&1 && [ -s prog.so ] && kept; then ok "-oprog.so writes prog.so only"; else bad "-oprog.so writes prog.so only" "$(cat out.txt; ls)"; fi
if "$B" -c x.c -MD -MTobj/t.o -MFdeps.o -oy.o >out.txt 2>&1 && [ -s y.o ] && grep -q '^obj/t\.o: x\.c' deps.o && kept; then ok "-MT and -MF joined to names ending in .o"; else bad "-MT and -MF joined to names ending in .o" "$(cat out.txt; ls)"; fi
if "$B" -c x.c -MD -MQq.a -oz.o >out.txt 2>&1 && grep -q '^q\.a: x\.c' z.d && kept; then ok "-MQ joined to a name ending in .a"; else bad "-MQ joined to a name ending in .a" "$(cat out.txt; ls)"; fi

echo "$pass passed, $fail failed"
[ $fail = 0 ]
