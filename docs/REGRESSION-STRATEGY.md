# Regression strategy for feature interactions

The silent miscompilations found late in the 0.3.0 reviews were not in any one feature. Each needed two or more to
meet, and each single-feature test passed. New code generation or layout work should be tested where features meet.

## Where they met

| Defect | Features that met |
|---|---|
| `case -1:` on `__int128` took the wrong branch | signed labels, widths above 64 bits |
| Packed `__int128` arrays and anonymous members faulted | packing, subscripts, anonymous members, `-O2` vector moves |
| A packed structure passed by value faulted | packing, the calling convention, aggregate copies |
| A bit-field store undid another thread's update | bit-fields, adjacent members |
| A static object was larger than `sizeof` | packed bit-field at the tail, static initialization, linker sections |
| Constant comparisons differed from run time | integer widths, static initialization |
| `x /= s.n` with a volatile field, and `(s.n = 3) - 4`, were computed unsigned | bit-field width, signedness, the value of an assignment or comma, evaluation order |

## The tests

`tests/interactions.py` builds, per seed, one program that combines every column below, and compares it with GCC and
Clang. `ci.sh` runs a fixed range of seeds.

| Interaction | How it is exercised | What fails |
|---|---|---|
| Signed and unsigned widths | 1 to 128 bits, members and bit-fields, assigned and compared across signedness; `switch` labels of either sign | printed values |
| Packing and alignment | `packed`, `#pragma pack`, natural; nested in arrays; loops the optimizer vectorizes | values, a fault, or an alignment claim in the IR |
| Alignment claims | every load, store and `byval` above `align 1` is checked at run time | a claim the address does not meet, even without a fault |
| Bit-fields and neighbours | bit-fields between and after other members | values; `tests/bitfield_access.py` checks the exact bytes each store writes |
| Static initialization and size | positional, designated and overriding initializers; one object per section | values, object bytes, section span |
| Anonymous members | anonymous structures and unions with their own packing, named directly in designators | values |
| Values taken from bit-fields | assignment, `^=`, `++`, `--`, comma and `?:` results in signed contexts; `/` and `%` by a right side with effects | printed values |
| Call paths | by value, behind six other arguments, variadic, returned from a member | values, a fault |

A seed where GCC and Clang disagree has no expected output. Its alignment claims are still checked, and the run fails
if fewer than nine seeds in ten are comparable.

## Adding to it

- A defect found by review or by a user gets a small fixture in `tests/c/` first.
- Then make the generator produce its shape, and check that it fails on the build that had the defect:
  `tests/interactions.py --bloodc OLD --start 1 --count 200`.
- `tests/interactions.py --emit SEED` prints a program for reduction.

## Not covered here

Concurrency is checked by `tests/c/bitfield_neighbours.c`, not by seeds. `_Atomic` members of packed structures,
floating-point members and `long double` are not generated; `tests/fuzz_layout.py` covers layout and ABI for the
latter two.
