#!/bin/sh
# Installs, upgrades, rolls back and removes bloodc. POSIX sh; needs only coreutils and sha256sum.
#
# usage: tools/install.sh [--bin FILE] [--prefix DIR] [--destdir DIR] [--force] [--dry-run] ACTION
#   install     install FILE (default build/bloodc) as $PREFIX/bin/bloodc, or upgrade an earlier install
#   rollback    undo the last install or upgrade: restore what it replaced, remove what it added
#   uninstall   remove the files this installer put down, and only those
#   status      print the installed version and the manifest
#
# PREFIX defaults to $HOME/.local, so no root is needed. DESTDIR, when given, is prepended to the prefix, so
# files go to $DESTDIR$PREFIX/...; the manifest records paths relative to the prefix.
#
# Ownership: $PREFIX/share/bloodc/MANIFEST lists every file this installer wrote, with its SHA-256.
# A file is replaced or removed only when the manifest lists it and its checksum still matches. A file that
# exists but is not in the manifest is a conflict and stops the install unless --force is given. A file the
# manifest lists whose contents changed is also a conflict unless --force is given.
#
# Rollback record: $PREFIX/share/bloodc/previous/ is written completely before any file changes. It holds a
# copy of every file the install replaces, the list of files it writes, the list of files that did not exist
# before, and the old manifest. A failed install restores from the record it made for itself. A successful
# install replaces the previous record only after it has finished. Rollback is one level deep by design.
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BIN="$ROOT/build/bloodc"; PREFIX="${PREFIX:-$HOME/.local}"; DESTDIR="${DESTDIR:-}"
FORCE=0; DRY=0; ACTION=""

die() { echo "install: $*" >&2; exit 1; }
usage() { sed -n '2,/^set -eu/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit "${1:-2}"; }

while [ $# -gt 0 ]; do
    case "$1" in
        --bin) [ $# -ge 2 ] || die "--bin needs a file"; BIN="$2"; shift 2 ;;
        --prefix) [ $# -ge 2 ] || die "--prefix needs a directory"; PREFIX="$2"; shift 2 ;;
        --destdir) [ $# -ge 2 ] || die "--destdir needs a directory"; DESTDIR="$2"; shift 2 ;;
        --force) FORCE=1; shift ;;
        --dry-run) DRY=1; shift ;;
        -h|--help) usage 0 ;;
        install|rollback|uninstall|status) [ -z "$ACTION" ] || die "more than one action given"; ACTION="$1"; shift ;;
        *) die "unknown argument: $1 (try --help)" ;;
    esac
done
[ -n "$ACTION" ] || usage 2
case "$PREFIX" in /*) ;; *) die "--prefix must be an absolute path: $PREFIX" ;; esac

# Paths relative to PREFIX, as the manifest records them. Everything written lands under $DESTDIR$PREFIX.
REL_BIN="bin/bloodc"
REL_DOC="share/doc/bloodc/README.md"
REL_LIC="share/doc/bloodc/LICENSE"
REL_STATE="share/bloodc"
TARGET="$DESTDIR$PREFIX"
MANIFEST="$TARGET/$REL_STATE/MANIFEST"
PREVIOUS="$TARGET/$REL_STATE/previous"   # the rollback record of the last successful install or upgrade
STAGED="$TARGET/$REL_STATE/previous.new" # the record of the install in progress

sha() { sha256sum "$1" | cut -d' ' -f1; }
say() { echo "$*"; }
run() { if [ "$DRY" = 1 ]; then echo "would: $*"; else "$@"; fi; }

# Every manifest line is "sha256 version relpath". The relpath is the last field and has no spaces here.
manifest_digest() { [ -f "$MANIFEST" ] && awk -v r="$1" '$3==r {print $1; exit}' "$MANIFEST" || true; }
manifest_version() { [ -f "$MANIFEST" ] && sed -n '1s/^[^ ]* \([^ ]*\) .*/\1/p' "$MANIFEST" || true; }

# ----- status -----
if [ "$ACTION" = status ]; then
    if [ -f "$MANIFEST" ]; then
        say "installed: bloodc $(manifest_version) at $TARGET"; cat "$MANIFEST"
    else say "not installed at $TARGET"; fi
    exit 0
fi

# ----- uninstall -----
if [ "$ACTION" = uninstall ]; then
    [ -f "$MANIFEST" ] || die "no bloodc manifest at $MANIFEST; nothing to remove"
    while read -r digest version rel; do
        f="$TARGET/$rel"
        if [ ! -e "$f" ]; then say "missing  $rel (already gone)"
        elif [ "$(sha "$f")" = "$digest" ]; then
            run rm -f "$f"
            if [ "$DRY" = 1 ]; then say "would remove $rel"; else say "removed  $rel"; fi
        else say "changed  $rel: contents differ from the manifest, kept"; fi
    done < "$MANIFEST"
    [ "$DRY" = 1 ] && { say "would remove manifest and empty directories"; exit 0; }
    # The manifest goes last, so a failure above leaves it to describe what is still ours.
    rm -f "$MANIFEST"; rm -rf "$PREVIOUS" "$STAGED"
    for d in "$TARGET/$REL_STATE" "$TARGET/share/doc/bloodc" "$TARGET/share/doc" "$TARGET/share" "$TARGET/bin"; do
        rmdir "$d" 2>/dev/null || true
    done
    say "uninstalled bloodc from $TARGET"; exit 0
fi

# ----- rollback -----
if [ "$ACTION" = rollback ]; then
    [ -f "$PREVIOUS/WRITTEN" ] || die "nothing to roll back: no install record is kept at $PREVIOUS"
    prev_version=$(sed -n '1s/^[^ ]* \([^ ]*\) .*/\1/p' "$PREVIOUS/MANIFEST" 2>/dev/null || true)
    # Check everything before the first file is touched, so a bad record or a changed file leaves all as it was.
    while read -r rel; do
        [ -n "$rel" ] || continue
        for suf in rollback.tmp restore.tmp; do
            if [ -e "$TARGET/$rel.$suf" ] || [ -L "$TARGET/$rel.$suf" ]; then
                die "$TARGET/$rel.$suf exists and bloodc needs that name; move it aside"
            fi
        done
        if grep -qxF "$rel" "$PREVIOUS/ABSENT" 2>/dev/null; then continue; fi
        [ -f "$PREVIOUS/$rel" ] || die "backup of $rel is missing; the rollback was not attempted"
        want=$(awk -v r="$rel" '$2==r {print $1; exit}' "$PREVIOUS/SUMS" 2>/dev/null || true)
        [ -n "$want" ] && [ "$(sha "$PREVIOUS/$rel")" = "$want" ] || die "backup of $rel does not match its record; the rollback was not attempted"
    done < "$PREVIOUS/WRITTEN"
    # A file is unchanged if it is still the installed version or the backed-up one (a rollback that failed part way
    # left it already restored); anything else was changed by the user since the install.
    changed=""
    if [ -f "$PREVIOUS/NEWSUMS" ]; then
        while read -r rel; do
            [ -n "$rel" ] && [ -f "$TARGET/$rel" ] || continue
            cur=$(sha "$TARGET/$rel")
            new=$(awk -v r="$rel" '$2==r {print $1; exit}' "$PREVIOUS/NEWSUMS")
            old=$(awk -v r="$rel" '$2==r {print $1; exit}' "$PREVIOUS/SUMS" 2>/dev/null || true)
            if [ "$cur" != "$new" ] && [ "$cur" != "$old" ]; then changed="$changed $rel"; fi
        done < "$PREVIOUS/WRITTEN"
    fi
    if [ -n "$changed" ] && [ "$FORCE" != 1 ]; then
        die "changed since the install:$changed; the rollback was not attempted (use --force to overwrite)"
    fi
    if [ -n "$changed" ]; then echo "install: warning: overwriting changed files (--force):$changed" >&2; fi
    if [ "$DRY" = 1 ]; then say "would roll back to the state before the last install or upgrade"; exit 0; fi
    while read -r rel; do
        [ -n "$rel" ] || continue
        if [ -f "$PREVIOUS/$rel" ]; then
            mkdir -p "$(dirname "$TARGET/$rel")" || die "cannot create the directory for $rel"
            cp -p "$PREVIOUS/$rel" "$TARGET/$rel.rollback.tmp" || { rm -f "$TARGET/$rel.rollback.tmp"; die "could not copy the backup of $rel; the record is kept, run rollback again"; }
            mv -f "$TARGET/$rel.rollback.tmp" "$TARGET/$rel" || { rm -f "$TARGET/$rel.rollback.tmp"; die "could not put back $rel; the record is kept, run rollback again"; }
            say "restored $rel"
        else
            rm -f "$TARGET/$rel" || die "could not remove $rel; the record is kept, run rollback again"
            say "removed  $rel (added by the install)"
        fi
    done < "$PREVIOUS/WRITTEN"
    if [ -s "$PREVIOUS/MANIFEST" ]; then
        { cp "$PREVIOUS/MANIFEST" "$MANIFEST.rollback.tmp" && mv -f "$MANIFEST.rollback.tmp" "$MANIFEST"; } || { rm -f "$MANIFEST.rollback.tmp"; die "could not restore the old manifest; the record is kept, run rollback again"; }
    else
        rm -f "$MANIFEST" || die "could not remove the manifest; the record is kept, run rollback again"
    fi
    rm -rf "$PREVIOUS"
    if [ -n "$prev_version" ]; then say "rolled back to bloodc $prev_version"; else say "rolled back to the state before the install"; fi
    exit 0
fi

# ----- install (fresh or upgrade) -----
[ -f "$BIN" ] && [ -x "$BIN" ] || die "no executable compiler at $BIN (build it with: blood build -o build/bloodc)"
[ -f "$ROOT/README.md" ] || die "README.md is missing from $ROOT; the package is incomplete"
[ -f "$ROOT/LICENSE" ] || die "LICENSE is missing from $ROOT; the package is incomplete"
version=$("$BIN" --version 2>/dev/null | sed -n 's/^bloodc \([^ ]*\).*/\1/p' | head -n 1)
[ -n "$version" ] || die "$BIN did not report a version with --version"

# Dependency diagnostics: bloodc calls clang for preprocessing, assembly and linking.
if ! command -v clang >/dev/null 2>&1; then
    echo "install: warning: clang is not on PATH. bloodc calls clang at run time (the reference toolchain is in docs/COMPATIBILITY.md)." >&2
fi

# The files this install writes, as "source relpath", tab-separated (source paths may contain spaces).
TAB=$(printf '\t')
SOURCES="$BIN$TAB$REL_BIN
$ROOT/README.md$TAB$REL_DOC
$ROOT/LICENSE$TAB$REL_LIC"
rels() { while IFS="$TAB" read -r src rel; do [ -n "$rel" ] && printf '%s\n' "$rel"; done <<LIST
$SOURCES
LIST
}

# Refuse before changing anything. Each destination is absent, an unchanged owned file, a modified owned file,
# an unowned file, or something that is not a regular file. Links and directories are never replaced.
[ -e "$TARGET" ] && [ ! -w "$TARGET" ] && die "$TARGET is not writable; choose a --prefix you own"
for rel in $(rels); do
    dst="$TARGET/$rel"
    for suf in new.tmp restore.tmp rollback.tmp; do
        if [ -e "$dst.$suf" ] || [ -L "$dst.$suf" ]; then
            die "$dst.$suf exists and bloodc needs that name for a temporary copy; move it aside"
        fi
    done
    anc=$(dirname "$dst"); while [ ! -d "$anc" ]; do anc=$(dirname "$anc"); done
    [ -w "$anc" ] || die "$anc is not writable; choose a --prefix you own"
    if [ ! -e "$dst" ] && [ ! -L "$dst" ]; then continue; fi
    if [ -L "$dst" ] || [ ! -f "$dst" ]; then
        die "$dst is not a regular file; move it aside (--force does not replace links or directories)"
    fi
    want=$(manifest_digest "$rel")
    if [ -n "$want" ] && [ "$(sha "$dst")" = "$want" ]; then
        :   # ours, unchanged: an upgrade may replace it
    elif [ -n "$want" ]; then
        [ "$FORCE" = 1 ] || die "conflict: $dst was changed after bloodc installed it. Use --force to replace it (it is backed up)."
        echo "install: warning: replacing $rel, which was changed after bloodc installed it (--force; backed up)" >&2
    else
        [ "$FORCE" = 1 ] || die "conflict: $dst exists and is not an unchanged bloodc file. Use --force to replace it."
        echo "install: warning: replacing $rel, which bloodc did not install (--force; backed up)" >&2
    fi
done

if [ "$DRY" = 1 ]; then
    say "would install bloodc $version at $TARGET"
    for rel in $(rels); do say "would write $TARGET/$rel"; done
    exit 0
fi

# ----- the rollback record for this install, written in full before anything changes -----
# Traps are armed first, so every exit after this point either finishes or puts back what it changed.
INSTALL_STARTED=0
DONE_LIST=$(mktemp)
MANIFEST_TMP="$MANIFEST.tmp.$$"
cleanup() { rm -f "$DONE_LIST" "$MANIFEST_TMP"; }

# Undo a failed or interrupted install from the record. Only files this run renamed are touched. If a restore
# fails, the record of the failed install becomes the rollback record, and the user is told to run rollback.
rollback_install() {
    [ -d "$STAGED" ] || return 0   # the record was already moved into place: the install is complete
    failed=0
    while IFS= read -r rel; do
        [ -n "$rel" ] || continue
        if [ -f "$STAGED/$rel" ]; then
            if cp -p "$STAGED/$rel" "$TARGET/$rel.restore.tmp" 2>/dev/null && mv -f "$TARGET/$rel.restore.tmp" "$TARGET/$rel" 2>/dev/null; then :
            else failed=1; echo "install: could not restore $rel" >&2; fi
        else
            if ! rm -f "$TARGET/$rel" 2>/dev/null && [ -e "$TARGET/$rel" ]; then failed=1; echo "install: could not remove $rel" >&2; fi
        fi
    done < "$DONE_LIST"
    while IFS= read -r rel; do rm -f "$TARGET/$rel.new.tmp" 2>/dev/null || true; done < "$STAGED/WRITTEN"
    if [ -s "$STAGED/MANIFEST" ]; then
        cp "$STAGED/MANIFEST" "$MANIFEST" 2>/dev/null || { failed=1; echo "install: could not restore the old manifest" >&2; }
    else
        rm -f "$MANIFEST" 2>/dev/null || true
    fi
    if [ "$failed" = 0 ]; then
        rm -rf "$STAGED"
        echo "install: failed; the previous state was restored" >&2
    else
        rm -rf "$PREVIOUS"; mv "$STAGED" "$PREVIOUS" 2>/dev/null || true
        echo "install: failed, and the restore is incomplete. Fix the files named above, then run: tools/install.sh rollback" >&2
    fi
}
on_exit() {
    rc=$?
    if [ "$rc" -ne 0 ]; then
        if [ "$INSTALL_STARTED" = 1 ]; then rollback_install; else rm -rf "$STAGED"; fi
    fi
    cleanup
    exit "$rc"
}
# An interrupt becomes an ordinary failure with a real status, so on_exit sees it and rolls back.
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
trap on_exit EXIT

mkdir -p "$TARGET" 2>/dev/null || die "cannot create $TARGET (permission?)"
rm -rf "$STAGED"; mkdir -p "$STAGED"
: > "$STAGED/WRITTEN"; : > "$STAGED/ABSENT"; : > "$STAGED/SUMS"
[ -f "$MANIFEST" ] && cp "$MANIFEST" "$STAGED/MANIFEST"
for rel in $(rels); do
    printf '%s\n' "$rel" >> "$STAGED/WRITTEN"
    dst="$TARGET/$rel"
    if [ -f "$dst" ]; then
        mkdir -p "$(dirname "$STAGED/$rel")"
        cp -p "$dst" "$STAGED/$rel"
        printf '%s %s\n' "$(sha "$STAGED/$rel")" "$rel" >> "$STAGED/SUMS"
    else
        printf '%s\n' "$rel" >> "$STAGED/ABSENT"
    fi
done

INSTALL_STARTED=1
while IFS="$TAB" read -r src rel; do
    [ -n "$rel" ] || continue
    dst="$TARGET/$rel"
    mkdir -p "$(dirname "$dst")"
    cp -p "$src" "$dst.new.tmp"
    printf '%s\n' "$rel" >> "$DONE_LIST"   # before the rename: a signal in between still restores this file
    mv -f "$dst.new.tmp" "$dst"
done <<LIST
$SOURCES
LIST

# The manifest and the checksums of what was written describe only files that are fully in place. The manifest
# is written atomically, then the record of the old install is replaced. Nothing after the checksums is needed
# by rollback_install, so an exit after the manifest keeps the new install and its record.
: > "$MANIFEST_TMP"; : > "$STAGED/NEWSUMS"
for rel in $(rels); do
    digest=$(sha "$TARGET/$rel")
    printf '%s %s %s\n' "$digest" "$version" "$rel" >> "$MANIFEST_TMP"
    printf '%s %s\n' "$digest" "$rel" >> "$STAGED/NEWSUMS"
done
mv -f "$MANIFEST_TMP" "$MANIFEST"
# From here the install is complete. Disarm the traps first: a signal during the record swap must not roll back.
INSTALL_STARTED=0
trap - EXIT INT TERM HUP
cleanup
if [ -d "$PREVIOUS" ] && ! mv "$PREVIOUS" "$PREVIOUS.old" 2>/dev/null; then
    echo "install: warning: could not replace the earlier rollback record; the new record is at $STAGED" >&2
elif ! mv "$STAGED" "$PREVIOUS" 2>/dev/null; then
    echo "install: warning: could not keep a rollback record at $PREVIOUS; rollback is not available for this install" >&2
else
    rm -rf "$PREVIOUS.old"
fi

say "installed bloodc $version at $TARGET"
say "  binary:   $TARGET/$REL_BIN"
say "  manifest: $MANIFEST"
say "  rollback record kept at $PREVIOUS (rollback undoes this install)"
case ":$PATH:" in *":$TARGET/bin:"*) ;; *) say "add $TARGET/bin to PATH to use it" ;; esac
exit 0
