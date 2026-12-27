#!/bin/sh
# Installs bloodc into its own versioned directory and makes it active with a symlink. Rollback re-points the link.
# POSIX sh; needs coreutils, sed and sha256sum.
#
# usage: tools/install.sh [--bin FILE] [--prefix DIR] [--destdir DIR] [--force] [--dry-run] ACTION
#   install     install FILE (default build/bloodc) as the version it reports, and make that version active
#   rollback    make the version that was active before the last install or rollback active again
#   uninstall   remove every installed version, and only the files whose contents still match their manifest
#   status      print the active version, the earlier version and every installed version
#   verify      check the active version against its manifest and run it
#
# PREFIX defaults to $HOME/.local, so no root is needed. DESTDIR, when given, is prepended to the prefix.
#
# Layout under $DESTDIR$PREFIX:
#   bin/bloodc                          symlink to the active version (relative, so DESTDIR works)
#   lib/bloodc/V/bin/bloodc             the compiler, version V
#   lib/bloodc/V/share/doc/bloodc/      README.md and LICENSE
#   lib/bloodc/V/MANIFEST               "sha256 relpath" for each file of V, relative to lib/bloodc/V
#   lib/bloodc/previous                 the version active before the last install or rollback
#
# Safety: a version directory is written in a staging directory and renamed into place once complete, so an
# installed version is never half written. Activation and rollback each change only the link, with one rename.
# Before the link changes, the record of the earlier version is written. If an install or rollback is interrupted,
# the link still points at a complete version. A signal removes this run's staging directory and temporary link.
#
# Ownership: uninstall removes a file only when the version's manifest lists it and its checksum still matches.
# A changed file is kept and reported. The link is removed only when it points into lib/bloodc. An existing
# bin/bloodc that bloodc did not make is refused, unless --force moves it aside to a new name (never deleted).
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
        install|rollback|uninstall|status|verify) [ -z "$ACTION" ] || die "more than one action given"; ACTION="$1"; shift ;;
        *) die "unknown argument: $1 (try --help)" ;;
    esac
done
[ -n "$ACTION" ] || usage 2
case "$PREFIX" in /*) ;; *) die "--prefix must be an absolute path: $PREFIX" ;; esac

TARGET="$DESTDIR$PREFIX"
LINK="$TARGET/bin/bloodc"
LIBDIR="$TARGET/lib/bloodc"
PREVFILE="$LIBDIR/previous"

sha() { sha256sum "$1" | cut -d' ' -f1; }
version_of() { "$1" --version 2>/dev/null | sed -n 's/^bloodc \([^ ]*\).*/\1/p' | head -n 1; }
valid_version() { case "$1" in ""|.*|*/*|*[!A-Za-z0-9._+-]*) return 1 ;; esac; return 0; }

# The version the link points at, or nothing when the link is absent or was not made by this installer.
link_version() {
    [ -L "$LINK" ] || return 0
    t=$(readlink "$LINK") || return 0
    printf '%s\n' "$t" | sed -n 's|^\.\./lib/bloodc/\([^/][^/]*\)/bin/bloodc$|\1|p'
}

# True when every file a version's manifest lists is present and unchanged.
manifest_ok() {
    [ -f "$1/MANIFEST" ] || return 1
    while read -r want rel; do
        [ -n "$rel" ] || continue
        [ -f "$1/$rel" ] && [ "$(sha "$1/$rel")" = "$want" ] || return 1
    done < "$1/MANIFEST"
    return 0
}

# Writes the rollback record atomically.
write_prev() {
    tmp="$PREVFILE.tmp.$$"
    printf '%s\n' "$1" > "$tmp" && mv -f "$tmp" "$PREVFILE" || { rm -f "$tmp"; die "could not write $PREVFILE"; }
}

# Points the link at version $1 with one rename.
activate() {
    tmp="$LINK.tmp.$$"
    ln -s "../lib/bloodc/$1/bin/bloodc" "$tmp" && mv -f "$tmp" "$LINK" || { rm -f "$tmp"; die "could not point $LINK at version $1"; }
}

# True when FILE runs and reports version VERSION.
reports_version() { [ "$(version_of "$1")" = "$2" ]; }

do_install() {
    [ -f "$BIN" ] && [ -x "$BIN" ] || die "no executable compiler at $BIN (build it with: blood build -o build/bloodc)"
    V=$(version_of "$BIN")
    valid_version "$V" || die "cannot read a version from $BIN (its --version output must start with 'bloodc VERSION')"
    VDIR="$LIBDIR/$V"
    CUR=$(link_version)
    ASIDE=""
    if [ -e "$LINK" ] || [ -L "$LINK" ]; then
        if [ -z "$CUR" ]; then
            [ "$FORCE" = 1 ] || die "$LINK exists and bloodc did not install it; use --force to move it aside"
            ASIDE="$LINK.replaced-$(date +%Y%m%d%H%M%S)"
        fi
    fi
    SAME=0
    if [ -e "$VDIR" ]; then
        if manifest_ok "$VDIR" && [ "$(sha "$VDIR/bin/bloodc")" = "$(sha "$BIN")" ]; then SAME=1
        else die "version $V is already installed with different contents at $VDIR; build a new version, or remove that directory"; fi
    fi
    if [ "$DRY" = 1 ]; then
        echo "would install bloodc $V at $TARGET (currently active: ${CUR:-none})"
        [ -n "$ASIDE" ] && echo "would move the unowned $LINK aside to $ASIDE"
        echo "would make $LINK point to $VDIR/bin/bloodc"
        exit 0
    fi

    mkdir -p "$LIBDIR" "$TARGET/bin" || die "cannot create $LIBDIR and $TARGET/bin"
    STG="$LIBDIR/.staging-$V.$$"
    TMPLINK="$LINK.tmp.$$"
    trap 'rm -rf "$STG" "$TMPLINK"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP

    if [ "$SAME" != 1 ]; then
        mkdir -p "$STG/bin" "$STG/share/doc/bloodc" || die "cannot stage in $LIBDIR"
        cp -p "$BIN" "$STG/bin/bloodc" || die "could not copy $BIN"
        cp -p "$ROOT/README.md" "$STG/share/doc/bloodc/README.md" || die "could not copy README.md"
        cp -p "$ROOT/LICENSE" "$STG/share/doc/bloodc/LICENSE" || die "could not copy LICENSE"
        : > "$STG/MANIFEST"
        for rel in bin/bloodc share/doc/bloodc/README.md share/doc/bloodc/LICENSE; do
            printf '%s %s\n' "$(sha "$STG/$rel")" "$rel" >> "$STG/MANIFEST"
        done
        mv "$STG" "$VDIR" || die "could not move the staged version into $VDIR"
    fi

    # The rollback record is written before the link changes, so an interrupted install leaves a record that a
    # rerun or a rollback corrects.
    if [ -n "$CUR" ] && [ "$CUR" != "$V" ]; then write_prev "$CUR"
    elif [ -z "$CUR" ]; then rm -f "$PREVFILE"; fi

    if [ -n "$ASIDE" ]; then mv "$LINK" "$ASIDE" || die "could not move $LINK aside"; echo "install: moved the unowned $LINK aside to $ASIDE" >&2; fi
    activate "$V"
    if ! reports_version "$LINK" "$V"; then
        if [ -n "$CUR" ]; then activate "$CUR"; fi
        die "the new link does not run version $V; the link was returned to ${CUR:-nothing}"
    fi
    echo "installed bloodc $V at $TARGET"
    echo "  active:  $LINK -> ../lib/bloodc/$V/bin/bloodc"
    if [ -n "$CUR" ] && [ "$CUR" != "$V" ]; then echo "  earlier: $CUR (rollback returns to it)"; fi
    case ":$PATH:" in *":$TARGET/bin:"*) ;; *) echo "add $TARGET/bin to PATH to use it" ;; esac
    exit 0
}

do_rollback() {
    [ -f "$PREVFILE" ] || die "nothing to roll back to: no earlier version is recorded at $PREVFILE"
    P=$(sed -n '1p' "$PREVFILE")
    valid_version "$P" || die "the rollback record is not valid: $PREVFILE"
    CUR=$(link_version)
    [ -n "$CUR" ] || die "$LINK is not a link made by bloodc's installer; not changed"
    [ "$P" != "$CUR" ] || die "the rollback record names the active version ($CUR); nothing to roll back to"
    PDIR="$LIBDIR/$P"
    [ -f "$PDIR/bin/bloodc" ] && [ -x "$PDIR/bin/bloodc" ] && manifest_ok "$PDIR" \
        || die "version $P is missing or changed; not rolled back"
    if [ "$DRY" = 1 ]; then echo "would make $LINK point to version $P (currently $CUR)"; exit 0; fi
    trap 'rm -f "$LINK.tmp.$$"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP
    write_prev "$CUR"
    activate "$P"
    echo "rolled back: active version is $P (was $CUR)"
    exit 0
}

do_uninstall() {
    CUR=$(link_version)
    if [ ! -d "$LIBDIR" ] && [ -z "$CUR" ] && [ ! -L "$LINK" ]; then echo "nothing installed at $TARGET"; exit 0; fi
    kept=0
    if [ -d "$LIBDIR" ]; then
        for vdir in "$LIBDIR"/*; do
            [ -d "$vdir" ] || continue
            if [ ! -f "$vdir/MANIFEST" ]; then echo "kept $vdir: it has no manifest, so bloodc does not own it"; kept=1; continue; fi
            while read -r want rel; do
                [ -n "$rel" ] || continue
                f="$vdir/$rel"
                if [ -f "$f" ] && [ "$(sha "$f")" = "$want" ]; then
                    if [ "$DRY" = 1 ]; then echo "would remove $f"; else rm -f "$f"; echo "removed $f"; fi
                elif [ -e "$f" ] || [ -L "$f" ]; then
                    echo "kept $f: it changed after installation"; kept=1
                fi
            done < "$vdir/MANIFEST"
            if [ "$DRY" != 1 ]; then
                # Remove only what is now empty, and the manifest only when every file it lists is gone.
                all_gone=1
                while read -r _ rel; do
                    [ -n "$rel" ] && [ -e "$vdir/$rel" ] && all_gone=0
                done < "$vdir/MANIFEST"
                if [ "$all_gone" = 1 ]; then rm -f "$vdir/MANIFEST"; fi
                for d in "$vdir/bin" "$vdir/share/doc/bloodc" "$vdir/share/doc" "$vdir/share" "$vdir"; do rmdir "$d" 2>/dev/null || true; done
            fi
        done
    fi
    if [ -n "$CUR" ]; then
        if [ -e "$LIBDIR/$CUR/bin/bloodc" ]; then
            echo "kept $LINK: version $CUR still has files, so the link stays"; kept=1
        elif [ "$DRY" = 1 ]; then echo "would remove $LINK"
        else rm -f "$LINK"; echo "removed $LINK"; fi
    fi
    if [ -f "$PREVFILE" ]; then
        P=$(sed -n '1p' "$PREVFILE")
        if [ ! -e "$LIBDIR/$P/bin/bloodc" ]; then
            if [ "$DRY" = 1 ]; then echo "would remove $PREVFILE"; else rm -f "$PREVFILE"; fi
        fi
    fi
    if [ "$DRY" != 1 ]; then rmdir "$LIBDIR" 2>/dev/null || true; fi
    if [ "$kept" = 1 ]; then echo "uninstall finished; some files were kept (see above)"; else echo "uninstall finished"; fi
    exit 0
}

do_status() {
    CUR=$(link_version)
    echo "active:  ${CUR:-none}"
    if [ -f "$PREVFILE" ]; then echo "earlier: $(sed -n '1p' "$PREVFILE")"; else echo "earlier: none"; fi
    if [ -z "$CUR" ] && [ -e "$LINK" ]; then echo "note: $LINK exists and was not made by bloodc's installer"; fi
    if [ -d "$LIBDIR" ]; then
        for vdir in "$LIBDIR"/*; do
            [ -d "$vdir" ] || continue
            v=$(basename "$vdir")
            if [ ! -f "$vdir/MANIFEST" ]; then state="no manifest"
            elif manifest_ok "$vdir"; then state="unchanged"
            else state="changed"; fi
            echo "version: $v ($state)"
        done
    fi
    exit 0
}

do_verify() {
    CUR=$(link_version)
    [ -n "$CUR" ] || die "no version is active at $LINK"
    manifest_ok "$LIBDIR/$CUR" || die "version $CUR changed since it was installed"
    reports_version "$LINK" "$CUR" || die "$LINK does not run version $CUR"
    echo "verified: bloodc $CUR at $LINK matches its manifest and runs"
    exit 0
}

case "$ACTION" in
    install) do_install ;;
    rollback) do_rollback ;;
    uninstall) do_uninstall ;;
    status) do_status ;;
    verify) do_verify ;;
esac
