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
