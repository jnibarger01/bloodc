# Implementation limits

BloodC refuses input that nests too deeply with a diagnostic (`... is nested too deeply`), and exits with
status 1. It does not crash or hang on such input. `tests/nesting_limits.py` checks every limit below at `-O0`
and `-O2`: each construct compiles at the depth listed as accepted, and is refused one step past the last
accepted depth.

## Shared nesting budget

Expressions, statements, declarators, struct bodies, initializers and the array suffixes of declarators share one
budget, `NEST_LIMIT` = 780 units (`src/ctx.blood`). Each level of a nested construct spends one unit. A parenthesised
expression spends three, because the parser enters the assignment, cast and unary levels for each one. The budget
is shared, so mixed nesting uses up the same total.

The preprocessor's `#if` expression evaluator has its own depth counter, with the same limit.

## Accepted depths

| Construct | Largest accepted depth | First refused depth | C11 minimum (5.2.4.1) |
|---|---|---|---|
| Parenthesised expression | 259 | 260 | 63 (the project requires 256) |
| Ternary chain, else branch | 777 | 778 | — |
| Ternary chain, middle branch | 777 | 778 | — |
| Unary operators | 388 | 389 | — |
| Casts | 777 | 778 | — |
| `sizeof` operand | 194 | 195 | — |
| Call arguments | 259 | 260 | — |
| Postfix chain (`->`, `[]`, `()`, `.`), per chain | 778 | 779 | — |
| Array declarator dimensions | 776 | 777 | 12 (declarators) |
| Parenthesised declarator | 778 | 779 | 12 (declarators) |
| Struct and union nesting | 778 | 779 | 15 |
| Initializer braces | 776 | 777 | — |
| Blocks | 781 | 782 | 63 |
| `if` statements | 777 | 778 | — |
| `#if` parentheses | 389 | 390 | 63 (conditional inclusion) |
| `#if` unary operators | 778 | 779 | 63 (conditional inclusion) |

The depths are found by a binary search on the built compiler, at both `-O0` and `-O2` (the results agree). The test
checks a depth inside the accepted range and one outside the refused range, so a boundary that moves fails it.

## Unlimited, checked for crashes only

These constructs do not nest, so their depth is not limited by the budget. Each was tested far beyond what a
program would use, and none crashed.

- Binary operator chains: `1+1+...`, accepted at 1,000,000 terms.
- `#if` operator chains: accepted at 20,000 terms.
- Conditional inclusion (`#if` blocks nested inside one another): accepted at 20,000 levels.

## Exceeded limits

Input past a limit is refused with a diagnostic that names the construct, and the compile exits with status 1. The
compiler never raises the process stack size and never suppresses a crash.

## Changing a limit

A limit is a constant in `src/ctx.blood` (`NEST_LIMIT`) or in the guard of the construct. Changing either requires
rerunning `tests/nesting_limits.py`, and updating this table from the new boundary search. The refused depths in
the test are chosen to fall outside the accepted ones, so a change that moves a boundary fails the test until the
numbers are updated.
