#!/usr/bin/env python3
"""Mutation tests for tests/conformance.py: each state transition a record can go through.

usage: python3 tests/conformance_test.py

Each test runs the real script against a three-program suite, a record in a temporary directory,
and a stand-in for BloodC whose behavior per program and per optimization level is chosen by the test.
The canonical record is never read or written by these tests.
"""
import importlib.util, os, pathlib, shutil, stat, subprocess, sys, tempfile, textwrap, unittest

HERE = pathlib.Path(__file__).resolve().parent
SCRIPT = HERE / "conformance.py"
HEADER = "test\tclang\tgcc\tbloodc\tclass\treason\n"
ALLOW_HEADER = "test\tjustification\n"

# A stand-in for BloodC. The mode for a program at a level comes from a file named <program>-<level>.
FAKE = textwrap.dedent('''\
    #!/bin/sh
    # Compiles like clang, except where the mode for this program and level says otherwise.
    src=""; out=""; opt=""
    while [ $# -gt 0 ]; do case "$1" in -O*) opt=$1;; -o) out=$2; shift;; -lm|-std*|-w) ;; *) src=$1;; esac; shift; done
    name=$(basename "$src" .c); mode=$(cat "$FAKE_MODES/$name-$opt" 2>/dev/null || echo ok)
    case $mode in
      ok) ;;
      refuse) echo "error: refused by the stand-in" >&2; exit 1;;
      crash) echo "internal error" >&2; exit 3;;
      hang) sleep 5; exit 0;;
      wrong) src=$FAKE_WRONG;;
      exit48) src=$FAKE_EXIT48;;
      signal) kill -SEGV $$;;
    esac
    exec clang -w $opt -o "$out" "$src" -lm
''')

PROGRAMS = {
    "t_ok": ('#include <stdio.h>\nint main(void) { puts("ok"); return 0; }\n', "ok\n"),
    "t_ub": ("int main(void) { return 0; }\n", ""),
    "t_bad": ("int main(void) { return 0; }\n", ""),
}
WRONG = '#include <stdio.h>\nint main(void) { puts("something else"); return 0; }\n'
EXIT48 = "int main(void) { return 48; }\n"


class Case(unittest.TestCase):
    def setUp(self):
        self.dir = pathlib.Path(tempfile.mkdtemp(prefix="conf-test-"))
        self.suite, self.modes = self.dir / "suite", self.dir / "modes"
        self.suite.mkdir(); self.modes.mkdir()
        for name, (src, expected) in PROGRAMS.items():
            (self.suite / f"{name}.c").write_text(src)
            (self.suite / f"{name}.c.expected").write_text(expected)
        (self.dir / "wrong.c").write_text(WRONG)
        (self.dir / "exit48.c").write_text(EXIT48)
        (self.dir / "signal.c").write_text("int main(void) { return 0; }\n")
        self.fake = self.dir / "fakebc"
        self.fake.write_text(FAKE)
        self.fake.chmod(self.fake.stat().st_mode | stat.S_IEXEC)
        self.record = self.dir / "record.tsv"
        self.allow = self.dir / "ub-allowlist.tsv"  # next to the record, as the canonical one is
        self.allow.write_text(ALLOW_HEADER)

    def tearDown(self):
        shutil.rmtree(self.dir, ignore_errors=True)

    def mode(self, program, level, value):
        (self.modes / f"{program}-{level}").write_text(value + "\n")

    def clear_modes(self):
        for f in self.modes.iterdir(): f.unlink()

    def run_script(self, *args, timeout_s=None):
        env = {**os.environ, "FAKE_MODES": str(self.modes), "FAKE_WRONG": str(self.dir / "wrong.c"),
               "FAKE_EXIT48": str(self.dir / "exit48.c")}
        if timeout_s is not None: env["BLOODC_CONFORMANCE_COMPILE_TIMEOUT"] = str(timeout_s)
        r = subprocess.run([sys.executable, str(SCRIPT), "--bloodc", str(self.fake), "--suite", str(self.suite),
                            "--record", str(self.record), *args], capture_output=True, text=True, env=env, timeout=600)
        return r.returncode, r.stdout + r.stderr

    def write_record(self, *rows):
        self.record.write_text(HEADER + "".join("\t".join(r) + "\n" for r in rows))

    def record_text(self):
        return self.record.read_text()

    def approve(self, *tests):
        self.allow.write_text(ALLOW_HEADER + "".join(f"{t}\tapproved by a test fixture\n" for t in tests))

    def bootstrap(self):
        """A record of the clean state, written by --update."""
        code, out = self.run_script("--update")
        self.assertEqual(code, 0, out)
        return self.record_text()

    def assertRefused(self, code, out, label):
        self.assertEqual(code, 1, f"{label}: expected exit 1\n{out}")


class Bootstrap(Case):
    def test_clean_state_matches_its_record(self):
        self.bootstrap()
        code, out = self.run_script()
        self.assertEqual(code, 0, out)
        self.assertIn("conformance: matches the record", out)


class CompileRegressions(Case):
    """A program that compiled in the record and then does not compile is never accepted."""

    def check_and_update(self, label):
        before = self.record_text()
        code, out = self.run_script()
        self.assertRefused(code, out, f"{label}: check")
        self.assertIn("compile regression", out)
        for args in (("--update",), ("--update", "--accept-regressions")):
            code, out = self.run_script(*args)
            self.assertRefused(code, out, f"{label}: {' '.join(args)}")
            self.assertIn("COMPILE REGRESSION", out)
            self.assertEqual(self.record_text(), before, f"{label}: the record was written")

    def test_refused_at_O2_is_refused(self):
        self.bootstrap(); self.mode("t_ok", "-O2", "refuse")
        self.check_and_update("refused -O2")

    def test_refused_at_O0_alone_is_refused(self):
        self.bootstrap(); self.mode("t_ok", "-O0", "refuse")
        self.check_and_update("refused -O0")

    def test_compiler_crash_is_refused(self):
        self.bootstrap(); self.mode("t_ok", "-O2", "crash")
        self.check_and_update("compiler crash")

    def test_compile_timeout_is_refused(self):
        self.bootstrap(); self.mode("t_ok", "-O2", "hang")
        code, out = self.run_script(timeout_s=1)
        self.assertRefused(code, out, "timeout check")
        self.assertIn("compile-timeout", out)
        self.assertIn("compile regression", out)
        before = self.record_text()
        code, out = self.run_script("--update", "--accept-regressions", timeout_s=1)
        self.assertRefused(code, out, "timeout update")
        self.assertEqual(self.record_text(), before)

    def test_undefined_behavior_test_that_stops_compiling_is_refused(self):
        self.approve("t_ub")
        self.write_record(["t_ok", "pass", "pass", "pass", "", ""],
                          ["t_ub", "pass", "pass", "pass/exit-48", "undefined-behavior", "unspecified result"],
                          ["t_bad", "pass", "pass", "pass", "", ""])
        self.mode("t_ub", "-O0", "refuse")
        self.check_and_update("undefined-behavior compile loss")


class RuntimeRegressions(Case):
    def test_wrong_output_needs_the_flag_and_a_classification(self):
        self.bootstrap(); self.mode("t_ok", "-O0", "wrong")
        code, out = self.run_script()
        self.assertRefused(code, out, "wrong output check")
        self.assertIn("FAIL regression", out)
        before = self.record_text()
        code, out = self.run_script("--update")
        self.assertRefused(code, out, "update without flag")
        self.assertEqual(self.record_text(), before)

    def test_wrong_output_with_the_flag_is_written_only_when_classified(self):
        self.bootstrap(); self.mode("t_ok", "-O0", "wrong")
        code, out = self.run_script("--update", "--accept-regressions")
        self.assertRefused(code, out, "unclassified with flag")
        self.assertIn("unclassified", out)
        self.write_record(["t_ok", "pass", "pass", "wrong-output/pass", "defect", "stand-in output"],
                          ["t_ub", "pass", "pass", "pass", "", ""], ["t_bad", "pass", "pass", "pass", "", ""])
        code, out = self.run_script("--update")
        self.assertEqual(code, 0, out)
        self.assertIn("t_ok\tpass\tpass\twrong-output/pass\tdefect\twrong-output", self.record_text())


class UndefinedBehavior(Case):
    def record_with_ub(self):  # sorted, as --update writes it, so a byte comparison means something
        self.approve("t_ub")
        self.write_record(["t_bad", "pass", "pass", "pass", "", ""],
                          ["t_ok", "pass", "pass", "pass", "", ""],
                          ["t_ub", "pass", "pass", "pass/exit-48", "undefined-behavior", "unspecified result"])

    def test_runtime_variation_is_a_note_and_keeps_the_record(self):
        self.record_with_ub()
        before = self.record_text()
        self.mode("t_ub", "-O0", "exit48")
        code, out = self.run_script()
        self.assertEqual(code, 0, out)
        self.assertIn("note: t_ub bloodc -O0: undefined behavior, recorded pass, got exit-48", out)
        self.assertIn("conformance: matches the record", out)
        code, out = self.run_script("--update")
        self.assertEqual(code, 0, out)
        self.assertEqual(self.record_text(), before, "the undefined-behavior row was rewritten")

    def test_runtime_variation_at_both_levels_is_allowed(self):
        self.approve("t_ub")
        self.write_record(["t_bad", "pass", "pass", "pass", "", ""], ["t_ok", "pass", "pass", "pass", "", ""],
                          ["t_ub", "pass", "pass", "pass/pass", "undefined-behavior", "unspecified result"])
        self.mode("t_ub", "-O0", "exit48"); self.mode("t_ub", "-O2", "exit48")
        before = self.record_text()
        code, out = self.run_script()
        self.assertEqual(code, 0, out)
        self.assertEqual(out.count("note: t_ub"), 2, out)
        code, out = self.run_script("--update")
        self.assertEqual(code, 0, out)
        # The recorded runtime value is kept, in the canonical single-value form.
        self.assertIn("t_ub\tpass\tpass\tpass\tundefined-behavior\tunspecified result", self.record_text())


class Classification(Case):
    def test_unclassified_failure_fails_the_check_and_stops_the_update(self):
        self.write_record(["t_ok", "pass", "pass", "pass", "", ""],
                          ["t_ub", "pass", "pass", "pass", "", ""],
                          ["t_bad", "pass", "pass", "refused", "", ""])
        self.mode("t_bad", "-O0", "refuse"); self.mode("t_bad", "-O2", "refuse")
        code, out = self.run_script()
        self.assertRefused(code, out, "unclassified check")
        self.assertIn("unclassified", out)
        before = self.record_text()
        code, out = self.run_script("--update")
        self.assertRefused(code, out, "unclassified update")
        self.assertEqual(self.record_text(), before)

    def test_fixed_test_is_reported_and_the_record_follows_only_on_update(self):
        self.write_record(["t_ok", "pass", "pass", "pass", "", ""],
                          ["t_ub", "pass", "pass", "pass", "", ""],
                          ["t_bad", "pass", "pass", "refused", "defect", "known"])
        code, out = self.run_script()
        self.assertRefused(code, out, "fixed check")
        self.assertIn("FAIL t_bad", out)
        code, out = self.run_script("--update")
        self.assertEqual(code, 0, out)
        self.assertIn("t_bad\tpass\tpass\tpass\t\t", self.record_text())

    def test_missing_row_fails(self):
        self.write_record(["t_ok", "pass", "pass", "pass", "", ""], ["t_ub", "pass", "pass", "pass", "", ""])
        code, out = self.run_script()
        self.assertRefused(code, out, "missing row")
        self.assertIn("t_bad: missing from the record", out)

    def test_malformed_row_fails_the_check(self):
        self.write_record(["t_ok", "pass", "pass", "pass", "", ""], ["t_ub", "pass", "pass", "pass", "", ""],
                          ["t_bad", "pass", "pass"])
        code, out = self.run_script()
        self.assertRefused(code, out, "malformed row")
        self.assertIn("malformed row with 3 fields", out)


class Hardening(Case):
    """Transitions the reviewers found: unusable prior outcomes, signal deaths, and class retention."""

    def test_malformed_prior_cell_with_refusal_is_refused_and_record_kept(self):
        self.write_record(["t_bad", "pass", "pass", "pass ", "defect", "planted"],
                          ["t_ok", "pass", "pass", "pass", "", ""], ["t_ub", "pass", "pass", "pass", "", ""])
        self.mode("t_bad", "-O0", "refuse"); self.mode("t_bad", "-O2", "refuse")
        before = self.record_text()
        code, out = self.run_script("--update")
        self.assertRefused(code, out, "malformed prior update")
        self.assertIn("COMPILE REGRESSION", out)
        self.assertEqual(self.record_text(), before)

    def test_dropped_row_with_refusal_is_refused(self):
        self.write_record(["t_ok", "pass", "pass", "pass", "", ""], ["t_ub", "pass", "pass", "pass", "", ""])
        self.mode("t_bad", "-O2", "refuse")
        before = self.record_text()
        code, out = self.run_script("--update", "--accept-regressions")
        self.assertRefused(code, out, "dropped row update")
        self.assertIn("no usable recorded outcome", out)
        self.assertEqual(self.record_text(), before)

    def test_signal_killed_compiler_is_a_compile_loss(self):
        self.bootstrap(); self.mode("t_ok", "-O2", "signal")
        code, out = self.run_script()
        self.assertRefused(code, out, "signal check")
        self.assertIn("FAIL compile regression", out)
        self.assertIn("compiler-crash-139", out)
        before = self.record_text()
        code, out = self.run_script("--update", "--accept-regressions")
        self.assertRefused(code, out, "signal update")
        self.assertEqual(self.record_text(), before)

    def test_duplicate_identifier_fails_the_check(self):
        self.write_record(["t_ok", "pass", "pass", "pass", "", ""], ["t_ok", "pass", "pass", "pass", "", ""],
                          ["t_ub", "pass", "pass", "pass", "", ""], ["t_bad", "pass", "pass", "pass", "", ""])
        code, out = self.run_script()
        self.assertRefused(code, out, "duplicate check")
        self.assertIn("duplicate identifier t_ok", out)

    def test_unexpected_identifier_fails_the_check(self):
        self.write_record(["t_ok", "pass", "pass", "pass", "", ""], ["t_ub", "pass", "pass", "pass", "", ""],
                          ["t_bad", "pass", "pass", "pass", "", ""], ["zz", "pass", "pass", "pass", "", ""])
        code, out = self.run_script()
        self.assertRefused(code, out, "unexpected check")
        self.assertIn("zz: unexpected identifier", out)

    def test_stale_reason_on_a_passing_row_fails_the_check(self):
        self.write_record(["t_ok", "pass", "pass", "pass", "defect", "stale reason"],
                          ["t_ub", "pass", "pass", "pass", "", ""], ["t_bad", "pass", "pass", "pass", "", ""])
        code, out = self.run_script()
        self.assertRefused(code, out, "stale reason check")
        self.assertIn("class and reason recorded", out)
        code, out = self.run_script("--update")
        self.assertEqual(code, 0, out)
        self.assertIn("t_ok\tpass\tpass\tpass\t\t", self.record_text())

    def test_duplicate_row_with_a_compile_loss_is_refused(self):
        # The first copy says the program is refused; the second says it passes. Neither is trustworthy history.
        self.write_record(["t_ok", "pass", "pass", "refused", "defect", "planted"],
                          ["t_ok", "pass", "pass", "pass", "", ""],
                          ["t_ub", "pass", "pass", "pass", "", ""], ["t_bad", "pass", "pass", "pass", "", ""])
        self.mode("t_ok", "-O2", "refuse")
        before = self.record_text()
        code, out = self.run_script("--update", "--accept-regressions")
        self.assertRefused(code, out, "duplicate update")
        self.assertIn("no usable recorded outcome", out)
        self.assertEqual(self.record_text(), before)

    def test_refused_becoming_wrong_output_needs_the_flag(self):
        self.write_record(["t_ok", "pass", "pass", "refused", "defect", "planted"],
                          ["t_ub", "pass", "pass", "pass", "", ""], ["t_bad", "pass", "pass", "pass", "", ""])
        self.mode("t_ok", "-O0", "wrong")
        before = self.record_text()
        code, out = self.run_script("--update")
        self.assertRefused(code, out, "refused to wrong update")
        self.assertIn("REGRESSION", out)
        self.assertEqual(self.record_text(), before)

    def test_stale_reason_on_a_refusal_fails_the_check_and_update_repairs_it(self):
        self.write_record(["t_ok", "pass", "pass", "pass", "", ""], ["t_ub", "pass", "pass", "pass", "", ""],
                          ["t_bad", "pass", "pass", "refused", "defect", "long-gone reason"])
        self.mode("t_bad", "-O0", "refuse"); self.mode("t_bad", "-O2", "refuse")
        code, out = self.run_script()
        self.assertRefused(code, out, "stale reason check")
        self.assertIn("class and reason recorded", out)
        code, out = self.run_script("--update")
        self.assertEqual(code, 0, out)
        self.assertIn("error: refused by the stand-in", self.record_text())

    def test_stale_reason_on_a_wrong_output_fails_the_check(self):
        self.write_record(["t_ok", "pass", "pass", "pass", "", ""], ["t_ub", "pass", "pass", "pass", "", ""],
                          ["t_bad", "pass", "pass", "wrong-output", "defect", "last week diagnostic text"])
        self.mode("t_bad", "-O0", "wrong"); self.mode("t_bad", "-O2", "wrong")
        code, out = self.run_script()
        self.assertRefused(code, out, "stale reason on wrong output")
        self.assertIn("class and reason recorded", out)

    def test_non_passing_row_without_a_reason_fails_the_check(self):
        self.write_record(["t_ok", "pass", "pass", "refused", "defect", ""],
                          ["t_ub", "pass", "pass", "pass", "", ""], ["t_bad", "pass", "pass", "pass", "", ""])
        code, out = self.run_script()
        self.assertRefused(code, out, "empty reason check")
        self.assertIn("gives no reason", out)

    def test_suite_update_without_record_is_refused(self):
        self.bootstrap()
        before = self.record_text()
        r = subprocess.run([sys.executable, str(SCRIPT), "--bloodc", str(self.fake), "--suite", str(self.suite), "--update"],
                           capture_output=True, text=True, env={**os.environ, "FAKE_MODES": str(self.modes)}, timeout=600)
        self.assertNotEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("needs --record", r.stdout + r.stderr)
        self.assertEqual(self.record_text(), before)

    def test_malformed_prior_cell_with_a_runtime_change_is_refused(self):
        self.write_record(["t_bad", "pass", "pass", "pass", "", ""], ["t_ok", "pass", "pass", "PASS", "defect", "planted"],
                          ["t_ub", "pass", "pass", "pass", "", ""])
        self.mode("t_ok", "-O0", "wrong"); self.mode("t_ok", "-O2", "wrong")
        before = self.record_text()
        code, out = self.run_script("--update")
        self.assertRefused(code, out, "malformed prior runtime change")
        self.assertEqual(self.record_text(), before)

    def test_update_that_would_fail_its_own_check_is_refused(self):
        self.approve("t_bad")
        # An undefined-behavior row keeps its human-written reason, so an empty one stays a problem.
        self.write_record(["t_ok", "pass", "pass", "pass", "", ""], ["t_ub", "pass", "pass", "pass", "", ""],
                          ["t_bad", "pass", "pass", "exit-48", "undefined-behavior", ""])
        self.mode("t_bad", "-O0", "exit48"); self.mode("t_bad", "-O2", "exit48")
        before = self.record_text()
        code, out = self.run_script("--update", "--accept-regressions")
        self.assertRefused(code, out, "update leaving a reasonless row")
        self.assertIn("would still fail its own check", out)
        self.assertEqual(self.record_text(), before)

    def test_undefined_behavior_class_survives_a_clean_rewrite(self):
        self.approve("t_ub")
        self.write_record(["t_bad", "pass", "pass", "pass", "", ""],
                          ["t_ok", "pass", "pass", "pass", "", ""],
                          ["t_ub", "pass", "pass", "pass", "undefined-behavior", "unspecified result"])
        code, out = self.run_script("--update")
        self.assertEqual(code, 0, out)
        self.assertIn("t_ub\tpass\tpass\tpass\tundefined-behavior\tunspecified result", self.record_text())


class Allowlist(Case):
    """The undefined-behavior class is approved by ub-allowlist.tsv, never by the record's column alone."""
    def hand_edited_passing_row(self):
        self.write_record(["t_bad", "pass", "pass", "pass", "", ""],
                          ["t_ok", "pass", "pass", "pass", "undefined-behavior", "unspecified result"],
                          ["t_ub", "pass", "pass", "pass", "", ""])

    def test_hand_edited_class_cannot_hide_a_regression(self):
        self.hand_edited_passing_row()
        self.mode("t_ok", "-O0", "wrong"); self.mode("t_ok", "-O2", "wrong")
        code, out = self.run_script()
        self.assertRefused(code, out, "unapproved class hiding a regression")
        self.assertIn("t_ok: undefined-behavior class is not approved in ub-allowlist.tsv", out)
        self.assertIn("FAIL regression: t_ok bloodc -O0: recorded pass, got wrong-output", out)
        self.assertNotIn("note:", out)

    def test_unapproved_undefined_behavior_row_fails_the_check(self):
        self.hand_edited_passing_row()
        code, out = self.run_script()
        self.assertRefused(code, out, "unapproved class")
        self.assertIn("FAIL record: t_ok: undefined-behavior class is not approved in ub-allowlist.tsv", out)

    def test_approval_for_a_row_that_is_not_undefined_behavior_fails(self):
        self.write_record(["t_bad", "pass", "pass", "pass", "", ""], ["t_ok", "pass", "pass", "pass", "", ""],
                          ["t_ub", "pass", "pass", "pass", "", ""])
        self.approve("t_bad")
        code, out = self.run_script()
        self.assertRefused(code, out, "approval without the class")
        self.assertIn("ub-allowlist.tsv: entry for t_bad: its record row is not undefined-behavior", out)

    def test_approval_for_no_test_fails(self):
        self.write_record(["t_bad", "pass", "pass", "pass", "", ""], ["t_ok", "pass", "pass", "pass", "", ""],
                          ["t_ub", "pass", "pass", "pass", "", ""])
        self.approve("t_gone")
        code, out = self.run_script()
        self.assertRefused(code, out, "approval for no test")
        self.assertIn("ub-allowlist.tsv: entry for t_gone: no such test", out)

    def test_duplicate_approval_fails(self):
        self.write_record(["t_bad", "pass", "pass", "pass", "", ""], ["t_ok", "pass", "pass", "pass", "", ""],
                          ["t_ub", "pass", "pass", "pass/exit-48", "undefined-behavior", "unspecified result"])
        self.approve("t_ub", "t_ub")
        code, out = self.run_script()
        self.assertRefused(code, out, "duplicate approval")
        self.assertIn("ub-allowlist.tsv: duplicate entry for t_ub", out)

    def test_approval_without_a_justification_fails(self):
        self.write_record(["t_bad", "pass", "pass", "pass", "", ""], ["t_ok", "pass", "pass", "pass", "", ""],
                          ["t_ub", "pass", "pass", "pass/exit-48", "undefined-behavior", "unspecified result"])
        self.allow.write_text(ALLOW_HEADER + "t_ub\t\n")
        code, out = self.run_script()
        self.assertRefused(code, out, "approval without justification")
        self.assertIn("ub-allowlist.tsv: entry for t_ub gives no justification", out)

    def test_missing_allowlist_fails_closed(self):
        self.write_record(["t_bad", "pass", "pass", "pass", "", ""], ["t_ok", "pass", "pass", "pass", "", ""],
                          ["t_ub", "pass", "pass", "pass/exit-48", "undefined-behavior", "unspecified result"])
        self.allow.unlink()
        code, out = self.run_script()
        self.assertRefused(code, out, "missing allowlist")
        self.assertIn("ub-allowlist.tsv is missing", out)

    def test_update_does_not_approve_an_unapproved_class(self):
        self.hand_edited_passing_row()
        before = self.record_text()
        code, out = self.run_script("--update")
        self.assertRefused(code, out, "update with an unapproved class")
        self.assertEqual(self.record_text(), before, "the update wrote a record that has an unapproved class")


class RecordProblems(Case):
    """A record that is malformed, incomplete or inconsistent is refused by the check, and the message says why."""

    def test_wrong_header_is_refused(self):
        self.bootstrap()
        self.record.write_text(self.record_text().replace("\treason\n", "\twhy\n", 1))
        code, out = self.run_script()
        self.assertRefused(code, out, "header")
        self.assertIn("record header is not", out)

    def test_row_with_an_extra_field_is_refused(self):
        self.bootstrap()
        self.record.write_text(self.record_text() + "t_ok\tpass\tpass\tpass\t\t\textra\n")
        code, out = self.run_script()
        self.assertRefused(code, out, "extra field")
        self.assertIn("malformed row with 7 fields", out)

    def test_malformed_recorded_cell_is_refused(self):
        self.bootstrap()
        self.record.write_text(self.record_text().replace("t_ok\tpass\tpass\tpass", "t_ok\tgarbage!\tpass\tpass", 1))
        code, out = self.run_script()
        self.assertRefused(code, out, "malformed cell")
        self.assertIn("malformed clang outcome", out)

    def test_unclassified_bloodc_failure_is_refused(self):
        self.bootstrap()
        self.record.write_text(HEADER + "t_ok\tpass\tpass\twrong-output\t\t\n" + "t_bad\tpass\tpass\tpass\t\t\nt_ub\tpass\tpass\tpass\t\t\n")
        code, out = self.run_script()
        self.assertRefused(code, out, "unclassified")
        self.assertIn("failure is unclassified", out)

    def test_infrastructure_class_is_accepted_for_a_failure(self):
        self.bootstrap(); self.mode("t_ok", "-O2", "refuse")
        self.record.write_text(HEADER + "t_ok\tpass\tpass\tpass/refused\tinfrastructure\tpass/refused\n" + "t_bad\tpass\tpass\tpass\t\t\nt_ub\tpass\tpass\tpass\t\t\n")
        code, out = self.run_script()
        self.assertEqual(code, 0, out)
        self.assertIn("conformance: matches the record", out)

    def test_a_compiler_crash_cell_round_trips(self):
        # A recorded crash is a classified failure; the check must accept its own cell, and reject a malformed one.
        self.mode("t_ok", "-O2", "signal")
        self.write_record(("t_ok", "pass", "pass", "pass/compiler-crash-139", "defect", "pass/compiler-crash-139"),
                          ("t_bad", "pass", "pass", "pass", "", ""), ("t_ub", "pass", "pass", "pass", "", ""))
        code, out = self.run_script()
        self.assertEqual(code, 0, out)
        self.assertIn("conformance: matches the record", out)



class MalformedHistory(Case):
    """A malformed recorded cell is not history: a change from it is not a regression, and the update repairs it."""

    def test_update_does_not_use_a_malformed_cell_as_history(self):
        # The malformed cell is repaired, not reported as a recorded outcome that changed.
        self.write_record(("t_ok", "pass", "pass", "pass/not-an-outcome", "defect", "pass/refused"),
                          ("t_bad", "pass", "pass", "pass", "", ""), ("t_ub", "pass", "pass", "pass", "", ""))
        code, out = self.run_script("--update")
        self.assertEqual(code, 0, out)
        self.assertNotIn("recorded not-an-outcome", out)
        self.assertIn("repaired record: t_ok: malformed bloodc outcome", out)


class CanonicalRecord(unittest.TestCase):
    """The canonical record has one row per test of the pinned c-testsuite, which the checker expects."""

    def test_the_expected_count_matches_the_canonical_record(self):
        spec2 = importlib.util.spec_from_file_location("conf_count", HERE / "conformance.py")
        conf_mod = importlib.util.module_from_spec(spec2)
        spec2.loader.exec_module(conf_mod)
        rows = [l for l in (HERE / "conformance" / "c-testsuite.tsv").read_text().splitlines()[1:] if l.strip()]
        self.assertEqual(len(rows), conf_mod.TESTS)
        self.assertEqual(conf_mod.TESTS, 220)


class CanonicalSize(unittest.TestCase):
    """The canonical suite must hold exactly TESTS programs: an extra program is refused before any run starts."""

    def test_an_extra_program_is_refused_before_any_run(self):
        spec = importlib.util.spec_from_file_location("conformance_size", HERE / "conformance.py")
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        d = pathlib.Path(tempfile.mkdtemp(prefix="conf-size-"))
        old_suite, old_argv = mod.SUITE, sys.argv
        try:
            for i in range(mod.TESTS + 1):
                (d / f"t{i:03}.c").write_text("int main(void){return 0;}\n")
            mod.SUITE = d
            sys.argv = ["conformance.py", "--bloodc", "/nonexistent/bloodc", "--record", str(d / "record.tsv")]
            with self.assertRaises(SystemExit) as cm:
                mod.main()
            self.assertIn(f"expected {mod.TESTS} tests", str(cm.exception))
        finally:
            mod.SUITE, sys.argv = old_suite, old_argv
            shutil.rmtree(d, ignore_errors=True)


# The attempt() classification tests run with these, so one command covers the whole checker.
sys.path.insert(0, str(HERE))
from conformance_attempt_test import Attempt  # noqa: E402,F401

if __name__ == "__main__":
    unittest.main(verbosity=2)
