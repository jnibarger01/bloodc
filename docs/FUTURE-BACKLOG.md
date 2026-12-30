# Future-development backlog

Non-blocking items from the final remediation review. None of them is a critical or high defect, a crash or hang, a
miscompilation, a loss of user files, or a broken install, rollback or uninstall guarantee, so none of them invalidates
a passing candidate. Each one is recorded here for a later release.

- **Installer under `dash`.** `tools/install.sh` is POSIX `sh`, but it was tested only under bash, because `dash` is
  not installed on the development machine. Its behaviour under `dash` is unverified. Owner: installer. Verify by
  running `tests/install_test.sh` under `dash` where it is available.
- **Installer needs GNU coreutils.** It uses `ln -T`, `mv -T`, `mv -n`, `stat -c` and `sha256sum`, so it does not run on
  BSD or macOS as written. Documented in docs/INSTALL.md. A portable variant would be a separate change.
- **Offsetof flexible-array index.** A flexible array, and an array that ends the object, accept any constant index up
  to 2^32 - 1 without checking the object's real size, as GCC and Clang do. Not a crash. Owner: compiler (low).
- **Range designators in automatic storage.** Each element becomes its own store, about 1 KiB of compiler memory per
  element with `clang`; a `memset`-like lowering would raise the 2^20 limit. Owner: compiler (low).
- **Dry-run summary wording (low).** A dry-run uninstall ends with "uninstall finished", the real run's words.
- **Installer diagnostics (low, from Reviewer A, round 16).** A directory entry named `bin` or `share` that is a
  symbolic link is kept, but reported as "a directory on its path is a link" rather than "bloodc did not install it".
  A symlinked `MANIFEST` is followed by the checksum check and reported as "changed"; nothing is removed. A manifest
  line with a checksum and no path is skipped silently by uninstall. A plain file at the link's name is ignored by
  uninstall (status does report it). None of these removes a file it does not own.
- **Symlinked `bin/` for the installer (low, Reviewer B, not decided).** A symlinked `TARGET/bin` is not refused. This may
  be intended for some setups; the decision is open.
- **GNU range designators inside a member or a second dimension** (`.a[0 ... 3] = 1`, `[0 ... 1][0 ... 1] = 1`) and
  an empty scalar initializer (`[0 ... 99] = {}`) are refused with a diagnostic; GCC and Clang accept them. Not C11.
  Owner: compiler (low).
- **`__builtin_offsetof` with a variable index** is refused; GCC and Clang accept it as an extension. Owner: compiler (low).
- **Wide operator chains** stop at the limits in docs/LIMITS.md, for example 389 terms of `a+a+...` in one expression.
  GCC and Clang accept more. Lowering an operator chain in a loop would raise the limit. Owner: compiler (low).

- **GNU inline linkage** (from Reviewer A, round 19). `extern __inline__ __attribute__((__gnu_inline__))` after a plain
  declaration emits an external definition in every translation unit, so two such units do not link. Under
  `-std=gnu89`, three declaration orders still differ from GCC. The released compiler has the first. Owner: compiler (medium).
- **Constant expressions in static initializers** (from Reviewer A, round 23): `__int128` arithmetic, a `long double`
  constant initializing a `double`, `float` or integer, and a difference of two addresses are refused; GCC and Clang
  accept them. The released compiler does the same. Owner: compiler (medium).
- **Conversions in static initializers** (from Reviewer A, round 27): a float converted to an integer and back to the
  object's type, `&&` or `?:` on floating values, and a float too large for `long` converted to `unsigned long` are
  refused. Owner: compiler (low).
- **`__int128` constant expressions** (same round): a cast to `__int128` is not folded, so it is refused in case labels,
  enumerators and array sizes. Owner: compiler (low).
- **Case ranges** (same round): empty ranges and ranges of more than 1025 values are refused; GCC accepts both.
  Owner: compiler (low).
- **Builtins and asm refused** (same review): the `isgreater` family of `<math.h>`, `__atomic_fetch_nand` and
  `__atomic_nand_fetch`, overflow builtins with mixed operand types, `=@cc` asm outputs, and vector types passed in
  calls. Each gets a diagnostic. Owner: compiler (low).
- **`gnu_inline` with `always_inline` at `-O0`** and no external definition does not link (same review). Owner: compiler (low).
- **Union members in overriding initializers** (from Reviewer A, round 24). Two cases keep other bytes than GCC or
  Clang. After a range designator, switching the union member of one element keeps the old bytes:
  `{ [0 ... 3] = { .i = -1 }, [2].s.b = 5 }` leaves `x[2].s.a` at -1, not 0, as the released compiler does. After a
  whole union is replaced by an expression, a later member designator may zero it, as GCC does and Clang does not:
  `{ .u.i = 1, .u = uv, .u.s.b = 2 }`. Owner: compiler (low).
- **Installer corner cases** (from Reviewer B, round 25): `--bin bloodc` without a slash checks the local file but asks
  the `bloodc` on `PATH` for its version; `--force` moves a relative foreign symlink aside without rewriting it, so it
  no longer resolves; the interrupted-install test may signal only a subshell. Owner: installer (low).
- **Driver output** (same review): `-o` naming an input overwrites it, as Clang does and GCC does not; an existing
  output keeps neither its mode nor read-only protection. Owner: driver (low).
- **CI actions** (same review) are pinned by tag, not commit. Owner: release (low).
- **Long hexadecimal floating constants** with more than 13 significant digits are refused instead of rounded.
  Owner: front end (low).
- **Runs of `goto` labels** stop near 780 with a diagnostic; `case` labels do not. Owner: compiler (low).
- **Misaligned `_Atomic` members** (round 28). An `_Atomic` member of a packed structure is accessed with the
  alignment of its type claimed in the IR. x86-64 performs the locked operation correctly at any address, and a
  split across cache lines is slow; Clang calls `libatomic` instead. Not a miscompilation seen in any test. Owner:
  compiler (low).

