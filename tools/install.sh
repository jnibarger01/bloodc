#!/bin/sh
# Installs, upgrades, rolls back and removes bloodc. POSIX sh; needs only coreutils and sha256sum.
#
# usage: tools/install.sh [--bin FILE] [--prefix DIR] [--destdir DIR] [--force] [--dry-run] ACTION
#   install     install FILE (default build/bloodc) as $PREFIX/bin/bloodc, or upgrade an earlier install
#   rollback    restore the files of the install that the last upgrade replaced
#   uninstall   remove the files this installer put down, and only those
#   status      print the installed version and the manifest
#
# PREFIX defaults to $HOME/.local, so no root is needed. DESTDIR, when given, is prepended to every path
# the manifest records, which lets a package be staged in a directory that is not the real root.
#
# Ownership: $PREFIX/share/bloodc/MANIFEST lists every file this installer wrote, with its SHA-256.
# A file is replaced or removed only when the manifest lists it and its checksum still matches. A file
# that exists but is not in the manifest is a conflict and stops the install unless --force is given.
# A file the manifest lists but whose contents changed is kept, and reported.
#
# Upgrade keeps the replaced files under $PREFIX/share/bloodc/previous/, so `rollback` can restore them.
# Each upgrade replaces the previous backup; rollback is one level deep by design.
# A failed install puts back what it changed before exiting.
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
REL_MANIFEST="$REL_STATE/MANIFEST"
REL_PREVIOUS="$REL_STATE/previous"
TARGET="$DESTDIR$PREFIX"
MANIFEST="$TARGET/$REL_MANIFEST"
PREVIOUS="$TARGET/$REL_PREVIOUS"

sha() { sha256sum "$1" | cut -d' ' -f1; }

# Every path in the manifest is "sha256 version relpath". Paths may contain spaces, so relpath is last.
manifest_entries() { [ -f "$MANIFEST" ] && cat "$MANIFEST" || true; }

say() { echo "$*"; }
run() { if [ "$DRY" = 1 ]; then echo "would: $*"; else "$@"; fi; }

# ----- status -----
if [ "$ACTION" = status ]; then
    if [ -f "$MANIFEST" ]; then
        v=$(sed -n '1s/^[^ ]* \([^ ]*\) .*/\1/p' "$MANIFEST")
        say "installed: bloodc $v at $TARGET"; cat "$MANIFEST"
    else say "not installed at $TARGET"; fi
    exit 0
fi

# ----- uninstall -----
if [ "$ACTION" = uninstall ]; then
    [ -f "$MANIFEST" ] || die "no bloodc manifest at $MANIFEST; nothing to remove"
    manifest_entries | while read -r digest version rel; do
        f="$TARGET/$rel"
        if [ ! -e "$f" ]; then say "missing  $rel (already gone)"
        elif [ "$(sha "$f")" = "$digest" ]; then
            run rm -f "$f"
            if [ "$DRY" = 1 ]; then say "would remove $rel"; else say "removed  $rel"; fi
        else say "changed  $rel: contents differ from the manifest, kept"; fi
    done
    [ "$DRY" = 1 ] && { say "would remove manifest and empty directories"; exit 0; }
    # The manifest goes last, so a failure above leaves it to describe what is still ours.
    rm -f "$MANIFEST"; rm -rf "$PREVIOUS"
    for d in "$TARGET/$REL_STATE" "$TARGET/share/doc/bloodc" "$TARGET/share/doc" "$TARGET/share" "$TARGET/bin"; do
        rmdir "$d" 2>/dev/null || true
    done
    say "uninstalled bloodc from $TARGET"; exit 0
fi

# ----- rollback -----
if [ "$ACTION" = rollback ]; then
    [ -f "$PREVIOUS/MANIFEST" ] || die "nothing to roll back: no previous install is kept at $PREVIOUS"
    prev_version=$(sed -n '1s/^[^ ]* \([^ ]*\) .*/\1/p' "$PREVIOUS/MANIFEST")
    # Check every backup before the first file is touched, so a bad backup leaves everything as it was.
    while read -r digest version rel; do
        [ -f "$PREVIOUS/$rel" ] || die "backup of $rel is missing; the rollback was not attempted"
        [ "$(sha "$PREVIOUS/$rel")" = "$digest" ] || die "backup of $rel does not match its checksum; the rollback was not attempted"
    done < "$PREVIOUS/MANIFEST"
    if [ -f "$PREVIOUS/REPLACED" ]; then
        while read -r rel; do
            [ -n "$rel" ] || continue
            [ -f "$PREVIOUS/$rel" ] || die "backup of $rel (replaced with --force) is missing; the rollback was not attempted"
        done < "$PREVIOUS/REPLACED"
    fi
    [ "$DRY" = 1 ] || cp "$PREVIOUS/MANIFEST" "$MANIFEST.rollback.tmp"
    # Files the current install wrote are replaced by the backups; anything else is not touched.
    while read -r digest version rel; do
        run mkdir -p "$(dirname "$TARGET/$rel")"
        run cp -p "$PREVIOUS/$rel" "$TARGET/$rel.rollback.tmp"
        run mv -f "$TARGET/$rel.rollback.tmp" "$TARGET/$rel"
        say "restored $rel"
    done < "$PREVIOUS/MANIFEST"
    if [ -f "$PREVIOUS/REPLACED" ]; then
        while read -r rel; do
            [ -n "$rel" ] || continue
            run mkdir -p "$(dirname "$TARGET/$rel")"
            run cp -p "$PREVIOUS/$rel" "$TARGET/$rel.rollback.tmp"
            run mv -f "$TARGET/$rel.rollback.tmp" "$TARGET/$rel"
            say "restored $rel (a file bloodc did not install, replaced with --force)"
        done < "$PREVIOUS/REPLACED"
    fi
    [ "$DRY" = 1 ] || { mv -f "$MANIFEST.rollback.tmp" "$MANIFEST"; rm -rf "$PREVIOUS"; }
    say "rolled back to bloodc $prev_version"; exit 0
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

# The files this install writes, as "source relpath".
# Fields are tab-separated: source paths may contain spaces.
TAB=$(printf '\t')
SOURCES="$BIN$TAB$REL_BIN
$ROOT/README.md$TAB$REL_DOC
$ROOT/LICENSE$TAB$REL_LIC"

# Refuse before changing anything: the target must be writable, and nothing unowned may be in the way.
mkdir -p "$TARGET" 2>/dev/null || die "cannot create $TARGET (permission?)"
[ -w "$TARGET" ] || die "$TARGET is not writable; choose a --prefix you own"
while IFS="$TAB" read -r src rel; do
    [ -n "$rel" ] || continue
    dst="$TARGET/$rel"
    if [ -e "$dst" ] || [ -L "$dst" ]; then
        if [ -L "$dst" ] || [ ! -f "$dst" ]; then
            die "$dst is not a regular file; move it aside (--force does not replace links or directories)"
        elif [ -f "$MANIFEST" ] && grep -q " $rel\$" "$MANIFEST" && [ "$(sha "$dst")" = "$(grep " $rel\$" "$MANIFEST" | cut -d' ' -f1)" ]; then
            :   # ours, unchanged: an upgrade may replace it
        elif [ "$FORCE" = 1 ]; then
            echo "install: warning: replacing $rel, which bloodc did not install (--force)" >&2
        else
            die "conflict: $dst exists and is not an unchanged bloodc file. Use --force to replace it."
        fi
    fi
done <<CHECK
$SOURCES
CHECK

if [ "$DRY" = 1 ]; then
    say "would install bloodc $version at $TARGET"
    while IFS="$TAB" read -r src rel; do [ -n "$rel" ] && say "would write $TARGET/$rel"; done <<DRYLIST
$SOURCES
DRYLIST
    exit 0
fi

# Stage the new files beside their destinations, then rename them into place. Keep whatever they replace.
NEW_LIST=$(mktemp)
OLD_LIST=$(mktemp)
DONE_LIST=$(mktemp)
manifest_entries > "$OLD_LIST"
rollback_install() {
    # Undo a partial install. Only files this run has renamed into place are touched: each is
    # restored from its backup, or removed if there was nothing there before.
    while IFS= read -r rel; do
        [ -n "$rel" ] || continue
        rm -f "$TARGET/$rel.new.tmp" 2>/dev/null || true
        if [ -f "$PREVIOUS/$rel" ]; then
            cp -p "$PREVIOUS/$rel" "$TARGET/$rel.restore.tmp" 2>/dev/null && mv -f "$TARGET/$rel.restore.tmp" "$TARGET/$rel" 2>/dev/null || true
        else
            rm -f "$TARGET/$rel" 2>/dev/null || true
        fi
    done < "$DONE_LIST"
    echo "install: failed; the previous state was restored" >&2
}
cleanup_install() { rm -f "$NEW_LIST" "$OLD_LIST" "$DONE_LIST"; }
trap 'rc=$?; if [ $rc -ne 0 ]; then rollback_install; fi; cleanup_install; exit $rc' EXIT INT TERM

while IFS="$TAB" read -r src rel; do [ -n "$rel" ] && printf '%s\t%s\n' "$src" "$rel"; done <<LIST > "$NEW_LIST"
$SOURCES
LIST

# Keep every file this install is about to replace, owned or not, so rollback can restore it.
# REPLACED names the ones bloodc did not install (--force); the rollback action restores them too.
rm -rf "$PREVIOUS"
mkdir -p "$PREVIOUS"
[ -s "$OLD_LIST" ] && cp -p "$OLD_LIST" "$PREVIOUS/MANIFEST"
: > "$PREVIOUS/REPLACED"
while IFS="$TAB" read -r src rel; do
    [ -n "$rel" ] || continue
    dst="$TARGET/$rel"
    if [ -f "$dst" ]; then
        mkdir -p "$(dirname "$PREVIOUS/$rel")"
        cp -p "$dst" "$PREVIOUS/$rel"
        grep -q " $rel\$" "$OLD_LIST" || printf '%s\n' "$rel" >> "$PREVIOUS/REPLACED"
    fi
done < "$NEW_LIST"

while IFS="$TAB" read -r src rel; do
    dst="$TARGET/$rel"
    mkdir -p "$(dirname "$dst")"
    cp -p "$src" "$dst.new.tmp"
    mv -f "$dst.new.tmp" "$dst"
    printf '%s\n' "$rel" >> "$DONE_LIST"
done < "$NEW_LIST"

# The manifest is written last and atomically: it only ever describes files that are fully in place.
tmp="$MANIFEST.tmp.$$"
mkdir -p "$TARGET/$REL_STATE"
: > "$tmp"
while IFS="$TAB" read -r src rel; do printf '%s %s %s\n' "$(sha "$TARGET/$rel")" "$version" "$rel" >> "$tmp"; done < "$NEW_LIST"
mv -f "$tmp" "$MANIFEST"
trap - EXIT INT TERM
rm -f "$NEW_LIST" "$OLD_LIST"
say "installed bloodc $version at $TARGET"
say "  binary:   $TARGET/$REL_BIN"
say "  manifest: $MANIFEST"
[ -d "$PREVIOUS" ] && say "  previous install kept for rollback at $PREVIOUS"
case ":$PATH:" in *":$TARGET/bin:"*) ;; *) say "add $TARGET/bin to PATH to use it" ;; esac
exit 0
