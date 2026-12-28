# Implementation limits

BloodC refuses input that nests too deeply with a diagnostic (`... is nested too deeply`), and exits with
status 1. It does not crash or hang on such input. `tests/nesting_limits.py` checks every limit below at `-O0`
and `-O2`: each construct compiles at the depth listed as accepted, and is refused one step past the last
accepted depth. The test asserts those exact pairs, so a boundary that moves fails it.

## One nesting budget

Every nested construct the parser handles spends from one budget, `NEST_LIMIT` = 780 units (`src/ctx.blood`).
The preprocessor counts against the same limit with its own counter (see below). The units are weighted
by the native stack each level costs, so the budget bounds the stack, not only the depth:

- A statement, declarator, initializer or cast level costs 1 unit (about 5 KiB of stack). A unary operator costs 2.
- A cast level costs 1 unit. Its type name (also the operand of `typeof`, `_Atomic` or `_Alignas`) costs 1 more while it
  is parsed, so the boundary of a cast chain is set by the cast levels alone.
- An operator chain (binary, comma, member access, call) costs 2 units for each tree node it builds. An implicit
  conversion wraps an operand, so it adds a node. A subscript costs about 8 units per level, because its lvalue load
  and index conversion add nodes. A folded constant builds no node, so a chain of integer constants is not limited.
- A compound assignment level (`a += ...`) costs 5 units: 4 for the compound chain and 1 for its assignment level.
- A parenthesised expression costs 3 units, because the parser enters the assignment, cast and unary levels for it.

The units of one operator chain stay spent while its outermost expression is parsed, because lowering walks the
combined spine. Nested chains (inside parentheses or in another chain's operand) therefore add to one total, and they
cannot stack past it. The total is released when the outermost expression ends.

The weights aim at about 5 KiB of native stack per unit. Lowering of a non-constant operator or cast uses more than
that per level, so the worst accepted form needs about 4480 KiB of the 8192 KiB default. The stack table below measures
this with `ulimit -s`, and it is the basis of the claim that the default stack is enough.

The preprocessor has its own depth counter, with the same limit. It counts `#if` expression levels and macro
expansions nested inside macro arguments.

## Accepted depths

| Construct | Largest accepted depth | First refused depth | C11 minimum (5.2.4.1) |
|---|---|---|---|
| Parenthesised expression | 259 | 260 | 63 (the project requires 256) |
| Ternary chain, else branch | 777 | 778 | — |
| Ternary chain, middle branch | 777 | 778 | — |
| Unary operators | 388 | 389 | — |
| Casts, `(int)(int)...` (each level also charges its type name) | 776 | 777 | — |
| `typeof` nesting (`__typeof__(__typeof__(int)))` | 778 | 779 | — |
| `_Atomic` nesting (`_Atomic(_Atomic(int)))`) | 778 | 779 | — |
| `sizeof` operand | 194 | 195 | — |
| Call arguments | 259 | 260 | — |
| Postfix chain (`->`, `.`, `()`), per chain | 194 | 195 | — |
| Subscript chain (`p[0][0]...`), per chain | 97 | 98 | — |
| Binary operators on non-constant operands (`a+a+...`), per chain | 389 | 390 | — |
| Binary operators with implicit conversions (`(a<b)==b...`), per chain | 193 | 194 | — |
| Floating-point operator chain (`1.0+1.0+...`), per chain | 389 | 390 | — |
| Comma operators on non-constant operands, per chain | 388 | 389 | — |
| Compound assignments (`a += a += ...`), per chain | 155 | 156 | — |
| Plain assignments (`a = a = ... 1`), per chain | 776 | 777 | — |
| Statements and operators sharing the budget (100 nested braced `if`s, then a chain) | 288 operators | 289 | — |
| Grouped operator chains sharing the budget (two parenthesised chains) | 387 operators | 388 | — |
| Macro arguments nested in macro arguments | 781 | 782 | — |
| Array declarator dimensions | 776 | 777 | 12 (declarators) |
| Parenthesised declarator | 778 | 779 | 12 (declarators) |
| Struct and union nesting | 778 | 779 | 15 |
| Initializer braces | 776 | 777 | — |
| Blocks | 781 | 782 | 63 |
| `if` statements | 777 | 778 | — |
| `#if` parentheses | 389 | 390 | 63 (conditional inclusion) |
| `#if` unary operators | 778 | 779 | 63 (conditional inclusion) |

The depths are found by a binary search on the built compiler, at both `-O0` and `-O2` (the results agree). The test
checks the accepted depth and the first refused depth. Nested groups of chains are refused once their combined
operators pass the budget: one group of 194 operators is accepted, but two groups of 194 (388 operators in all),
three groups of 130 (390 operators) and 100 groups of 10 (1,000 operators) are each refused with a diagnostic, not
crashed on.

## Native stack at the largest accepted depth

Measured as the smallest `ulimit -s` (in KiB) on which the input compiles, at both `-O0` and `-O2`:

Each row is an upper bound for the constructs in it, measured at the largest accepted depth of the worst construct in
the row. The measured minimum for a given construct can be lower (parentheses need about 1024 KiB, blocks about 2.7 MiB).

| Construct group | Stack needed (upper bound) |
|---|---|
| Unary operators, constant-folded casts | 512 KiB |
| Constant-folded ternary chain, `sizeof`, initializer braces, constant-folded cast chain | 1024 KiB |
| Parenthesised expression, call arguments, postfix chain, struct nesting, macro arguments, subscript chain, compound chain | 2048 KiB |
| Blocks, `if` statements, binary, comma, floating-point and mixed-type chains | 4096 KiB |
| Assignment chain (`a = a = ...`), 776 levels | about 4480 KiB measured |
| Non-constant ternary chain (`a?a:a?a:...`) and non-constant cast chain (`(long)(int)...a`), the worst case | about 4480 KiB measured |

Precondition: an accepted worst-case input needs about 4480 KiB of stack. The exact minimum is not fixed: in repeated runs
at `-O0` and `-O2` the same input passed in some runs and crashed (SIGSEGV) in others between about 4470 KiB and 4479 KiB,
and it passed in every run at 4480 KiB. At 4400 KiB it crashed in every run. The 8 MiB default stack (8192 KiB) meets the
requirement with a margin of about 3.6 MiB (8192 KiB less about 4480 KiB).

The table uses folded constants for some rows, which need less stack. The non-constant ternary and cast chains are the
worst case: about 4480 KiB, which is about 55 % of the 8192 KiB default. A mixture the budget accepts was checked too: 100 nested braced
`if`s with a chain of 289 terms at the innermost statement compiles in 4096 KiB, and a ternary of 700 with a 37-term chain
leaf needs about 4.3 MiB. The compiler does not use more than the default stack on any accepted input we measured, but
the margin is about 3.6 MiB, not the 4 MiB the weights were aimed at.

## Unlimited, checked for crashes only

These constructs build no deep tree, so their depth is not limited by the budget.

`__builtin_offsetof` designators are read by a flat loop, so they build no tree and need no nesting charge. Each
designator is type-checked: a subscript applies only to an array, and a constant index must be below the array's
length, and every index must fit in 32 bits (a flexible array, length 0, has no length to check against). `a[0][0]` on `int a[1]` and `a[2]` on
`int a[2]` are refused with a diagnostic, and so is a negative index (`a[-1]`, out of range). A bit-field member
(`__builtin_offsetof(struct S, a)` with `int a : 3`) is refused: it has no byte offset. A sum or product that would overflow
the 64-bit offset is refused with the same diagnostic, not a trap. Object sizes above 2^32 bytes are refused
(`array is too large`, `struct is too large`): static data is allocated in full, so a larger object would exhaust the
arena. Clang accepts larger objects, so this is a documented limit of bloodc. The valid nested designators are covered
by `tests/c/offsetof_designators.c`, whose output matches clang. The refusals are `tests/c/bad_offsetof_*.c`,
`tests/c/bad_array_huge.c` and `tests/c/bad_struct_huge.c`.

- Binary operator chains on integer constants (`1+1+...`): the test checks 20,000 terms. A probe accepted 1,000,000.
  The chain folds to one number as it is parsed.
- `#if` operator chains: the test checks 20,000 terms.
- Conditional inclusion (`#if` blocks nested inside one another): the test checks 1,000 levels. An earlier probe
  accepted 20,000 without a crash.

## Exceeded limits

Input past a limit is refused with a diagnostic that names the construct, and the compile exits with status 1. The
compiler never raises the process stack size and never suppresses a crash.

## Changing a limit

A limit is the constant `NEST_LIMIT` in `src/ctx.blood`, or the weight a construct charges against it. Changing either requires
rerunning `tests/nesting_limits.py`, and updating this table from the new boundary search. The test compares exact
pairs, so a change that moves a boundary fails the test until the numbers are updated.
