#!/bin/sh
# Installation lifecycle tests for tools/install.sh. usage: tests/install_test.sh path/to/bloodc
# Every case installs into its own directory whose name contains a space, so paths with spaces are always tested.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
B=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
INST="$ROOT/tools/install.sh"
T=$(mktemp -d "${TMPDIR:-/tmp}/bloodc install test.XXXXXX"); pass=0; fail=0; skipped=0
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT

ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1${2:+: $2}"; }
fresh() { d="$T/$1 case"; rm -rf "$d"; mkdir -p "$d"; }
# A fake compiler whose --version names a different version, for upgrade and rollback tests.
fake_bin() { printf '#!/bin/sh\necho "bloodc %s (fake)"\n' "$2" > "$1"; chmod +x "$1"; }
ver() { sed -n '1s/^[^ ]* \([^ ]*\) .*/\1/p' "$1/share/bloodc/MANIFEST" 2>/dev/null; }

# 1. Fresh install into a prefix with spaces; the installed compiler works outside the checkout.
fresh fresh
P="$d/prefix dir"
if sh "$INST" --bin "$B" --prefix "$P" install >"$T/out.txt" 2>&1 && [ -x "$P/bin/bloodc" ] && [ -f "$P/share/bloodc/MANIFEST" ]; then
    cd "$d" && printf 'int main(void){ return 41; }\n' > t.c && "$P/bin/bloodc" t.c -o t && ./t; rc=$?
    if [ $rc = 41 ]; then ok "fresh install into a path with spaces compiles and runs a program"; else bad "fresh install compiles and runs" "rc=$rc"; fi
else bad "fresh install" "$(cat "$T/out.txt")"; fi

# 2. Reinstalling the same files is repeatable and leaves the manifest unchanged.
cp "$P/share/bloodc/MANIFEST" before.txt
if sh "$INST" --bin "$B" --prefix "$P" install >"$T/out.txt" 2>&1 && cmp -s before.txt "$P/share/bloodc/MANIFEST"; then ok "reinstall is repeatable and keeps the manifest"; else bad "reinstall repeatable" "$(cat "$T/out.txt")"; fi

# 3. An unowned file in the way is a conflict; nothing is changed.
fresh conflict
P="$d/prefix"; mkdir -p "$P/bin"; printf 'USER\n' > "$P/bin/bloodc"
if sh "$INST" --bin "$B" --prefix "$P" install >"$T/out.txt" 2>&1; then bad "unowned file blocks install" "install succeeded"
elif [ "$(cat "$P/bin/bloodc")" = USER ] && [ ! -e "$P/share/bloodc/MANIFEST" ] && grep -q conflict "$T/out.txt"; then ok "unowned bin/bloodc is a conflict; the user's file is kept"; else bad "conflict handling" "$(cat "$T/out.txt")"; fi

# 4. --force replaces an unowned file, with a warning.
if sh "$INST" --bin "$B" --prefix "$P" --force install >"$T/out.txt" 2>&1 && grep -q 'replacing' "$T/out.txt" && "$P/bin/bloodc" --version >/dev/null; then ok "--force replaces an unowned file and warns"; else bad "--force" "$(cat "$T/out.txt")"; fi

# 5. Upgrade keeps the previous install; rollback restores it exactly.
fresh upgrade
P="$d/prefix"; fake_bin "$d/old-bloodc" 0.2.9
sh "$INST" --bin "$d/old-bloodc" --prefix "$P" install >/dev/null 2>&1
old_sum=$(sha256sum "$P/bin/bloodc" | cut -d' ' -f1)
if sh "$INST" --bin "$B" --prefix "$P" install >"$T/out.txt" 2>&1 && [ "$(ver "$P")" = "$("$B" --version | sed -n 's/^bloodc \([^ ]*\).*/\1/p')" ] && [ -f "$P/share/bloodc/previous/bin/bloodc" ]; then ok "upgrade replaces the binary and keeps the previous install"; else bad "upgrade" "$(cat "$T/out.txt")"; fi
if sh "$INST" --prefix "$P" rollback >"$T/out.txt" 2>&1 && [ "$(sha256sum "$P/bin/bloodc" | cut -d' ' -f1)" = "$old_sum" ] && [ "$(ver "$P")" = 0.2.9 ]; then ok "rollback restores the previous binary byte for byte"; else bad "rollback" "$(cat "$T/out.txt")"; fi

# 6. Uninstall removes only what the manifest lists, keeps a modified file and an unrelated file.
fresh uninstall
P="$d/prefix"; sh "$INST" --bin "$B" --prefix "$P" install >/dev/null 2>&1
printf 'my notes\n' > "$P/share/doc/bloodc/README.md"
mkdir -p "$P/share/other" && printf 'unrelated\n' > "$P/share/other/keep.txt"
if sh "$INST" --prefix "$P" uninstall >"$T/out.txt" 2>&1 && [ ! -e "$P/bin/bloodc" ] && [ ! -e "$P/share/bloodc" ] && [ "$(cat "$P/share/doc/bloodc/README.md")" = "my notes" ] && [ -f "$P/share/other/keep.txt" ] && grep -q 'changed  share/doc/bloodc/README.md' "$T/out.txt"; then
    ok "uninstall removes owned files, keeps a modified file and unrelated files"; else bad "uninstall" "$(cat "$T/out.txt")"; fi

# 7. Failed install leaves no partial installation: a directory in the way makes the copy fail midway.
fresh interrupted
# share/doc is a file, so the copy of bin/bloodc succeeds and the documentation copy fails midway.
P="$d/prefix"; mkdir -p "$P/share"; printf 'x\n' > "$P/share/doc"
if sh "$INST" --bin "$B" --prefix "$P" install >"$T/out.txt" 2>&1; then bad "install into a blocked path" "install succeeded"
elif grep -q 'failed; the previous state was restored' "$T/out.txt" && [ ! -e "$P/bin/bloodc" ] && [ ! -e "$P/share/bloodc/MANIFEST" ] && [ "$(cat "$P/share/doc")" = x ]; then ok "failed install rolls back the binary it had already copied and writes no manifest"; else bad "failed install cleanup" "$(ls -R "$P" | head -n 20)"; fi

# 8. DESTDIR stages files under $DESTDIR$PREFIX; the manifest records prefix-relative paths.
fresh destdir
PFX="$d/usr/local"; DST="$d/stage"
if sh "$INST" --bin "$B" --prefix "$PFX" --destdir "$DST" install >"$T/out.txt" 2>&1 && [ -x "$DST$PFX/bin/bloodc" ] && [ ! -e "$PFX/bin/bloodc" ] && grep -q ' bin/bloodc$' "$DST$PFX/share/bloodc/MANIFEST"; then ok "DESTDIR staging writes under DESTDIR and records prefix-relative paths"; else bad "DESTDIR" "$(cat "$T/out.txt")"; fi

# 9. Dry run changes nothing.
fresh dryrun
P="$d/prefix"
if sh "$INST" --bin "$B" --prefix "$P" --dry-run install >"$T/out.txt" 2>&1 && [ ! -e "$P/bin/bloodc" ] && [ ! -e "$P/share/bloodc" ] && grep -q 'would write' "$T/out.txt"; then ok "--dry-run writes nothing"; else bad "--dry-run" "$(cat "$T/out.txt")"; fi

# 10. Missing compiler, unwritable prefix and a relative prefix are refused before anything is written.
fresh refusals
if sh "$INST" --bin "$d/nope" --prefix "$d/p" install >/dev/null 2>&1 || [ -e "$d/p" ]; then bad "missing compiler is refused" "wrote or succeeded"; else ok "missing compiler is refused and nothing is created"; fi
if sh "$INST" --bin "$B" --prefix relative/dir install >/dev/null 2>&1; then bad "relative prefix is refused" "succeeded"; else ok "relative prefix is refused"; fi
mkdir -p "$d/ro"; chmod 555 "$d/ro"
if [ "$(id -u)" = 0 ]; then skipped=$((skipped+1)); echo "SKIP unwritable prefix: running as root, so permissions cannot refuse the install"; elif sh "$INST" --bin "$B" --prefix "$d/ro/p" install >/dev/null 2>&1; then bad "unwritable prefix refused" "succeeded"; else ok "unwritable prefix is refused with no partial install"; fi
chmod 755 "$d/ro"

# 11. Uninstall without a manifest says so and changes nothing.
fresh nothing_to_remove
if sh "$INST" --prefix "$d/p" uninstall >"$T/out.txt" 2>&1; then bad "uninstall without manifest" "succeeded"; else ok "uninstall without a manifest refuses"; fi

# 12. A failed --force install restores the user's file it replaced, and touches nothing else.
# The cp shim makes the copy of LICENSE fail after README has already been replaced.
fresh force_fail
P="$d/prefix"; mkdir -p "$P/share/doc/bloodc" "$d/shim"; printf 'USER README\n' > "$P/share/doc/bloodc/README.md"
printf 'notes\n' > "$P/share/doc/bloodc/notes.txt"
printf '#!/bin/sh\ncase "$*" in *LICENSE.new.tmp*) exit 1 ;; esac\nexec /bin/cp "$@"\n' > "$d/shim/cp"; chmod +x "$d/shim/cp"
if PATH="$d/shim:$PATH" sh "$INST" --bin "$B" --prefix "$P" --force install >"$T/out.txt" 2>&1; then bad "--force install with a failing copy" "succeeded"
elif [ "$(cat "$P/share/doc/bloodc/README.md")" = "USER README" ] && [ "$(cat "$P/share/doc/bloodc/notes.txt")" = notes ] && [ ! -e "$P/bin/bloodc" ] && [ ! -e "$P/share/bloodc/MANIFEST" ]; then ok "failed --force install restores the file it replaced and keeps unrelated files"; else bad "failed --force install" "$(cat "$T/out.txt")"; fi

# 13. Rollback with a missing backup refuses before touching anything.
fresh rollback_missing
P="$d/prefix"; fake_bin "$d/old-bloodc" 0.2.9
sh "$INST" --bin "$d/old-bloodc" --prefix "$P" install >/dev/null 2>&1
sh "$INST" --bin "$B" --prefix "$P" install >/dev/null 2>&1; new_sum=$(sha256sum "$P/bin/bloodc" | cut -d' ' -f1)
rm -f "$P/share/bloodc/previous/share/doc/bloodc/LICENSE"
if sh "$INST" --prefix "$P" rollback >"$T/out.txt" 2>&1; then bad "rollback with a missing backup" "succeeded"
elif [ "$(sha256sum "$P/bin/bloodc" | cut -d' ' -f1)" = "$new_sum" ] && [ "$(ver "$P")" = "$("$B" --version | sed -n 's/^bloodc \([^ ]*\).*/\1/p')" ]; then ok "rollback with a missing backup changes nothing"; else bad "rollback with a missing backup" "partially restored"; fi

# 14. uninstall --dry-run says what it would remove, not what it removed.
fresh uninstall_dry
P="$d/prefix"; sh "$INST" --bin "$B" --prefix "$P" install >/dev/null 2>&1
if sh "$INST" --prefix "$P" --dry-run uninstall >"$T/out.txt" 2>&1 && grep -q 'would remove bin/bloodc' "$T/out.txt" && ! grep -q '^removed' "$T/out.txt" && [ -x "$P/bin/bloodc" ]; then ok "uninstall --dry-run reports 'would remove' and removes nothing"; else bad "uninstall --dry-run wording" "$(cat "$T/out.txt")"; fi

# 15. A signal during the copy is an ordinary failure: the install exits 143 and rolls back what it wrote.
# A cp shim sends TERM to the installer just before the README copy, and sleeps so the trap runs after it.
fresh sigterm_mid_copy
P="$d/prefix"; mkdir -p "$d/shim"
printf '#!/bin/sh\ncase "$*" in *README.md.new.tmp*) kill -TERM $PPID; sleep 2; exit 0 ;; esac\nexec /bin/cp "$@"\n' > "$d/shim/cp"; chmod +x "$d/shim/cp"
PATH="$d/shim:$PATH" sh "$INST" --bin "$B" --prefix "$P" install >"$T/out.txt" 2>&1; rc=$?
if [ $rc = 143 ] && [ ! -e "$P/bin/bloodc" ] && [ ! -e "$P/share/bloodc/MANIFEST" ] && grep -q 'previous state was restored' "$T/out.txt"; then ok "SIGTERM mid-install exits 143 and rolls back"; else bad "SIGTERM mid-install" "rc=$rc $(cat "$T/out.txt")"; fi

# 16. Upgrade where an owned file was missing before: rollback removes the file the upgrade added.
fresh missing_owned
P="$d/prefix"; fake_bin "$d/old-bloodc" 0.2.9
sh "$INST" --bin "$d/old-bloodc" --prefix "$P" install >/dev/null 2>&1
rm -f "$P/share/doc/bloodc/LICENSE"
old_sum=$(sha256sum "$P/bin/bloodc" | cut -d' ' -f1)
if sh "$INST" --bin "$B" --prefix "$P" install >"$T/out.txt" 2>&1 && sh "$INST" --prefix "$P" rollback >"$T/out.txt" 2>&1 && [ "$(sha256sum "$P/bin/bloodc" | cut -d' ' -f1)" = "$old_sum" ] && [ ! -e "$P/share/doc/bloodc/LICENSE" ]; then ok "rollback after an upgrade over a missing owned file removes what the upgrade added"; else bad "rollback over a missing owned file" "$(cat "$T/out.txt")"; fi

# 17. --force over a binary the user changed after install: the change is backed up and rollback restores it.
fresh modified_owned
P="$d/prefix"; sh "$INST" --bin "$B" --prefix "$P" install >/dev/null 2>&1
printf 'user change\n' > "$P/bin/bloodc"
if sh "$INST" --bin "$B" --prefix "$P" install >"$T/out.txt" 2>&1; then bad "modified owned file without --force" "install succeeded"; else
    if sh "$INST" --bin "$B" --prefix "$P" --force install >"$T/out.txt" 2>&1 && sh "$INST" --prefix "$P" rollback >"$T/out.txt" 2>&1 && [ "$(cat "$P/bin/bloodc")" = "user change" ]; then ok "--force over a changed owned file is backed up and rollback restores it"; else bad "--force over a changed owned file" "$(cat "$T/out.txt")"; fi
fi

# 18. Fresh --force over an unowned file: rollback restores the user's file.
fresh fresh_force_rollback
P="$d/prefix"; mkdir -p "$P/bin"; printf 'USER\n' > "$P/bin/bloodc"
if sh "$INST" --bin "$B" --prefix "$P" --force install >"$T/out.txt" 2>&1 && sh "$INST" --prefix "$P" rollback >"$T/out.txt" 2>&1 && [ "$(cat "$P/bin/bloodc")" = USER ] && [ ! -e "$P/share/bloodc/MANIFEST" ]; then ok "rollback of a fresh --force install restores the user's file"; else bad "fresh --force rollback" "$(cat "$T/out.txt")"; fi

# 19. --dry-run creates nothing, not even the prefix.
fresh dryrun_no_mkdir
P="$d/not/yet"
if sh "$INST" --bin "$B" --prefix "$P" --dry-run install >"$T/out.txt" 2>&1 && [ ! -e "$d/not" ]; then ok "--dry-run creates no directories"; else bad "--dry-run created directories" "$(ls -R "$d" | head -n 5)"; fi

# 20. Rollback refuses to overwrite an installed file the user changed; --force overwrites it.
fresh rollback_changed
P="$d/prefix"; fake_bin "$d/old-bloodc" 0.2.9
sh "$INST" --bin "$d/old-bloodc" --prefix "$P" install >/dev/null 2>&1
sh "$INST" --bin "$B" --prefix "$P" install >/dev/null 2>&1
printf 'user edit\n' > "$P/bin/bloodc"
if sh "$INST" --prefix "$P" rollback >"$T/out.txt" 2>&1; then bad "rollback over a changed file" "succeeded"
elif [ "$(cat "$P/bin/bloodc")" = "user edit" ] && [ -f "$P/share/bloodc/previous/WRITTEN" ] && grep -q 'changed since the install' "$T/out.txt"; then ok "rollback refuses to overwrite a changed file and keeps the record"; else bad "rollback over a changed file" "$(cat "$T/out.txt")"; fi

# 21. A user's bin/bloodc.new.tmp is refused and kept: the install needs that name for its temporary copy.
fresh user_new_tmp
P="$d/prefix"; mkdir -p "$P/bin"; printf 'USER TMP\n' > "$P/bin/bloodc.new.tmp"
if sh "$INST" --bin "$B" --prefix "$P" install >"$T/out.txt" 2>&1; then bad "install over a user .new.tmp" "succeeded"
elif [ "$(cat "$P/bin/bloodc.new.tmp")" = "USER TMP" ] && [ ! -e "$P/bin/bloodc" ]; then ok "a user's .new.tmp file is refused and kept"; else bad "user .new.tmp" "$(cat "$T/out.txt")"; fi

# 22. The copy of LICENSE fails, and then the restore of README fails: reported as incomplete, record kept for rollback.
fresh restore_fails
P="$d/prefix"; mkdir -p "$P/share/doc/bloodc" "$d/shim"; printf 'USER README\n' > "$P/share/doc/bloodc/README.md"
printf '#!/bin/sh\ncase "$*" in *LICENSE.new.tmp*) exit 1 ;; *restore.tmp*) exit 1 ;; esac\nexec /bin/cp "$@"\n' > "$d/shim/cp"; chmod +x "$d/shim/cp"
if PATH="$d/shim:$PATH" sh "$INST" --bin "$B" --prefix "$P" --force install >"$T/out.txt" 2>&1; then bad "install with a failing restore" "succeeded"
elif grep -q 'restore is incomplete' "$T/out.txt" && ! grep -q 'previous state was restored' "$T/out.txt" && [ -f "$P/share/bloodc/previous/WRITTEN" ]; then ok "a failed restore is reported as incomplete and its record is kept"; else bad "failed restore" "$(cat "$T/out.txt")"; fi

# 23. A rollback that fails part way is run again and finishes the job.
fresh rollback_rerun
P="$d/prefix"; fake_bin "$d/old-bloodc" 0.2.9
sh "$INST" --bin "$d/old-bloodc" --prefix "$P" install >/dev/null 2>&1
sh "$INST" --bin "$B" --prefix "$P" install >/dev/null 2>&1
mkdir -p "$d/shim"; printf '#!/bin/sh\ncase "$*" in *MANIFEST.rollback.tmp*) exit 1 ;; esac\nexec /bin/cp "$@"\n' > "$d/shim/cp"; chmod +x "$d/shim/cp"
if PATH="$d/shim:$PATH" sh "$INST" --prefix "$P" rollback >"$T/out.txt" 2>&1; then bad "rollback with a failing manifest restore" "succeeded"
elif [ -f "$P/share/bloodc/previous/WRITTEN" ] && sh "$INST" --prefix "$P" rollback >"$T/out2.txt" 2>&1 && "$P/bin/bloodc" | grep -q 0.2.9; then ok "a failed rollback keeps its record and a second run finishes it"
else bad "rollback rerun" "$(cat "$T/out.txt" "$T/out2.txt" 2>/dev/null)"; fi

echo "$pass passed, $fail failed, $skipped skipped"
[ $fail = 0 ]
