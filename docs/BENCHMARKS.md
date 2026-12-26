# Benchmarks

Measured on 2026-12-26 with BloodC 0.2.0 at commit `75f5a2a`, in a shared two-CPU cloud machine.

- **Compile time** equals Clang's. Nearly all of it *is* Clang's: BloodC's own stages are about 1% of
  an `-O2` build and an eighth of an `-O0` build.
- **Memory** while compiling is within 3% of Clang's, and lower than GCC's.
- **Generated code** at `-O2` executes 0 to 7% more instructions than Clang's, depending on the
  program. The missing alias, `nonnull` and range information is the likely reason, but that has not
  been tested.
- **Code size** at `-O2` is within 1% of Clang's, and 14% larger than GCC's. At `-O0` it is 23% larger
  than Clang's. The CPython interpreter is smaller than Clang's because it has no computed `goto`
  loop and no SIMD hashes, so that is not a like-for-like result.

These numbers say that BloodC gets what LLVM gives it. They do not show that BloodC optimizes
anything itself. It has no optimization passes.

Times on this machine vary by up to 30% between runs, so treat a difference smaller than the spread
as zero. Instruction counts are repeatable for the C programs. CPython's move by a few percent,
because it hashes some objects by address.

```sh
bench/bench.py --runs 7 --python BLOODC_PYTHON CLANG_PYTHON
```

Least CPU time of 7 runs on Intel(R) Xeon(R) Processor @ 2.10GHz, 2 CPUs.
bloodc 0.2.0 (C11 subset, x86_64-unknown-linux-gnu, LLVM backend via clang); Ubuntu clang version 18.1.3 (1ubuntu1); gcc (Ubuntu 13.3.0-6ubuntu2~24.04.2) 13.3.0.

### Compiling SQLite 3.51.3 (one 9 MB file)

| Level | Compiler | Time | Spread | vs Clang | Peak memory | Code size | vs Clang |
|---|---|---|---|---|---|---|---|
| -O0 | bloodc | 1.41 s | +11% | 1.01x | 178 MB | 1317 KB | 1.23x |
| -O0 | clang | 1.41 s | +21% | 1.00x | 174 MB | 1073 KB | 1.00x |
| -O0 | gcc | 3.64 s | +30% | 2.59x | 277 MB | 1096 KB | 1.02x |
| -O2 | bloodc | 22.20 s | +11% | 1.01x | 225 MB | 1089 KB | 1.01x |
| -O2 | clang | 22.07 s | +6% | 1.00x | 231 MB | 1075 KB | 1.00x |
| -O2 | gcc | 24.76 s | +12% | 1.12x | 364 MB | 953 KB | 0.89x |

BloodC's own stages (tokens to LLVM IR text) take about 0.17 s of that and peak at 87 MB: 1540 thousand source lines per second. The rest is Clang preprocessing, optimizing and assembling.

### Running SQLite's speedtest1

| Level | Compiler | Time | Spread | vs Clang | Instructions (size 5) | vs Clang |
|---|---|---|---|---|---|---|
| -O0 | bloodc | 2.41 s | +3% | 1.12x | 1166 M | 1.05x |
| -O0 | clang | 2.16 s | +25% | 1.00x | 1116 M | 1.00x |
| -O0 | gcc | 2.19 s | +5% | 1.02x | 1209 M | 1.08x |
| -O2 | bloodc | 3.59 s | +5% | 1.02x | 611 M | 1.03x |
| -O2 | clang | 3.52 s | +26% | 1.00x | 595 M | 1.00x |
| -O2 | gcc | 3.37 s | +7% | 0.96x | 605 M | 1.02x |

### Kernels at -O2

| Kernel | BloodC | Clang | GCC | vs Clang | vs GCC | Worst spread |
|---|---|---|---|---|---|---|
| hash | 0.20 s | 0.21 s | 0.20 s | 0.94x | 1.02x | +6% |
| interp | 0.47 s | 0.47 s | 0.57 s | 1.00x | 0.83x | +4% |
| matmul | 0.58 s | 0.58 s | 0.59 s | 1.01x | 0.99x | +6% |
| nbody | 0.20 s | 0.25 s | 0.24 s | 0.79x | 0.82x | +8% |
| sieve | 0.53 s | 0.52 s | 0.57 s | 1.01x | 0.93x | +15% |


### CPython 3.15.3 built by each compiler at its default -O3, instructions net of start-up

| Workload | BloodC | Clang | vs Clang |
|---|---|---|---|
| start-up | 50 M | 50 M | 1.01x |
| function calls | 35 M | 32 M | 1.07x |
| dict and str | 225 M | 215 M | 1.05x |
| float loop | 696 M | 657 M | 1.06x |
| sort | 106 M | 103 M | 1.02x |
| json | 207 M | 200 M | 1.04x |
| big int | 667 M | 666 M | 1.00x |
| interpreter code size | 4.39 MB | 5.15 MB | 0.85x |
