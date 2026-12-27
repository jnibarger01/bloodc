# Workboard

Work that is ready to pick up. Move a line to Done with the commit that finished it.

## Correctness

- [ ] Fuzz pointers, loops, strings and floating point; `tests/fuzz.py` covers integers, bit-fields and calls
- [ ] `_Atomic` arithmetic on floats, and atomics larger than 8 bytes (now refused)
- [ ] Overflow builtins with mixed operand types (now refused)

## Language

- [ ] Computed `goto`
- [ ] K&R definitions
- [ ] `cleanup`, `alias`
- [ ] Hexadecimal `long double` literals
- [ ] `_Complex`
- [ ] Vector types

## Infrastructure

- [ ] Own preprocessor: dependency files (`-MD`), then make it the default (roadmap 1)
- [ ] Own `<stddef.h>`, `<stdarg.h>` and the other freestanding headers
- [ ] Narrow the layout fuzzer: Clang and GCC disagree on almost half of its seeds, which are then skipped
- [ ] Choose a rejection-testing suite and pin it (roadmap 2)
- [ ] Line tables for `-g` (roadmap 3)
- [ ] Warn when `-g` is ignored
- [ ] Trace the four remaining extra test skips in CPython
- [ ] Run the full gate with Clang 23 and GCC 16
- [ ] Run the GitHub workflow for the first time; it has not run, because the repository has no remote

## Done

- [x] Diagnose pointer conversions, conflicting redeclarations and jumps into variable-length arrays
- [x] Preprocessor that matches Clang's on system headers, SQLite and CPython, behind a flag
- [x] Layout, visibility and argument-passing bugs, and the fuzzer that finds them
- [x] Expression fuzzer and reducer
- [x] CPython 3.15.3 builds and runs
- [x] c-testsuite failures classified
- [x] CI gate, benchmarks and documents
- [x] Toolchain and suites pinned
