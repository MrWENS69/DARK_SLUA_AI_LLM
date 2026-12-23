"""The sluaint binary: the corpus with its assertion markers, and the command line.

The binary is looked up in SLUAINT, then in build/. Without one the tests are
skipped, unless SLUAINT_REQUIRED=1 says that there must be one (the CI builds).
"""

import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
SCRIPTS = ROOT / "tests" / "scripts"
LINE = re.compile(r"^(?P<path>.+?):(?P<line>\d+):(?P<col>\d+): (?P<level>error|warning): \[(?P<code>[EW]\d{4})\] (?P<message>.+)$")
SUMMARY = re.compile(r"^(\d+) file\(s\), (\d+) error\(s\), (\d+) warning\(s\)( -> FAIL)?$")
MARKER = re.compile(r"\$\[([EW]\d{4})\]")


def find_binary():
    candidates = [os.environ.get("SLUAINT")]
    for folder in ("build", "build/Release", "build/RelWithDebInfo", "build/Debug"):
        for name in ("sluaint", "sluaint.exe"):
            candidates.append(str(ROOT / folder / name))
    for candidate in candidates:
        if candidate and os.path.isfile(candidate):
            return os.path.abspath(candidate)
    return None


BINARY = find_binary()


def run(*args, stdin=None, cwd=ROOT):
    """(exit code, stdout, stderr) of sluaint, the output decoded as UTF-8 and never translated."""
    done = subprocess.run(
        [BINARY] + [str(a) for a in args], input=stdin, stdout=subprocess.PIPE, stderr=subprocess.PIPE, cwd=str(cwd), timeout=300
    )
    return done.returncode, done.stdout.decode("utf-8"), done.stderr.decode("utf-8")


class BinaryTestCase(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if BINARY is None:
            if os.environ.get("SLUAINT_REQUIRED"):
                raise AssertionError("no sluaint binary: build it, or set SLUAINT")
            raise unittest.SkipTest("no sluaint binary: build it, or set SLUAINT")


class CorpusTest(BinaryTestCase):
    def test_every_marker_matches(self):
        code, out, err = run("-A", "tests/scripts")
        problems = [line for line in out.splitlines() if not line.endswith(": passed")]
        self.assertEqual(problems, [], "\n" + out + err)
        self.assertEqual(code, 0)
        self.assertGreater(len(out.splitlines()), 5)

    def test_a_wrong_marker_fails(self):
        with tempfile.TemporaryDirectory() as tmp:
            script = pathlib.Path(tmp) / "wrong.luau"
            script.write_text('llSay(0, "x") -- $[W3007]\nlocal unused = 1\n', encoding="utf-8")
            code, out, _ = run("-A", script)
            self.assertEqual(code, 1)
            self.assertIn("unexpected: ", out)
            self.assertIn("[E1101]", out)
            self.assertIn(":1: [W3007] was expected on this line", out)
            self.assertIn("unexpected: %s:2:7: warning: [W3007]" % script, out)
            self.assertTrue(out.rstrip().endswith("FAILED"))

    def test_the_codes_of_sluaint_all_have_a_script(self):
        """Every code that is not a plain Luau type error or lint is exercised by the corpus."""
        _, out, _ = run("--codes", "--json")
        codes = [entry["code"] for entry in json.loads(out)["codes"]]
        marked = set()
        for path in SCRIPTS.rglob("*"):
            if path.is_file() and path.suffix in (".luau", ".slua", ".lua"):
                marked.update(MARKER.findall(path.read_text(encoding="utf-8")))
        own = [code for code in codes if code[1] in "14"]
        self.assertEqual([code for code in own if code not in marked], [])
        self.assertEqual([code for code in sorted(marked) if code not in codes], [])


class CommandLineTest(BinaryTestCase):
    def test_clean_script(self):
        code, out, err = run("tests/scripts/cli/clean.slua")
        self.assertEqual((code, out, err), (0, "1 file(s), 0 error(s), 0 warning(s)\n", ""))

    def test_warning_passes_unless_strict(self):
        code, out, _ = run("tests/scripts/cli/warn_only.luau")
        self.assertEqual(code, 0)
        lines = out.splitlines()
        match = LINE.match(lines[0])
        self.assertEqual(
            (match["path"], match["line"], match["col"], match["level"], match["code"]),
            ("tests/scripts/cli/warn_only.luau", "1", "7", "warning", "W3007"),
        )
        self.assertEqual(lines[1], "1 file(s), 0 error(s), 1 warning(s)")
        code, out, _ = run("--strict", "tests/scripts/cli/warn_only.luau")
        self.assertEqual(code, 1)
        self.assertTrue(out.endswith("1 file(s), 0 error(s), 1 warning(s) -> FAIL\n"))

    def test_error_fails(self):
        code, out, _ = run("tests/scripts/cli/error.luau")
        self.assertEqual(code, 1)
        self.assertEqual(
            out,
            "tests/scripts/cli/error.luau:1:1: error: [E1101] 'llSay' is not defined: "
            "SLua functions live in the ll table, write ll.Say\n"
            "1 file(s), 1 error(s), 0 warning(s) -> FAIL\n",
        )

    def test_directory_scan_is_sorted_and_takes_the_three_extensions(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            (root / "sub").mkdir()
            (root / "node_modules").mkdir()
            for name in ("b.luau", "a.slua", "sub/c.lua", "notes.txt", "types.d.luau", "node_modules/dep.luau"):
                (root / name).write_text("local unused = 1\n", encoding="utf-8")
            code, out, _ = run(".", cwd=root)
            self.assertEqual(code, 0)
            self.assertEqual([LINE.match(line)["path"] for line in out.splitlines()[:-1]], ["./a.slua", "./b.luau", "./sub/c.lua"])
            self.assertEqual(out.splitlines()[-1], "3 file(s), 0 error(s), 3 warning(s)")

    def test_quiet(self):
        code, out, _ = run("-q", "tests/scripts/cli")
        self.assertEqual(code, 1)
        self.assertEqual(out, "3 file(s), 1 error(s), 1 warning(s) -> FAIL\n")

    def test_stdin(self):
        code, out, _ = run("-", stdin=b'llSay(0, "x")\n')
        self.assertEqual(code, 1)
        self.assertTrue(out.startswith("stdin.luau:1:1: error: [E1101]"))
        code, out, _ = run("--stdin-name=door.luau", "-", stdin=b"local x = 1\nprint(x)\n")
        self.assertEqual((code, out), (0, "1 file(s), 0 error(s), 0 warning(s)\n"))

    def test_crlf_and_utf8(self):
        code, out, _ = run("-", stdin='local text = "h\u00e9llo \u2713"\r\nprint(text)\r\nllSay(0, text)\r\n'.encode("utf-8"))
        self.assertEqual(code, 1)
        self.assertTrue(out.startswith("stdin.luau:3:1: error: [E1101]"), out)

    def test_byte_order_mark_is_not_part_of_the_script(self):
        code, out, _ = run("-", stdin=b"\xef\xbb\xbflocal x = 1\nprint(x)\n")
        self.assertEqual((code, out), (0, "1 file(s), 0 error(s), 0 warning(s)\n"))
        code, out, _ = run("-", stdin=b"\xef\xbb\xbfllSay(0, 'x')\n")
        self.assertTrue(out.startswith("stdin.luau:1:1: error: [E1101]"), out)

    def test_bytes_that_are_not_utf8(self):
        source = b'local s = "\xff\xfe"\nprint(s)\nlocal caf\xc3\xa9 = 1\nlocal bad\xe9 = 2\n'
        code, out, _ = run("-", stdin=source)       # decoding the report as UTF-8 does not fail
        self.assertEqual(code, 1)
        self.assertIn("[E1001]", out)
        code, out, _ = run("--json", "-", stdin=source)
        report = json.loads(out)
        self.assertEqual(report["total"]["files"], 1)
        with tempfile.TemporaryDirectory() as tmp:
            if os.name != "nt" and sys.platform != "darwin":
                name = os.path.join(os.fsencode(tmp), b"caf\xe9.luau")       # a file name that is not UTF-8
                with open(name, "wb") as handle:
                    handle.write(b"local unused = 1\n")
                done = subprocess.run([BINARY, "--json", name], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
                report = json.loads(done.stdout.decode("utf-8"))
                self.assertIn("\ufffd.luau", report["files"][0]["path"])
                self.assertEqual(report["files"][0]["warnings"], 1)

    def test_disable(self):
        code, out, _ = run("--disable=W3007,E1101", "tests/scripts/cli")
        self.assertEqual((code, out), (0, "3 file(s), 0 error(s), 0 warning(s)\n"))
        code, _, err = run("--disable=W9999", "tests/scripts/cli")
        self.assertEqual(code, 2)
        self.assertIn("unknown diagnostic code 'W9999'", err)

    def test_no_lint_and_modes(self):
        code, out, _ = run("--no-lint", "tests/scripts/cli/warn_only.luau")
        self.assertEqual(out, "1 file(s), 0 error(s), 0 warning(s)\n")
        source = b'local n = 0\nn = "text"\nprint(n)\n'
        self.assertEqual(run("-", stdin=source)[1], "1 file(s), 0 error(s), 0 warning(s)\n")
        code, out, _ = run("--mode=strict", "-", stdin=source)
        self.assertIn("stdin.luau:2:5: warning: [W2001]", out)
        self.assertEqual(run("--mode=nocheck", "-", stdin=b'll.Say("0", 1)\n')[1], "1 file(s), 0 error(s), 0 warning(s)\n")
        # a comment in the script wins over the option
        code, out, _ = run("--mode=strict", "-", stdin=b"--!nonstrict\n" + source)
        self.assertEqual(out, "1 file(s), 0 error(s), 0 warning(s)\n")

    def test_no_rules(self):
        code, out, _ = run("--no-rules", "tests/scripts/rules/zero_index.luau", "tests/scripts/rules/line_table.luau")
        self.assertNotIn("[E1104]", out)
        self.assertNotIn("[W4", out)
        self.assertIn("[W3022]", out)

    def test_line_table_cost_is_measured(self):
        code, out, _ = run("tests/scripts/rules/line_table.luau")
        self.assertEqual(code, 0)
        self.assertEqual(
            out.splitlines()[0],
            "tests/scripts/rules/line_table.luau:4:1: warning: [W4001] the top-level code has no instruction between "
            "lines 4 and 265: a gap of more than 255 lines makes its line table take 828 bytes of script memory instead "
            "of 4. Move the code of the top level into functions of its own, or the long comment, string or nested "
            "function out of it",
        )

    def test_new_solver_runs(self):
        code, out, _ = run("--solver=new", "tests/scripts/cli/error.luau")
        self.assertEqual(code, 1)
        self.assertIn("[E1101] 'llSay' is not defined", out)
        code, out, _ = run("--solver=new", "tests/scripts/cli/clean.slua")
        self.assertEqual((code, out), (0, "1 file(s), 0 error(s), 0 warning(s)\n"))

    def test_json(self):
        code, out, _ = run("--json", "--strict", "tests/scripts/cli", "missing.luau")
        self.assertEqual(code, 2)
        report = json.loads(out)
        self.assertEqual(
            sorted(report), ["definitions", "engine", "failures", "files", "ok", "options", "sluaint", "total"]
        )
        self.assertEqual(report["total"], {"files": 3, "errors": 1, "warnings": 1})
        self.assertFalse(report["ok"])
        self.assertEqual(report["failures"], [{"path": "missing.luau", "error": "no such file or directory"}])
        self.assertEqual(
            report["options"], {"mode": "nonstrict", "solver": "old", "lint": True, "rules": True, "strict": True, "disabled": []}
        )
        self.assertRegex(report["engine"]["commit"], "^[0-9a-f]{40}$")
        self.assertRegex(report["definitions"]["commit"], "^[0-9a-f]{40}$")
        by_path = {entry["path"]: entry for entry in report["files"]}
        self.assertEqual(sorted(by_path), ["tests/scripts/cli/clean.slua", "tests/scripts/cli/error.luau", "tests/scripts/cli/warn_only.luau"])
        self.assertEqual(by_path["tests/scripts/cli/clean.slua"], {"path": "tests/scripts/cli/clean.slua", "errors": 0, "warnings": 0, "messages": []})
        message = by_path["tests/scripts/cli/error.luau"]["messages"][0]
        self.assertEqual(
            {key: message[key] for key in ("level", "code", "name", "line", "col", "end_line", "end_col")},
            {"level": "error", "code": "E1101", "name": "UndefinedGlobal", "line": 1, "col": 1, "end_line": 1, "end_col": 6},
        )
        self.assertIn("ll.Say", message["message"])
        code, out, _ = run("--json", "tests/scripts/cli/clean.slua")
        self.assertEqual(code, 0)
        self.assertTrue(json.loads(out)["ok"])

    def test_codes(self):
        code, out, _ = run("--codes")
        self.assertEqual(code, 0)
        listed = [line.split()[0] for line in out.splitlines()]
        self.assertEqual(listed, sorted(listed))
        self.assertEqual(len(listed), len(set(listed)))
        self.assertIn("E1001", listed)
        entries = json.loads(run("--codes", "--json")[1])["codes"]
        self.assertEqual([entry["code"] for entry in entries], listed)
        for entry in entries:
            self.assertEqual(entry["level"], "error" if entry["code"].startswith("E") else "warning")
            self.assertRegex(entry["name"], "^[A-Z][A-Za-z]+$")
            self.assertTrue(entry["summary"].endswith("."), entry)

    def test_version_and_help(self):
        code, out, _ = run("--version")
        self.assertEqual(code, 0)
        self.assertRegex(out, r"^\S+\n$")
        code, out, _ = run("-V")
        self.assertRegex(out, r"^sluaint \S+\nengine: secondlife/slua [0-9a-f]{40} \(Luau [0-9.]+\)\ndefinitions: secondlife/lsl-definitions [0-9a-f]{40}\n$")
        engine = (ROOT / "engine" / "VERSION.txt").read_text(encoding="utf-8")
        definitions = (ROOT / "definitions" / "VERSION.txt").read_text(encoding="utf-8")
        self.assertIn(re.search(r"^Commit: (\w+)$", engine, re.M).group(1), out)
        self.assertIn(re.search(r"^Commit: (\w+)$", definitions, re.M).group(1), out)
        code, out, _ = run("--help")
        self.assertEqual(code, 0)
        for option in ("--strict", "--json", "--mode=MODE", "--solver=NAME", "--no-lint", "--no-rules", "--disable=CODE", "--assert", "--codes", "--doc NAME", "--definitions=DIR", "--examples", "--notes", "Exit status"):
            self.assertIn(option, out)

    def test_usage_errors(self):
        for args, text in ((["--frob"], "unknown option '--frob'"), ([], "give SLua scripts or directories")):
            code, out, err = run(*args)
            self.assertEqual((code, out), (2, ""))
            self.assertIn(text, err)
        code, out, err = run("missing.luau")
        self.assertEqual((code, out), (2, ""))
        self.assertIn("missing.luau: no such file or directory", err)
        with tempfile.TemporaryDirectory() as tmp:
            code, out, err = run(tmp)
            self.assertEqual(code, 2)
            self.assertIn("no SLua script found", err)

    def test_long_messages_stay_on_one_line(self):
        code, out, _ = run("-", stdin=b"local t = { a = 1 }\nprint(ll.Sayy, t.b)\n")
        for line in out.splitlines()[:-1]:
            self.assertIsNotNone(LINE.match(line), line)
            self.assertLess(len(line), 600)
            self.assertNotIn("TRUNCATED", line)

    def test_a_script_next_door_can_be_required(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            (root / "helper.luau").write_text("local helper = {}\nfunction helper.double(n: number): number\n    return n * 2\nend\nreturn helper\n", encoding="utf-8")
            (root / "main.luau").write_text('local helper = require("./helper")\nprint(helper.double("4"))\nprint(helper.triple(1))\n', encoding="utf-8")
            code, out, _ = run("main.luau", cwd=root)
            self.assertEqual(code, 0)
            self.assertIn("main.luau:2:21: warning: [W2001]", out)
            self.assertIn("main.luau:3:7: warning: [W2003]", out)
            self.assertNotIn("helper.luau:", out)


class DocTest(BinaryTestCase):
    def test_function_card(self):
        code, out, err = run("--doc", "ll.GetSubString")
        self.assertEqual((code, err), (0, ""))
        lines = out.splitlines()
        self.assertEqual(lines[0], "ll.GetSubString(src: string, start_index: number, end_index: number): string")
        self.assertIn("  start_index: number - Starting codepoint index (inclusive). Supports negative indexing.", lines)
        self.assertIn("  index: start_index, end_index count from 1 (0 is an error, -1 is the last)", lines)
        self.assertIn("  LSL: llGetSubString", lines)
        # the page, then what more there is to read about the name
        self.assertTrue(lines[-2].startswith("  https://"))
        self.assertRegex(lines[-1], r"^  more: .* with --(examples|notes)$")

    def test_spellings(self):
        first = run("--doc", "ll.Say")[1]
        self.assertTrue(first.startswith("ll.Say(channel: number, msg: string)\n"))
        for spelling in ("llSay", "Say", "LL.SAY", "ll.say"):
            self.assertEqual(run("--doc", spelling)[1], first, spelling)
        self.assertEqual(run("--doc", "LLEvents.on")[1], run("--doc", "LLEvents:on")[1])
        self.assertTrue(run("--doc", "TRUE")[1].startswith("TRUE (removed from SLua, constant)\n"))
        self.assertTrue(run("--doc", "true")[1].startswith("true: boolean = true (constant)\n"))

    def test_options_delay_and_deprecation(self):
        out = run("--doc", "ll.HTTPRequest")[1]
        self.assertIn("  HttpRequestParams = { accept: {string}?,", out)
        self.assertNotIn("  list = ", out)
        out = run("--doc", "ll.Email")[1]
        self.assertIn("  delay: 20 s, energy: 10\n", out)
        out = run("--doc", "ll.ListFindList")[1]
        self.assertIn("  deprecated: use table.find. Prefer dictionaries or single-item searches.\n", out)
        self.assertIn("  result: an index counted from 1, nil when nothing is found\n", out)

    def test_event_constant_type_and_removed(self):
        code, out, _ = run("--doc", "touch_start", "PUBLIC_CHANNEL", "HttpRequestParams", "ll.SetTimerEvent", "DetectedEvent")
        self.assertEqual(code, 0)
        cards = out.split("\n\n")
        self.assertEqual(len(cards), 5)
        self.assertTrue(cards[0].startswith('touch_start (event)\n  LLEvents:on("touch_start", function(events: {DetectedEvent}) end)\n'))
        self.assertTrue(cards[1].startswith("PUBLIC_CHANNEL: number = 0 (constant)\n"))
        self.assertTrue(cards[2].startswith("HttpRequestParams (type)\n  HttpRequestParams = { accept:"))
        self.assertIn("  Instead: use LLTimers:every(seconds, handler) or LLTimers:once(seconds, handler)\n", cards[3])
        self.assertIn("  Still there for ported scripts: llcompat.SetTimerEvent", cards[3])
        self.assertIn("  members: index: number,", cards[4])

    def test_prefix(self):
        code, out, _ = run("--doc", "ll.GetSub")
        self.assertEqual(code, 0)
        self.assertEqual(out, "ll.GetSub: 1 name\n  ll.GetSubString(src: string, start_index: number, end_index: number): string\n")
        code, out, _ = run("--doc", "getsub")
        self.assertEqual(out.splitlines()[1:], ["  ll.GetSubString(src: string, start_index: number, end_index: number): string"])
        code, out, _ = run("--doc", "PRIM_")
        lines = out.splitlines()
        self.assertRegex(lines[0], r"^PRIM_: \d+ names$")
        self.assertEqual(len(lines), 62)
        self.assertRegex(lines[-1], r"^  \.\.\. \d+ more, narrow the prefix$")
        code, out, _ = run("--doc", "lljson.")
        self.assertIn("  lljson.encode(value: any, options: LLJsonEncodeOptions?): string", out.splitlines())

    def test_nothing_found(self):
        code, out, _ = run("--doc", "ll.Say", "frobnicate")
        self.assertEqual(code, 1)
        self.assertTrue(out.endswith("\nfrobnicate: no function, event, constant or type with that name or prefix\n"))

    def test_json(self):
        code, out, _ = run("--json", "--doc", "ll.GetSubString", "listen", "nothing_like_it", "PRIM_TEXT")
        self.assertEqual(code, 1)
        report = json.loads(out)
        self.assertEqual(report["source"], "https://github.com/secondlife/lsl-definitions")
        self.assertRegex(report["commit"], "^[0-9a-f]{40}$")
        queries = {result["query"]: result for result in report["results"]}
        function = queries["ll.GetSubString"]["matches"][0]
        self.assertEqual((function["name"], function["kind"], function["index-args"], function["return"]), ("ll.GetSubString", "function", [1, 2], "string"))
        self.assertEqual(function["args"][0], ["src", "string", "Source string to slice."])
        self.assertTrue(queries["ll.GetSubString"]["exact"])
        self.assertEqual(queries["listen"]["matches"][0]["kind"], "event")
        self.assertEqual(queries["nothing_like_it"], {"query": "nothing_like_it", "exact": False, "matches": []})
        self.assertGreater(len(queries["PRIM_TEXT"]["matches"]), 0)

    def test_the_committed_reference_is_the_embedded_one(self):
        report = json.loads(run("--json", "--doc", "ll.Say")[1])
        doc = json.loads((ROOT / "definitions" / "slua_doc.json").read_text(encoding="utf-8"))
        self.assertEqual(report["commit"], doc["commit"])
        entry = dict(report["results"][0]["matches"][0])
        self.assertEqual((entry.pop("name"), entry.pop("kind")), ("ll.Say", "function"))
        self.assertEqual(entry, doc["functions"]["ll.Say"])

    def test_usage(self):
        code, _, err = run("--doc")
        self.assertEqual(code, 2)
        self.assertIn("--doc needs a name", err)
        code, _, err = run("script.luau", "--doc", "ll.Say")
        self.assertEqual(code, 2)
        self.assertIn("--doc takes names only", err)


class DefinitionsDirectoryTest(BinaryTestCase):
    """--definitions=DIR: the files of a directory in the place of the built-in definitions."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.directory = pathlib.Path(self.tmp.name) / "definitions"
        self.directory.mkdir()
        # the committed definitions, with one function that only this directory knows
        for name in ("secondlife.d.luau", "secondlife_newsolver.d.luau"):
            text = (ROOT / "definitions" / name).read_text(encoding="utf-8")
            marker = "\n  GetTimestamp: () -> string,"
            self.assertIn(marker, text)
            (self.directory / name).write_bytes(text.replace(marker, marker + "\n  BrandNewFunction: (amount: number) -> string,", 1).encode("utf-8"))
        document = json.loads((ROOT / "definitions" / "slua_doc.json").read_text(encoding="utf-8"))
        document["commit"] = "f" * 40
        document["functions"]["ll.BrandNewFunction"] = {
            "args": [["amount", "number", "How many."]], "return": "string",
            "signature": "ll.BrandNewFunction(amount: number): string", "tooltip": "Only these definitions have it.",
        }
        (self.directory / "slua_doc.json").write_text(json.dumps(document), encoding="utf-8")
        self.script = pathlib.Path(self.tmp.name) / "new.luau"
        self.script.write_bytes(b"--!strict\nprint(ll.BrandNewFunction(3))\nprint(ll.BrandNewFunction(\"three\"))\n")
        self.option = "--definitions=%s" % self.directory

    def test_a_function_only_the_directory_knows(self):
        code, out, _ = run(self.script)
        self.assertEqual(code, 1)
        self.assertEqual(out.count("[E1102] ll.BrandNewFunction does not exist"), 2)
        for solver in ("--solver=old", "--solver=new"):
            code, out, _ = run(self.option, solver, self.script)
            self.assertNotIn("E1102", out, solver)
            self.assertNotIn(":2:", out, solver)
            self.assertIn(":3:", out, solver + ": the types of the directory are checked, a string is no number")

    def test_the_reports_say_which_definitions(self):
        code, out, _ = run(self.option, "-V")
        self.assertEqual(code, 0)
        self.assertTrue(out.endswith("definitions: secondlife/lsl-definitions %s (from %s)\n" % ("f" * 40, self.directory)), out)
        self.assertEqual(run("-V", self.option)[1], out, "wherever the option stands")
        report = json.loads(run(self.option, "--json", self.script)[1])
        self.assertEqual(report["definitions"], {"source": "secondlife/lsl-definitions", "commit": "f" * 40, "directory": str(self.directory)})
        self.assertNotIn("directory", json.loads(run("--json", self.script)[1])["definitions"])

    def test_the_reference_is_the_one_of_the_directory(self):
        code, out, _ = run(self.option, "--doc", "ll.BrandNewFunction")
        self.assertEqual(code, 0)
        self.assertIn("ll.BrandNewFunction(amount: number): string\n  Only these definitions have it.", out)
        self.assertEqual(run("--doc", "ll.BrandNewFunction")[0], 1)

    def test_a_directory_that_is_not_one_is_refused(self):
        code, out, err = run("--definitions=%s" % (self.directory / "missing"), self.script)
        self.assertEqual((code, out), (2, ""))
        self.assertIn("secondlife.d.luau: cannot be read", err)
        self.assertIn("update_definitions.py --out DIR", err)
        (self.directory / "slua_doc.json").write_text('{"format": 2}', encoding="utf-8")
        code, out, err = run(self.option, self.script)
        self.assertEqual((code, out), (2, ""))
        self.assertIn("is not in format 1", err)
        (self.directory / "slua_doc.json").write_text("not json", encoding="utf-8")
        code, out, err = run(self.option, "--doc", "ll.Say")
        self.assertEqual((code, out), (2, ""))
        self.assertIn("is not valid JSON", err)

    def test_what_the_tool_writes_is_such_a_directory(self):
        """tools/update_definitions.py --out DIR, on the reduced copy of lsl-definitions of the tests."""
        sys.path.insert(0, str(ROOT / "tools"))
        import update_definitions as upd
        fixture = ROOT / "tests" / "fixtures" / "lsl-definitions"
        files = {path: (fixture / path).read_text(encoding="utf-8") for path in tuple(upd.VERBATIM) + upd.SOURCES}
        out = pathlib.Path(self.tmp.name) / "written"
        out.mkdir()
        for name, text in upd.build_outputs(files, "0123456789abcdef0123456789abcdef01234567", "2026-01-02").items():
            (out / name).write_bytes(text.encode("utf-8"))
        option = "--definitions=%s" % out
        code, text, err = run(option, "--doc", "ll.Say")
        self.assertEqual(code, 0, err)
        self.assertIn("ll.Say(channel: number, msg: string)", text)
        self.assertIn("  delay: 20 s in LSL, 0 s in LSL compiled to Mono (not known for SLua), energy: 10\n", run(option, "--doc", "ll.Email")[1])
        self.assertIn("0123456789abcdef0123456789abcdef01234567 (from ", run(option, "-V")[1])
        hello = pathlib.Path(self.tmp.name) / "hello.luau"
        hello.write_bytes(b"--!strict\nll.Say(0, \"hello\")\n")
        # the copy of the tests is cut short: its types do not load, and that is said, not guessed around
        code, text, err = run(option, hello)
        self.assertEqual((code, text), (2, ""))
        self.assertIn("the Second Life definitions did not load: ", err)
        self.assertIn("sluaint --definitions=DIR", (ROOT / "tools" / "update_definitions.py").read_text(encoding="utf-8"))


class DocExamplesTest(BinaryTestCase):
    """--doc --examples and --doc --notes: what the binary shows is what examples/ holds."""

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.examples = json.loads((ROOT / "examples" / "slua_examples.json").read_text(encoding="utf-8"))
        cls.notes = json.loads((ROOT / "examples" / "slua_notes.json").read_text(encoding="utf-8"))

    def test_a_card_says_what_there_is(self):
        code, out, _ = run("--doc", "ll.HTTPRequest")
        self.assertEqual(code, 0)
        self.assertRegex(out, r"\n  more: \d examples? with --examples, [a-z, ]+ with --notes\n$")
        self.assertNotIn("examples, from published scripts", out)
        code, out, _ = run("--doc", "PUBLIC_CHANNEL")
        self.assertNotIn("more:", out)

    def test_examples_come_with_their_script_and_its_license(self):
        code, out, _ = run("--doc", "ll.HTTPRequest", "--examples")
        self.assertEqual(code, 0)
        wanted = self.examples["examples"]["ll.HTTPRequest"]
        self.assertIn("  examples, from published scripts (lines sluaint reports nothing about):\n", out)
        for example in wanted:
            source = self.examples["sources"][example["source"]]
            self.assertIn("    %s/%s:%d (%s, %s)\n" % (example["source"], example["file"], example["line"], source["repository"], source["license"]), out)
            for line in example["code"].split("\n"):
                if line.strip():
                    self.assertIn("      " + line + "\n", out)
        self.assertEqual(run("--examples", "--doc", "ll.HTTPRequest")[1], out, "the option before or after --doc")
        # an event, and a name nobody uses in the corpus
        self.assertIn("LLEvents", run("--doc", "listen", "--examples")[1])
        unused = next(name for name in json.loads((ROOT / "definitions" / "slua_doc.json").read_text(encoding="utf-8"))["functions"]
                      if name.startswith("ll.") and name not in self.examples["examples"])
        self.assertIn("  examples: none in the published scripts sluaint is tested on\n", run("--doc", unused, "--examples")[1])

    def test_notes_say_that_they_were_written_for_lsl(self):
        code, out, _ = run("--doc", "ll.HTTPRequest", "--notes")
        self.assertEqual(code, 0)
        entry = self.notes["notes"]["llHTTPRequest"]
        self.assertEqual(entry["language"], "LSL")
        self.assertIn("  notes, from Linden Lab's LSL reference page of llHTTPRequest (%s). The function is the same in the simulator, "
                      "but the page was written for LSL" % entry["license"], out)
        for section in entry["sections"]:
            self.assertIn("    %s\n" % section["heading"], out)
            self.assertIn("      " + section["text"].split("\n")[0] + "\n", out)
        self.assertIn("notes, from Linden Lab's LSL reference page of llHTTPRequest", run("--doc", "llcompat.HTTPRequest", "--notes")[1])
        self.assertIn("  notes: none on Linden Lab's reference page\n", run("--doc", "lljson.decode", "--notes")[1])

    def test_as_data(self):
        code, out, _ = run("--json", "--doc", "ll.HTTPRequest", "listen", "--examples", "--notes")
        self.assertEqual(code, 0)
        report = json.loads(out)
        self.assertEqual(report["notes_source"], self.notes["source"])
        function = report["results"][0]["matches"][0]
        self.assertEqual(function["notes"], self.notes["notes"]["llHTTPRequest"])
        for shown, stored in zip(function["examples"], self.examples["examples"]["ll.HTTPRequest"]):
            source = self.examples["sources"][stored["source"]]
            self.assertEqual(shown, dict(stored, repository=source["repository"], commit=source["commit"], license=source["license"], copyright=source["copyright"]))
        self.assertEqual(len(report["results"][1]["matches"][0]["examples"]), len(self.examples["examples"]["listen"]))
        plain = json.loads(run("--json", "--doc", "ll.HTTPRequest")[1])
        self.assertNotIn("notes_source", plain)
        self.assertNotIn("examples", plain["results"][0]["matches"][0])
        self.assertNotIn("notes", plain["results"][0]["matches"][0])

    def test_what_follows_a_flag(self):
        self.assertIn("\n  followed in a list by face: number, color: vector, alpha: number (0 to 1)\n", run("--doc", "PRIM_COLOR")[1])
        self.assertNotIn("followed in a list", run("--doc", "ALL_SIDES")[1])

    def test_the_options_go_with_doc(self):
        for option in ("--examples", "--notes"):
            code, out, err = run(option, "tests/scripts")
            self.assertEqual((code, out), (2, ""))
            self.assertIn("--examples and --notes go with --doc", err)


if __name__ == "__main__":
    unittest.main()
