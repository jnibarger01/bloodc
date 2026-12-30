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
| BC-09 | Medium | Reproduced by fault injection: a failed `-O2` reference compile reused stale `-O0` objects and `run.sh` exited 0 with the ABI cases marked PASS | Fixed: every reference build is checked; C reference objects are per test and level, and the gcc ABI reference objects are built once, since they do not depend on the level; missing executables are infrastructure failures (exit 2); `ci.sh` no longer hides `run.sh`'s status behind a pipeline (also demonstrated) | Fault-injected run: `INFRA` reported, exit 2, no ABI PASS (`repro/bc09`) | `repro/bc09/run-fakeclang.log`, `run-fault-fixed.log`, `run-clean-fixed.log` |
| BC-10 | High | Reproduced: with a failing `nm`, both visibility export checks printed PASS and the run exited 0 (`pipeline status = sort`) | Fixed: each extraction step is checked and written to a file; two readers (nm, readelf) must agree; the list must contain the names each build must export; any failure is infrastructure (exit 2). Adjacent pipelines audited and fixed: `sqlite.sh` speedtest status, `sqlite_full.sh` fuzz result (`errors out` lines were not checked for zero), `sqlite_full.sh` testfixture listing, `driver.sh` BC-05 stdout checks, `cpython.sh` failure list | `tests/run_selftest.sh`: red on `HEAD` (original `run.sh`: exit 0, both PASS); green on fix (exit 2, INFRA) | `~/projects/_evidence/bloodc-remediation/` run_selftest outputs (see Revision 2 section) |
| BC-11 | High | Reproduced with the unmodified script: `--update` accepted a BloodC compile regression at `-O0` for `t_ub` (recorded `pass/exit-48`) and exited 0; the undefined-behavior branch skipped the regression check whenever runtime outcomes differed | Fixed: compile-state is judged per compiler and per level; a program that compiled and no longer compiles fails the check and is never written by `--update` (even with `--accept-regressions`); runtime regressions need the flag; undefined-behavior rows keep their recorded runtime value and print a note | `tests/conformance_test.py` (29 mutation tests: refused, crash, compile timeout, per-level, UB compile loss, UB runtime variation, unclassified, improvement, malformed, missing) | Scratch reproduction (old script); `tests/conformance_test.py` output in the gate log |

Findings BC-10 and BC-11 were raised by the second review of `04d3fd1` and are dispositioned in the Revision 2 section below. Two further findings in the review were static. Both are now reproduced or ruled out as above
(BC-08 and BC-09 by mutation and fault injection).

## Behavior changes

- **Intermediates:** link-mode objects and temporary LLVM IR are created in an exclusive `bloodc-PID-TIME-N`
  directory under `$TMPDIR` (or `/tmp`) and removed on every path. A user file is never a temporary.
- **Scratch directory and `TMPDIR`:** `-E`, `-S`, `-M` need no scratch directory and work with an unusable
  `TMPDIR`. `-c` and link do need one (the intermediate `.ll` and objects), so with an unusable `TMPDIR` they
  fail with a diagnostic and leave no output. The base code wrote the intermediate next to the output for
  `-c`; that changed with the scratch directory and is recorded here as a deliberate behaviour change.
- **Failed cleanup:** if the scratch directory cannot be removed, a warning names it. The compile's own
  error, or success, is kept.
- **Duplicate outputs:** with `-c` or `-S`, two inputs that would write the same file are an error
  (`bloodc: several inputs would write 'foo.o'`). Every output name is checked before any input is compiled,
  so a rejected invocation writes nothing and leaves a pre-existing file byte-identical.
- **`sizeof`:** a variably-modified operand is evaluated. This matches GCC and Clang. Fixed-size operands are unchanged.
  For a type-name, the bounds of a pointer's array are not evaluated, because the pointer's size does not depend on
  them: `sizeof(int (*)[n++][2])` leaves `n` at 4, as GCC and Clang do (`tests/c/vla_sizeof_pointer_type.c`, red
  before the fix). A variable array type named directly, such as `sizeof(int [n++])`, is still evaluated.
- **Constant folding:** `N / -1` and `N % -1` are accepted except at `MIN / -1` for the operand's width.
- **`_Generic`:** a second `default` association is rejected.
- **Conformance record:** `tests/conformance.py` fails on any missing, duplicate, unexpected or malformed row.
  `--update` prints every change, refuses to write over a regression unless `--accept-regressions` is given
  (a BloodC outcome change that is not a pass is a regression, except for an undefined-behavior row, whose runtime
  variation is tolerated and reported as a note without rewriting its recorded value, as BC-11 requires;
  a compile loss is never accepted),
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

## Known limitations (as of `04d3fd1`; the current state is in round 6 below)

- **Independent review not yet done.** Every fix in this branch was written and verified by the same
  session. Two reviewers who did not implement the fixes still need to examine `04d3fd1`.
- **CPython and long SQLite** were not complete when this record was written.
- **Undefined-behavior record row:** `00144` now produces `pass` at both levels on this LLVM, where the
  record says `pass/exit-48`. Its class allows this, so the gate passes. The record was not updated.
- **Not run:** the CI host profile (Clang 18.1.3, GCC 13.3.0); GitHub Actions; any push.
- **Unchanged:** no debug info (`test_gdb` still fails only under BloodC); no standards compliance claim.

## Release

- Version: **provisional**. Nothing is tagged, merged or published. The branch is `rc/correctness-candidate`;
  the commit under review is named in the round 6 section. `04d3fd1` is the earlier revision these sections describe.
- Rollback: discard the candidate branch, or revert its merge commits. `v0.2.0` and `main` are untouched.

## Revision 2: candidate with BC-10 and BC-11

The second review (`04d3fd1`) was accepted. The candidate was extended with BC-10 and BC-11 and the
CPython gate was made fresh. Earlier sections describe `04d3fd1` and remain as recorded.

| Role | Revision |
|---|---|
| Visibility and extraction fix (BC-10) | `43ef7a6` |
| Conformance per-level judgment and mutation tests (BC-11) | `1d86076` |
| Fresh CPython runs, failure-list checks, junit output | `3b60bcc` |
| Default gate on `3b60bcc` | `CI PASS (gate)`, exit 0 (`candidate-gate-run2-3b60bcc.log`) |

### Default gate on `3b60bcc`

- Blood unit tests 14 of 14; differential 104 passed, 0 failed; driver 11 passed, 0 failed.
- c-testsuite: clang, gcc and bloodc 220/220 at `-O0` and `-O2`; `conformance: matches the record`, with the
  `00144` note.
- New: conformance state-transition tests (`tests/conformance_test.py`) and run.sh self-tests
  (`tests/run_selftest.sh`) both pass.
- Dependency files 796 option sets, 0 failed; warnings vs Clang 0 files differ; layout fuzz 193 agree,
  7 references differ (unchanged); Microsoft layout fuzz unchanged; macro fuzz 791 agree, 627 both refuse,
  82 references differ (unchanged).
- Lint: 20 advisories, the same as the baseline.
- SQLite (short) PASS for both versions. SQLite long: see the SQLite result below.

### CPython: unresolved

The first full CPython comparison (`candidate-cpython.log`) ended with `FAIL cpython` (exit 1). Failures
under BloodC only: `test_gdb.test_pretty_print` (known: BloodC emits no debug information) and
**`test_subprocess`** (not previously recorded).

What is known:
- The original summary says `test_subprocess failed (1 error, 2 failures)` at load average about 6.7, with
  no tracebacks: the non-verbose log does not name the assertions.
- Isolated runs of `test_subprocess` on the BloodC-built interpreter passed 4 of 4 (one verbose, three
  repeats); the Clang-built interpreter passed in the full run and in isolation. An isolated pass is not
  evidence that the full run is flaky; the failure is unexplained.
- The original logs are still in `.ext/cpython-gate/` in this worktree (`bloodc-a34d55ebc32b/test.log`, `failed`)
  and in `~/projects/_evidence/bloodc-remediation/candidate-cpython.log`. They have not yet been copied to the
  evidence directory.

What was changed to investigate: `tests/cpython.sh` now runs fresh (earlier logs are archived under
`.ext/cpython-gate/<build>/archive/`, never reused), writes a `junit.xml` with each failure's traceback, and checks
its failure list against the summary's `failed=` count.

**Not done:** the fresh full CPython comparison. The command that starts it was denied by the automatic
action check in this session, so it was not run and no fresh result exists for `3b60bcc`. Until it passes,
CPython is **not verified** for this candidate. The cause of `test_subprocess` is **unresolved uncertainty**.

### Row `00144` (undefined behavior): proposed disposition

Program (c-testsuite `single-exec/00144.c`, pinned commit): `int i; i = i ? 0 : 0l;` reads `i` before it
is initialized. The object's address is never taken. C11 6.3.2.1p2 makes an indeterminate-value read of
such an object undefined behavior. The result of `main` therefore depends on a stack value, and the test
has no defined expected exit status.

Observed on this workstation (Clang 23.1.7, GCC 16.2.1):

| Build | `-O0` exit | `-O2` exit |
|---|---|---|
| baseline `991f07f` BloodC | 0 | 0 |
| candidate `3b60bcc` BloodC | 0 | 0 |
| clang 23.1.7 | 0 | 0 |
| gcc 16.2.1 | 0 | 0 |

The environment was varied from 0 to 144 times 37 bytes of padding for both BloodC `-O2` binaries and both
reference binaries: exit 0 every time. The recorded `pass/exit-48` came from `fb664e8`, a commit that also
records a CI host profile run (Clang 18.1.3). That is consistent with LLVM-version dependence, but it is a
**hypothesis**: Clang 18.1.3 is not installed here and was not run.

Proposal, not applied (the owner decides): keep the row unchanged. The class `undefined-behavior` is
correct. The new `--update` keeps the recorded runtime value and reports a note, so the gate passes. Optionally
amend the reason text to say the value depends on the LLVM version. Do not change the value without owner
approval.

### SQLite long gate

`./ci.sh sqlite` on `3b60bcc`: `CI PASS (sqlite)`, exit 0 (`candidate-sqlite-run2-3b60bcc.log`). Eight fuzz
databases each report `0 errors out of N tests`. The TCL `veryquick` suite reports `0 errors out of 329084 tests`.
The short SQLite workloads and speedtest1 pass for both versions.

### Gaps before any release decision

1. CPython fresh comparison not run (denied in this session); `test_subprocess` cause unexplained.
2. CI host profile (Clang 18.1.3, GCC 13.3.0) not installed; not run.
3. GitHub Actions not run; no push has been made.
4. Independent reviewer verdicts: see the review rounds section below.

## Review round 1 (frozen at `23bab4b`): BLOCK, both passes

Two isolated reviewers (Pass A Investigator, Pass B Blind Challenger) reviewed `23bab4b` against the
contract. Neither had seen the other's output or the author's reasoning. Both returned **BLOCK**. Their
reports are kept here in summary; the findings were re-checked against the source before any change.

| Finding | Raised by | Severity | Disposition |
|---|---|---|---|
| A malformed prior cell (for example `pass `) was treated as no history, so `--update` wrote a compile regression | A and B | high | Fixed (`9f3166a`): no usable prior outcome means a refusal is a compile loss and `--update` refuses. Mutation test `test_malformed_prior_cell_with_refusal_is_refused_and_record_kept`. |
| A dropped row had the same bypass | B | high | Fixed (`9f3166a`). Test `test_dropped_row_with_refusal_is_refused`. |
| A compiler killed by a signal was recorded as `compiler-crash--11` and judged a runtime change | A and B | high | Fixed (`9f3166a`): reported as `compiler-crash-(128+signal)`, a compile loss. Test `test_signal_killed_compiler_is_a_compile_loss`. |
| An undefined-behavior row lost its class on a clean rewrite (pre-existing, `991f07f`) | A | medium | Fixed (`9f3166a`). Test `test_undefined_behavior_class_survives_a_clean_rewrite`. |
| `cpython.sh` archive check ran from the wrong directory, so the earlier logs were overwritten | A and B | high (evidence) | Fixed (`9f3166a`): the directory is entered first; the summary line is required. Checked by simulation; no full CPython run yet. |
| With several inputs and no `-o`, `-c` or `-S` overwrote a pre-existing output before rejecting the collision | B | medium | Fixed (`b4d0ccb`): outputs are named before any compile. Driver tests `rejected_collision_keeps_outputs` (red on the previous binary). |
| The sizeof comment misnamed the C11 concept | B | low | Fixed (`b4d0ccb`), comment only. |
| On SIGINT or SIGTERM the scratch directory under `$TMPDIR` is not removed | A and B | low | **Not fixed, documented.** The compiler has no signal cleanup. Normal exits, failed compiles and failed links are covered. A stale `bloodc-PID-*` directory can remain after a signal. |
| The origin of BC-05 is undetermined: the candidate changed nothing in the `-E` path | B | low | Recorded as is. The BC-05 cases are guards that passed on `991f07f` too, so they are not red-to-green evidence. |

Reviewer checks that passed and are not changed: the constant-folding edge cases (`INT_MIN / -1`,
`LONG_MIN / -1`, `%` by `-1`, unsigned division by zero, and narrow signed types); VLA `sizeof` evaluating
`p++` once for a pointer to a VLA, and leaving a fixed-size operand unevaluated; the `run.sh` extraction
rejecting a failing readelf, a missing required name, and an empty object; temporary directory fallback
and cleanup.

### Review round 2

The second round is recorded in the section below once the fresh reviewers have reported on the new
candidate. Its verdicts apply only to the revision they name.

## Review round 5 (frozen at `8332b8b`): Reviewer A BLOCK, Reviewer B PASS

Reviewer A (build from the frozen commit, sha256 `6602ec7e…`) blocked on:
- **F1 (medium, BC-08):** a wrong-output row kept a stale reason. Fixed: a non-passing BloodC row without a
  diagnostic takes its outcome as its reason; an undefined-behaviour row keeps its human reason. Test
  `test_stale_reason_on_a_wrong_output_fails_the_check`.
- **F2 (medium, BC-01):** a compiler killed by a signal (SIGSEGV on deeply nested input) leaves its empty 0700
  scratch directory behind. No user file is touched. Blood 0.0.23's standard library exposes only `signalfd`,
  not a signal-handler API, so this is the same signal-time limitation as SIGINT and SIGTERM. **Open:** it
  needs an owner decision (accept as a limitation, or a sweep of stale directories on the next run).
- **F3 (low):** a compiler that exits 0 without writing an executable crashed the checker. Fixed: a compile loss.

Reviewer B passed with no critical or high findings and raised:
- **F1 (medium):** the same stale-reason gap. Fixed as above.
- **F2 (medium, BC-08/BC-11):** the checker trusts a record's `undefined-behavior` class. A hand-edited class on a
  previously passing row would silence a regression. The check cannot tell an edit from a real classification;
  the record's git history is the guard. **Limitation, not fixed.**
- **F4 (low, pre-existing, not in the contract):** link mode with `-o -` behaves differently from `-E`/`-S`.
  Not changed.
- **F5/F6/F7 (low, test strength):** a failed-compile path after the intermediate exists, the missing-program
  branch of the BC-03 runtime case, and the run.sh missing-name branch have no direct test. Not changed.
- **F9 (low):** the compile-timeout test would pass with the process-group kill removed, so the kill is
  unverified by a repository test. Already declared.

## Round 6: installer, fault injection, mutation, sanitizers

Evidence is in the evidence tree, not in the repository: `final/mutation/`, `final/sanitizers/`,
`final/gate-frozen/`, `final/cpython-*.log`, `final/perf-*/`. The commits are listed in the ledger.

**Interrupted compilation (item 1).** Changed after round 5 (`50682b6` moved IR to a pipe and staged `-c` output
in scratch; `tests/driver.sh` gained the matching cases). The interrupted-compile check now requires the compile to
still be running when the signal is sent, so an instantly-exiting compiler cannot pass it. The residue limitation
below still applies.

**Mutation testing (item 4).** Full harness (conformance, selftest and driver groups), run on the candidate before
the review fixes: 87 of 87 valid non-equivalent mutants killed, from 41 of 87 at the start of this round. The
denominator is the survey's (91 rows, 4 equivalent, 87 valid) and was not changed.

Four rows are excluded as equivalent, each with a reason:
- C41: rows are already inserted in sorted order, so the file content is the same.
- C47: the later self-check refuses the same state.
- S12: the required-name loop fails on an empty list.
- T06: `run.sh` exits 0 only when both export checks print PASS. This depends on the guard at `run.sh:104-106`;
  if that guard were also removed, T06 would survive. That double fault is not tested.

Disclosures about the harness:
- C15 was first defined as a 20 s to 200 s timeout change. That mutant survived in a run that used a stale copy of
  the tree. It was then redefined as `RUN_TIMEOUT * 10`, which the new test kills. The row keeps its number and the
  count is unchanged. The original definition is recorded here and in the ledger.
- Round 6 added the `run_faults.sh` and `driver_selftest.sh` stand-ins. Each one names the `FAIL` line it must
  produce, and the meta-test checks for that line. This closes a gap where a stand-in could fail for a different
  reason and still count as caught.

**Installation (item 6).** `tools/install.sh` installs, upgrades, rolls back and uninstalls, with a manifest of
owned files. (This in-place design was replaced in `fc795ad`; the paragraph describes it as it was at `963e838`.) `tests/install_test.sh` ran 26 cases at that commit. The rollback model was rewritten after the round-2 review: the
rollback record is written in full before any file changes; a failed or interrupted install (INT, TERM, HUP)
restores from it; a successful install replaces the earlier record only at the end; rollback checks every backup
first and also works for a fresh `--force` install. Usage and limits are in `docs/INSTALL.md`. Known limits: one
level of rollback; a rollback that fails part way leaves the record in place so that it can be run again.

**Sanitizers (item 7).** Valgrind memcheck on the compiler built in the pinned container from `04242d6`: 150 runs,
0 errors; on 62 generated programs: 0 errors. Not done: AddressSanitizer and UndefinedBehaviorSanitizer on the
compiler (`blood build` has no sanitizer flags) and on generated code (the driver does not forward `-fsanitize`).

**Which commit is gated.** `src/` is identical from `24d2fcf` to the current candidate. Tests and tools changed in
later commits (`tests/driver_selftest.sh`, `tests/run_selftest_faults.sh`, `tests/driver.sh`, `tools/install.sh`,
`tests/install_test.sh`). Each gate and mutation result below names the commit it ran on. The current candidate is
gated only where a result below names its commit. Documentation-only commits do not change the code under review.

**Gates, by commit.** `24d2fcf` is the commit of the round-1 review. `3893a18` is the review-fix commit; it
changes no file under `src/`, and its compiler binary is byte-identical to the one `24d2fcf` built.
- Default gate, host: `24d2fcf` PASS; `3893a18` PASS (`./ci.sh gate`).
- Default gate, pinned `ubuntu:24.04` container (clang 18.1.3, gcc 13.3.0, glibc 2.39): `24d2fcf` PASS
  (`final/gate-frozen/gate.log`). `3893a18`: pending when this section was written.
- CPython, host: `24d2fcf` PASS, 51,843 tests run; the only BloodC-only failure is the known
  `test_gdb.test_pretty_print` (`final/cpython-24d2fcf.log`). Earlier evidence `final/cpython-9dee786.log` is a
  different commit and is kept only as history.
- CPython and SQLite in the pinned container, and the mutation re-run on `3893a18`: pending when this section
  was written.

**Nesting (fixed in `02c8c86`).** The open limit from review A round 1 is fixed. Every recursive parse path now
spends a unit of the shared `NEST_LIMIT` budget: conditional else branches, array suffixes, struct and union bodies,
initializer braces, the postfix chain, and the `#if` evaluator. Probes that crashed at 20,000 levels (ternary chains,
array dimensions, nested structs and unions, `#if` parentheses and unary operators) now give a diagnostic at both
`-O0` and `-O2`. A postfix chain that crashed at 1,282 levels inside a function is refused at 390 nodes. The measured limits
and the C11 minimums they satisfy are in `docs/LIMITS.md`; `tests/nesting_limits.py` checks them. Parentheses keep
their earlier depth: 259 accepted, which satisfies the project's requirement of 256.

**Installation (replaced in `fc795ad`).** The installer now installs each version into `lib/bloodc/V/` and makes it
active with one rename of the relative symlink `bin/bloodc`. Rollback re-points the link, so it copies nothing. The
earlier in-place design was reviewed in rounds 3 to 5, and each round found a new window for interruption in its
rollback; the new layout has no in-place file replacement. `tests/install_test.sh` runs 22 cases at round 8 (27 at round 9). Round 6 review of
`ae2aedf` found five installer defects (the record written before the link moved, a failed activation that left a
broken link, a move-aside name collision, a predictable temporary name, and a link removed while its version still had a
file). Round 7 review of `921fcba` found more: operator chains that build several nodes per operator (a crash below the
limit), a subscript chain, a broken move-aside check, and a signal after the move-aside. These are fixed. The chain
limits now count the nodes built. Round 8 review of `d08bae2` found compound-assignment chains crashing below the
limit (fixed: each compound level costs two units), and installer defects: a move-aside that could move the link into a
directory (fixed: a fresh directory is created with mkdir, and the link is hard-linked into it), cleanup that removed
temporary names and the staging directory without checking that this run created them (fixed), a manifest entry with
`..` (fixed: only the three known files are touched), and a first install that kept an earlier record (fixed).
Tests cover the rollback and activation cases and the signal after the move-aside. The temporary-name cases and the
race at the move-aside are not covered by a test.

**Gates for the current candidate.** See the candidate record at the end of this section. Earlier gate and mutation
results name the commits they ran on and are not evidence for later commits.

**Rounds 10 and 11 (installer and nesting, commits `96a9b85`, `59803f4`).** Round 10 reviewers found an unbounded
type-name recursion (`typeof`, `_Atomic`, `_Alignas`), which is now charged, and a temporary-name write that followed
a planted link. Round 11 found that `ln -s` wrote through an existing name, that a failed rollback left the record
changed, that a manifest could omit the binary, that a failed checksum was masked, and that a symlinked library
directory was followed. Each is fixed and covered by `tests/install_test.sh` (32 cases) or the nesting harness
(180 checks). The installer now needs GNU coreutils (`ln -T`). Reviews of the round 11 fixes are not yet run.

**Round 12 (commit `8ff36e6`, reviewed).** Reviewer A passed the nesting code and harness (180 checks) with seven
documentation and diagnostic corrections, all made: the weights, the subscript and unary costs, the nested-group
totals, the preprocessor's separate counter, the stack table (now upper bounds, with the assignment chain and the
4476 KB precondition; superseded by docs/LIMITS.md, which states 4480 KiB), and two clearer diagnostics. Reviewer B blocked the installer on one high and four medium
findings: a failed checksum during staging was masked, a manifest whose last line had no newline dropped its last file,
`mv` and `cp` followed planted links, a link to a directory blocked the activation, and an unreadable link was reported
as restored. All are fixed; `tests/install_test.sh` now runs 32 cases, including the checksum failure and the
unterminated manifest. These fixes are not yet re-reviewed.

**Round 13 (commit `e4475ef`, reviewed).** Reviewer A (nesting) blocked narrowly: three diagnostic texts added in round 12
did not match their inputs; they were reverted to the earlier wording, and the stack precondition was restated as a
measured band (4470 to 4479 KiB, passing at 4480 KiB). Reviewer B blocked on three installer findings: uninstall
dropped its last manifest line when it had no final newline; an install or rollback proceeded when readlink failed;
and a `--force` move-aside onto a link to a directory left a directory behind. All fixed; `tests/install_test.sh` runs
31 cases.

**Round 14 (commit `3f2b897`, reviewed).** Reviewer A (nesting) found the stack band, the unit mix, and the diagnostics
the reverted texts left misleading; the stack band is documented in docs/LIMITS.md. It also found that
`__builtin_offsetof` designators are not type-checked (`a[0][0]` on `int a[1]` is accepted): an open finding, see
below. Reviewer B found that uninstall removed the user's link when readlink failed (high), an unlisted file lost its
manifest, a link to a directory created files before refusing, and a dangling version link was not counted. All fixed;
32 installer cases.

**Fixed in round 16 (offsetof).** `__builtin_offsetof` designators were not type-checked: `a[0][0]` on `int a[1]`
compiled with exit 0. Now a subscript needs an array, and a constant index must be in range when the length is known
(src/expr.blood, `Cc.builtin`). Valid nested array, struct and union designators are unchanged and match clang
(`tests/c/offsetof_designators.c`). Invalid ones are refused (`tests/c/bad_offsetof_scalar.c`,
`tests/c/bad_offsetof_range.c`). The earlier "open finding" is closed by this change.

**Round 15 (commit `6d0c586`).** Reviewer A passed the nesting code and documentation (180 harness checks); its four
documentation items were applied: this record, the offsetof entry above, the KiB/MiB unit unification in
docs/LIMITS.md, and the superseded round 12 figure.

**Round 16 (Phase 1 of the final remediation, batch on top of `e67b4a8`).** The eight installer findings from the
round 15 reviews are each fixed with a regression case in `tests/install_test.sh` (now 47 cases): the dry run predicts
the link removal; an unexpected file keeps its version manifest and is reported; dangling and staging entries are
reported; a removal failure is reported with a non-zero exit; a checksum failure is reported as such; a link whose
version is `.` or `..` is not treated as bloodc's; an unreadable link is reported as unreadable; and a failed
activation removes its temporary link, with rollback checking the link it switched to. The offsetof designator defect
is fixed and covered by the three `tests/c/` programs named in the fixed entry above. Low-severity wording items and
other non-blocking notes are listed in docs/FUTURE-BACKLOG.md.

**Round 17 (on top of `2b3079b`).** Reviews of the round 16 commits each ended in BLOCK and were fixed in turn. The two
reviews of `2b3079b` stopped before a verdict, so it was audited directly, with these results:

- The round 16 range check refused valid programs that `e67b4a8`, GCC and Clang accept: one-past-end offsetof
  (`m[2]`) and the trailing-array idiom (`d[16]` on a last `char d[1]`). Now accepted
  (`tests/c/offsetof_designators.c`); the refusals are `tests/c/bad_offsetof_*.c`.
- Compiler traps on extreme constants in initializers (index overflow, static data and range expansion running out of
  memory), some older than this branch. A sweep of 20 extreme values through 54 constant positions went from 186
  inputs exiting other than 0 or 1 to none. Limits are in docs/LIMITS.md; tests are `tests/c/bad_designator_*.c`,
  `bad_static_data_*.c`, `bad_range_expansion*.c`, `bad_vector_huge.c`, and `static_init_bounds.c`.
- Out-of-range nested designators (`[1][5]` on `int a[2][2]`) and flexible array members initialized at block scope
  were accepted and wrote outside the object. Both are refused (`bad_designator_*range.c`, `bad_flex_*.c`).
- Uninstall: an unlistable `lib/bloodc` or unsearchable `lib` was treated as empty; a dry run disagreed with the real
  run on unwritable directories and on `previous`; a planted record link was removed. Dry and real runs now share one
  removal predicate, and `tests/install_test.sh` (76 cases) compares them over 22 states. Version names `previous`
  and `-...` are refused.

## Round 18: the CPython gate, translation limits, output files (2026-12-28)

Found on `5797179`, whose container gate and SQLite run passed and whose CPython run failed.

- **CPython configure failed in the container** (`./config.status: line 530: 0a1,846: command not found`). The driver
  wrote `-S`, `-E`, `-MF` and `-c` outputs with an atomic rename, which replaces the destination node.
  `tests/diagnostics.py` compiles with `-S -o /dev/null`, and the CI container runs as root, so `/dev/null` became a
  9 KiB file of LLVM IR for the rest of the job. Reproduced on the unchanged commit with a watcher on the device
  node. Non-regular destinations are now written in place (`write_output` in `src/main.blood`; `special_outputs` in
  `tests/driver.sh`). Run unprivileged, the old compiler failed with `I/O error on /dev/null` instead.
- **Valid input past the nesting budget.** 775 consecutive `case` labels were refused, below the C11 minimum of 1023,
  and so were wide expressions such as a 4x4 determinant. Labels are now parsed and lowered in a loop, and an
  expression is charged for its deepest path instead of the sum of its operands (`docs/LIMITS.md`;
  `tests/c/translation_limits.c`). The stack needed by the worst accepted input is unchanged, and 2,608 adversarial
  compiles on a 6 MiB stack ended without a crash. `NEST_LIMIT` and the stack size are unchanged.
- **Exponential macro expansion trapped the compiler** (`arena_out_of_memory`, exit 101, after 25 s and 1 GiB) on 30
  short `#define` lines, as the released compiler does. Clang also runs out of memory. Macro replacement now has a
  budget and a diagnostic (`tests/c/bad_macro_expansion*.c`). The SQLite amalgamation uses about 1/39 of it.


## Round 19: pull request 5 (2026-12-28)

Pull request 5, the fixes from the review of pull request 2, was still open and was not part of the candidate. Run
against the candidate as of round 18, its own tests failed: 77 of 400 jump programs around variable-length arrays
(crashes among them), 349 of 600 include trees, jumps into variably modified scope that were accepted, the predefined
inline macros of C90, and the order of `-W` options. Its commits are merged here. Its way of writing to devices is
replaced by `write_output` of round 18; the IR still reaches Clang through a pipe.

## Round 20: review of `3b92ee3` (2026-12-28)

An independent compiler review blocked the candidate. All six findings are fixed; all but the first were also in the
released compiler.

- **Valid code refused as nested too deeply.** A chain's units were held until the outermost expression ended, so the
  statements of a statement expression, the elements of a compound literal, and the operands of `=` and `?:` added up.
  Each chain now releases its units when it ends, and a subscript counts the deeper of its two sides.
- **Endless compile** on a structure with a flexible array member, or many empty elements, passed or returned by value.
- **Wrong return convention** for a structure holding only a `long double`: it comes back in `st0`.
- **Silently wrong initialization** after a nested designator: what follows now continues from the designated member
  (`tests/c/designator_continue.c`).
- **Memory growth** on deeply nested macro arguments, ahead of the depth diagnostic: argument copies now count against
  the macro budget.
- **Stack overflow** on a designator or a structure argument through very many typedef levels.

Found while fixing these, also in the released compiler: a tagged or typedef'd struct or union with no declarator
inside another (`struct outer { struct inner { int a; }; int x; };`) became an anonymous member, as if
`-fms-extensions` were given, so the outer one had another size than with GCC and Clang
(`tests/c/anon_member.c`).

## Round 21: review of `a49bfac` (2026-12-28)

The review found the six fixes of round 20 mostly holding, and blocked on one defect the third of them introduced.

- **Wrong calling convention** for some unions of a `long double` with other members: the new loop merged all members
  into one result, and with x87 the order matters. Each aggregate is now classed on its own, in declaration order
  (`x7` to `x11` in `tests/c/abi.h`).
- **Stack overflow** on types stacked thousands deep through typedefs: a declared type now has at most 2048
  derivations (docs/LIMITS.md). The released compiler crashed on these too, at other depths.

## Round 22: review of `71ad881` (2026-12-28)

Both fixes of round 21 held. The review found two older defects, also in the released compiler.

- **Result address not returned:** a function returning a structure in memory did not leave that address in `%rax`,
  as the x86-64 ABI requires. It is now declared `sret` to LLVM (`tests/c/abi_sret_lib.c`).
- **Exponential compile time:** comparing two function types whose parameters repeat the type below took four times as
  long for each two levels. A pair of function types is now compared once.

## Round 23: review of `f4377b0` (2026-12-29)

Both fixes of round 22 held. The review found two silent wrong-code defects, both also in the released compiler.

- **Overridden initializers kept old values.** A braced list or a string for a subobject that already had a value now
  replaces the whole subobject, as does initializing a union through another member (`tests/c/designator_override.c`).
  A designator inside a structure initialized from an expression keeps the rest, as Clang does; GCC differs there.
- **Copies of volatile structures and unions were not volatile**, so LLVM removed or merged them. Assignment,
  initialization, zeroing, argument passing and return of an aggregate that is volatile or has a volatile member are
  now volatile accesses (`tests/volatile.py`).

## Round 25: release review of `047ed8d` (2026-12-29)

A second independent review, of everything around the compiler, blocked on three points.

- **A joined `-oFILE.o` was ignored and another file overwritten**, also in the released compiler: any argument ending
  in `.o`, `.a` or `.so` was given to the linker, so `-ofoo.o`, `-MFdeps.o` and `-MTobj/foo.o` were too. A suffix now
  marks only a file name, not an option (`tests/driver.sh`, `tests/deps.py`).
- **The SQLite gate passed when speedtest1 differed at `-O0`**: a failing comparison in an `&&` list does not stop a
  `set -e` script, and the `-O2` result became the exit status. It now stops (`tests/sqlite_selftest.sh`).
- **The release archive lacked Blood's licence**, which a distributed `bloodc` has to include.

## Round 26: independent audit of `7ba78fd` (2026-12-29)

An audit found three silent miscompilations that the reviews and gates had passed. All three reproduced, and all three
are also in the released compiler's code paths.

- **`__builtin_trap` did not trap.** It was lowered like `__builtin_unreachable`: at `-O0` execution ran on, and at
  `-O2` the optimizer deleted the check leading to it, so an out-of-range access went ahead. It now calls `llvm.trap`
  (`tests/c/builtin_trap.c`).
- **A bit-field store rewrote other members.** It read and wrote the whole declared-type unit, so `s.a = 1` on
  `struct { int a : 24; _Atomic unsigned char rc; }` could undo another thread's update of `rc`. Where a unit holds
  bytes of another memory location (C11 3.14), only the field's own bytes are now accessed
  (`tests/c/bitfield_neighbours.c`, `tests/bitfield_access.py`).
- **An integer converted to `float` in a static initializer was rounded twice**, through `double`, and could differ by
  one unit in the last place from the same conversion at run time. The same folding decided constant comparisons
  (`tests/c/static_float_rounding.c`).

Looking for the same kind of error among the other builtins found that `__builtin_expect` did not evaluate its second
argument, so a side effect there was lost; it does now (`tests/c/builtin_expect_effects.c`).

The installer also now installs every licence notice its source has, including Blood's from a release archive
(`tests/install_test.sh`).

## Round 27: fresh review of `78d0cfc` (2026-12-29)

The review blocked the candidate. All three findings reproduced; they are older than the changes it was reviewing.

- **`switch` on `__int128` took the wrong branch for a negative case label.** The label was held in 64 bits and
  zero-extended, so `case -1:` matched 2^64 - 1 and not -1 (`tests/c/switch_int128.c`).
- **Accesses inside packed objects could fault at `-O2`.** Array subscripts and packed anonymous members kept their
  type's alignment, and the optimizer used aligned vector instructions on them. The alignment of an access now follows
  from the object and the offset in it (`tests/c/packed_alignment.c`).
- **A static object could be larger than `sizeof`** when a packed bit-field ended it, which broke tables walked
  through `__start_` and `__stop_` symbols (`tests/c/static_object_size.c`).

## Round 28: interaction regression (2026-12-29)

A seeded test that combines the features behind the earlier findings (`tests/interactions.py`,
[docs/REGRESSION-STRATEGY.md](REGRESSION-STRATEGY.md)) found one more defect in `525a07b`, on the same theme as
round 27.

- **A structure passed by value from a less aligned place could fault.** The call handed `byval` the member's own
  address and claimed the calling convention's alignment for it. A member of a packed structure holding `__int128`
  segfaulted at `-O0` and `-O2`; smaller claims (`align 8` on a 4-aligned address) were false without faulting. Such
  an argument is now copied first, as Clang does (`tests/c/packed_alignment.c`).

## Round 29: promotion of values taken from bit-fields (2026-12-29)

An independent review of the round 28 build found two silent miscompilations, both also in 0.2.0. An unsigned bit-field
narrower than `int` promotes to `int`, and BloodC applied that only to the member itself:

- The value of an assignment, compound assignment, prefix `++` or `--`, comma, or `a ?: b` on such a field had the
  declared `unsigned` type, so `(s.n = 3) - 4 < 0` was false.
- A right side with effects is evaluated into a temporary first. The temporary had the declared type, so
  `x /= volatile_field` divided unsigned.

Expressions now follow the value back to its bit-field, as Clang does, and both temporaries have the promoted type.
Where GCC and Clang differ (postfix `++` and statement expressions), BloodC keeps Clang's behaviour. The regression is
`tests/c/bitfield_promotion.c`, which printed 79 wrong lines before the fix, and `tests/interactions.py` now generates
these forms. The same review's run of the pinned image showed that the interaction test needed a sanitizer run-time
library the image does not have; its reference build now uses trap mode.
