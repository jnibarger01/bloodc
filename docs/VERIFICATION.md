# Verification

## 0.3.0

The release notes on the release page name the commit and the results of the runs made on it. The gate is still
`./ci.sh --full`. Since 0.2.0 it also checks the compiler driver's handling of files, the documented nesting limits,
installation and rollback, dependency files, required diagnostics, the built-in preprocessor against Clang's, and that
copies of volatile aggregates survive optimization.

## 0.2.0

The full gate, `./ci.sh --full`, on commit `79a136e` (tag `v0.2.0`), on three machines, on
2026-12-26. It passed on all three.

| | Cloud workspace | GitHub Actions, run 52027220494 | Workstation |
|---|---|---|---|
| System | Ubuntu 24.04, glibc 2.39 | `ubuntu:24.04` container | CachyOS, glibc 2.44 |
| Clang / GCC | 18.1.3 / 13.3.0 | 18.1.3 / 13.3.0 | 23.1.7 / 16.2.1 |
| Blood | 0.0.23 `304e45c1` | the same | the same |
| Regression checks | 84 of 84 | 84 of 84 | 84 of 84 |
| c-testsuite | 219 of 220 | 219 of 220 | 220 of 220 |
| Expression fuzzing, 400 seeds | 400 agree | 400 agree | 400 agree |
| Layout and ABI fuzzing, 200 seeds | 105 agree, 95 not usable | 105 agree, 95 not usable | 193 agree, 7 not usable |
| SQLite `veryquick` | 0 errors in 329,086 | 0 errors in 329,064 | 0 errors in 329,084 |
| SQLite fuzz corpus | 0 errors in 46,388 | 0 errors in 46,388 | 0 errors in 46,388 |
| CPython tests run / skipped | 51,540 / 3,329 | 51,242 / 3,096 | 51,843 / 2,755 |
| Test files that fail under BloodC and Clang | `test_socket`, `test_urllib` | none | `test_misc` of the three `test_multiprocessing_*` |
| Test files that fail under BloodC only | `test_gdb` | none | `test_gdb` |

### Differences, and why

**c-testsuite 00144.** The test reads an uninitialized variable, which is undefined behavior. It
exits 48 at `-O2` with Clang 18 and happens to pass with Clang 23. So 220 of 220 on the workstation
is not a better result.

**Layout fuzzing.** A seed is usable only when Clang and GCC agree with each other. Clang 23 and
GCC 16 agree far more often than Clang 18 and GCC 13. That is why the workstation found two groups
of bugs that the other two machines could not see:

- A struct field whose typedef changes its alignment. BloodC had copied Clang 18, which later
  changed to what GCC does
- `ms_struct` bit-fields combined with packing. Clang 18 and GCC 13 each differ from the newer pair

The first is fixed in 0.2.0, the second only in part: a review of pull request 1 found a struct that
0.2.0 gives the wrong size without a message. 0.3 fixes it and adds `tests/fuzz_ms.py`, on which the
0.2.0 compiler fails. A wider run on the workstation, seeds 1 to 3000, gave 2,848 that agree and
no failure.

**`test_gdb`.** It needs debug information, which BloodC does not write. It is skipped on GitHub,
because gdb is not installed there. The gate allows this one file.

**`test_socket` and `test_urllib`** fail in the cloud workspace under Clang as well. Its network is
restricted.

**`test_multiprocessing_*.test_misc`** fail on the workstation under Clang as well. The reason has
not been traced.

**Different numbers of CPython tests.** Each machine has different optional libraries, and CPython
leaves out what it cannot build: `_decimal` and `_zstd` are built only on the workstation, and two
more modules are missing on GitHub than in the cloud workspace.

**Different numbers of SQLite tests.** They differ by up to 22 between machines. The suite decides at run time
what it can test. The cause of the exact numbers has not been traced; there are no errors on any.

## Checks on the gate itself

Each of these was made to fail on purpose, and did:

- A compiler that refuses a c-testsuite program that is recorded as passing, or 00144
- A CPython test log that ends early
- The previous compiler, against the regression tests for struct layout, symbol visibility and
  argument passing
- A push to `main` of a commit without a green `full-gate`, and one that rewinds `main`

**What the gate missed in 0.3.** A review of pull request 2, after it was merged, found cases that no
test generated. The native preprocessor expanded an argument again for each use, so `__COUNTER__`
counted twice; it applied `#pragma once` to a path and not to a file; it expanded macros inside
`__has_include(<linux/...>)`; and it could read a forced include twice. The gate also ignored the exit
code of one step. The logs of every run up to then show that step passing. SQLite and CPython have none
of these cases, which is why their results were right. `tests/fuzz_includes.py`, `__COUNTER__` in
`tests/fuzz_macros.py`, `tests/preprocess.py --predefined` and the option check in
`tests/diagnostics.py` cover them now, and all fail on the compiler from before the fix.

The workstation, where the gate does not run as root, then found one more, as old as 0.1: outputs are
written by renaming a finished file, so `-o /dev/null` failed, and as root replaced the device.

The review of the fix, pull request 5, led to an older and worse one. At `-O0`, a program crashed when a
`goto` or `case` entered a block before the declaration of its variable-length array, which is valid C.
0.2.0 has this bug. The stack pointer was saved at the start of the block, which the jump skipped. It
is now saved where each array is allocated, and every way out of a scope restores it, `goto` included.
`tests/fuzz_jumps.py` covers this; the 0.2.0 compiler fails 36 of its first 60 programs.

## Protection of main

The repository is public, and ruleset 30597461 protects `main`. It requires a pull request, the checks
`gate`, `sqlite`, `cpython` and `full-gate` from GitHub Actions, a branch that is current, and resolved
conversations. It forbids force pushes and deletion. Nobody can bypass it, administrators included, and
no second reviewer is needed.

The rules were tested on 2026-12-26 with the owner's credentials, from a clone without a local hook. The
attempts used empty commits, so that a failure of the rule could not have changed a file.

| Attempt | Answer |
|---|---|
| Push a commit to `main` | Refused: pull request and 4 checks required |
| Force push; the same through the API | Refused: cannot force-push |
| Write a file through the API | Refused: pull request and 4 checks required |
| Delete `main` | Refused, by GitHub's own rule for the default branch, before the ruleset is asked |
| Merge with checks pending, also with `--admin` | Refused: 4 of 4 checks have not succeeded |
| Merge a green pull request with an open conversation | Refused: a conversation must be resolved |
| Merge a green pull request whose branch is behind | Refused: 4 of 4 checks are expected |
| Merge a green, current, resolved pull request without a reviewer | Accepted |

`gh api repos/jnibarger01/bloodc/rules/branches/main` shows the rules in force. `.githooks/pre-push`
is now only an early warning.

## Audit before publication

Done on 2026-12-26 over all 18 commits that GitHub served (branches, tag, pull request refs), every
file version in them, the logs of all 8 workflow runs, all 6 artifacts, check results, and the text of
the pull requests.

- **Credentials:** none. Gitleaks found nothing in the history, the logs or the artifacts, and does find
  a planted token. A second search with other patterns agrees. The repository has no secrets, deploy
  keys, webhooks or self-hosted runners, and workflows get a read-only token
- **A Python cache file**, `tests/__pycache__/fuzz.cpython-313.pyc`, is in the history between `3119208`
  and `5c0011f`. It is a compiled draft of `tests/fuzz.py` and names the folder of a cloud workspace.
  Nothing else in it is missing from the source
- **Personal data:** the author's name and email address, on every commit
- **Third-party source:** none. Every tracked file was compared line by line with c-testsuite, SQLite,
  CPython, Blood, and the headers of LLVM and GCC. Two casts in `tests/c/params.c` were close to
  c-testsuite's 00210 and have been replaced. `src/predef.blood` lists macro names and values from
  Clang's output. See [THIRD-PARTY-NOTICES.md](../THIRD-PARTY-NOTICES.md)

## Running heavy checks within limits

The full gate, the CPython and SQLite runs and mutation testing can each use several GiB. On a workstation that runs
`systemd-oomd`, run them one at a time through `tools/limited.sh`, which puts the command in its own memory-limited
cgroup so that a runaway child is killed instead of the whole session:

```sh
tools/limited.sh --name gate --log /tmp/bloodc-verify --timeout 3600 -- ./ci.sh gate
tools/limited.sh --name linux --log /tmp/bloodc-verify --docker -- -v "$PWD:/src:ro" ubuntu:24.04 sh /src/ci.sh
```

It needs Linux with cgroup v2 and a systemd user manager, and Docker for `--docker`. Limits: `MemoryHigh` 8 GiB,
`MemoryMax` 10 GiB, no swap, CPUs 0 and 1; a container gets 8 GiB and no swap. It refuses to start with less than
6 GiB available or while another run is active, and stops the run if the host falls below 3 GiB. `NAME.status` in
the log folder records the command, the revision, the limits, the peak memory and `verdict=ok|failed|incomplete`.
A run stopped by a limit, a timeout or by hand is `incomplete`, never a pass.

