# Installing bloodc

`tools/install.sh` installs, upgrades, rolls back and removes the compiler. It is POSIX `sh` and needs only
coreutils and `sha256sum`. The default prefix is `$HOME/.local`, which needs no root.

Build the compiler first (see the README), then:

```sh
tools/install.sh install                     # installs build/bloodc to ~/.local/bin/bloodc
tools/install.sh --prefix /opt/bloodc install
tools/install.sh --bin dist/bloodc --prefix "$HOME/tools/bloodc" install
```

## What it writes

| Path under `$PREFIX` | Contents |
|---|---|
| `bin/bloodc` | the compiler |
| `share/doc/bloodc/README.md`, `share/doc/bloodc/LICENSE` | documentation |
| `share/bloodc/MANIFEST` | one line per file the installer wrote: `sha256 version relpath` |
| `share/bloodc/previous/` | the files the last upgrade replaced, for `rollback` |

Paths may contain spaces: the manifest records the path last on each line.

## Actions

- `install`: installs the file, or upgrades an earlier install. The replaced files are kept in `previous/`.
- `rollback`: restores the files that the last upgrade replaced. It is one level deep by design: each
  upgrade replaces the previous backup.
- `uninstall`: removes the files listed in the manifest, and only those whose checksum still matches. A file
  that was changed after installation is kept and reported. Unrelated files in the prefix are never touched.
- `status`: prints the installed version and the manifest.

## Options

- `--bin FILE`: the compiler to install (default `build/bloodc`).
- `--prefix DIR`: the install prefix, an absolute path (default `$HOME/.local`).
- `--destdir DIR`: prepended to the prefix, so the files go to `DESTDIR$PREFIX/...`. The manifest records paths
  relative to the prefix, so it is the same with or without `DESTDIR`. Nothing is written outside `DESTDIR`.
- `--force`: allows the install to replace files that exist but are not in the manifest. Without it, such a
  file is a conflict, and the install stops before changing anything.
- `--dry-run`: prints what would change.

## Safety

- The target must be writable, and no unowned file may be in the way, before anything is changed.
- New files are staged next to their destinations and renamed into place. The manifest is written last, so it
  only describes files that are fully in place.
- A failed install puts back what it changed before exiting. It touches only the files it has already renamed
  into place.
- Without `--force`, the install replaces only files the manifest lists. With `--force`, it also replaces files
  that bloodc did not install, after backing them up; `rollback` restores them. Links and directories are never
  replaced.
- `uninstall` removes only manifest files whose checksum still matches.

## Verifying an installation

```sh
tools/install.sh --prefix "$P" status
"$P/bin/bloodc" --version
```

`tests/install_test.sh build/bloodc` runs the installer's test cases in temporary directories: fresh install,
reinstall, conflict, `--force`, upgrade and byte-exact rollback, uninstall that keeps modified files, a failed
mid-copy install that rolls back, `DESTDIR`, dry run, a missing compiler, relative and unwritable prefixes, and
uninstall without a manifest. It is part of `ci.sh`.

## Limits

- Rollback restores only the last upgrade. Earlier versions are not kept.
- The installer does not install the C runtime or the system toolchain. The compiler calls `clang` for
  preprocessing, assembly and linking, so `clang` must be on `PATH` when bloodc runs. The installer warns when
  it is missing. The reference toolchain is listed in `docs/COMPATIBILITY.md`.
