#!/bin/sh
# Fault-injection self-test for tests/driver.sh: each stand-in compiler misbehaves in one way, and driver.sh must
# report the failure. A driver check that could never fail is not a check, so every stand-in must be caught.
# usage: tests/driver_selftest.sh path/to/bloodc   (the argument is only used to find tests/driver.sh's neighbours)
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); pass=0; fail=0
trap 'rm -rf "$T"' EXIT
ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1${2:+: $2}"; }

# Runs driver.sh with a stand-in compiler, and requires the named check to report FAIL.
expect_caught() {
    label=$1; check=$2; stand_in=$3
    out="$T/$label.out"
    sh "$HERE/driver.sh" "$stand_in" >"$out" 2>&1
    if grep -q "^FAIL $check" "$out"; then ok "driver catches: $label"; else bad "driver catches: $label" "no FAIL for '$check'"; fi
}

# A stand-in that overwrites an object the user owns, next to the source (BC-01).
cat > "$T/overwrites-object" <<'EOF'
#!/bin/sh
# Writes into inc.o, the user's file beside the source, then "links" a program.
case " $* " in *" inc.c "*) [ -e inc.o ] && printf 'EVIL' > inc.o ;; esac
out=a.out; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
printf '#!/bin/sh\nexit 0\n' > "$out"; chmod +x "$out"
EOF

# A stand-in that leaves a file in TMPDIR after a successful compile (BC-03 / cleanup).
cat > "$T/leaves-scratch" <<'EOF'
#!/bin/sh
# A successful run that forgets its scratch file.
: > "${TMPDIR:-/tmp}/bloodc-leftover.ll"
out=a.out; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
printf '#!/bin/sh\nexit 0\n' > "$out"; chmod +x "$out"
EOF

# A stand-in that writes the executable and then fails (BC-06: a failed link leaves no output).
cat > "$T/writes-then-fails" <<'EOF'
#!/bin/sh
# Creates the requested output, then reports failure.
out=a.out; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
printf 'partial' > "$out"
echo "stand-in: link failed" >&2; exit 1
EOF

# A stand-in that accepts -c -o - silently and writes nothing to the user's standard output but an object (D03).
cat > "$T/refuses-quietly" <<'EOF2'
#!/bin/sh
# Refuses -c -o - with a message that does not say the form is not supported.
case " $* " in *" -c "*" -o - "*|*" -o - "*" -c "*) echo "stand-in: no" >&2; exit 1 ;; esac
out=a.out; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
printf '#!/bin/sh\nexit 0\n' > "$out"; chmod +x "$out"
EOF2

# A stand-in that reports an unusable TMPDIR, but still writes the requested object (D04).
cat > "$T/writes-object-after-tmpdir-failure" <<'EOF2'
#!/bin/sh
# The message is right; the object is the fault.
echo "stand-in: cannot create a temporary directory" >&2
out=a.out; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
printf 'object' > "$out"; exit 1
EOF2

# A stand-in that overwrites the user's a.o when asked for a dependency file (D05).
cat > "$T/overwrites-a-o-under-M" <<'EOF2'
#!/bin/sh
# -M must not touch objects; this one does.
case " $* " in *" -M "*) [ -e a.o ] && printf 'EVIL' > a.o; echo "dep: a.s" ;; esac
out=a.out; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
[ -n "$out" ] && [ "$out" != a.out ] && true
exit 0
EOF2

# A stand-in that deletes the user's source file after a failed compile (D06).
cat > "$T/deletes-source-on-failure" <<'EOF2'
#!/bin/sh
# Fails on broken.c and removes the first source it was given.
case " $* " in *" broken.c "*) rm -f inc.c; echo "stand-in: broken" >&2; exit 1 ;; esac
out=a.out; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
printf '#!/bin/sh\nexit 0\n' > "$out"; chmod +x "$out"
EOF2

# A stand-in that writes its preprocessor output to standard output as well as the file (D08).
cat > "$T/prints-preprocessed-output" <<'EOF2'
#!/bin/sh
# -E -o FILE must write only FILE.
out=a.out; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
case " $* " in *" -E "*) echo 'int x = 42;'; echo 'int x = 42;' > "$out"; exit 0 ;; esac
printf '#!/bin/sh\nexit 0\n' > "$out"; chmod +x "$out"
EOF2

# A stand-in that accepts two inputs for one -c object without complaint (D12).
cat > "$T/accepts-two-inputs" <<'EOF2'
#!/bin/sh
# Refuses two inputs for one object, but with a message that is not about the clash.
case " $* " in *" -c "*) n=0; for a in "$@"; do case $a in *.c) n=$((n+1));; esac; done
  if [ $n -gt 1 ]; then echo "stand-in: too many files" >&2; exit 1; fi ;; esac
out=a.out; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
printf 'object' > "$out"
EOF2

for f in overwrites-object leaves-scratch writes-then-fails refuses-quietly writes-object-after-tmpdir-failure overwrites-a-o-under-M deletes-source-on-failure prints-preprocessed-output accepts-two-inputs; do chmod +x "$T/$f"; done

expect_caught "overwrites the user's object" "BC-01 existing inc.o is untouched" "$T/overwrites-object"
expect_caught "leaves a scratch file in TMPDIR" "TMPDIR is empty after success" "$T/leaves-scratch"
expect_caught "writes output and then fails" "BC-06 failed link leaves no intermediate" "$T/writes-then-fails"
expect_caught "-c -o - refused without the reason" "-c -o - is refused" "$T/refuses-quietly"
expect_caught "object written after an unusable TMPDIR" "-c fails cleanly with an unusable TMPDIR" "$T/writes-object-after-tmpdir-failure"
expect_caught "dependency run overwrites a.o" "-M on assembly input keeps a user's a.o" "$T/overwrites-a-o-under-M"
expect_caught "failed compile deletes a source" "BC-06 failed compile leaves no intermediate" "$T/deletes-source-on-failure"
expect_caught "-E -o also prints to stdout" "BC-05 -E -o writes the requested file" "$T/prints-preprocessed-output"
expect_caught "second input for one object accepted" "rejected -c keeps x.o" "$T/accepts-two-inputs"

echo "$pass passed, $fail failed"
[ $fail = 0 ]
