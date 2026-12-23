"""sluaint --test and --run: scripts run in the SLua machine, driven by test scripts."""

import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tests"))
from test_sluaint import BINARY, BinaryTestCase, run  # noqa: E402

TEMPLATES = ROOT / "skills" / "slua-dev" / "templates"
FIXTURES = "tests/fixtures/runner"
SUMMARY = re.compile(r"^(\d+) test\(s\), (\d+) failure\(s\)( -> FAIL)?$")


class TemplatesTest(BinaryTestCase):
    """Every template of the skill ships with its tests, and passes them."""

    def test_the_templates_pass(self):
        code, out, err = run("--test", "skills/slua-dev/templates/tests")
        self.assertEqual((code, err), (0, ""), out)
        lines = out.splitlines()
        tests, failures, failed = SUMMARY.match(lines[-1]).groups()
        self.assertGreaterEqual(int(tests), 20)
        self.assertEqual((failures, failed), ("0", None))
        for line in lines[:-1]:
            self.assertRegex(line, r"^skills/slua-dev/templates/tests/\w+\.test\.luau: .+: passed$")

    def test_every_template_is_loaded_by_a_test(self):
        tests = "".join(path.read_text(encoding="utf-8") for path in sorted((TEMPLATES / "tests").glob("*.test.luau")))
        for template in sorted(TEMPLATES.glob("*.luau")):
            self.assertIn('test.load("../%s")' % template.name, tests, "%s has no test" % template.name)

    def test_the_tests_are_scripts_the_checker_accepts(self):
        # a test file may use `test`, which no script in Second Life has
        code, out, _ = run("--strict", "skills/slua-dev/templates/tests")
        self.assertEqual(code, 0, out)
        with tempfile.TemporaryDirectory() as tmp:
            script = pathlib.Path(tmp) / "plain.luau"
            script.write_bytes(b"test.equal(1, 1)\n")
            self.assertIn("[E1101] 'test' is not defined", run(script)[1])


class RunnerTest(BinaryTestCase):
    def test_what_the_library_plays_and_what_it_reports(self):
        started = time.time()
        code, out, err = run("--test", "tests/runner")
        self.assertEqual((code, err), (0, ""), out)
        tests, failures, failed = SUMMARY.match(out.splitlines()[-1]).groups()
        self.assertGreaterEqual(int(tests), 20)
        self.assertEqual((failures, failed), ("0", None))
        for name in ("a loop that never ends is told, not waited for", "a script that takes too much memory is stopped by the machine",
                     "LLTimers fire in order, on the virtual clock", "a script that resets itself starts again"):
            self.assertIn("%s: passed\n" % name, out)
        self.assertLess(time.time() - started, 30, "time is virtual: the tests wait for no timer")

    def test_random_numbers_are_the_same_at_every_run(self):
        first, second = (run("--test", "tests/runner/answers.test.luau")[1] for _ in range(2))
        self.assertRegex(first, r"\n  \| \d+\t0\.\d+\ttrue\n")
        self.assertEqual(first, second)

    def test_a_failure_names_the_test_and_its_line(self):
        code, out, err = run("--test", FIXTURES + "/mixed.test.luau")
        self.assertEqual((code, err), (1, ""))
        path = FIXTURES + "/mixed.test.luau"
        self.assertEqual(out.splitlines(), [
            path + ": this one passes: passed",
            path + ': this one fails: FAILED: %s:8: the word: expected "wanted", got "got"' % path,
            path + ": the others still run: passed",
            "  | said by the test",
            "3 test(s), 1 failure(s) -> FAIL",
        ])
        code, quiet, _ = run("--test", "-q", path)
        self.assertEqual(quiet.splitlines(), [out.splitlines()[1], out.splitlines()[-1]])

    def test_an_error_outside_a_case_and_a_test_that_does_not_parse(self):
        code, out, _ = run("--test", FIXTURES + "/outside.test.luau")
        self.assertEqual(code, 1)
        self.assertIn("before the error: passed\n", out)
        self.assertIn(": (the file): FAILED: %s/outside.test.luau:4: raised outside any case\n" % FIXTURES, out)
        code, out, _ = run("--test", FIXTURES + "/broken.test.luau")
        self.assertEqual(code, 1)
        self.assertRegex(out, r"broken\.test\.luau: \(the file\): FAILED: .*broken\.test\.luau:1: ")

    def test_as_data(self):
        code, out, _ = run("--test", "--json", FIXTURES + "/mixed.test.luau")
        self.assertEqual(code, 1)
        report = json.loads(out)
        self.assertEqual(sorted(report), ["files", "ok", "total"])
        self.assertEqual((report["ok"], report["total"]), (False, {"tests": 3, "failures": 1}))
        entry = report["files"][0]
        self.assertEqual((entry["path"], entry["output"], entry["error"]), (FIXTURES + "/mixed.test.luau", ["said by the test"], ""))
        self.assertEqual([(case["name"], case["passed"]) for case in entry["tests"]],
                         [("this one passes", True), ("this one fails", False), ("the others still run", True)])
        self.assertIn("expected", entry["tests"][1]["message"])
        self.assertTrue(json.loads(run("--test", "--json", "skills/slua-dev/templates/tests/door.test.luau")[1])["ok"])

    def test_a_directory_runs_its_test_files_only(self):
        code, out, _ = run("--test", FIXTURES)
        self.assertEqual(code, 1)
        named = sorted(set(line.split(": ")[0] for line in out.splitlines()[:-1] if not line.startswith("  | ")))
        self.assertEqual(named, [FIXTURES + "/%s.test.luau" % name for name in ("broken", "endless", "mixed", "outside")])

    def test_a_test_that_never_ends_is_stopped(self):
        started = time.time()
        code, out, _ = run("--test", FIXTURES + "/endless.test.luau")
        self.assertLess(time.time() - started, 20)
        path = FIXTURES + "/endless.test.luau"
        lines = out.splitlines()
        # the line is the one of the loop: 5 (its head) or 6 (its body), as the compiler counts it
        self.assertRegex(lines[0], "^%s: a test that never ends: FAILED: %s:[56]: the test ran for more than 0.2 seconds: a loop that never ends\\?$"
                         % (re.escape(path), re.escape(path)))
        self.assertEqual(lines[1:], [path + ": the next one still runs: passed", "2 test(s), 1 failure(s) -> FAIL"])
        self.assertEqual(code, 1)

    def test_what_cannot_be_run(self):
        for arguments, message in (
            (["--test"], "--test needs test files or a directory"),
            (["--test", "no/such/file.test.luau"], "no such file or directory"),
            (["--test", "tests/scripts/cli"], "no test found: a test is a file named NAME.test.luau"),
            (["--run"], "--run needs a script"),
            (["--run", "a.luau", "b.luau"], "--run starts one script"),
            (["--run", "no/such.luau"], "no such file"),
            (["--test", "--run", "a.luau"], "not both"),
        ):
            code, out, err = run(*arguments)
            self.assertEqual((code, out), (2, ""), arguments)
            self.assertIn(message, err, arguments)


class SmokeRunTest(BinaryTestCase):
    def test_a_script_is_started_and_what_it_did_is_said(self):
        code, out, err = run("--run", "skills/slua-dev/templates/http_server.luau")
        self.assertEqual((code, err), (0, ""))
        lines = out.splitlines()
        self.assertEqual(lines[0], "Listening on https://simhost.example/cap/1")
        self.assertEqual(lines[1], "calls: ll.RequestURL")
        self.assertRegex(lines[2], r"^memory: \d+ bytes$")
        report = json.loads(run("--run", "--json", "skills/slua-dev/templates/http_server.luau")[1])
        self.assertEqual((report["ok"], report["output"][:2], report["error"]), (True, lines[:2], ""))

    def test_a_script_that_fails_at_start(self):
        code, out, _ = run("--run", FIXTURES + "/crash.luau")
        self.assertEqual(code, 1)
        lines = out.splitlines()
        self.assertEqual(lines[0], "about to fail")
        self.assertIn("calls: none", lines)
        # the error names the script and its line, not the name the machine gives every script
        self.assertRegex(lines[-1], r"^tests/fixtures/runner/crash\.luau: FAILED: crash\.luau:3: attempt to index nil with 'name'")
        self.assertNotIn("lua_script", out)
        report = json.loads(run("--run", "--json", FIXTURES + "/crash.luau")[1])
        self.assertEqual((report["ok"], report["output"][0]), (False, "about to fail"))
        self.assertIn("attempt to index nil with 'name'", report["error"])

    def test_a_script_that_does_not_compile(self):
        code, out, _ = run("--run", "tests/runner/scripts/syntax.luau")
        self.assertEqual(code, 1)
        self.assertRegex(out, r"^tests/runner/scripts/syntax\.luau: FAILED: syntax\.luau:2: ")

    def test_the_checker_and_the_machine_agree(self):
        """What E1104 says cannot work does fail when it runs, with the error the rule quotes."""
        self.assertIn("[E1104]", run("tests/runner/scripts/faulty.luau")[1])
        facts = (ROOT / "engine" / "FACTS.json").read_text(encoding="utf-8")
        self.assertIn("passed 0 when a 1-based index was expected", facts)
        self.assertIn('"passed 0 when a 1-based index was expected")', (ROOT / "tests" / "runner" / "failures.test.luau").read_text(encoding="utf-8"))


class LibraryTest(unittest.TestCase):
    """runner/sluatest.luau: what the wiki documents is what the library has."""

    def test_the_documented_functions_exist(self):
        library = "".join((ROOT / "runner" / name).read_text(encoding="utf-8") for name in ("sluatest.luau", "prims.luau"))
        page = (ROOT / "wiki" / "Testing-scripts.md").read_text(encoding="utf-8")
        documented = set(re.findall(r"`((?:test\.|script:|prim:)\w+)\(", page))
        self.assertGreater(len(documented), 20)
        for name in sorted(documented):
            definition = "function %s(" % name.replace("script:", "Script:").replace("prim:", "Prim:")
            self.assertIn(definition, library, "%s is documented, not defined" % name)
        defined = set(re.findall(r"^function (test\.\w+|Script:\w+|Prim:\w+)\(", library, re.M))
        for name in sorted(defined):
            if name.startswith("Script:_") or name == "test.smoke":
                continue
            self.assertIn("`%s(" % name.replace("Script:", "script:").replace("Prim:", "prim:"), page, "%s is not documented in the wiki" % name)


if __name__ == "__main__":
    unittest.main()
