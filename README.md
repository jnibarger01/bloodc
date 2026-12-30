# BloodC

A C compiler written in [Blood](https://github.com/anomalyco/blood). It compiles unmodified SQLite
3.46.0 and 3.51.3 and unmodified CPython 3.15.3 for x86-64 Linux.

```
C source -> preprocess -> lex -> parse + types -> BCIR -> verify -> LLVM IR -> clang -c -> object
            └────────────────────── BloodC ───────────────────────┘
```

BloodC implements a large subset of C11 with many GNU extensions. **It is not a conforming C
compiler and does not claim to be one.** [COMPATIBILITY.md](docs/COMPATIBILITY.md) lists what works,
what is refused, and what the evidence is.

## Use

```sh
blood build -o build/bloodc
build/bloodc -O2 hello.c -o hello     # also -c, -S (LLVM IR), -E, -MD, -v
```

It needs the exact tool versions in `toolchain.toml`; `tools/pins.py doctor` checks them.
[What BloodC still needs from others](docs/COMPATIBILITY.md#what-bloodc-still-needs-from-others)
lists where Clang is used. There is no debug information yet: `-g` is accepted and ignored.

## Test

```sh
./ci.sh            # the merge gate; downloads the pinned suites into .ext/ on first use
./ci.sh --full     # adds SQLite's TCL suite and fuzz corpus, and CPython's test suite
```

| Test | What it shows |
|---|---|
| `blood test` | The IR verifier and front end reject what they should |
| `tests/run.sh` | Programs, exports and struct passing match Clang; unsupported code is refused |
| `tests/conformance.py` | c-testsuite results match the reviewed record, case by case |
| `tests/fuzz.py`, `tests/fuzz_layout.py` | Random programs match Clang and GCC, also across an object boundary |
| `tests/interactions.py` | Programs mixing widths, packing, bit-fields, static and anonymous members match Clang and GCC, and every alignment claim holds ([strategy](docs/REGRESSION-STRATEGY.md)) |
| `tests/fuzz_jumps.py` | Jumps, loops and switches around variable-length arrays behave the same, and leak no stack |
| `tests/fuzz_ms.py` | `ms_struct` layouts match GCC and Clang, or are refused where those two disagree |
| `tests/preprocess.py`, `tests/fuzz_macros.py` | The preprocessor gives the tokens, and the LLVM IR, that `clang -E` leads to |
| `tests/fuzz_includes.py` | Random trees of headers are included as Clang and GCC do |
| `tests/deps.py` | Dependency files equal Clang's byte for byte, and `make` rebuilds what it should |
| `tests/diagnostics.py` | Warnings are on the same lines as Clang's, and `-W` options combine as in Clang and GCC |
| `tests/sqlite.sh`, `tests/sqlite_full.sh` | SQLite's workloads and its own suites |
| `tests/cpython.sh` | CPython builds, and fails no test file that a Clang build passes |

When a fuzz seed fails, `tests/fuzz.py --emit SEED` prints the program and `tools/reduce.py` shrinks it.

## Documents

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): how it works and why
- [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md): features, platforms, conformance results
- [docs/CPYTHON.md](docs/CPYTHON.md): what compiling CPython takes
- [docs/VERIFICATION.md](docs/VERIFICATION.md): the gate on three machines, and how they differ
- [docs/BENCHMARKS.md](docs/BENCHMARKS.md): measured against Clang and GCC
- [ROADMAP.md](ROADMAP.md) and [WORKBOARD.md](WORKBOARD.md): where it goes next

## License

[Apache License 2.0](LICENSE). [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) covers what a compiled
`bloodc` contains and what the tests download.
