<div align="center">

<img src="docs/assets/bloodc-banner.svg" alt="BloodC: a C compiler written in Blood" width="100%">

<br>

[![Release](https://img.shields.io/github/v/release/jnibarger01/bloodc?style=for-the-badge&label=release&color=8a0303&labelColor=1c0204)](https://github.com/jnibarger01/bloodc/releases/latest)
[![CI](https://img.shields.io/github/actions/workflow/status/jnibarger01/bloodc/ci.yml?branch=main&style=for-the-badge&label=ci&labelColor=1c0204)](https://github.com/jnibarger01/bloodc/actions/workflows/ci.yml)
[![Written in Blood](https://img.shields.io/badge/written%20in-Blood-d0101e?style=for-the-badge&labelColor=1c0204)](https://github.com/anomalyco/blood)
[![Platform](https://img.shields.io/badge/platform-x86--64%20Linux-b30012?style=for-the-badge&labelColor=1c0204)](docs/COMPATIBILITY.md#platforms)
[![c-testsuite](https://img.shields.io/badge/c--testsuite-219%20%2F%20220-b30012?style=for-the-badge&labelColor=1c0204)](docs/COMPATIBILITY.md#c-testsuite)
[![C conformance](https://img.shields.io/badge/C%20conformance-not%20claimed-5c0009?style=for-the-badge&labelColor=1c0204)](docs/COMPATIBILITY.md)
[![License](https://img.shields.io/badge/license-Apache--2.0-8a0303?style=for-the-badge&labelColor=1c0204)](LICENSE)

### *C in. LLVM out. Blood all the way through.*

Compiles unmodified SQLite 3.46.0 / 3.51.3 and CPython 3.15.3 on x86-64 Linux.

[Install](#-first-draw-install) · [Quick start](#-quick-start) · [Vital signs](#-vital-signs-what-030-does) · [Tests](#-blood-work-tests) · [Limits](#-contraindications-known-limits) · [Docs](#-the-blood-bank-documents) · [Releases](https://github.com/jnibarger01/bloodc/releases)

</div>

<img src="docs/assets/bloodc-divider.svg" alt="" width="100%">

A C compiler written entirely in [Blood](https://github.com/anomalyco/blood).

```
C source -> preprocess -> lex -> parse + types -> BCIR -> verify -> LLVM IR -> clang -c -> object
            └───────────────────── BloodC ──────────────────────┘
```

> [!IMPORTANT]
> BloodC implements a large subset of C11 with many GNU extensions. **It is not a conforming C
> compiler and does not claim to be one.** [COMPATIBILITY.md](docs/COMPATIBILITY.md) lists what works,
> what is refused, and what the evidence is.

| | |
|---|---|
| **Is** | A C compiler written entirely in Blood. Emits LLVM IR text. |
| **Is not** | A conforming C compiler. Not C23. Not arm64, musl, macOS, Windows, or 32-bit. |
| **Still needs** | Clang for optimization, assembly, linking, and freestanding headers. |

## 🩸 Vital signs: what 0.3.0 does

| | |
|---|---|
| **Compiles, unmodified** | SQLite 3.46.0 and 3.51.3, CPython 3.15.3 |
| **c-testsuite** | 219 of 220, each at `-O0` and `-O2`. The one left reads an uninitialized variable, so any result is allowed ([details](docs/COMPATIBILITY.md#c-testsuite)) |
| **Language** | A large subset of C11 with GNU extensions; `-std=gnu11` by default |
| **Platform** | x86-64 Linux with glibc only |
| **Compile time** | Essentially Clang's. BloodC's own stages are about 1% of an `-O2` build ([BENCHMARKS.md](docs/BENCHMARKS.md)) |
| **Gated on** | Clang 18.1.3 and GCC 13.3 in CI, and also passed on Clang 23.1.7 and GCC 16.2.1 ([VERIFICATION.md](docs/VERIFICATION.md)) |
| **Since 0.2.0** | Its own preprocessor, required diagnostics, resource limits instead of crashes, and a user-local installer ([release notes](https://github.com/jnibarger01/bloodc/releases/tag/v0.3.0)) |

## 🩸 First draw: install

**From a release.** Each release has a prebuilt compiler for x86-64 Linux and its checksums.

```sh
curl -LO https://github.com/jnibarger01/bloodc/releases/download/v0.3.0/bloodc-0.3.0-x86_64-linux.tar.gz
curl -LO https://github.com/jnibarger01/bloodc/releases/download/v0.3.0/SHA256SUMS
sha256sum -c SHA256SUMS --ignore-missing
tar xzf bloodc-0.3.0-x86_64-linux.tar.gz && cd bloodc-0.3.0-x86_64-linux
tools/install.sh install        # into ~/.local, no root; also verify, status, rollback, uninstall
```

[INSTALL.md](docs/INSTALL.md) covers the installer's options and layout.

**From source.** Requires Blood 0.0.23 and the exact tool versions in `toolchain.toml`.

```sh
tools/pins.py doctor             # verify pins
blood build -o build/bloodc
build/bloodc -O2 hello.c -o hello     # also -c, -S (LLVM IR), -E, -MD, -v
```

[What BloodC still needs from others](docs/COMPATIBILITY.md#what-bloodc-still-needs-from-others)
lists where Clang is used. There is no debug information yet: `-g` is accepted and ignored.

## 🩸 Quick start

```c
#include <stdio.h>

int main(void) {
    puts("It's alive.");
    return 0;
}
```

```sh
bloodc -O2 hello.c -o hello && ./hello
```

## 🩸 Blood work: tests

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

## 🩸 Contraindications: known limits

- **Not a conforming compiler.** No claim of conformance to any C standard is made. C23 is not attempted.
- **One platform.** x86-64 Linux with glibc only.
- **Refused, with an error:** `_Complex`, K&R function definitions, enums wider than 32 bits, and the other cases in [COMPATIBILITY.md](docs/COMPATIBILITY.md#language).
- **Still leans on Clang** to optimize, emit machine code, assemble and link, and for the freestanding headers ([details](docs/COMPATIBILITY.md#what-bloodc-still-needs-from-others)).
- **No debug information.** `-g` is accepted and ignored.
- **Resource limits.** Very deep nesting, very large objects and runaway macro expansion are refused with a diagnostic; the accepted depths are in [LIMITS.md](docs/LIMITS.md).
- **Still on 0.2.0?** It has known miscompilations that 0.3.0 fixes. The [0.3.0 release notes](https://github.com/jnibarger01/bloodc/releases/tag/v0.3.0) list them.

## 🩸 The blood bank: documents

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): how it works and why
- [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md): features, platforms, conformance results
- [docs/CPYTHON.md](docs/CPYTHON.md): what compiling CPython takes
- [docs/VERIFICATION.md](docs/VERIFICATION.md): the gate on three machines, and how they differ
- [docs/BENCHMARKS.md](docs/BENCHMARKS.md): measured against Clang and GCC
- [docs/INSTALL.md](docs/INSTALL.md): the user-local installer
- [docs/LIMITS.md](docs/LIMITS.md): implementation limits and the accepted nesting depths
- [ROADMAP.md](ROADMAP.md) and [WORKBOARD.md](WORKBOARD.md): where it goes next

## License

[Apache License 2.0](LICENSE). [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) covers what a compiled
`bloodc` contains and what the tests download.

<img src="docs/assets/bloodc-divider.svg" alt="" width="100%">

<div align="center"><sub>Written in Blood · checked against Clang and GCC · Apache-2.0</sub></div>
