# Future-development backlog

Non-blocking items from the final remediation review. None of them is a critical or high defect, a crash or hang, a
miscompilation, a loss of user files, or a broken install, rollback or uninstall guarantee, so none of them invalidates
a passing candidate. Each one is recorded here for a later release.

- **Installer under `dash`.** `tools/install.sh` is POSIX `sh`, but it was tested only under bash, because `dash` is
  not installed on the development machine. Its behaviour under `dash` is unverified. Owner: installer. Verify by
  running `tests/install_test.sh` under `dash` where it is available.
- **Installer needs GNU coreutils.** It uses `ln -T`, `mv -T`, `mv -n`, `stat -c` and `sha256sum`, so it does not run on
  BSD or macOS as written. Documented in docs/INSTALL.md. A portable variant would be a separate change.
- **Offsetof flexible-array index.** A flexible array (length 0) accepts any constant index up to 2^32 - 1, so
  `offsetof(struct Fam, d[1000000])` is accepted without checking the object's real size. This is C undefined behaviour
  for the index, not a crash, and it is not diagnosed. Owner: compiler (low).
- **Installer diagnostics (low, from Reviewer A, round 16).** A directory entry named `bin` or `share` that is a
  symbolic link is kept, but reported as "a directory on its path is a link" rather than "bloodc did not install it".
  A symlinked `MANIFEST` is followed by the checksum check and reported as "changed"; nothing is removed. A manifest
  line with a checksum and no path is skipped silently by uninstall. A plain file at the link's name is ignored by
  uninstall (status does report it). None of these removes a file it does not own.
- **Dry-run prediction of `previous` (low, Reviewer B).** `uninstall --dry-run` does not print "would remove" for
  `lib/bloodc/previous`, although the real run removes it. Cause: the record check runs after the bin paths it tests
  still exist during a dry run.
- **Install checksum wording for a version's binary (low, Reviewer B).** Install now distinguishes a checksum failure
  from different contents when the manifest is read; a binary that cannot be checksummed during the compare reports
  the checksum error, and the wording of the first check is unchanged. Refusing is still safe.
- **Missing `bin/bloodc` wording (low, Reviewer B).** `verify` and `status` report a version whose binary is missing as
  "changed". The wording is misleading; nothing is removed.
- **Uninstall and the record path (low, Reviewer B).** Uninstall does not refuse a `previous` record path that is a
  link or not a regular file, so it removes the link and not its target. The target is kept. Install and rollback
  refuse this case.
- **Symlinked `bin/` for the installer (low, Reviewer B, not decided).** A symlinked `TARGET/bin` is not refused. This may
  be intended for some setups; the decision is open.
