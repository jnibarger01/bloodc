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
| `lib/bloodc/V/share/doc/bloodc/` | `README.md` and `LICENSE` |
| `lib/bloodc/V/MANIFEST` | one line per file in `V`: `sha256 relpath` |
| `lib/bloodc/previous` | the version that was active before the last install or rollback |

Each version is in its own directory, so several can be installed at once. The link is relative, so a tree staged
with `--destdir` works after it is moved.

## What each action does

- **install** installs the compiler as the version it reports. The version is written in a staging directory and
  renamed into place only when complete. The earlier version is recorded in `previous`, then the link is pointed at
  the new version with one rename. Reinstalling the same build changes nothing. Installing a different build under
  a version that is already installed is refused, so a build is never replaced silently.
- **rollback** makes the recorded earlier version active again, with one rename. It records the version it left, so
  a second rollback returns. It refuses if the earlier version is missing or has changed since it was installed.
- **uninstall** removes each file that a manifest lists and whose checksum still matches. A file that has changed
  is kept and reported, and the link is kept if the version it points at still has files. Unrelated files in the
  prefix are never touched, and directories are removed only when they are empty.
- **status** prints the active version, the earlier version, and each installed version with whether its files match.
- **verify** checks the active version against its manifest and runs it. It exits non-zero if either fails.

## Safety

- The installer checks the compiler, the destination and the record before it changes anything. A refused install
  creates no directories.
- An existing `bin/bloodc` that bloodc did not make is refused. `--force` moves it to `bin/bloodc.replaced-<time>`,
  so its contents are kept.
- A signal (INT, TERM, HUP) during an install removes the staging directory and the temporary link, and leaves the
  link as it was. A version directory is never half written.
- Activation and rollback are single renames. An interrupted rollback, or one interrupted between writing the record
  and moving the link, leaves the link on a complete version. `status` shows the record, and a rerun corrects it.

## Limits

- Rollback is one step deep in each direction: it swaps the active version with the earlier one. Older versions stay
  on disk until they are removed by hand.
- Versions are not removed by an install. Remove an old version by deleting its directory under `lib/bloodc`, after
  `status` shows that it is not active.
- An interrupt between a rollback's two renames leaves the record naming the version that is now active. `status`
  shows this, and the next install or rollback corrects it.
- The installer does not install the C runtime or the system toolchain. The compiler calls `clang` for
  preprocessing, assembly and linking, so `clang` must be on `PATH` when bloodc runs. The reference toolchain is
  listed in `docs/COMPATIBILITY.md`.
- The installer is POSIX `sh`. The pinned CI image runs it under `dash`, and the container gate is the check for
  that.

## Tests

`tests/install_test.sh build/bloodc` runs 17 cases in temporary directories: a fresh install, reinstalling, an
upgrade, rollback in both directions, rollback that refuses a changed or missing version, an unowned `bin/bloodc`
with and without `--force`, uninstall that keeps changed files, `DESTDIR`, dry run, a relative prefix, a signal during
staging, `verify` after a change, and a binary without a version. It is part of `ci.sh`.
