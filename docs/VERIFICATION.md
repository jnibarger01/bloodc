# Verification of 0.2.0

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

## Differences, and why

**c-testsuite 00144.** The test reads an uninitialized variable, which is undefined behavior. It
exits 48 at `-O2` with Clang 18 and happens to pass with Clang 23. So 220 of 220 on the workstation
is not a better result.

**Layout fuzzing.** A seed is usable only when Clang and GCC agree with each other. Clang 23 and
GCC 16 agree far more often than Clang 18 and GCC 13. That is why the workstation found two groups
of bugs that the other two machines could not see:

- A struct field whose typedef changes its alignment. BloodC had copied Clang 18, which later
  changed to what GCC does
- `ms_struct` bit-fields combined with packing. Clang 18 and GCC 13 each differ from the newer pair

Both are fixed in 0.2.0. A wider run on the workstation, seeds 1 to 3000, gave 2,848 that agree and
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

## Branch protection

GitHub offers neither branch protection nor rulesets for private repositories on the free plan (HTTP
403, "Upgrade to GitHub Pro or make this repository public"). `.githooks/pre-push` stands in for it.
It is weaker: it guards only clones that turn it on, `--no-verify` skips it, and it does not cover
the merge button. With a paid plan, this turns the real thing on:

```sh
gh api -X PUT repos/jnibarger01/bloodc/branches/main/protection --input - <<'J'
{"required_status_checks": {"strict": true, "checks": [{"context": "full-gate", "app_id": 15368}]},
 "enforce_admins": true, "required_pull_request_reviews": null, "restrictions": null,
 "allow_force_pushes": false, "allow_deletions": false}
J
```

## Audit of the tracked files

- **Credentials:** none, in any commit. Checked for the usual key and token formats and for
  passwords in URLs. GitGuardian's check on pull request 1 agrees
- **Logs and machine-specific files:** a Python cache file with the path of a cloud workspace was
  committed by mistake. It is gone from the tree, and remains in the history before `5c0011f`. The
  repository contains no other private path or host name
- **Personal data:** the commit author's name and email address
- **Licensing:** the repository has no license, so all rights are reserved. It contains no
  third-party source: c-testsuite, SQLite and CPython are downloaded by `tools/pins.py` and never
  committed. `tests/conformance/c-testsuite.tsv` holds only test numbers and results.
  `src/predef.blood` lists macro names and values taken from Clang's output. The compiled program
  contains parts of Blood's runtime, which is under the MIT license
