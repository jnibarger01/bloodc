#!/bin/sh
# Fault-injection self-test for tests/driver.sh. Each stand-in compiler misbehaves in exactly one way, and
# driver.sh must report the matching check as FAIL. Each stand-in is written so that only its own fault can fail
# the check: a stand-in that fails for some other reason would let a weakened check pass unnoticed.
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

# BC-01: writes into the user's inc.o, which sits beside the source, then links a program.
cat > "$T/overwrites-object" <<'EOF2'
#!/bin/sh
case " $* " in *" inc.c "*) [ -e inc.o ] && printf 'EVIL' > inc.o ;; esac
out=a.out; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
printf '#!/bin/sh\nexit 0\n' > "$out"; chmod +x "$out"
EOF2

# TMPDIR check: leaves a file in TMPDIR after a success, but refuses the other two cases of that check, so the
# leftover file is the only thing that can fail it.
cat > "$T/leaves-scratch" <<'EOF2'
#!/bin/sh
case " $* " in *" bad.c "*|*" -lno_such_library_xyz "*) echo "stand-in: refused" >&2; exit 1 ;; esac
out=a.out; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
: > "${TMPDIR:-/tmp}/bloodc-leftover.ll"
printf '#!/bin/sh\nexit 0\n' > "$out"; chmod +x "$out"
EOF2

# BC-06 (compile): writes the requested output and then reports failure.
cat > "$T/writes-then-fails" <<'EOF2'
#!/bin/sh
out=a.out; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
printf 'partial' > "$out"
echo "stand-in: link failed" >&2; exit 1
EOF2

# BC-06 (link): the link fails, creates no output, and leaves a stray file behind.
cat > "$T/leaves-after-link-failure" <<'EOF2'
#!/bin/sh
echo "stand-in: link failed" >&2
: > stray.o
exit 1
EOF2

# -c -o -: accepts the form silently, and refuses it with a message that does not say why.
cat > "$T/refuses-quietly" <<'EOF2'
#!/bin/sh
case " $* " in *" -c "*" -o - "*|*" -o - "*" -c "*) echo "stand-in: no" >&2; exit 1 ;; esac
out=a.out; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
printf '#!/bin/sh\nexit 0\n' > "$out"; chmod +x "$out"
EOF2

# TMPDIR for -c: reports an unusable TMPDIR, but still writes the requested object.
cat > "$T/writes-object-after-tmpdir-failure" <<'EOF2'
#!/bin/sh
echo "stand-in: cannot create a temporary directory" >&2
out=a.out; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
printf 'object' > "$out"; exit 1
EOF2

# -M on assembly input: overwrites a.o, which the user owns.
cat > "$T/overwrites-a-o-under-M" <<'EOF2'
#!/bin/sh
case " $* " in *" -M "*) [ -e a.o ] && printf 'EVIL' > a.o; echo "dep: a.s" ;; esac
exit 0
EOF2

# A failed compile deletes the user's source file (BC-06).
cat > "$T/deletes-source-on-failure" <<'EOF2'
#!/bin/sh
case " $* " in *" broken.c "*) rm -f inc.c; echo "stand-in: broken" >&2; exit 1 ;; esac
out=a.out; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
printf '#!/bin/sh\nexit 0\n' > "$out"; chmod +x "$out"
EOF2

# -E -o: writes the file, and also prints the same text to standard output (BC-05).
cat > "$T/prints-preprocessed-output" <<'EOF2'
#!/bin/sh
case " $* " in *" -E "*) out=pp.i; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
  echo 'int x = 42;'; echo 'int x = 42;' > "$out"; exit 0 ;; esac
out=a.out; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
printf '#!/bin/sh\nexit 0\n' > "$out"; chmod +x "$out"
EOF2

# Two inputs for one -c object: refused, but with the wrong message, so the check that the rejection says why
# (driver.sh's "several inputs would write" text, D12) must fail. The object is left alone.
cat > "$T/rejects-with-wrong-message" <<'EOF2'
#!/bin/sh
echo "stand-in: refused" >&2; exit 1
EOF2

# Two inputs for one -c object: accepted without complaint, so driver.sh must report the acceptance (D12, D13).
cat > "$T/accepts-two-inputs" <<'EOF2'
#!/bin/sh
out=a.out; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
printf 'object' > "$out"
EOF2

for f in overwrites-object leaves-scratch writes-then-fails leaves-after-link-failure refuses-quietly \
         writes-object-after-tmpdir-failure overwrites-a-o-under-M deletes-source-on-failure \
         prints-preprocessed-output accepts-two-inputs rejects-with-wrong-message; do
    chmod +x "$T/$f"
done

expect_caught "overwrites the user's object" "BC-01 existing inc.o is untouched" "$T/overwrites-object"
expect_caught "leaves a scratch file in TMPDIR" "TMPDIR is empty after success" "$T/leaves-scratch"
expect_caught "writes output and then fails" "BC-06 failed link leaves no intermediate" "$T/writes-then-fails"
expect_caught "link fails and leaves a stray file" "BC-06 failed link leaves no intermediate" "$T/leaves-after-link-failure"
expect_caught "-c -o - refused without the reason" "-c -o - is refused" "$T/refuses-quietly"
expect_caught "object written after an unusable TMPDIR" "-c fails cleanly with an unusable TMPDIR" "$T/writes-object-after-tmpdir-failure"
expect_caught "dependency run overwrites a.o" "-M on assembly input keeps a user's a.o" "$T/overwrites-a-o-under-M"
expect_caught "failed compile deletes a source" "BC-06 failed compile leaves no intermediate" "$T/deletes-source-on-failure"
expect_caught "-E -o also prints to stdout" "BC-05 -E -o writes the requested file" "$T/prints-preprocessed-output"
expect_caught "second input for one object accepted" "rejected -c keeps x.o: accepted two inputs" "$T/accepts-two-inputs"
expect_caught "second input refused without the reason" "rejected -c keeps x.o" "$T/rejects-with-wrong-message"

echo "$pass passed, $fail failed"
[ $fail = 0 ]
