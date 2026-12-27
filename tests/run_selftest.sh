#!/bin/sh
# Self-tests for tests/run.sh's symbol visibility check. A failing or truncated symbol extraction
# must never be reported as a pass. These tests were red before the visibility check was made
# checked: with a failing nm, both sides printed PASS and the run exited 0.
# usage: tests/run_selftest.sh path/to/bloodc
set -u
B=$1; R=$(cd "$(dirname "$0")/.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
REAL_NM=$(command -v nm) || { echo "FAIL: nm is not installed"; exit 2; }
mkdir "$T/failing" "$T/truncated"
printf '#!/bin/sh\necho "nm: simulated failure" >&2\nexit 3\n' >"$T/failing/nm"
cat >"$T/truncated/nm" <<'EOF2'
#!/bin/sh
# A real nm, except that the library built by bloodc (its path contains libgot) loses its last symbol.
out=$("$REAL_NM" "$@") || exit $?
case "$*" in *libgot*) printf '%s\n' "$out" | sed '$d';; *) printf '%s\n' "$out";; esac
EOF2
chmod +x "$T/failing/nm" "$T/truncated/nm"
status=0
expect() { echo "ok:   $1"; }
bad() { echo "FAIL: $1"; status=1; }

out=$(PATH="$T/failing:$PATH" REAL_NM="$REAL_NM" "$R/tests/run.sh" "$B" 2>&1); s=$?
[ "$s" = 2 ] && expect "failing nm: exit 2 (infrastructure), not 0" || bad "failing nm: exit $s, expected 2"
for v in hidden default; do
  case "$out" in *"PASS visibility $v: exports"*) bad "failing nm: $v exports reported as a pass";; *) ;; esac
  case "$out" in *"INFRA visibility $v"*) expect "failing nm: $v exports reported as infrastructure";; *) bad "failing nm: no infrastructure report for $v";; esac
done

out=$(PATH="$T/truncated:$PATH" REAL_NM="$REAL_NM" "$R/tests/run.sh" "$B" 2>&1); s=$?
[ "$s" != 0 ] && expect "truncated nm: not reported as success (exit $s)" || bad "truncated nm: exit 0"
for v in hidden default; do
  case "$out" in *"PASS visibility $v: exports"*) bad "truncated nm: $v exports reported as a pass";; *) ;; esac
done

out=$("$R/tests/run.sh" "$B" 2>&1); s=$?
[ "$s" = 0 ] && expect "real nm: exit 0, both export checks pass" || bad "real nm: exit $s"
case "$out" in *"PASS visibility hidden: exports"*"PASS visibility default: exports"*|*"PASS visibility default: exports"*"PASS visibility hidden: exports"*) ;; *) bad "real nm: export checks did not both pass";; esac

[ $status = 0 ] && echo "run.sh self-tests: all passed" || echo "run.sh self-tests: FAILED"
exit $status
