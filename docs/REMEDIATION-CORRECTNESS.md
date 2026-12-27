# Correctness remediation: findings BC-01 to BC-09

This records how each finding from the independent review of `9edc0ba` was checked against
`991f07f` (current main when the work started), what was changed, and the evidence. Nothing here
claims standards compliance.

## Revisions

| Role | Revision |
|---|---|
| Review revision | `9edc0ba` (historical; the review's own numbers are not re-verified here) |
| Baseline (current main at start) | `991f07f` |
| Candidate code revision | `04d3fd1` (merge of the three worker branches, plus one follow-up commit) |

The toolchain is the pinned set: Blood 0.0.23 (`#304e45c1`, sha256 verified against `toolchain.toml`),
Clang 23.1.7 and GCC 16.2.1 (the `workstation` host profile). The CI host profile (Clang 18.1.3, GCC 13.3.0)
was not run.

Evidence lives in `~/projects/_evidence/bloodc-remediation/` on the workstation, outside the repository.

## Finding matrix

| ID | Severity | On `991f07f` | Disposition | Regression test | Evidence |
|---|---|---|---|---|---|
| BC-01 | Critical | Reproduced: `bloodc inc.c` deletes an existing `inc.o` | Fixed: per-invocation scratch directory; intermediates never share a user's name | `tests/driver.sh` (existing `inc.o`, `m.o`, `inc.tmp.ll`; eight concurrent links) | `repro/bc01b`, `driver-red-baseline.log`, `driver-green-fixed.log` |
| BC-02 | Critical | Reproduced: `sizeof *p++` on a VLA does not evaluate `p++`; exit 0 at both levels, GCC and Clang give 1 | Fixed: a variably-modified operand is evaluated once, before its size is read (C11 6.5.3.4p2); fixed-size operands stay unevaluated | `tests/c/vla_sizeof_effects.c`, `tests/c/vla_sizeof_nested.c` | `repro/bc02`; semantics red runs |
| BC-03 | High | Reproduced: `a/foo.c b/foo.c -o prog` fails with `I/O error on prog.foo.o` | Fixed: intermediates are named by input position in the scratch directory | `tests/driver.sh` (identical basenames link and run correctly) | `repro/bc03` |
| BC-04 | High | Reproduced: `enum { A = 6 / -1 }` rejected; GCC and Clang accept | Fixed: only `MIN / -1` at the operand's width is undefined (also for `%`); division by zero still rejected | `tests/c/const_div_signed.c` (int, long, promoted char, `%`); `tests/c/bad_const_div_min.c` (guard, passes before and after) | `repro/bc04` |
| BC-05 | Medium | **Not reproducible on `991f07f`**: `-E inc.c -o pp.i` writes `pp.i`; `-o -` and stdout work | No code change needed. The `-E` output path was rewritten by the native-preprocessor commits (`6227cfd` onward). Guard tests added | `tests/driver.sh` (`-E -o` writes the file; `-o -` and no `-o` write stdout) | `repro/bc05`, `driver-red-baseline.log` |
| BC-06 | Medium | Reproduced: failed compile leaves `demo.inc.o` | Fixed: cleanup covers every exit path; a cleanup failure is reported without hiding the compile error | `tests/driver.sh` (failed compile; failed link) | `repro/bc06`, `driver-red-baseline.log` |
| BC-07 | Medium | Reproduced: `_Generic(0, default: 1, default: 2)` accepted, returns 2 | Fixed: a second `default` is a diagnostic | `tests/c/bad_generic_default.c`; `tests/c/generic_default.c` (valid selections still work) | `repro/bc07` |
| BC-08 | Medium | Reproduced by mutation: removing a row, duplicating a row, and adding a malformed row each printed "matches the record" and exited 0 | Fixed: the whole record is checked against the suite; malformed, duplicate, missing and unexpected rows fail; `--update` refuses to hide a regression | Mutation runs (`repro/bc08`, `repro/bc08-fixed`): all three now exit 1 with the exact reason | `repro/bc08-fixed/*.log`, `conf-update/` |
| BC-09 | Medium | Reproduced by fault injection: a failed `-O2` reference compile reused stale `-O0` objects and `run.sh` exited 0 with the ABI cases marked PASS | Fixed: every reference build is checked; artifacts are per test and level; missing executables are infrastructure failures (exit 2); `ci.sh` no longer hides `run.sh`'s status behind a pipeline (also demonstrated) | Fault-injected run: `INFRA` reported, exit 2, no ABI PASS (`repro/bc09`) | `repro/bc09/run-fakeclang.log`, `run-fault-fixed.log`, `run-clean-fixed.log` |

Two further findings in the review were static. Both are now reproduced or ruled out as above
(BC-08 and BC-09 by mutation and fault injection).

## Behavior changes

- **Intermediates:** link-mode objects and temporary LLVM IR are created in an exclusive `bloodc-PID-TIME-N`
  directory under `$TMPDIR` (or `/tmp`) and removed on every path. A user file is never a temporary.
- **Failed cleanup:** if the scratch directory cannot be removed, a warning names it. The compile's own
  error, or success, is kept.
- **Duplicate outputs:** with `-c` or `-S`, two inputs that would write the same file are an error
  (`bloodc: several inputs would write 'foo.o'`). The first output is still written, as gcc does.
- **`sizeof`:** a variably-modified operand is evaluated. This matches GCC and Clang. Fixed-size operands are unchanged.
- **Constant folding:** `N / -1` and `N % -1` are accepted except at `MIN / -1` for the operand's width.
- **`_Generic`:** a second `default` association is rejected.
- **Conformance record:** `tests/conformance.py` fails on any missing, duplicate, unexpected or malformed row.
  `--update` prints every change, refuses to write over a regression unless `--accept-regressions` is given,
  and writes atomically.
- **Differential harness:** exit 0 only when everything passed; 1 for a regression; 2 for an infrastructure
  failure.

## Verification run on `04d3fd1`

| Gate | Result |
|---|---|
| `./ci.sh gate` (default) | `CI PASS (gate)`, exit 0 (`candidate-gate.log`) |
| Blood unit tests | 14 of 14 (the earlier "7/7" figure was from an older revision) |
| Differential suite (`tests/run.sh`) | 104 passed, 0 failed, including the new cases |
| Compiler driver (`tests/driver.sh`) | 11 passed, 0 failed |
| c-testsuite | clang, gcc and bloodc 220/220 at `-O0` and `-O2`; record matches |
| Conformance mutation tests | removed row, duplicate row, malformed row: each FAIL, exit 1 |
| Conformance `--update` | refuses on regression (exit 1, record unchanged); writes on the real build |
| Dependency files | 796 option sets, 0 failed |
| Warnings vs Clang | 3 files, 19 warnings, 0 files differ; SQLite 1 file, 2 warnings, 0 files differ |
| Layout and ABI fuzzing | `193 agree, 7 references differ` (same as the baseline) |
| Microsoft layout fuzzing | `105 agree, refused, 6684 agree, same, 894 differ, as clang, 277 differ, refused, 40 unusable` (verbatim, unchanged from the baseline) |
| SQLite (short) | PASS, both versions |
| `blood lint` | 20 advisories, the same as the baseline |

SQLite long and CPython results are recorded in the evidence directory once they finish; see the
remaining-blockers section below.

Two gates ran on the baseline before any change: the full default gate passed (`baseline-gate-991f07f.log`),
and the BC-01 to BC-09 reproductions are in `repro/`.

## Known limitations

- **Independent review not yet done.** Every fix in this branch was written and verified by the same
  session. Two reviewers who did not implement the fixes still need to examine `04d3fd1`.
- **CPython and long SQLite** were not complete when this record was written.
- **Undefined-behavior record row:** `00144` now produces `pass` at both levels on this LLVM, where the
  record says `pass/exit-48`. Its class allows this, so the gate passes. The record was not updated.
- **Not run:** the CI host profile (Clang 18.1.3, GCC 13.3.0); GitHub Actions; any push.
- **Unchanged:** no debug info (`test_gdb` still fails only under BloodC); no standards compliance claim.

## Release

- Version: **provisional**. Nothing is tagged, merged or published. The candidate is branch
  `rc/correctness-candidate` at `04d3fd1`, plus this document.
- Rollback: discard the candidate branch, or revert its merge commits. `v0.2.0` and `main` are untouched.
