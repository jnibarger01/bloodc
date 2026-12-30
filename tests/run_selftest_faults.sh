#!/bin/sh
# Fault-injection self-test for tests/run_selftest.sh. Each broken copy of tests/run.sh changes its exit status for
# one case that run_selftest.sh asserts on. The self-test must report failure for every broken copy, and must pass
# when run.sh is unchanged: an assertion that no fault can trip is not a check.
# usage: tests/run_selftest_faults.sh path/to/bloodc
set -u
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
B=$1
T=$(mktemp -d); pass=0; fail=0
trap 'rm -rf "$T"' EXIT
ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1${2:+: $2}"; }

# make_copy NAME CLAUSE: a copy of the self-test in which run.sh runs the real script, then applies CLAUSE to its status.
# The self-test finds the fake nm and readelf directories on PATH, so CLAUSE can tell which case is running.
make_copy() {
    d="$T/$1"; mkdir -p "$d/tests"
    cp "$HERE/run_selftest.sh" "$d/tests/run_selftest.sh"
    {
        printf '#!/bin/sh\n'
        printf 'out=$(sh "%s/tests/run.sh" "$@" 2>&1); s=$?\n' "$ROOT"
        printf '%s\n' "$2"
        printf '%s\n' 'printf "%s\n" "$out"' 'exit $s'
    } > "$d/tests/run.sh"
    chmod +x "$d/tests/run.sh"
    # A copy that does not parse would make the self-test fail for the wrong reason, so refuse to use it.
    sh -n "$d/tests/run.sh" || { echo "internal error: broken stand-in $1" >&2; exit 2; }
}

# fault NAME CLAUSE LABEL EXPECT: the self-test must exit non-zero, and must print the FAIL line for this fault
# (EXPECT is its text). A non-zero exit for any other reason would not show that the fault was caught.
fault() {
    make_copy "$1" "$2"
    out=$(sh "$T/$1/tests/run_selftest.sh" "$B" 2>&1); s=$?
    if [ "$s" = 0 ]; then bad "self-test catches: $3" "exit 0 with run.sh faulty"
    elif printf '%s\n' "$out" | grep -qF "FAIL: $4"; then ok "self-test catches: $3"
    else bad "self-test catches: $3" "exit $s, but no 'FAIL: $4' line"; fi
}

make_copy control ""
out=$(sh "$T/control/tests/run_selftest.sh" "$B" 2>&1); s=$?
if [ "$s" = 0 ]; then ok "unchanged run.sh: self-test passes"; else bad "unchanged run.sh: self-test fails" "$(printf '%s' "$out" | tail -n 3)"; fi

fault failing-status 'case "$PATH" in */failing:*) s=1;; esac' "failing nm exits 1 instead of 2" "failing nm: exit 1, expected 2"
fault truncated-status 'case "$PATH" in */truncated:*) s=0;; esac' "truncated nm reported as success" "truncated nm: exit 0"
fault empty-status 'case "$PATH" in */empty:*) s=0;; esac' "empty nm output reported as success" "empty nm output: exit 0, expected 2"
fault readelf-status 'case "$PATH" in */noreadelf:*) s=0;; esac' "failing readelf reported as success" "failing readelf: exit 0, expected 2"
fault real-status 'case "$PATH" in */failing:*|*/truncated:*|*/empty:*|*/noreadelf:*) ;; *) s=2;; esac' "real run reports infrastructure (2)" "real nm: exit 2"

# The same question for run.sh's own comparisons, with stand-in compilers and nm that misbehave for one input each.
if sh "$HERE/run_faults.sh" "$B"; then ok "run.sh comparisons reject every injected fault"; else bad "run.sh comparisons reject every injected fault"; fi

echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
