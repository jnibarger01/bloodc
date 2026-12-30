# Installing bloodc

`tools/install.sh` installs bloodc for one user, under `~/.local`, with no root privileges. It never replaces a
system compiler. POSIX `sh`; it needs coreutils, `sed` and `sha256sum`.

Build the compiler first (see the README), then:

```sh
tools/install.sh install                       # build/bloodc -> ~/.local, active as ~/.local/bin/bloodc
tools/install.sh verify                        # check the active version against its manifest
tools/install.sh status                        # active, earlier and installed versions
tools/install.sh rollback                      # make the earlier version active again
tools/install.sh uninstall                     # remove bloodc's files; keep anything changed
```

Options (before the action): `--bin FILE` (the compiler, default `build/bloodc`), `--prefix DIR` (absolute, default
`$HOME/.local`), `--destdir DIR` (prepended to the prefix, for staging a package), `--force` (move an unowned
`bin/bloodc` aside), `--dry-run` (print what would change). `PREFIX` and `DESTDIR` may also be set in the
environment; the options take precedence.

Add `~/.local/bin` to `PATH` to run `bloodc` by name. The installer says so if it is missing.

## Layout

| Path under the prefix | What it is |
|---|---|
| `bin/bloodc` | a relative symlink to the active version, `../lib/bloodc/V/bin/bloodc` |
| `lib/bloodc/V/bin/bloodc` | the compiler, version `V` (the version it reports) |
| `lib/bloodc/V/share/doc/bloodc/` | `README.md`, `LICENSE`, `NOTICE`, `THIRD-PARTY-NOTICES.md` and, from a release archive, Blood's licences as `blood-*` |
| `lib/bloodc/V/MANIFEST` | one line per file in `V`: `sha256 relpath` |
| `lib/bloodc/previous` | the rollback record: `PREVIOUS CURRENT`, two versions (`-` means none) |

Each version is in its own directory, so several can be installed at once. The link is relative, so a tree staged
with `--destdir` works after it is moved.

## What each action does

- **install** installs the compiler as the version it reports. The version is written in a staging directory and
  renamed into place only when complete. Any unowned `bin/bloodc` is moved aside (with `--force`). The record is then
  written as `PREVIOUS CURRENT` (the version being replaced, then the new one), and the link is pointed at the new
  version with one rename. If the install stops before the link moves, the record and the link
  disagree, and the next rollback or install finishes the change. Reinstalling the same build changes nothing. Installing a different build under
  a version that is already installed is refused, so a build is never replaced silently.
- **rollback** makes the recorded earlier version active again. It writes the record as `PREVIOUS CURRENT` first (the
  version it leaves, then the one it moves to), then moves the link with one rename, so a second rollback returns. If an earlier rollback or install stopped after
  writing the record, the next rollback finishes that change, moving to the version the record names. It refuses if the earlier version is missing or has changed since it was installed.
- **uninstall** removes each file that a manifest lists and whose checksum still matches. A file that has changed
  is kept and reported, and the link is kept if the version it points at still has files. Unrelated files in the
  prefix are never touched, and directories are removed only when they are empty. A file bloodc did not install
  inside a version (for example `notes.txt`), a dangling entry in `lib/bloodc`, and an interrupted-install directory
  are each listed and kept, and the manifest of a version that keeps such a file is kept too. A record path that is a
  link or not a regular file is kept and reported. If a file cannot be removed, uninstall reports it, finishes what it
  can, and exits non-zero. A dry run changes nothing and reports the same things with the same exit status, with
  "would remove" for each file; it predicts a removal that would fail from the directory's permissions, so a failure
  with another cause (a read-only or immutable file system entry) shows only in the real run.
- **status** prints the active version, the earlier version, and each installed version with whether its files match.
  A link it cannot read is reported as unreadable, and a checksum that cannot be computed is reported as such, not as a change.
- **verify** checks the active version against its manifest and runs it. It exits non-zero if either fails, and says
  which of the three happened: an unreadable link, a checksum failure, or a changed version. A directory the installer
  must read that cannot be searched or listed (`lib`, `lib/bloodc`, a version directory or its `bin`, `share` or `doc`
  directories, or any directory on the way to the link) is reported as such, and nothing under it is removed or assumed
  absent. A version is a name of letters, digits and `._+-` that does not start with `.` or `-` and is not `previous`.

## Safety

- The installer checks the compiler and the destination before it changes anything. An install refused before staging
  creates no directories. A failure while copying the README or LICENSE can leave the library directories behind;
  they are empty, and uninstall removes them only when it can.
- If activation fails, or the new version does not run through the link, the installer puts back the earlier link
  and record, and moves a file it set aside back to `bin/bloodc`. A signal (INT, TERM, HUP) after the file is moved
  aside also puts it back. The earlier state is then in place.
- An existing `bin/bloodc` that bloodc did not make is refused. `--force` moves it to `bin/bloodc.replaced-<time>-<pid>/bloodc` (a new directory holds it, so nothing is replaced),
  so its contents are kept.
- A signal (INT, TERM, HUP) during an install puts back a file moved aside, and removes this run's staging directory
  and temporary names once this run has created them. A name created just before a signal arrives, and before the
  run records it, can be left behind; `status` and a rerun show the state. Before activation the link is unchanged.
  After it, the link names the new version. A version directory is never half written.
- Temporary names and the staging directory are removed only when this run created them. Manifest entries are
  limited to the files install writes; any other entry is kept and reported by uninstall.
- Uninstall and the checksum checks never follow a symbolic link: a version directory, or a directory on the path to
  a file, that is a link is kept and reported. A directory or non-link at the link's name is refused, so a new link is
  never moved into it. A record path that is not a regular file is refused before any change by install and rollback, and kept by
  uninstall.
- Activation and rollback are single renames of the link, so the link always names a complete version. The record
  is written with noclobber, and a planted file or symlink at its temporary name is not followed.

## Limits

- Rollback is one step deep in each direction: it swaps the active version with the earlier one. Older versions stay
  on disk until they are removed by hand.
- Versions are not removed by an install. Remove an old version by deleting its directory under `lib/bloodc`, after
  `status` shows that it is not active.
- If a changed file of the active version is kept, uninstall keeps the link too, and `verify` reports the change.
- If uninstall cannot read the link, it keeps the link and removes no version at all, because the link might point at
  one of them, and it exits non-zero. A version directory that cannot be searched is kept whole, and uninstall exits non-zero. A version directory with a file the manifest does not list keeps its manifest and reports that file.
- An interrupted install or rollback leaves the record and the link out of step. `status` reports the pending swap,
  and the next rollback completes it. A rerun of install completes an interrupted install.
- The installer does not install the C runtime or the system toolchain. The compiler calls `clang` for
  preprocessing, assembly and linking, so `clang` must be on `PATH` when bloodc runs. The reference toolchain is
  listed in `docs/COMPATIBILITY.md`.
- The installer is POSIX `sh` with GNU coreutils (`ln -T`, `mv -n`, `sha256sum`). It was tested under bash, the `/bin/sh` of the development machine; `dash` is not
  installed there, so its behaviour under `dash` is not verified.

## Tests

`tests/install_test.sh build/bloodc` runs 76 cases in temporary directories: a fresh install, reinstalling, an
upgrade, rollback in both directions, rollback that refuses a changed or missing version, an unowned `bin/bloodc`
with and without `--force` (including a directory planted at the aside name, and a failed move-aside that writes no
record), uninstall that keeps changed files and never follows a link, `DESTDIR`, dry run, a relative prefix, a signal during
staging, `verify` after a change, a binary without a version, an interrupted install completed by rollback, a failed
activation restored with and without `--force`, a link kept while a file of its version remains, a dry-run uninstall
compared with the real one over many damaged and permission-restricted states, a record path that is not a regular file, and a directory at the
link's name, and the round 16 cases: a dry run that predicts the link removal, an unexpected file that keeps its
manifest, dangling and staging entries reported, a failed removal exiting non-zero, a checksum failure not reported as
a change, a link whose version is `.` refused, an unreadable link reported by `verify`, and a failed activation that
leaves no temporary link. It is part of `ci.sh`. As root it runs itself again as `nobody` (with `setpriv`), because root ignores
the permissions many cases deny.
