#!/bin/sh
# Installs bloodc into its own versioned directory and makes it active with a symlink. Rollback re-points the link.
# POSIX sh with GNU coreutils (ln -T, mv -n, sha256sum) and sed.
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
#   lib/bloodc/V/share/doc/bloodc/      README.md, LICENSE and the other licence notices the source has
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
# Set once this run creates the object, so cleanup removes only what it made.
ASIDE=""; ASIDE_DIR=""; STG=""; STG_MADE=0; LTMP_MADE=0; PTMP_MADE=0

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

sha() { h=$(sha256sum "$1") || return 1; printf '%s\n' "${h%% *}"; }
version_of() { "$1" --version 2>/dev/null | sed -n 's/^bloodc \([^ ]*\).*/\1/p' | head -n 1; }
# "previous" is the record's file name and "-" means "no version" in it, so neither names a version.
valid_version() { case "$1" in ""|.*|-*|previous|*/*|*[!A-Za-z0-9._+-]*) return 1 ;; esac; return 0; }

# The version the link points at, or nothing when the link is absent or was not made by this installer.
# True when a directory on the way to the link exists but cannot be searched, so the link cannot be seen.
# Each directory from the root down is checked before the next, so a directory the walk cannot enter is caught.
link_unreadable() {
    _rest=$(dirname "$LINK"); _p=""
    while [ -n "$_rest" ]; do
        case "$_rest" in
            */*) _c=${_rest%%/*}; _rest=${_rest#*/} ;;
            *) _c=$_rest; _rest="" ;;
        esac
        [ -n "$_c" ] || continue
        _p="$_p/$_c"
        [ -d "$_p" ] || return 1
        [ -x "$_p" ] || return 0
    done
    return 1
}

link_version() {
    if link_unreadable; then echo "?"; return 0; fi
    [ -L "$LINK" ] || return 0
    t=$(readlink "$LINK") || { echo "?"; return 0; }
    v=$(printf '%s\n' "$t" | sed -n 's|^\.\./lib/bloodc/\([^/][^/]*\)/bin/bloodc$|\1|p')
    # A target whose version is not a valid name ("." or "..") is not a link this installer made.
    if valid_version "$v"; then printf '%s\n' "$v"; fi
    return 0
}

# Copies $1 to the new file $2 without following a link or replacing a name that exists, keeping the mode.
copy_new() {
    (set -C; cat "$1" > "$2") 2>/dev/null || return 1
    chmod "$(stat -c %a "$1")" "$2"
}

# True when something is at PATH, even a dangling symbolic link.
present() { [ -e "$1" ] || [ -L "$1" ]; }

# True when the version directory $1, and every directory and the entry $2 on the way to it, is not a symbolic link.
# Removal and checksums use this, so a planted link never sends them outside the version directory.
plain_rel() {
    [ -d "$1" ] && [ ! -L "$1" ] || return 1
    _p=$1; _r=$2
    while :; do
        case "$_r" in
            */*) _s=${_r%%/*}; _r=${_r#*/} ;;
            *) _s=$_r; _r="" ;;
        esac
        _p="$_p/$_s"
        [ ! -L "$_p" ] || return 1
        [ -n "$_r" ] || break
    done
    return 0
}

# True when the library directory, or the one holding it, exists but cannot be searched or listed. Everything under
# it is then hidden, so nothing there is assumed absent.
lib_blind() {
    if [ -d "$TARGET/lib" ] && [ ! -x "$TARGET/lib" ]; then return 0; fi
    [ -d "$LIBDIR" ] && { [ ! -x "$LIBDIR" ] || [ ! -r "$LIBDIR" ]; }
}

# True when a directory of version $1 that the installer reads exists but cannot be searched.
unsearchable_version() {
    for _d in "$1" "$1/bin" "$1/share" "$1/share/doc" "$1/share/doc/bloodc"; do
        if [ -e "$_d" ] && { [ ! -x "$_d" ] || { [ -d "$_d" ] && [ ! -r "$_d" ]; }; }; then return 0; fi
    done
    return 1
}

# True when every file a version's manifest lists is present and unchanged.
manifest_ok() {
    MANIFEST_ERR=changed
    if lib_blind || unsearchable_version "$1"; then MANIFEST_ERR=unreadable; return 1; fi
    if [ -e "$1/MANIFEST" ] && [ ! -r "$1/MANIFEST" ]; then MANIFEST_ERR=unreadable; return 1; fi
    [ -d "$1" ] && [ ! -L "$1" ] && [ -f "$1/MANIFEST" ] || return 1
    s1=0; s2=0; s3=0
    while read -r want rel || [ -n "$want" ]; do
        # Every line is "<64 hex digits> <known path>"; anything else, including a blank line, is refused.
        case "$want" in *[!0-9a-f]*) return 1 ;; esac
        [ "${#want}" -eq 64 ] && [ -n "$rel" ] || return 1
        known_rel "$rel" && plain_rel "$1" "$rel" || return 1
        [ -f "$1/$rel" ] && [ ! -L "$1/$rel" ] || return 1
        h=$(sha "$1/$rel") || { MANIFEST_ERR=checksum; return 1; }
        [ "$h" = "$want" ] || return 1
        case "$rel" in
            bin/bloodc) s1=1 ;;
            share/doc/bloodc/README.md) s2=1 ;;
            share/doc/bloodc/LICENSE) s3=1 ;;
        esac
    done < "$1/MANIFEST"
    # A manifest that omits one of the three files cannot vouch for the version.
    [ "$s1$s2$s3" = 111 ] || return 1
    return 0
}

# The record path must be a regular file or absent: install and rollback write it, and restore cannot put back
# anything else that was there.
check_record_path() {
    if [ -L "$PREVFILE" ] || { [ -e "$PREVFILE" ] && [ ! -f "$PREVFILE" ]; }; then
        die "$PREVFILE is not a regular file; move it away and run again"
    fi
}

# The rollback record is one line, "PREVIOUS CURRENT", where CURRENT is the version the record was written for
# and PREVIOUS is the one to return to. "-" means none. read_rec sets REC_P and REC_C.
read_rec() {
    REC_P=-; REC_C=-
    if [ -f "$PREVFILE" ]; then read -r REC_P REC_C < "$PREVFILE" || true; fi
    [ -n "$REC_P" ] || REC_P=-
    [ -n "$REC_C" ] || REC_C=-
    # A field that is neither "-" nor a version name is not trusted: it reads as "-".
    [ "$REC_P" = "-" ] || valid_version "$REC_P" || REC_P=-
    [ "$REC_C" = "-" ] || valid_version "$REC_C" || REC_C=-
}

# Writes the record atomically. noclobber makes the write fail, and touch nothing, if the temporary name is taken.
write_rec() {
    tmp="$PREVFILE.tmp.$$"
    if ! (set -C; printf '%s %s\n' "$1" "$2" > "$tmp") 2>/dev/null; then die "could not write $PREVFILE: $tmp is taken"; fi
    PTMP_MADE=1
    if mv -fT "$tmp" "$PREVFILE"; then PTMP_MADE=0; else die "could not write $PREVFILE"; fi
}

# Only the manifest entries that install writes are ever touched.
# True when the manifest $2 lists the path $1.
listed_rel() {
    while read -r _ r || [ -n "$r" ]; do [ "$r" = "$1" ] && return 0; done < "$2"
    return 1
}

# Licence notices, as INSTALLED-NAME:SOURCE-PATH. They are installed when the source has them: a release archive
# carries Blood's, under third-party/blood, because the compiler contains Blood's runtime and standard library.
NOTICES="NOTICE:NOTICE THIRD-PARTY-NOTICES.md:THIRD-PARTY-NOTICES.md blood-LICENSE:third-party/blood/LICENSE
 blood-THIRD-PARTY-NOTICES.md:third-party/blood/THIRD-PARTY-NOTICES.md
 blood-UNICODE-LICENSE.txt:third-party/blood/UNICODE-LICENSE.txt"
# Every path install can write, relative to the version directory.
FILES="bin/bloodc share/doc/bloodc/README.md share/doc/bloodc/LICENSE"
for n in $NOTICES; do FILES="$FILES share/doc/bloodc/${n%%:*}"; done

known_rel() {
    for k in $FILES; do [ "$1" = "$k" ] && return 0; done
    return 1
}

# Runs on every exit: removes only what this run created, and puts back a moved-aside file.
cleanup() {
    put_back_aside
    if [ "$STG_MADE" = 1 ]; then rm -rf "$STG"; fi
    if [ "$LTMP_MADE" = 1 ]; then rm -f "$LINK.tmp.$$"; fi
    if [ "$PTMP_MADE" = 1 ]; then rm -f "$PREVFILE.tmp.$$"; fi
    return 0
}

# Points the link at version $1 with one rename. Returns non-zero, and leaves the link as it was, on failure.
activate() {
    tmp="$LINK.tmp.$$"
    # A directory, or a file that is not a link, at the link's name is refused: mv would move the new link into it.
    if [ -e "$LINK" ] && [ ! -L "$LINK" ]; then return 1; fi
    # ln -s would write into a directory, or follow a link, at the temporary name, so an occupied name is refused.
    if present "$tmp"; then return 1; fi
    # ln does not replace a name that exists, so a file of the user's at that name is never touched.
    if ! ln -s -T "../lib/bloodc/$1/bin/bloodc" "$tmp" 2>/dev/null; then return 1; fi
    LTMP_MADE=1
    if mv -fT "$tmp" "$LINK"; then LTMP_MADE=0; return 0; fi
    if rm -f "$tmp"; then LTMP_MADE=0; fi
    return 1
}

# Puts back a file that install moved aside, if the link is not in place. Used on every exit.
put_back_aside() {
    if [ -n "$ASIDE" ] && [ ! -e "$LINK" ] && [ ! -L "$LINK" ] && { [ -e "$ASIDE" ] || [ -L "$ASIDE" ]; }; then
        if mv -n "$ASIDE" "$LINK" 2>/dev/null; then rmdir "$ASIDE_DIR" 2>/dev/null || true
        else echo "install: the unowned file is still at $ASIDE" >&2; fi
    fi
}

# The checksum the manifest of version $1 lists for the path $2; fails when it lists none.
manifest_hash() {
    while read -r w r || [ -n "$w$r" ]; do
        if [ "$r" = "$2" ]; then printf '%s\n' "$w"; return 0; fi
    done < "$1/MANIFEST"
    return 1
}

# True when uninstall would remove the file $2 of version directory $1: it is one install writes, the manifest lists
# it, it is plain, and its checksum still matches.
removable() {
    known_rel "$2" && [ -f "$1/MANIFEST" ] && [ -r "$1/MANIFEST" ] || return 1
    h=$(manifest_hash "$1" "$2") || return 1
    [ -n "$h" ] && plain_rel "$1" "$2" && [ -f "$1/$2" ] && [ ! -L "$1/$2" ] && [ "$(sha "$1/$2" 2>/dev/null)" = "$h" ]
}

# True when the file $2 of version directory $1 is not there after this run. A dry run predicts the removal.
gone() {
    present "$1/$2" || return 0
    [ "$DRY" = 1 ] && removable "$1" "$2" && [ -w "$(dirname "$1/$2")" ]
}

# True when the binary of version $1 is not there after this run.
bin_gone() {
    if unsearchable_version "$LIBDIR/$1"; then return 1; fi
    gone "$LIBDIR/$1" bin/bloodc
}

# True when a file of version directory $1 is still there after uninstall.
version_left() {
    if [ -L "$1" ] || unsearchable_version "$1"; then return 0; fi
    [ -d "$1" ] || return 1
    for k in $FILES; do
        gone "$1" "$k" || return 0
    done
    # A file bloodc did not install is still a file of the version, so the link stays.
    [ -z "$(unexpected_in "$1")" ] || return 0
    return 1
}

# Removes $1, or in a dry run says that it would. A file that cannot be removed is kept, reported, and fails the run;
# a dry run predicts that from the directory's permissions.
take() {
    if [ "$DRY" = 1 ]; then
        if [ -w "$(dirname "$1")" ]; then echo "would remove $1"; return 0; fi
    elif rm -f "$1" 2>/dev/null; then echo "removed $1"; return 0
    fi
    echo "kept $1: could not remove it"; kept=1; failed=1
}

# Paths under the version directory $1 that bloodc does not install. Prints nothing when there are none.
unexpected_in() {
    find "$1" -mindepth 1 2>/dev/null | while IFS= read -r p; do
        case "${p#"$1"/}" in
            MANIFEST|bin|share|share/doc|share/doc/bloodc) ;;
            *) known_rel "${p#"$1"/}" || printf '%s\n' "$p" ;;
        esac
    done
}

# True when FILE runs and reports version VERSION.
reports_version() { [ "$(version_of "$1")" = "$2" ]; }

# Puts back what was there before this install: the earlier link and record, or no link, and the moved-aside file.
# The link is removed only when it is the one this install made.
RESTORE_OK=1
restore_earlier() {
    if [ -n "$CUR" ]; then
        if [ "$(link_version)" != "$CUR" ]; then
            activate "$CUR" || { RESTORE_OK=0; echo "install: could not restore the link to $CUR" >&2; }
        fi
    else
        lv=$(link_version)
        if [ "$lv" = "$V" ]; then rm -f "$LINK" || RESTORE_OK=0
        elif [ "$lv" = "?" ]; then RESTORE_OK=0; echo "install: could not read $LINK; if it points to version $V, remove it by hand" >&2
        fi
    fi
    if [ "$HAD_REC" = 1 ]; then write_rec "$OLD_P" "$OLD_C"; else rm -f "$PREVFILE"; fi
    put_back_aside
}

restored_die() {
    if [ "$RESTORE_OK" = 1 ]; then die "$1; the earlier state was restored"; fi
    die "$1; the earlier state could not be fully restored (see above)"
}

do_install() {
    [ -f "$BIN" ] && [ -x "$BIN" ] || die "no executable compiler at $BIN (build it with: blood build -o build/bloodc)"
    V=$(version_of "$BIN")
    valid_version "$V" || die "cannot read a version from $BIN (its --version output must start with 'bloodc VERSION')"
    VDIR="$LIBDIR/$V"
    CUR=$(link_version); [ "$CUR" != "?" ] || die "could not read $LINK; check it by hand, then try again"
    if [ -d "$LINK" ]; then die "$LINK is a directory, or a link to one; not changed"; fi
    if lib_blind; then die "$LIBDIR cannot be searched or listed (nothing was changed)"; fi
    read_rec
    OLD_P=$REC_P; OLD_C=$REC_C
    check_record_path
    HAD_REC=0; if [ -f "$PREVFILE" ]; then HAD_REC=1; fi
    if [ -n "$CUR" ]; then FROM=$CUR; else FROM=-; fi
    if [ -e "$LINK" ] || [ -L "$LINK" ]; then
        if [ -z "$CUR" ]; then
            [ "$FORCE" = 1 ] || die "$LINK exists and bloodc did not install it; use --force to move it aside"
            ASIDE_DIR="$LINK.replaced-$(date +%Y%m%d%H%M%S)-$$"; ASIDE="$ASIDE_DIR/bloodc"
        fi
    fi
    SAME=0
    if present "$VDIR"; then
        if manifest_ok "$VDIR"; then
            b=$(sha "$VDIR/bin/bloodc") || die "could not checksum $VDIR/bin/bloodc (nothing was changed)"
            n=$(sha "$BIN") || die "could not checksum $BIN (nothing was changed)"
            if [ "$b" = "$n" ]; then SAME=1
            else die "version $V is already installed with different contents at $VDIR; build a new version, or remove that directory"; fi
        elif [ "$MANIFEST_ERR" = unreadable ]; then die "could not read the files of version $V at $VDIR (nothing was changed)"
        elif [ "$MANIFEST_ERR" = checksum ]; then die "could not checksum the files of version $V at $VDIR (nothing was changed)"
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
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP

    if [ "$SAME" != 1 ]; then
        # mkdir without -p fails if the name exists, so a directory of the user's is never used or removed.
        mkdir "$STG" || die "cannot stage in $LIBDIR: $STG is taken"
        STG_MADE=1
        mkdir "$STG/bin" && mkdir -p "$STG/share/doc/bloodc" || die "cannot stage in $LIBDIR"
        copy_new "$BIN" "$STG/bin/bloodc" || die "could not copy $BIN"
        copy_new "$ROOT/README.md" "$STG/share/doc/bloodc/README.md" || die "could not copy README.md"
        copy_new "$ROOT/LICENSE" "$STG/share/doc/bloodc/LICENSE" || die "could not copy LICENSE"
        for n in $NOTICES; do
            [ -f "$ROOT/${n#*:}" ] || continue
            copy_new "$ROOT/${n#*:}" "$STG/share/doc/bloodc/${n%%:*}" || die "could not copy ${n#*:}"
        done
        : > "$STG/MANIFEST"
        for rel in $FILES; do
            [ -f "$STG/$rel" ] || continue
            h=$(sha "$STG/$rel") || die "could not checksum $rel"
            printf '%s %s\n' "$h" "$rel" >> "$STG/MANIFEST"
        done
        if present "$VDIR"; then die "$VDIR already exists"; fi
        mv -T "$STG" "$VDIR" || die "could not move the staged version into $VDIR"
        STG_MADE=0
    fi

    if [ -n "$ASIDE" ]; then
        # A fresh directory is made with mkdir, which fails if the name exists. The link is hard-linked to the aside
        # name, which must not exist, and only then is the original removed. A directory that is not a link is refused.
        mkdir "$ASIDE_DIR" || die "could not move $LINK aside: $ASIDE_DIR is taken"
        if present "$ASIDE" || ! ln -T "$LINK" "$ASIDE" 2>/dev/null; then rmdir "$ASIDE_DIR" 2>/dev/null; die "could not move $LINK aside"; fi
        if [ -d "$ASIDE" ]; then rm -f "$ASIDE"; rmdir "$ASIDE_DIR" 2>/dev/null; die "could not move $LINK aside: $ASIDE is a directory, so $LINK was left in place"; fi
        if ! rm -f "$LINK"; then rm -f "$ASIDE"; rmdir "$ASIDE_DIR" 2>/dev/null; die "could not move $LINK aside"; fi
        echo "install: moved the unowned $LINK aside to $ASIDE" >&2
    fi

    # The record names the version being replaced, and is written after the move-aside and before the link moves.
    # If an install is interrupted before the link moves, the record is out of step with the link, and rollback finishes
    # the swap or a rerun of install does.
    if [ -n "$CUR" ] && [ "$CUR" != "$V" ]; then write_rec "$FROM" "$V"
    elif [ -z "$CUR" ] && [ "$HAD_REC" = 1 ]; then write_rec - "$V"; fi

    if ! activate "$V"; then
        restore_earlier
        restored_die "could not point $LINK at version $V"
    fi
    if ! reports_version "$LINK" "$V"; then
        restore_earlier
        restored_die "the new link does not run version $V"
    fi
    echo "installed bloodc $V at $TARGET"
    echo "  active:  $LINK -> ../lib/bloodc/$V/bin/bloodc"
    if [ -n "$CUR" ] && [ "$CUR" != "$V" ]; then echo "  earlier: $CUR (rollback returns to it)"; fi
    case ":$PATH:" in *":$TARGET/bin:"*) ;; *) echo "add $TARGET/bin to PATH to use it" ;; esac
    exit 0
}

do_rollback() {
    check_record_path
    CUR=$(link_version); [ "$CUR" != "?" ] || die "could not read $LINK; check it by hand, then try again"
    [ -n "$CUR" ] || die "$LINK is not a link made by bloodc's installer; not changed"
    read_rec
    if [ "$REC_C" = "$CUR" ] && [ "$REC_P" != "-" ] && [ "$REC_P" != "$CUR" ]; then
        P=$REC_P
    elif [ "$REC_P" = "$CUR" ] && [ "$REC_C" != "-" ] && [ "$REC_C" != "$CUR" ]; then
        # An earlier rollback or install stopped after the record was written and before the link moved: finish it.
        P=$REC_C
    else
        die "nothing to roll back to: the record ($REC_P -> $REC_C) does not describe the active version ($CUR); run install again"
    fi
    PDIR="$LIBDIR/$P"
    if lib_blind || unsearchable_version "$PDIR"; then die "could not read version $P (nothing was changed)"; fi
    [ -f "$PDIR/bin/bloodc" ] && [ -x "$PDIR/bin/bloodc" ] || die "version $P is missing; not rolled back"
    if ! manifest_ok "$PDIR"; then
        if [ "$MANIFEST_ERR" = unreadable ]; then die "could not read version $P (nothing was changed)"; fi
        if [ "$MANIFEST_ERR" = checksum ]; then die "could not checksum version $P (nothing was changed)"; fi
        die "version $P changed since it was installed; not rolled back"
    fi
    if [ "$DRY" = 1 ]; then echo "would make $LINK point to version $P (currently $CUR)"; exit 0; fi
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP
    write_rec "$CUR" "$P"
    if ! activate "$P"; then
        write_rec "$REC_P" "$REC_C"
        die "could not point $LINK at version $P; the record was restored"
    fi
    if ! reports_version "$LINK" "$P"; then
        if activate "$CUR"; then write_rec "$REC_P" "$REC_C"; die "$LINK does not run version $P; it was put back to $CUR"; fi
        die "$LINK does not run version $P, and could not be put back to $CUR"
    fi
    echo "rolled back: active version is $P (was $CUR)"
    exit 0
}

do_uninstall() {
    CUR=$(link_version)
    UNREAD=0
    if [ "$CUR" = "?" ]; then echo "kept $LINK: could not read it, so bloodc does not know what it points to"; UNREAD=1; CUR=""; fi
    LIBBLIND=0
    if lib_blind; then LIBBLIND=1; fi
    if [ ! -d "$LIBDIR" ] && [ -z "$CUR" ] && [ ! -L "$LINK" ] && [ "$UNREAD" = 0 ] && [ "$LIBBLIND" = 0 ]; then
        echo "nothing installed at $TARGET"; exit 0
    fi
    kept=$UNREAD
    failed=0
    # A library that cannot be searched or listed hides every version and the link's version: nothing is removed.
    if [ "$LIBBLIND" = 1 ]; then
        kept=1; failed=1; echo "kept $LIBDIR: it cannot be searched or listed, so no version or link is removed"
    fi
    # While the link cannot be read, no version may be removed: the link might point at one of them.
    if [ -d "$LIBDIR" ] && [ "$UNREAD" = 0 ] && [ "$LIBBLIND" = 0 ]; then
        for vdir in "$LIBDIR"/* "$LIBDIR"/.[!.]* "$LIBDIR"/..?*; do
            present "$vdir" || continue
            b=${vdir#"$LIBDIR"/}
            if [ "$b" = previous ]; then continue; fi
            if [ ! -d "$vdir" ] || [ -L "$vdir" ]; then echo "kept $vdir: it is not a version directory, so bloodc does not own it"; kept=1; continue; fi
            case "$b" in .staging-*) echo "kept $vdir: an interrupted install left it; remove it by hand"; kept=1; continue ;; esac
            if unsearchable_version "$vdir"; then echo "kept $vdir: it cannot be searched, so bloodc cannot check it"; kept=1; failed=1; continue; fi
            if [ ! -f "$vdir/MANIFEST" ]; then echo "kept $vdir: it has no manifest, so bloodc does not own it"; kept=1; continue; fi
            if [ ! -r "$vdir/MANIFEST" ]; then echo "kept $vdir: its manifest cannot be read, so bloodc cannot check it"; kept=1; failed=1; continue; fi
            while read -r want rel || [ -n "$want" ]; do
                [ -n "$rel" ] || continue
                if ! known_rel "$rel"; then echo "kept: unexpected manifest entry '$rel' in $vdir"; kept=1; continue; fi
                f="${vdir:?}/$rel"
                if ! plain_rel "$vdir" "$rel"; then echo "kept $f: a directory on its path is a link"; kept=1; continue; fi
                if [ -f "$f" ] && [ ! -L "$f" ]; then
                    if ! h=$(sha "$f" 2>/dev/null); then echo "kept $f: could not checksum it"; kept=1; failed=1; continue; fi
                    if [ "$h" != "$want" ]; then echo "kept $f: it changed after installation"; kept=1; continue; fi
                    take "$f"
                elif present "$f"; then
                    echo "kept $f: it changed after installation"; kept=1
                fi
            done < "$vdir/MANIFEST"
            # The manifest goes only when every file it lists is gone, and no file bloodc did not install is left.
            all_gone=1
            while read -r _ rel || [ -n "$rel" ]; do
                if [ -n "$rel" ] && ! gone "${vdir:?}" "$rel"; then all_gone=0; fi
            done < "$vdir/MANIFEST"
            unexp=$(unexpected_in "$vdir")
            if [ -n "$unexp" ]; then
                if [ "$DRY" = 1 ]; then verb="would keep"; else verb="kept"; fi
                printf '%s\n' "$unexp" | while IFS= read -r p; do echo "$verb $p: bloodc did not install it"; done
                kept=1; all_gone=0
            fi
            for k in $FILES; do
                if present "${vdir:?}/$k" && ! listed_rel "$k" "$vdir/MANIFEST"; then
                    all_gone=0; kept=1; echo "kept $vdir/$k: it is not in the manifest"
                fi
            done
            if [ "$all_gone" = 1 ]; then
                if [ "$DRY" = 1 ]; then [ -w "$vdir" ] || { echo "kept $vdir/MANIFEST: could not remove it"; kept=1; failed=1; }
                elif ! rm -f "${vdir:?}/MANIFEST" 2>/dev/null; then echo "kept $vdir/MANIFEST: could not remove it"; kept=1; failed=1
                fi
            fi
            if [ "$DRY" != 1 ]; then
                for d in bin share/doc/bloodc share/doc share; do
                    if plain_rel "$vdir" "$d"; then rmdir "${vdir:?}/${d:?}" 2>/dev/null || true; fi
                done
                rmdir "${vdir:?}" 2>/dev/null || true
            fi
        done
    fi
    if [ -n "$CUR" ]; then
        if [ "$LIBBLIND" = 1 ]; then echo "kept $LINK: its version cannot be checked"; kept=1
        elif version_left "${LIBDIR:?}/$CUR"; then echo "kept $LINK: version $CUR still has files, so the link stays"; kept=1
        else take "$LINK"
        fi
    fi
    # The record stays whenever the versions it names do: all of them, while the link or the library cannot be read.
    if [ "$LIBBLIND" = 0 ] && [ "$UNREAD" = 0 ] && present "$PREVFILE"; then
        if [ -L "$PREVFILE" ] || [ ! -f "$PREVFILE" ]; then echo "kept $PREVFILE: it is not a regular file, so bloodc does not own it"; kept=1
        else
            read_rec
            if { [ "$REC_P" = "-" ] || bin_gone "$REC_P"; } && { [ "$REC_C" = "-" ] || bin_gone "$REC_C"; }; then take "$PREVFILE"; fi
        fi
    fi
    if [ "$DRY" != 1 ]; then rmdir "${LIBDIR:?}" 2>/dev/null || true; fi
    if [ "$failed" = 1 ] || [ "$UNREAD" = 1 ]; then echo "uninstall could not finish: some files could not be removed or checked (see above)"; exit 1; fi
    if [ "$kept" = 1 ]; then echo "uninstall finished; some files were kept (see above)"; else echo "uninstall finished"; fi
    exit 0
}

do_status() {
    CUR=$(link_version)
    UNREADABLE=0
    if [ "$CUR" = "?" ]; then echo "active:  unreadable link at $LINK (not changed)"; UNREADABLE=1; CUR=""
    else echo "active:  ${CUR:-none}"; fi
    read_rec
    if [ "$UNREADABLE" = 1 ]; then echo "earlier: unknown"
    elif [ "$REC_C" = "${CUR:--}" ] && [ "$REC_P" != "-" ]; then echo "earlier: $REC_P"
    elif [ -n "$CUR" ] && [ "$REC_P" = "$CUR" ] && [ "$REC_C" != "-" ]; then echo "earlier: $CUR (an interrupted swap to $REC_C is pending; rollback completes it)"
    else echo "earlier: none"; fi
    if [ -z "$CUR" ] && [ "$UNREADABLE" = 0 ] && present "$LINK"; then echo "note: $LINK exists and was not made by bloodc's installer"; fi
    if lib_blind; then echo "versions: $LIBDIR cannot be searched or listed"; fi
    if [ -d "$LIBDIR" ]; then
        for vdir in "$LIBDIR"/* "$LIBDIR"/.[!.]* "$LIBDIR"/..?*; do
            present "$vdir" || continue
            v=$(basename "$vdir")
            if [ "$v" = previous ]; then continue; fi
            if [ ! -d "$vdir" ] || [ -L "$vdir" ]; then echo "entry: $v (not a version directory)"; continue; fi
            case "$v" in .staging-*) echo "entry: $v (an interrupted install; remove it by hand)"; continue ;; esac
            if unsearchable_version "$vdir"; then state="cannot search"
            elif [ ! -f "$vdir/MANIFEST" ]; then state="no manifest"
            elif manifest_ok "$vdir"; then state="unchanged"
            elif [ "$MANIFEST_ERR" = unreadable ]; then state="cannot read"
            elif [ "$MANIFEST_ERR" = checksum ]; then state="could not checksum"
            else state="changed"; fi
            echo "version: $v ($state)"
        done
    fi
    exit 0
}

do_verify() {
    CUR=$(link_version)
    [ "$CUR" != "?" ] || die "could not read $LINK; check it by hand (nothing was verified)"
    [ -n "$CUR" ] || die "no version is active at $LINK"
    if ! manifest_ok "$LIBDIR/$CUR"; then
        if [ "$MANIFEST_ERR" = unreadable ]; then die "could not read the files of version $CUR (nothing was changed)"; fi
        if [ "$MANIFEST_ERR" = checksum ]; then die "could not checksum the files of version $CUR (nothing was changed)"; fi
        die "version $CUR changed since it was installed"
    fi
    reports_version "$LINK" "$CUR" || die "$LINK does not run version $CUR"
    echo "verified: bloodc $CUR at $LINK matches its manifest and runs"
    exit 0
}

if [ -L "$TARGET/lib" ] || [ -L "$LIBDIR" ]; then die "$TARGET/lib or $LIBDIR is a link; refused"; fi

case "$ACTION" in
    install) do_install ;;
    rollback) do_rollback ;;
    uninstall) do_uninstall ;;
    status) do_status ;;
    verify) do_verify ;;
esac
