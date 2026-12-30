#!/bin/sh
# Installation lifecycle tests for tools/install.sh. usage: tests/install_test.sh path/to/bloodc
# Every case installs into its own directory whose name contains a space, so paths with spaces are always tested.
# The cases use fake compilers that report a version; the real compiler is checked by ci.sh's other steps.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
B=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
# Many cases deny permissions, which root ignores. As root (CI's container), the whole suite runs again as the
# unprivileged user "nobody", from a copy that user can read. No case is skipped.
if [ "$(id -u)" = 0 ]; then
    W=$(mktemp -d /tmp/bloodc-unprivileged.XXXXXX) || exit 2
    mkdir "$W/tools" "$W/tests" "$W/tmp" && cp "$ROOT/tools/install.sh" "$W/tools/" && cp "$ROOT/tests/install_test.sh" "$W/tests/" \
        && cp "$ROOT/README.md" "$ROOT/LICENSE" "$ROOT/NOTICE" "$ROOT/THIRD-PARTY-NOTICES.md" "$W/" && cp "$B" "$W/bloodc" && chmod -R a+rX "$W" && chmod 1777 "$W/tmp" || exit 2
    TMPDIR="$W/tmp" HOME="$W/tmp" setpriv --reuid=65534 --regid=65534 --clear-groups sh "$W/tests/install_test.sh" "$W/bloodc"; rc=$?
    rm -rf "$W"; exit "$rc"
fi
INST="$ROOT/tools/install.sh"
T=$(mktemp -d "${TMPDIR:-/tmp}/bloodc install test.XXXXXX"); pass=0; fail=0
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT

ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1${2:+: $2}"; }
fresh() { d="$T/$1 case"; rm -rf "$d"; mkdir -p "$d"; }
# A fake compiler that reports version $2; its contents differ per version, so each version has its own checksum.
fake_bin() { printf '#!/bin/sh\necho "bloodc %s (fake)"\n' "$2" > "$1"; chmod +x "$1"; }
# The version an install's link runs, or nothing.
linked() { "$1/bin/bloodc" --version 2>/dev/null | sed -n 's/^bloodc \([^ ]*\).*/\1/p' | head -n 1; }
inst() { sh "$INST" "$@"; }
# The rollback record is "PREVIOUS CURRENT"; these read its two fields.
rec_p() { read -r a _ < "$1/lib/bloodc/previous" 2>/dev/null; printf '%s\n' "$a"; }
rec_c() { read -r _ b < "$1/lib/bloodc/previous" 2>/dev/null; printf '%s\n' "$b"; }

# 1. A fresh install makes a versioned directory, a relative link to it, and a manifest that verifies.
fresh fresh
P="$d/pre fix"
if inst --bin "$B" --prefix "$P" install >"$T/o" 2>&1 \
   && [ -L "$P/bin/bloodc" ] \
   && case "$(readlink "$P/bin/bloodc")" in ../lib/bloodc/*/bin/bloodc) true ;; *) false ;; esac \
   && inst --prefix "$P" verify >"$T/v" 2>&1; then
    ok "fresh install creates a versioned directory and a relative link, and verifies"
else bad "fresh install" "$(cat "$T/o" "$T/v" 2>/dev/null)"; fi

# 2. The installed link runs; the manifest lists the compiler, the documents and this tree's two notices.
V=$(linked "$P")
if [ -n "$V" ] && [ -f "$P/lib/bloodc/$V/MANIFEST" ] && [ "$(wc -l < "$P/lib/bloodc/$V/MANIFEST")" -eq 5 ]; then
    ok "the link runs the installed version and its manifest lists five files"
else bad "manifest" "version '$V'"; fi

# 3. Reinstalling the same build changes nothing and does not record a rollback target.
fresh reinstall
P="$d/prefix"; inst --bin "$B" --prefix "$P" install >/dev/null 2>&1
before=$(readlink "$P/bin/bloodc")
if inst --bin "$B" --prefix "$P" install >"$T/o" 2>&1 && [ "$(readlink "$P/bin/bloodc")" = "$before" ] && [ ! -f "$P/lib/bloodc/previous" ]; then
    ok "reinstalling the same build is a no-op"
else bad "reinstall" "$(cat "$T/o")"; fi

# 4. An upgrade activates the new version and records the old one for rollback; both versions stay on disk.
fresh upgrade
P="$d/prefix"; fake_bin "$d/old" 0.2.9; fake_bin "$d/new" 0.3.0
inst --bin "$d/old" --prefix "$P" install >/dev/null 2>&1
if inst --bin "$d/new" --prefix "$P" install >"$T/o" 2>&1 && [ "$(linked "$P")" = "0.3.0" ] \
   && [ "$(rec_p "$P")" = "0.2.9" ] && [ "$(rec_c "$P")" = "0.3.0" ] && [ -f "$P/lib/bloodc/0.2.9/bin/bloodc" ]; then
    ok "an upgrade activates the new version and keeps the old one for rollback"
else bad "upgrade" "$(cat "$T/o")"; fi

# 5. Rollback re-points the link to the earlier version and records the one it left, so a second rollback returns.
if inst --prefix "$P" rollback >"$T/r1" 2>&1 && [ "$(linked "$P")" = "0.2.9" ] && [ "$(rec_p "$P")" = "0.3.0" ] \
   && inst --prefix "$P" rollback >"$T/r2" 2>&1 && [ "$(linked "$P")" = "0.3.0" ]; then
    ok "rollback switches back and forth between the two versions"
else bad "rollback" "$(cat "$T/r1" "$T/r2")"; fi

# 6. Rollback refuses when nothing is recorded, and changes nothing.
fresh rollback_none
P="$d/prefix"; fake_bin "$d/only" 0.3.0
inst --bin "$d/only" --prefix "$P" install >/dev/null 2>&1
if ! inst --prefix "$P" rollback >"$T/o" 2>&1 && [ "$(linked "$P")" = "0.3.0" ]; then
    ok "rollback with no earlier version refuses and changes nothing"
else bad "rollback without a record" "$(cat "$T/o")"; fi

# 7. Rollback refuses when the earlier version has changed, and leaves the active version as it was.
fresh rollback_changed
P="$d/prefix"; fake_bin "$d/old" 0.2.9; fake_bin "$d/new" 0.3.0
inst --bin "$d/old" --prefix "$P" install >/dev/null 2>&1; inst --bin "$d/new" --prefix "$P" install >/dev/null 2>&1
printf 'user edit\n' > "$P/lib/bloodc/0.2.9/bin/bloodc"
if ! inst --prefix "$P" rollback >"$T/o" 2>&1 && [ "$(linked "$P")" = "0.3.0" ] && grep -q "changed" "$T/o"; then
    ok "rollback refuses a changed earlier version and keeps the active one"
else bad "rollback over a changed version" "$(cat "$T/o")"; fi

# 8. An existing bin/bloodc that bloodc did not make is refused; --force moves it aside, and never deletes it.
fresh unowned
P="$d/prefix"; mkdir -p "$P/bin"; printf 'someone else\n' > "$P/bin/bloodc"
if ! inst --bin "$B" --prefix "$P" install >"$T/o" 2>&1 && [ "$(cat "$P/bin/bloodc")" = "someone else" ]; then
    ok "an unowned bin/bloodc is refused and kept"
else bad "unowned bin/bloodc" "$(cat "$T/o")"; fi
if inst --bin "$B" --prefix "$P" --force install >"$T/o2" 2>&1 && [ -L "$P/bin/bloodc" ] \
   && grep -q "someone else" "$P"/bin/bloodc.replaced-*/bloodc 2>/dev/null; then
    ok "--force moves an unowned bin/bloodc aside and keeps its contents"
else bad "--force over an unowned file" "$(cat "$T/o2")"; fi

# 9. Uninstall removes what the manifests list, unrelated files stay, and empty directories go.
fresh uninstall
P="$d/prefix"; fake_bin "$d/old" 0.2.9; fake_bin "$d/new" 0.3.0
inst --bin "$d/old" --prefix "$P" install >/dev/null 2>&1; inst --bin "$d/new" --prefix "$P" install >/dev/null 2>&1
mkdir -p "$P/share/doc/other" "$P/bin"; printf 'keep\n' > "$P/share/doc/other/notes.txt"; printf 'keep\n' > "$P/bin/tool"
if inst --prefix "$P" uninstall >"$T/o" 2>&1 && [ ! -e "$P/bin/bloodc" ] && [ ! -e "$P/lib/bloodc" ] \
   && [ "$(cat "$P/share/doc/other/notes.txt")" = "keep" ] && [ "$(cat "$P/bin/tool")" = "keep" ]; then
    ok "uninstall removes bloodc's files and leaves unrelated files"
else bad "uninstall" "$(cat "$T/o")"; fi

# 10. Uninstall keeps a file that changed after installation, and keeps the link that points at it.
fresh uninstall_changed
P="$d/prefix"; fake_bin "$d/only" 0.3.0
inst --bin "$d/only" --prefix "$P" install >/dev/null 2>&1
printf 'user edit\n' > "$P/lib/bloodc/0.3.0/share/doc/bloodc/README.md"
if inst --prefix "$P" uninstall >"$T/o" 2>&1 && [ -L "$P/bin/bloodc" ] && [ -f "$P/lib/bloodc/0.3.0/share/doc/bloodc/README.md" ] \
   && [ "$(cat "$P/lib/bloodc/0.3.0/share/doc/bloodc/README.md")" = "user edit" ] && grep -q "changed after installation" "$T/o"; then
    ok "uninstall keeps a changed file and reports it"
else bad "uninstall of a changed file" "$(cat "$T/o")"; fi

# 11. DESTDIR: files go under DESTDIR$PREFIX and the link is relative, so the tree can be moved.
fresh destdir
D="$d/stage"; P="/usr/local"
if inst --bin "$B" --destdir "$D" --prefix "$P" install >"$T/o" 2>&1 && [ -L "$D$P/bin/bloodc" ] \
   && [ "$(readlink "$D$P/bin/bloodc" | cut -c1-3)" = "../" ] && [ ! -e "$P/bin/bloodc" ]; then
    ok "DESTDIR puts everything under the staging directory with a relative link"
else bad "DESTDIR" "$(cat "$T/o")"; fi

# 12. Dry run changes nothing, not even the prefix.
fresh dry
P="$d/never/prefix"
if inst --bin "$B" --prefix "$P" --dry-run install >"$T/o" 2>&1 && [ ! -e "$d/never" ]; then
    ok "dry run creates nothing"
else bad "dry run" "$(cat "$T/o")"; fi

# 13. A relative prefix is refused.
fresh relative
if ! inst --bin "$B" --prefix relative/prefix install >"$T/o" 2>&1; then ok "a relative prefix is refused"
else bad "relative prefix" "accepted"; fi

# 14. A signal while the version is being staged leaves no version directory and no link.
fresh interrupt
P="$d/prefix"; mkdir -p "$d/shim"
printf '#!/bin/sh\nkill -TERM $PPID\nexec /bin/cat "$@"\n' > "$d/shim/cat"; chmod +x "$d/shim/cat"
PATH="$d/shim:$PATH" inst --bin "$B" --prefix "$P" install >"$T/o" 2>&1; rc=$?
leftovers=$(ls -A "$P/lib/bloodc" 2>/dev/null | grep -v '^$' || true)
if [ "$rc" -ne 0 ] && [ ! -L "$P/bin/bloodc" ] && [ -z "$leftovers" ]; then
    ok "a signal while staging leaves no version and no link"
else bad "interrupted install" "rc=$rc leftovers=$leftovers"; fi

# 15. Verify fails when an installed file has changed.
fresh verify_changed
P="$d/prefix"; fake_bin "$d/only" 0.3.0
inst --bin "$d/only" --prefix "$P" install >/dev/null 2>&1
printf 'tampered\n' > "$P/lib/bloodc/0.3.0/bin/bloodc"
if ! inst --prefix "$P" verify >"$T/o" 2>&1; then ok "verify fails when an installed file has changed"
else bad "verify after a change" "$(cat "$T/o")"; fi

# 16. A binary that does not report a version is refused before anything is written.
fresh bad_version
P="$d/prefix"; printf '#!/bin/sh\necho hello\n' > "$d/nov"; chmod +x "$d/nov"
if ! inst --bin "$d/nov" --prefix "$P" install >"$T/o" 2>&1 && [ ! -e "$P/lib/bloodc" ] && [ ! -e "$P/bin/bloodc" ]; then
    ok "a binary without a version is refused and nothing is written"
else bad "binary without a version" "$(cat "$T/o")"; fi

# 17. An install interrupted after its record was written and before the link moved: the record is out of step with the
# link, and rollback completes the swap instead of refusing.
fresh pending_install
P="$d/prefix"; fake_bin "$d/old" 0.2.9; fake_bin "$d/new" 0.3.0
inst --bin "$d/old" --prefix "$P" install >/dev/null 2>&1
inst --bin "$d/new" --prefix "$P" install >/dev/null 2>&1
# The state after an install stopped before its link moved: the link is back on 0.2.9 and the record says 0.2.9 -> 0.3.0.
ln -sfn ../lib/bloodc/0.2.9/bin/bloodc "$P/bin/bloodc"
printf '0.2.9 0.3.0\n' > "$P/lib/bloodc/previous"
if inst --prefix "$P" rollback >"$T/o" 2>&1 && [ "$(linked "$P")" = "0.3.0" ]; then
    ok "rollback completes an install whose link never moved"
else bad "pending install" "$(cat "$T/o")"; fi

# 18. A failed activation restores the earlier link and record, and never leaves a broken link.
fresh failed_activation
P="$d/prefix"; fake_bin "$d/old" 0.2.9
inst --bin "$d/old" --prefix "$P" install >/dev/null 2>&1
# The new build reports 9.9 when it runs from lib/bloodc, so the link check fails after activation.
printf '#!/bin/sh\ncase "$(readlink -f "$0")" in */lib/bloodc/*) echo "bloodc 9.9 (broken)";; *) echo "bloodc 0.3.0 (fake)";; esac\n' > "$d/broken"; chmod +x "$d/broken"
if ! inst --bin "$d/broken" --prefix "$P" install >"$T/o" 2>&1 && [ "$(linked "$P")" = "0.2.9" ] && grep -q "earlier state was restored" "$T/o"; then
    ok "a failed activation restores the earlier link"
else bad "failed activation" "$(cat "$T/o") linked=$(linked "$P")"; fi

# 19. The same failure with --force puts back the unowned file it moved aside.
fresh failed_force
P="$d/prefix"; mkdir -p "$P/bin"; printf 'someone else\n' > "$P/bin/bloodc"
if ! inst --bin "$d/broken" --prefix "$P" --force install >"$T/o" 2>&1 && [ -f "$P/bin/bloodc" ] && [ "$(cat "$P/bin/bloodc")" = "someone else" ]; then
    ok "a failed --force install restores the unowned file"
else bad "failed --force install" "$(cat "$T/o")"; fi

# 20. Uninstall keeps the link while the active version still has a changed-but-kept file, even if its binary is gone.
fresh link_kept_docs
P="$d/prefix"; fake_bin "$d/only" 0.3.0
inst --bin "$d/only" --prefix "$P" install >/dev/null 2>&1
printf 'user edit\n' > "$P/lib/bloodc/0.3.0/share/doc/bloodc/LICENSE"
inst --prefix "$P" uninstall >/dev/null 2>&1
if [ -L "$P/bin/bloodc" ]; then ok "uninstall keeps the link while a file of the active version remains"
else bad "link kept" "link removed"; fi

# 21. A signal after the unowned file is moved aside and before the link is made puts that file back.
fresh signal_aside
P="$d/prefix"; mkdir -p "$P/bin" "$d/shim2"; printf 'someone else\n' > "$P/bin/bloodc"
# The shim lets the hard link for the move-aside through, and sends TERM when the symlink for the link is made.
printf '#!/bin/sh\ncase "$*" in *-s*) kill -TERM $PPID; exit 1 ;; *) exec /bin/ln "$@" ;; esac\n' > "$d/shim2/ln"; chmod +x "$d/shim2/ln"
PATH="$d/shim2:$PATH" inst --bin "$B" --prefix "$P" --force install >"$T/o" 2>&1
if [ -f "$P/bin/bloodc" ] && [ "$(cat "$P/bin/bloodc")" = "someone else" ]; then
    ok "a signal after --force moves the unowned file aside puts it back"
else bad "signal after move-aside" "$(cat "$T/o") $(ls -la "$P/bin" 2>&1)"; fi

# 22. A directory planted at the aside name, after the directory is made, is refused: the link stays where it was.
fresh aside_planted
P="$d/prefix"; mkdir -p "$P/bin"; printf 'someone else\n' > "$P/bin/bloodc"
mkdir -p "$d/shim3"; printf '#!/bin/sh\ncase "$*" in *"/bloodc.replaced-"*"/bloodc"*) for x; do last=$x; done; mkdir "$last" ;; esac\nexec /bin/ln "$@"\n' > "$d/shim3/ln"; chmod +x "$d/shim3/ln"
if ! PATH="$d/shim3:$PATH" inst --bin "$B" --prefix "$P" --force install >"$T/o" 2>&1 && [ -f "$P/bin/bloodc" ] && [ ! -L "$P/bin/bloodc" ] \
   && [ "$(cat "$P/bin/bloodc")" = "someone else" ]; then
    ok "a directory planted at the aside name is refused and the unowned link is left in place"
else bad "planted aside" "$(cat "$T/o")"; fi

# 23. A failed move-aside writes no rollback record, and the unowned file stays in place.
fresh aside_failed
P="$d/prefix"; mkdir -p "$P/bin"; printf 'someone else\n' > "$P/bin/bloodc"
mkdir -p "$d/shim4"; printf '#!/bin/sh\ncase "$*" in *"/bloodc.replaced-"*"/bloodc"*) exit 1 ;; esac\nexec /bin/ln "$@"\n' > "$d/shim4/ln"; chmod +x "$d/shim4/ln"
if ! PATH="$d/shim4:$PATH" inst --bin "$B" --prefix "$P" --force install >"$T/o" 2>&1 && [ ! -e "$P/lib/bloodc/previous" ] \
   && [ "$(cat "$P/bin/bloodc")" = "someone else" ]; then
    ok "a failed move-aside writes no record and keeps the unowned file"
else bad "failed move-aside" "$(cat "$T/o")"; fi

# 24. Uninstall never follows a symbolic link: a version directory that is a link is kept, and its target is untouched.
fresh symlink_version
P="$d/prefix"; mkdir -p "$d/outside" "$P/lib/bloodc"; printf 'victim\n' > "$d/outside/bloodc"
printf '%s bin/bloodc\n' "$(sha256sum "$d/outside/bloodc" | cut -d' ' -f1)" > "$d/outside/MANIFEST"
ln -s "$d/outside" "$P/lib/bloodc/0.3.0"
inst --prefix "$P" uninstall >"$T/o" 2>&1
if [ "$(cat "$d/outside/bloodc")" = "victim" ] && [ -f "$d/outside/MANIFEST" ]; then
    ok "uninstall keeps a version directory that is a link, and what it points to"
else bad "symlinked version" "$(cat "$T/o")"; fi

# 25. A record path that is not a regular file is refused before anything changes.
fresh record_link
P="$d/prefix"; mkdir -p "$P/lib/bloodc"; ln -s "$d/nowhere" "$P/lib/bloodc/previous"
if ! inst --bin "$B" --prefix "$P" install >"$T/o" 2>&1 && [ -L "$P/lib/bloodc/previous" ] && [ ! -e "$P/bin/bloodc" ]; then
    ok "a record path that is not a regular file is refused and left alone"
else bad "record path" "$(cat "$T/o")"; fi

# 26. A directory at the link name is never replaced by a new link, even with --force.
fresh link_dir
P="$d/prefix"; mkdir -p "$P/bin/bloodc/keep"; fake_bin "$d/one" 0.3.0
if ! inst --bin "$d/one" --prefix "$P" --force install >"$T/o" 2>&1 && [ -d "$P/bin/bloodc/keep" ] && [ ! -L "$P/bin/bloodc" ]; then
    ok "a directory at the link name is kept and no link is made over it"
else bad "link directory" "$(cat "$T/o")"; fi

# 28. A failed checksum while staging is a failed install: nothing is installed.
fresh sha_fail
P="$d/prefix"; mkdir -p "$d/shim"; fake_bin "$d/nb" 0.3.0
printf '#!/bin/sh\nexit 1\n' > "$d/shim/sha256sum"; chmod +x "$d/shim/sha256sum"
PATH="$d/shim:$PATH" inst --bin "$d/nb" --prefix "$P" install >"$T/o" 2>&1; rc=$?
if [ "$rc" -ne 0 ] && [ ! -L "$P/bin/bloodc" ] && [ ! -e "$P/lib/bloodc/0.3.0" ]; then
    ok "a failed checksum during install installs nothing"
else bad "sha failure" "rc=$rc"; fi

# 29. A manifest whose last line has no newline still covers its last file.
fresh unterminated
P="$d/prefix"; fake_bin "$d/nb" 0.3.0
inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
m="$P/lib/bloodc/0.3.0/MANIFEST"; printf '%s' "$(cat "$m")" > "$m.new" && mv "$m.new" "$m"
printf 'tampered\n' >> "$P/lib/bloodc/0.3.0/share/doc/bloodc/LICENSE"
if ! inst --prefix "$P" verify >"$T/o" 2>&1; then ok "a changed last file is caught when the manifest has no final newline"
else bad "unterminated manifest" "verify passed"; fi

# 30. Uninstall removes the last file even when the manifest has no final newline.
fresh uninst_nonl
P="$d/prefix"; fake_bin "$d/nb" 0.3.0
inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
m="$P/lib/bloodc/0.3.0/MANIFEST"; printf '%s' "$(cat "$m")" > "$m.new" && mv "$m.new" "$m"
inst --prefix "$P" uninstall >"$T/o" 2>&1
if [ ! -e "$P/lib/bloodc/0.3.0/share/doc/bloodc/LICENSE" ]; then ok "uninstall removes the last listed file without a final newline"
else bad "uninstall last line" "LICENSE kept"; fi

# 31. An install refuses to run when the current link cannot be read, and changes nothing.
fresh unreadable_link
P="$d/prefix"; mkdir -p "$d/shim"; fake_bin "$d/nb" 0.3.0; fake_bin "$d/nb2" 0.4.0
inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
printf '#!/bin/sh\nexit 1\n' > "$d/shim/readlink"; chmod +x "$d/shim/readlink"
PATH="$d/shim:$PATH" inst --bin "$d/nb2" --prefix "$P" install >"$T/o" 2>&1; rc=$?
if [ "$rc" -ne 0 ] && [ "$(readlink "$P/bin/bloodc")" = "../lib/bloodc/0.3.0/bin/bloodc" ] && [ ! -e "$P/lib/bloodc/0.4.0" ]; then
    ok "an unreadable link stops the install and nothing changes"
else bad "unreadable link" "rc=$rc"; fi

# 32. Uninstall keeps the link when it cannot read it, and keeps its files.
fresh uninst_unread
P="$d/prefix"; mkdir -p "$d/shim"; fake_bin "$d/nb" 0.3.0
inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
printf '#!/bin/sh\nexit 1\n' > "$d/shim/readlink"; chmod +x "$d/shim/readlink"
PATH="$d/shim:$PATH" inst --prefix "$P" uninstall >"$T/o" 2>&1
if [ -L "$P/bin/bloodc" ] && [ -f "$P/lib/bloodc/0.3.0/bin/bloodc" ]; then ok "uninstall keeps a link it cannot read"
else bad "uninstall unreadable link" "link or files removed"; fi

# 33. The dry run predicts that uninstall removes the link.
fresh dry_pred
P="$d/prefix"; fake_bin "$d/nb" 0.3.0
inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
inst --dry-run --prefix "$P" uninstall >"$T/o" 2>&1
if grep -q "would remove $P/bin/bloodc" "$T/o" && ! grep -q "still has files" "$T/o"; then ok "the dry run predicts the link is removed"
else bad "dry run prediction" "$(cat "$T/o")"; fi

# 34. An unexpected file in a version keeps its manifest and is reported.
fresh unexpected_file
P="$d/prefix"; fake_bin "$d/nb" 0.3.0
inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
printf 'mine\n' > "$P/lib/bloodc/0.3.0/share/doc/bloodc/notes.txt"
inst --prefix "$P" uninstall >"$T/o" 2>&1; rc=$?
if [ "$rc" -eq 0 ] && [ -f "$P/lib/bloodc/0.3.0/MANIFEST" ] && [ -f "$P/lib/bloodc/0.3.0/share/doc/bloodc/notes.txt" ] && grep -q "notes.txt" "$T/o"; then
    ok "an unexpected file keeps the manifest and is reported"
else bad "unexpected file" "rc=$rc"; fi

# 35. A dangling entry and a leftover staging directory are reported, not skipped.
fresh odd_entries
P="$d/prefix"; fake_bin "$d/nb" 0.3.0
inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
ln -s nowhere "$P/lib/bloodc/9.9.9"; mkdir "$P/lib/bloodc/.staging-1.0.0.1"
inst --prefix "$P" uninstall >"$T/o" 2>&1; rc=$?
if [ "$rc" -eq 0 ] && grep -q "9.9.9" "$T/o" && grep -q "staging-1.0.0.1" "$T/o"; then ok "dangling and staging entries are reported"
else bad "odd entries" "rc=$rc $(cat "$T/o")"; fi

# 36. A file that cannot be removed is reported as a failure, with a non-zero exit.
fresh remove_fail
P="$d/prefix"; fake_bin "$d/nb" 0.3.0
inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
chmod 555 "$P/lib/bloodc/0.3.0/bin"
inst --prefix "$P" uninstall >"$T/o" 2>&1; rc=$?
chmod 755 "$P/lib/bloodc/0.3.0/bin"
if [ "$rc" -ne 0 ] && grep -q "could not remove" "$T/o" && grep -q "could not finish" "$T/o"; then ok "a removal failure exits non-zero with a summary"
else bad "removal failure" "rc=$rc $(cat "$T/o")"; fi

# 37. A checksum failure is reported as a checksum failure, not as a change.
fresh checksum_err
P="$d/prefix"; mkdir -p "$d/shim"; fake_bin "$d/nb" 0.3.0
inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
printf '#!/bin/sh\nexit 1\n' > "$d/shim/sha256sum"; chmod +x "$d/shim/sha256sum"
PATH="$d/shim:$PATH" inst --prefix "$P" verify >"$T/o" 2>&1; rc=$?
if [ "$rc" -ne 0 ] && grep -q "could not checksum" "$T/o" && ! grep -q "changed since" "$T/o"; then ok "a checksum failure in verify is not reported as a change"
else bad "checksum error" "rc=$rc $(cat "$T/o")"; fi

# 38. A link whose version is "." is not bloodc's: install refuses without --force and leaves it alone.
fresh dot_version
P="$d/prefix"; mkdir -p "$P/bin" "$P/lib/bloodc"; fake_bin "$d/nb" 0.3.0
ln -s "../lib/bloodc/../bin/bloodc" "$P/bin/bloodc"
before=$(readlink "$P/bin/bloodc")
inst --bin "$d/nb" --prefix "$P" install >"$T/o" 2>&1; rc=$?
if [ "$rc" -ne 0 ] && [ "$(readlink "$P/bin/bloodc")" = "$before" ] && [ ! -e "$P/lib/bloodc/0.3.0" ]; then ok "a foreign link with version \".\" is refused and kept"
else bad "dot version link" "rc=$rc"; fi

# 39. An unreadable link is reported as unreadable by verify, not as a changed version.
fresh unreadable_verify
P="$d/prefix"; mkdir -p "$d/shim"; fake_bin "$d/nb" 0.3.0
inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
printf '#!/bin/sh\nexit 1\n' > "$d/shim/readlink"; chmod +x "$d/shim/readlink"
PATH="$d/shim:$PATH" inst --prefix "$P" verify >"$T/o" 2>&1; rc=$?
if [ "$rc" -ne 0 ] && grep -q "could not read" "$T/o" && ! grep -q "changed" "$T/o"; then ok "an unreadable link is reported as unreadable"
else bad "unreadable verify" "rc=$rc $(cat "$T/o")"; fi

# 40. A failed activation removes its temporary link and leaves the earlier link in place.
fresh activate_tmp
P="$d/prefix"; mkdir -p "$d/shim"; fake_bin "$d/nb" 0.3.0; fake_bin "$d/nb2" 0.4.0
inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
realmv=$(command -v mv)
printf '#!/bin/sh\ncase "$*" in *"bin/bloodc.tmp."*) exit 1 ;; esac\nexec %s "$@"\n' "$realmv" > "$d/shim/mv"; chmod +x "$d/shim/mv"
PATH="$d/shim:$PATH" inst --bin "$d/nb2" --prefix "$P" install >"$T/o" 2>&1; rc=$?
leftover=$(ls -A "$P/bin" | grep -v '^bloodc$' || true)
if [ "$rc" -ne 0 ] && [ -z "$leftover" ] && [ "$(readlink "$P/bin/bloodc")" = "../lib/bloodc/0.3.0/bin/bloodc" ]; then ok "a failed activation leaves no temporary link"
else bad "activation temp" "rc=$rc leftover=$leftover"; fi

# 41. A link inside an unsearchable directory is unreadable: status and verify say so, and uninstall removes no version.
fresh unsearchable_bin
P="$d/prefix"; fake_bin "$d/nb" 0.3.0
inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
chmod 000 "$P/bin"
inst --prefix "$P" status >"$T/s" 2>&1; src=$?
inst --prefix "$P" verify >"$T/v" 2>&1; vrc=$?
inst --prefix "$P" uninstall >"$T/u" 2>&1
chmod 755 "$P/bin"
if [ "$src" -eq 0 ] && grep -q "unreadable link" "$T/s" && [ "$vrc" -ne 0 ] && grep -q "could not read" "$T/v" \
   && [ -f "$P/lib/bloodc/0.3.0/bin/bloodc" ] && grep -q "kept $P/bin/bloodc" "$T/u"; then
    ok "an unsearchable bin keeps every version and is reported as unreadable"
else bad "unsearchable bin" "status: $(cat "$T/s") verify: $(cat "$T/v") uninstall: $(cat "$T/u")"; fi

# 42. An unsearchable prefix hides the link: status and verify say unreadable, and uninstall keeps every version and fails.
fresh unsearchable_prefix
P="$d/prefix"; fake_bin "$d/nb" 0.3.0
inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
chmod 000 "$P"
inst --prefix "$P" status >"$T/s" 2>&1; src=$?
inst --prefix "$P" verify >"$T/v" 2>&1; vrc=$?
inst --prefix "$P" uninstall >"$T/u" 2>&1; urc=$?
chmod 755 "$P"
if [ "$src" -eq 0 ] && grep -q "unreadable link" "$T/s" && [ "$vrc" -ne 0 ] && grep -q "could not read" "$T/v" \
   && [ "$urc" -ne 0 ] && [ -f "$P/lib/bloodc/0.3.0/bin/bloodc" ] && [ -L "$P/bin/bloodc" ]; then
    ok "an unsearchable prefix is reported as unreadable and keeps the install"
else bad "unsearchable prefix" "status: $(cat "$T/s") verify: $(cat "$T/v") uninstall rc=$urc: $(cat "$T/u")"; fi

# 43. A version directory that cannot be searched is kept whole: uninstall fails, and no file, manifest or link goes.
fresh unsearchable_version
P="$d/prefix"; fake_bin "$d/nb" 0.3.0
inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
chmod 000 "$P/lib/bloodc/0.3.0/share/doc/bloodc"
inst --prefix "$P" uninstall >"$T/u" 2>&1; urc=$?
inst --prefix "$P" status >"$T/s" 2>&1
chmod 755 "$P/lib/bloodc/0.3.0/share/doc/bloodc"
if [ "$urc" -ne 0 ] && grep -q "cannot be searched" "$T/u" && [ -f "$P/lib/bloodc/0.3.0/MANIFEST" ] \
   && [ -f "$P/lib/bloodc/0.3.0/bin/bloodc" ] && [ -L "$P/bin/bloodc" ] && grep -q "cannot search" "$T/s"; then
    ok "an unsearchable version directory is kept whole and uninstall fails"
else bad "unsearchable version" "uninstall rc=$urc: $(cat "$T/u") status: $(cat "$T/s")"; fi

# 44. A dry run predicts the removal of lib/bloodc/previous, which the real run then removes.
fresh dry_previous
P="$d/prefix"; fake_bin "$d/nb" 1.0.0; fake_bin "$d/nb2" 2.0.0
inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
inst --bin "$d/nb2" --prefix "$P" install >/dev/null 2>&1
inst --dry-run --prefix "$P" uninstall >"$T/o" 2>&1
if grep -q "would remove $P/lib/bloodc/previous" "$T/o"; then ok "the dry run predicts the removal of previous"
else bad "dry run previous" "$(cat "$T/o")"; fi

# 45. A version directory that can be searched but not read is kept whole, not listed as empty.
fresh unreadable_dir
P="$d/prefix"; fake_bin "$d/nb" 0.3.0
inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
printf 'mine\n' > "$P/lib/bloodc/0.3.0/share/doc/bloodc/USERFILE"
chmod 300 "$P/lib/bloodc/0.3.0/share/doc/bloodc"
inst --prefix "$P" uninstall >"$T/u" 2>&1; urc=$?
chmod 755 "$P/lib/bloodc/0.3.0/share/doc/bloodc"
if [ "$urc" -ne 0 ] && [ -f "$P/lib/bloodc/0.3.0/MANIFEST" ] && [ -L "$P/bin/bloodc" ] && [ -f "$P/lib/bloodc/0.3.0/share/doc/bloodc/USERFILE" ]; then
    ok "a version directory that cannot be listed is kept whole"
else bad "unreadable dir" "rc=$urc: $(cat "$T/u")"; fi

# 46. An unexpected file in the active version keeps the link, as well as its manifest.
fresh unexpected_keeps_link
P="$d/prefix"; fake_bin "$d/nb" 0.3.0
inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
printf 'mine\n' > "$P/lib/bloodc/0.3.0/bin/extra.txt"
inst --prefix "$P" uninstall >"$T/u" 2>&1
if [ -L "$P/bin/bloodc" ] && [ -f "$P/lib/bloodc/0.3.0/bin/extra.txt" ] && grep -q "extra.txt" "$T/u"; then
    ok "an unexpected file keeps the active link"
else bad "unexpected keeps link" "$(cat "$T/u")"; fi

# 47. An unreadable manifest in an installed version: uninstall keeps that version, prints a summary and exits non-zero.
fresh unreadable_manifest
P="$d/prefix"; fake_bin "$d/nb" 1.0.0; fake_bin "$d/nb2" 2.0.0
inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
inst --bin "$d/nb2" --prefix "$P" install >/dev/null 2>&1
chmod 000 "$P/lib/bloodc/2.0.0/MANIFEST"
inst --prefix "$P" uninstall >"$T/u" 2>&1; urc=$?
chmod 644 "$P/lib/bloodc/2.0.0/MANIFEST"
if [ "$urc" -ne 0 ] && grep -q "could not finish" "$T/u" && [ -L "$P/bin/bloodc" ] && [ -f "$P/lib/bloodc/2.0.0/bin/bloodc" ]; then
    ok "an unreadable manifest is reported with a summary and keeps its version"
else bad "unreadable manifest" "rc=$urc: $(cat "$T/u")"; fi

# A dry-run uninstall changes nothing, and predicts the real run: the same files, the same reasons, the same exit
# status. Each state is built by `twin NAME 'commands'`, with $P an installed prefix holding 1.0.0 and 2.0.0.
listing() { find "$1" -printf '%y %m %s %l %p\n' 2>/dev/null | sort; }
twin() {
    name=$1; fresh "twin $name"; P="$d/prefix"; fake_bin "$d/a" 1.0.0; fake_bin "$d/b" 2.0.0
    inst --bin "$d/a" --prefix "$P" install >/dev/null 2>&1; inst --bin "$d/b" --prefix "$P" install >/dev/null 2>&1
    L="$P/lib/bloodc"; eval "$2"
    listing "$P" >"$T/before"
    inst --dry-run --prefix "$P" uninstall >"$T/dry" 2>&1; drc=$?
    listing "$P" >"$T/after"
    inst --prefix "$P" uninstall >"$T/real" 2>&1; rrc=$?
    chmod -R u+rwx "$P" 2>/dev/null
    sed 's/^would remove /removed /; s/^would keep /kept /' "$T/dry" | sort >"$T/want"; sort "$T/real" >"$T/got"
    if ! cmp -s "$T/before" "$T/after"; then bad "dry run, $name" "the dry run changed the prefix"
    elif [ "$drc" != "$rrc" ] || ! cmp -s "$T/want" "$T/got"; then bad "dry run, $name" "rc $drc/$rrc: $(diff "$T/want" "$T/got" | head -6)"
    else ok "dry run predicts uninstall: $name"; fi
}
twin "two versions" ':'
twin "changed file" 'echo x >> "$L/2.0.0/bin/bloodc"'
twin "unexpected file" 'echo x > "$L/1.0.0/extra"'
twin "missing file" 'rm "$L/1.0.0/share/doc/bloodc/LICENSE"'
twin "no manifest" 'rm "$L/1.0.0/MANIFEST"'
twin "unreadable manifest" 'chmod 000 "$L/1.0.0/MANIFEST"'
twin "unreadable file" 'chmod 000 "$L/1.0.0/bin/bloodc"'
twin "unsearchable version directory" 'chmod 600 "$L/1.0.0/bin"'
twin "unlistable library directory" 'chmod 300 "$L"'
twin "unsearchable library directory" 'chmod 600 "$L"'
twin "unsearchable lib" 'chmod 000 "$P/lib"'
twin "unsearchable prefix bin" 'chmod 000 "$P/bin"'
twin "unreadable record" 'chmod 000 "$L/previous"'
twin "unwritable bin of a version" 'chmod 500 "$L/2.0.0/bin"'
twin "unwritable version directory" 'chmod 500 "$L/1.0.0"'
twin "unwritable library directory" 'chmod 500 "$L"'
twin "unwritable prefix bin" 'chmod 500 "$P/bin"'
twin "version removed by hand" 'rm -rf "$L/2.0.0"'
twin "foreign link" 'ln -sfn /bin/true "$P/bin/bloodc"'
twin "hidden entries" 'mkdir "$L/.staging-9.9.9.1"; echo x > "$L/..hidden"; ln -s /nowhere "$L/dangling"'
twin "record is a link" 'rm "$L/previous"; echo "1.0.0 2.0.0" > "$d/mine"; ln -s "$d/mine" "$L/previous"'
twin "record is a directory" 'rm "$L/previous"; mkdir "$L/previous"'

# Nothing under a library directory that cannot be listed is assumed absent.
fresh unlistable_lib
P="$d/prefix"; fake_bin "$d/nb" 0.3.0; inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1; rm "$P/bin/bloodc"
chmod 300 "$P/lib/bloodc"
inst --prefix "$P" uninstall >"$T/u" 2>&1; urc=$?; inst --prefix "$P" status >"$T/s" 2>&1
chmod 755 "$P/lib/bloodc"
if [ "$urc" -ne 0 ] && grep -q "cannot be searched or listed" "$T/u" && grep -q "cannot be searched or listed" "$T/s" && [ -f "$P/lib/bloodc/0.3.0/bin/bloodc" ]; then
    ok "an unlistable library directory is reported and nothing is assumed absent"
else bad "unlistable library" "rc=$urc: $(cat "$T/u" "$T/s")"; fi

# Install into a library that cannot be listed says so, in a dry run too, and changes nothing.
fresh install_blind
P="$d/prefix"; fake_bin "$d/nb" 0.3.0; fake_bin "$d/nb2" 0.4.0; inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
chmod 300 "$P/lib/bloodc"
inst --bin "$d/nb2" --prefix "$P" --dry-run install >"$T/dry" 2>&1; drc=$?
inst --bin "$d/nb2" --prefix "$P" install >"$T/o" 2>&1; rrc=$?
chmod 755 "$P/lib/bloodc"
if [ "$drc" -ne 0 ] && [ "$rrc" -ne 0 ] && grep -q "cannot be searched or listed" "$T/dry" && grep -q "cannot be searched or listed" "$T/o" && [ "$(linked "$P")" = 0.3.0 ]; then
    ok "install refuses a library that cannot be listed"
else bad "install blind" "rc=$drc/$rrc: $(cat "$T/dry" "$T/o")"; fi

# The same when the directory holding the library cannot be searched: the link stays.
fresh unsearchable_lib
P="$d/prefix"; fake_bin "$d/nb" 0.3.0; inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
chmod 000 "$P/lib"
inst --prefix "$P" uninstall >"$T/u" 2>&1; urc=$?; inst --prefix "$P" verify >"$T/v" 2>&1
chmod 755 "$P/lib"
if [ "$urc" -ne 0 ] && [ -L "$P/bin/bloodc" ] && grep -q "could not read" "$T/v" && ! grep -q "changed since" "$T/v"; then
    ok "an unsearchable lib directory keeps the link and is not reported as a change"
else bad "unsearchable lib" "rc=$urc: $(cat "$T/u" "$T/v")"; fi

# A record path that is a link or a directory is kept and reported, and a hidden entry is listed.
fresh odd_record
P="$d/prefix"; fake_bin "$d/nb" 0.3.0; inst --bin "$d/nb" --prefix "$P" install >/dev/null 2>&1
echo "- 0.3.0" > "$d/mine"; ln -s "$d/mine" "$P/lib/bloodc/previous"; echo x > "$P/lib/bloodc/..hidden"
inst --prefix "$P" uninstall >"$T/u" 2>&1
if [ -L "$P/lib/bloodc/previous" ] && grep -q "previous: it is not a regular file" "$T/u" && grep -q '\.\.hidden' "$T/u"; then
    ok "a planted record link is kept, and hidden entries are listed"
else bad "odd record" "$(cat "$T/u")"; fi

# Names the rollback record uses for itself are not versions.
for v in previous - -x; do
    fresh "name $v"; P="$d/prefix"; fake_bin "$d/nb" "$v"
    if ! inst --bin "$d/nb" --prefix "$P" install >"$T/o" 2>&1 && grep -q "cannot read a version" "$T/o" && [ ! -e "$P/lib" ]; then
        ok "a version named '$v' is refused"
    else bad "version name '$v'" "$(cat "$T/o")"; fi
done

# A release archive also carries Blood's licences. All are installed, listed, verified and uninstalled.
fresh archive
A="$d/bloodc archive"; P="$d/prefix"
mkdir -p "$A/tools" "$A/third-party/blood" && cp "$INST" "$A/tools/" && cp "$ROOT/README.md" "$ROOT/LICENSE" "$ROOT/NOTICE" "$ROOT/THIRD-PARTY-NOTICES.md" "$A/"
for f in LICENSE THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt; do printf 'blood %s\n' "$f" > "$A/third-party/blood/$f"; done
fake_bin "$d/only" 0.3.0; D="$P/lib/bloodc/0.3.0/share/doc/bloodc"
if sh "$A/tools/install.sh" --bin "$d/only" --prefix "$P" install >"$T/o" 2>&1 && sh "$A/tools/install.sh" --prefix "$P" verify >>"$T/o" 2>&1 \
   && cmp -s "$D/NOTICE" "$A/NOTICE" && cmp -s "$D/THIRD-PARTY-NOTICES.md" "$A/THIRD-PARTY-NOTICES.md" \
   && cmp -s "$D/blood-LICENSE" "$A/third-party/blood/LICENSE" && cmp -s "$D/blood-UNICODE-LICENSE.txt" "$A/third-party/blood/UNICODE-LICENSE.txt" \
   && cmp -s "$D/blood-THIRD-PARTY-NOTICES.md" "$A/third-party/blood/THIRD-PARTY-NOTICES.md" \
   && [ "$(wc -l < "$P/lib/bloodc/0.3.0/MANIFEST")" -eq 8 ]; then
    ok "install from a release archive includes every licence notice"
else bad "archive notices" "$(cat "$T/o")"; fi
printf 'tampered\n' >> "$D/blood-LICENSE"
if ! sh "$A/tools/install.sh" --prefix "$P" verify >"$T/o" 2>&1; then ok "a changed licence notice fails verify"
else bad "changed notice" "$(cat "$T/o")"; fi
cp "$A/third-party/blood/LICENSE" "$D/blood-LICENSE"
if sh "$A/tools/install.sh" --prefix "$P" uninstall >"$T/o" 2>&1 && [ ! -e "$P/lib/bloodc" ] && [ ! -e "$P/bin/bloodc" ]; then
    ok "uninstall removes the licence notices too"
else bad "uninstall notices" "$(cat "$T/o")"; fi

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
