# Roadmap

Correctness comes before optimization. A milestone is done when its gate passes in `ci.sh`, not when
the code is written.

## Done

| Milestone | Evidence |
|---|---|
| Blood can host a C compiler | 6,500 lines of Blood, no other dependency |
| Reusable IR with a verifier | `src/bcir.blood`, independent of C and of LLVM |
| C front end, LLVM for code generation | `tests/run.sh`, c-testsuite 219 of 220 |
| SQLite | 3.46.0 and 3.51.3; its TCL suite and fuzz corpus |
| CPython 3.15.3, unmodified | [docs/CPYTHON.md](docs/CPYTHON.md) |
| Differential testing and a deterministic gate | `ci.sh` |
| Native preprocessor and dependency files | `tests/preprocess.py`, `tests/fuzz_macros.py`, `tests/deps.py` |

## Next

**1. Finish owning the preprocessor.** It is BloodC's own by default. Still Clang's: the
freestanding headers.
*Gate:* no run of `clang` before code generation.

**2. Diagnose what C requires.** Incompatible pointers, dropped `const`, conflicting redeclarations.
Then run a suite that tests rejection as well as acceptance. GCC's `c-c++-common` and `gcc.dg` tests
are the obvious choice. Until then, no claim about any standard is possible.
*Gate:* every failure in the chosen suite is classified, as was done for c-testsuite.

**3. Debug information.** Line tables, then locals and types.
*Gate:* CPython's `test_gdb`.

**4. SSA construction in BCIR.** Dominance frontiers, phi nodes, promotion of slots.
*Gate:* the verifier checks dominance; every existing gate passes with promotion on and LLVM's
`mem2reg` off.

**5. Our own passes.** In this order, each with a benchmark that shows it matters: constant folding
and dead code, local value numbering, inlining of small static functions, loop-invariant motion.
Start by comparing against LLVM `-O0`, because LLVM at `-O2` will hide any gain.
*Gate:* fuzzing with each pass alone and all together; no benchmark slower.

**6. Decide on a native backend.** Build it only if one of these holds:

- The Clang dependency has to go, for distribution or for bootstrapping
- Compile time at `-O0` matters to a real user. [BENCHMARKS.md](docs/BENCHMARKS.md) shows how much
  of it is spent in Clang

Upstream Blood already has x64 encoders and a linker. Before writing one, check whether they can be
used as they are, without a change to Blood. *Gate for a first version:* SQLite at `-O0`, correct,
compiled faster than through LLVM.

**7. More platforms.** arm64 Linux first: another ABI, no x87, `char` unsigned. `lower.blood` has
the System V rules in one place, but the front end assumes 80-bit `long double`.

## Not planned

C++, Objective-C, 32-bit targets, and matching GCC's or Clang's command line in full.
