# BloodC

A C compiler written in [Blood](https://github.com/anomalyco/blood). It compiles unmodified SQLite
3.46.0 and 3.51.3 and unmodified CPython 3.15.3 for x86-64 Linux.

```
C source -> clang -E -> lex -> parse + types -> BCIR -> verify -> LLVM IR -> clang -c -> object
                        └────────────── BloodC ──────────────┘
```

BloodC implements a large subset of C11 with many GNU extensions. **It is not a conforming C
compiler and does not claim to be one.** [COMPATIBILITY.md](docs/COMPATIBILITY.md) lists what works,
what is refused, and what the evidence is.

## Use

```sh
blood build -o build/bloodc
build/bloodc -O2 hello.c -o hello     # also -c, -S (LLVM IR), -E, -v
```

It needs the exact tool versions in `toolchain.toml`; `tools/pins.py doctor` checks them.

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
| `tests/sqlite.sh`, `tests/sqlite_full.sh` | SQLite's workloads and its own suites |
| `tests/cpython.sh` | CPython builds, and fails no test file that a Clang build passes |

When a fuzz seed fails, `tests/fuzz.py --emit SEED` prints the program and `tools/reduce.py` shrinks it.

## Documents

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): how it works and why
- [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md): features, platforms, conformance results
- [docs/CPYTHON.md](docs/CPYTHON.md): what compiling CPython takes
- [docs/BENCHMARKS.md](docs/BENCHMARKS.md): measured against Clang and GCC
- [ROADMAP.md](ROADMAP.md) and [WORKBOARD.md](WORKBOARD.md): where it goes next

## License

[Apache License 2.0](LICENSE). [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) covers what a compiled
`bloodc` contains and what the tests download.
