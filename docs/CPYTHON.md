# Compiling CPython

Question: what does BloodC need to compile an unmodified CPython release?

Answer: as of 0.2.0, nothing more to build and run it. `tests/cpython.sh` builds the pinned v3.15.3
source with `CC=bloodc`, changes no file in it, and runs CPython's own test suite. `configure`
detects C11 support, `__int128`, `<stdatomic.h>` and thread-local storage by itself.

| | BloodC | Clang 18 |
|---|---|---|
| Modules built | 113 of 116 | 113 of 116, the same ones |
| Modules that fail to import | 0 | 0 |
| Tests run | 51,540 | 51,540 |
| Tests skipped | 3,329 | 3,319 |
| Test files failed | `test_gdb`, `test_socket`, `test_urllib` | `test_socket`, `test_urllib` |

`test_socket` and `test_urllib` fail under both, because the sandbox restricts networking. Six of the
ten extra skips are `ctypes` tests that need `_Complex`. The other four have not been traced.

## What it took

Added because CPython or a header it includes uses it:

| Feature | Where it is needed |
|---|---|
| `_Atomic`, `__atomic_*` | `pyatomic_gcc.h`, mimalloc |
| `_Thread_local` | The current thread state |
| `__int128` | A `configure` probe, `object.h`, and libmpdec when it is built |
| Inline assembly | x87 control word, stack unwinding, mimalloc |
| Scalar compound literals as lvalues | Object initializers |
| `_Static_assert` inside a struct | Internal headers |
| `constructor` attributes | mimalloc start-up |
| `.S` inputs | The perf trampoline |
| `__builtin_frame_address` | Stack overflow checks |
| Position-independent code, frame pointers, `-fvisibility=hidden` | Extension modules, profiling |

Found by running CPython's tests, not by compiling it:

| Test | Bug | Status |
|---|---|---|
| `test_ctypes` | `ms_struct` was ignored | Fixed |
| `test_c_stack_unwind` | No unwind tables | Fixed |
| `test_gdb` | No debug information | Open |

`_ctypes_test` also uses bit-fields under `#pragma pack`. BloodC used to lay them out wrong without a
diagnostic. Reviewing the pragma handling and layout fuzzing found that, not a CPython failure.

## What remains

Nothing below blocks the default build.

| Gap | Effect | Size |
|---|---|---|
| Debug information (`-g` is accepted and ignored) | `test_gdb` fails, and debuggers see no source lines | Medium: line tables first, then variables and types |
| `_Complex` | `ctypes` leaves out complex numbers, and their tests are skipped | Medium |
| Computed `goto` | CPython falls back to a `switch` interpreter loop | Small in the front end; needs an indirect branch in BCIR |
| Vector types and SSE intrinsics | The SIMD versions of the built-in hashes are left out. `configure` detects this | Large |
| `preserve_none` and `musttail` | The tail-calling interpreter is unavailable. It is off by default | Small |
| `asm goto`, `cleanup`, `ifunc` | Not used by the default build | Small to medium |
| `--with-lto`, `--enable-optimizations` | LTO needs bitcode output, and PGO needs profile instrumentation | Large |
| The JIT | Its build requires Clang to make the stencils; not attempted | Unknown |
| Free-threaded build (`--disable-gil`) | Not attempted. It uses many more atomics | Unknown |

Not covered by the gate: `_decimal`, `_tkinter` and `_zstd`, whose libraries are not installed. The
Clang build lacks the same three.

## A test that depends on the machine

`test_socket`'s `RDSTest.testPeek` sends one datagram over the kernel's RDS sockets and closes the sender at once. The
first datagram of a new network namespace can be lost that way, and the test then waits until its timeout. This happens
without BloodC: the system Python lost it in 23 to 33 of 60 fresh namespaces on Linux 7.4 with one or two
CPUs, and in none of 60 when the sender stayed open. `tests/cpython.sh` sends one datagram before it tests either build.
