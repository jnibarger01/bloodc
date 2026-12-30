# Compatibility

BloodC makes no claim of conformance to any C standard. It accepts C11 with GNU extensions by
default (`-std=gnu11`). `-std=` only affects the preprocessor, and what `inline` means before C99. This page says what has been
shown to work and what is known not to.

## Platforms

| | Status |
|---|---|
| x86-64 Linux, glibc 2.39, Clang 18.1.3, GCC 13.3 | Every gate runs here |
| x86-64 Linux, glibc 2.44, Clang 23.1.7, GCC 16.2.1 | Every gate has passed here too; see [VERIFICATION.md](VERIFICATION.md) |
| arm64, musl, macOS, Windows, 32-bit | Not supported |

## Language

| Feature | Status |
|---|---|
| C89 and C99 core, designated initializers, compound literals, flexible arrays | Works |
| Variable-length arrays, `[static n]`, `[*]` | Works; over-aligned VLAs are refused |
| `_Generic`, `_Static_assert`, `_Alignas`, `_Noreturn`, anonymous members | Works |
| `_Thread_local` | Works |
| `_Atomic`, `<stdatomic.h>`, `__atomic_*`, `__sync_*` | Works for integers and pointers up to 8 bytes. Floats load and store only. Larger types are refused |
| Wide, `u8`, `u` and `U` literals | Works |
| `long double` | x87. Hexadecimal `long double` literals are refused, and so is a `long double` constant as the initializer of a static `double`, `float` or integer |
| Bit-fields | Works, including `ms_struct`. Also in packed and `#pragma pack` structs. Refused when over-aligned, on a typedef with changed alignment, or where GCC and Clang disagree about `ms_struct` with packing and BloodC could match neither |
| `_Complex` | Refused |
| K&R function definitions | Refused |
| Enums wider than 32 bits | Refused |
| C23 | Not attempted |

## Warnings

BloodC warns about implicit conversions between incompatible pointers, or that drop `const` or
`volatile`; about mixing pointers and integers; about comparing or choosing between distinct pointer
types; and about returning a value from a `void` function. It warns on the same lines as Clang 18 in
`tests/c/diag` and nowhere in the C files of SQLite and CPython. Conflicting redeclarations, and
jumps into the scope of a variably modified name, are errors. `-w`, `-Werror`, `-Wno-error`, `-WNAME`,
`-Wno-NAME`, `-Werror=NAME` and `-Wno-error=NAME` work for these warnings, in any order, and for
`#warning` (`cpp`) and redefined macros (`macro-redefined`).

## Preprocessor

BloodC has its own, and it is the default. `-fpreprocessor=clang` selects `clang -E` instead.
`tests/preprocess.py` and `tests/fuzz_macros.py` compare the two. `__has_builtin`, `__has_attribute`
and `__has_feature` answer for BloodC.

Dependency files: `-MD`, `-MMD`, `-M`, `-MM`, `-MF`, `-MT`, `-MQ`, `-MP` and the `-Wp,-MD,FILE` form.
`-MG` is refused, and so are several inputs that would share one dependency file. `CPATH`,
`C_INCLUDE_PATH` and `SOURCE_DATE_EPOCH` work as in Clang. 0.2.0 named the dependency file and its
target wrongly when `-o` was given, so `make` could miss a changed header.

`-undef` and dialects newer than C17 still go to `clang -E`. A C23 dialect changes only the
preprocessor; the language stays C11.

## Debugging

**There is no debug information.** `-g` is accepted and ignored without a message, so gdb and lldb
show no source lines, variables or types, only function names. CPython's `test_gdb` fails for this
reason, and it is the only test file that the gate allows to fail. `-fno-omit-frame-pointer` works, so
profilers and backtraces can walk the stack. Line tables are roadmap 3.

## What BloodC still needs from others

| Needed for | From | Until |
|---|---|---|
| Optimizing, machine code, assembling, `.s` and `.S` files | Clang | Roadmap 6 decides |
| Linking, startup files, `libgcc` for 128-bit division | Clang's driver and what it finds | The same |
| `<stddef.h>`, `<stdarg.h>`, `<limits.h>` and the other freestanding headers | Clang's resource directory, which BloodC asks for on each run | Own headers are on the workboard |
| `-undef`, `-std=c23` and newer | `clang -E` | Not planned |
| The C library and its headers | glibc | Not planned |
| Building BloodC | Blood 0.0.23 and Clang | Not planned |
| Running the tests | Python 3, GCC, make, and Tcl for SQLite | Not planned |

## GNU extensions

| Feature | Status |
|---|---|
| Statement expressions, `typeof`, `?:` with an omitted middle, case ranges, zero-length arrays | Works; a case range that is empty or spans more than 1025 values is refused |
| `__int128`, including `va_arg` | Works; arithmetic in a static initializer or constant expression is refused |
| Inline assembly | Works with common x86 constraints. `asm goto` and register variables are refused |
| `packed`, `aligned`, `section`, `weak`, `visibility`, `constructor`, `destructor`, `mode`, `transparent_union`, `gnu_inline` | Works |
| `cleanup`, `alias`, `ifunc`, `vector_size` arithmetic, any attribute not on the allowlist | Refused |
| `#pragma pack`, `#pragma weak`, `#pragma GCC visibility` | Works |
| Computed `goto`, nested functions, SSE intrinsics | Refused |
| `__builtin_*` | Those that glibc, SQLite and CPython use. Others are refused |

## Accepted, but a conforming compiler must diagnose them

- Conversions between a function pointer and `void *`
- `extern` and `static` disagreements that go through a block scope
- An unknown number of others: no suite that tests rejection has been run yet (roadmap 2)

## Behavior that C leaves open

Signed overflow wraps. Type punning through pointers works, because no alias information is given to
LLVM. The right side of a compound assignment is evaluated first, like GCC and Clang.

## c-testsuite

220 tests at commit `5c72756`, each at `-O0` and `-O2`. Clang and GCC pass all 220.

| Test | BloodC 0.1.0 | Class | Now |
|---|---|---|---|
| 00144 | Fail | Undefined behavior: reads an uninitialized variable, so any result is allowed | Unchanged |
| 00162 | Refused | Compiler defect: qualifiers and `static` in array parameters | Pass |
| 00174 | Fail | Test infrastructure: the runner has to link `-lm` | Pass |
| 00204 | Refused | Compiler defect: static `long double` initialized from a double | Pass |
| 00207 | Refused | Unsupported feature: variable-length arrays | Pass |
| 00210 | Refused | Compiler defect: attributes inside a declarator | Pass |
| 00216 | Refused | Compiler defect: struct literals and ranges in static initializers | Pass |
| 00220 | Refused | Unsupported feature: wide string literals | Pass |

No failure was a platform dependency. BloodC now passes 219 of 220. The record is
`tests/conformance/c-testsuite.tsv`, and `tests/conformance.py` fails on any difference from it.

This suite is small and does not test diagnostics. It is evidence that common code works, not
evidence of conformance.

## Known differences between Clang and GCC

A structure with a flexible array member, passed or returned by value, goes in memory as with Clang. GCC passes a
small one in registers, so such a call does not work across a BloodC and GCC object boundary.

Both are references here. Where they disagree, BloodC follows Clang, except as noted:

- A struct whose first eight bytes are padding is passed differently, so the two cannot call each
  other with one. The same goes for some structs aligned beyond 16 bytes.
- Whether a struct field is misaligned, when a typedef changes the type's alignment. Clang 18 goes by
  the typedef; GCC, and Clang by version 23, go by the type itself. BloodC does what GCC does.
- Bit-fields wider than `int` take part in arithmetic at their exact width in GCC and at their
  declared width in Clang.

Clang 18 prints a wrong value for an `_Atomic float` passed to a variadic function. BloodC matches
GCC there.
