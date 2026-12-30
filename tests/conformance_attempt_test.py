#!/usr/bin/env python3
"""Unit tests for tests/conformance.py's attempt(): how one compile-and-run is classified.

usage: python3 tests/conformance_attempt_test.py

These call attempt() directly with a stand-in compiler (a shell script whose behavior each test sets) or with
clang itself for programs. They pin the classification that the mutation survey found unguarded: compile
timeouts, killed process groups, compiler exits that produce no program, diagnostics and paths, exit statuses,
and the exact comparison of standard output and standard error.
"""
import importlib.util, os, pathlib, shutil, stat, sys, tempfile, time, unittest

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("conformance", HERE / "conformance.py")
conf = importlib.util.module_from_spec(spec)
spec.loader.exec_module(conf)


class Attempt(unittest.TestCase):
    def setUp(self):
        self.dir = pathlib.Path(tempfile.mkdtemp(prefix="attempt-test-"))
        self.src = self.dir / "prog.c"
        self.src.write_text("int main(void) { return 0; }\n")
        self.src.with_name("prog.c.expected").write_text("")
        self.saved = (conf.COMPILE_TIMEOUT, conf.RUN_TIMEOUT)

    def tearDown(self):
        conf.COMPILE_TIMEOUT, conf.RUN_TIMEOUT = self.saved
        shutil.rmtree(self.dir, ignore_errors=True)

    def stand_in(self, body):
        """A compiler script. It runs with the arguments attempt() passes: an optimization flag, the source, -o, the output."""
        p = self.dir / "cc"
        p.write_text("#!/bin/sh\n" + body + "\n")
        p.chmod(p.stat().st_mode | stat.S_IEXEC)
        return [str(p)]

    def clang_program(self, source, expected, name="prog"):
        src = self.dir / f"{name}.c"
        src.write_text(source)
        src.with_name(f"{name}.c.expected").write_bytes(expected)
        return src

    def test_compile_timeout_is_classified_as_compile_timeout(self):
        conf.COMPILE_TIMEOUT = 1
        outcome, _ = conf.attempt(self.stand_in("sleep 30"), [], self.src, "-O0")
        self.assertEqual(outcome, "compile-timeout")

    def test_timeout_kills_the_compilers_children(self):
        # The compiler starts a child that would write a file after 2 seconds. The timeout must kill the whole
        # group, so the file never appears.
        conf.COMPILE_TIMEOUT = 1
        sentinel = self.dir / "orphan-wrote-this"
        cc = self.stand_in(f"(sleep 2; touch '{sentinel}') &\nsleep 30")
        outcome, _ = conf.attempt(cc, [], self.src, "-O0")
        self.assertEqual(outcome, "compile-timeout")
        time.sleep(3)
        self.assertFalse(sentinel.exists(), "a child of the timed-out compiler kept running")

    def test_exit_zero_without_a_program_is_a_compile_loss(self):
        outcome, reason = conf.attempt(self.stand_in("exit 0"), [], self.src, "-O0")
        self.assertEqual(outcome, "refused")
        self.assertEqual(reason, "no executable produced")

    def test_exit_one_is_refused_and_reports_the_error_line_not_a_warning(self):
        cc = self.stand_in('echo "prog.c:1: warning: unused" >&2\necho "prog.c:2: error: boom" >&2\nexit 1')
        outcome, reason = conf.attempt(cc, [], self.src, "-O0")
        self.assertEqual(outcome, "refused")
        self.assertEqual(reason, "prog.c:2: error: boom")

    def test_other_exit_statuses_are_compiler_crashes(self):
        outcome, _ = conf.attempt(self.stand_in("exit 3"), [], self.src, "-O0")
        self.assertEqual(outcome, "compiler-crash-3")

    def test_a_signal_is_reported_as_the_shell_status(self):
        outcome, _ = conf.attempt(self.stand_in("kill -SEGV $$"), [], self.src, "-O0")
        self.assertEqual(outcome, "compiler-crash-139")

    def test_the_source_path_is_shortened_in_a_diagnostic(self):
        cc = self.stand_in(f'echo "{self.src}: error: bad" >&2\nexit 1')
        outcome, reason = conf.attempt(cc, [], self.src, "-O0")
        self.assertEqual(outcome, "refused")
        self.assertNotIn(str(self.dir), reason)
        self.assertIn("prog.c: error: bad", reason)

    def test_a_program_that_runs_too_long_is_a_run_timeout(self):
        conf.RUN_TIMEOUT = 1
        src = self.clang_program("int main(void) { for (;;) { } }\n", b"")
        start = time.monotonic()
        outcome, _ = conf.attempt(["clang"], [], src, "-O0")
        self.assertEqual(outcome, "run-timeout")
        self.assertLess(time.monotonic() - start, 5, "the run timeout was not applied promptly")

    def test_a_nonzero_exit_of_the_program_is_reported(self):
        src = self.clang_program("int main(void) { return 3; }\n", b"")
        outcome, _ = conf.attempt(["clang"], [], src, "-O0")
        self.assertEqual(outcome, "exit-3")

    def test_standard_error_is_compared_not_ignored(self):
        src = self.clang_program('#include <stdio.h>\nint main(void) { fputs("bad\\n", stderr); return 0; }\n', b"ok\n")
        outcome, _ = conf.attempt(["clang"], [], src, "-O0")
        self.assertEqual(outcome, "wrong-output")

    def test_output_on_standard_error_alone_is_compared_and_can_pass(self):
        src = self.clang_program('#include <stdio.h>\nint main(void) { fputs("ok\\n", stderr); return 0; }\n', b"ok\n")
        outcome, _ = conf.attempt(["clang"], [], src, "-O0")
        self.assertEqual(outcome, "pass")

    def test_wrong_standard_error_is_a_difference_even_when_standard_output_matches(self):
        src = self.clang_program('#include <stdio.h>\nint main(void) { puts("ok"); fputs("bad\\n", stderr); return 0; }\n', b"ok\n")
        outcome, _ = conf.attempt(["clang"], [], src, "-O0")
        self.assertEqual(outcome, "wrong-output")

    def test_a_missing_final_newline_is_a_difference(self):
        src = self.clang_program('#include <stdio.h>\nint main(void) { fputs("ok", stdout); return 0; }\n', b"ok\n")
        outcome, _ = conf.attempt(["clang"], [], src, "-O0")
        self.assertEqual(outcome, "wrong-output")

    def test_an_extra_trailing_newline_is_a_difference(self):
        src = self.clang_program('#include <stdio.h>\nint main(void) { puts("ok"); return 0; }\n', b"ok")
        outcome, _ = conf.attempt(["clang"], [], src, "-O0")
        self.assertEqual(outcome, "wrong-output")

    def test_matching_output_passes(self):
        src = self.clang_program('#include <stdio.h>\nint main(void) { puts("ok"); return 0; }\n', b"ok\n")
        outcome, _ = conf.attempt(["clang"], [], src, "-O2")
        self.assertEqual(outcome, "pass")


if __name__ == "__main__":
    unittest.main()
