# BloodC

A C compiler written in [Blood](https://github.com/anomalyco/blood). It compiles unmodified SQLite 3.46.0.

```
C source -> clang -E -> lex -> parse + types -> BCIR -> verify -> LLVM IR -> clang -c -> object
                        └────────────── BloodC ──────────────┘
```

## Use

```sh
blood build -o build/bloodc
build/bloodc -O2 hello.c -o hello     # also -c, -S (LLVM IR), -E, -v
```

Needs Blood 0.0.23 and Clang 16+ on x86-64 Linux.

## Test

```sh
blood test                                   # IR and frontend unit tests
tests/run.sh build/bloodc                    # programs compared with clang, ABI cross-linking, refusals
tests/sqlite.sh build/bloodc SQLITE_DIR     # directory holding sqlite3.c and sqlite3.h
```

## Layout

| File | Job |
|---|---|
| `src/bcir.blood` | BCIR: the IR, its builder and verifier. Knows nothing about C |
| `src/emit_llvm.blood` | BCIR to LLVM IR text. Depends only on `bcir` |
| `src/lex.blood` | Tokens, number and string literals, x87 literals |
| `src/ctx.blood` | Shared state, C types, scopes |
| `src/decl.blood` | Specifiers, struct layout, declarators |
| `src/expr.blood` | Expressions, conversions, constant folding, builtins |
| `src/init.blood` | Initializers for static and automatic objects |
| `src/stmt.blood` | Statements, declarations, functions |
| `src/lower.blood` | AST to BCIR and the SysV calling convention |
| `src/main.blood` | Command line driver |

## Decisions

- **Own IR, not Blood's BIR.** BIR carries Blood's ownership and layout model, has a versioned wire
  format, and changes between pre-1.0 releases. C needs raw addresses and wrapping arithmetic.
- **Separate package, not a fork.** Upstream does not take outside pull requests.
- **Memory slots, not phis.** Variables are stack slots; LLVM's mem2reg promotes them. A native
  backend or serious BCIR passes will need SSA construction first.
- **Defined where C is not.** Signed overflow wraps, and no type-based alias information is emitted.

## Not supported

These are refused with an error: VLAs, computed goto, inline assembly, `_Complex`, `__int128`,
`_Atomic`, `_Thread_local`, K&R definitions, wide and unicode literals, vector types,
`va_arg` of register-sized structs, bit-fields in packed structs, and `?:` with an omitted middle.

Accepted without complaint, though a conforming compiler must diagnose them: conversions between
unrelated pointer types, and conversions that drop `const`.

Preprocessing and assembly come from the host Clang. There is no debug info. Targets other than
x86-64 Linux are not supported.
