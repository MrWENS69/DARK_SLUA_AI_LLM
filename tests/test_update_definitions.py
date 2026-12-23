"""update_definitions.py on a reduced copy of lsl-definitions, and the committed definitions."""

import io
import json
import os
import pathlib
import sys
import tempfile
import unittest
from contextlib import redirect_stdout

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "tools"))
import update_definitions as upd  # noqa: E402

FIXTURE = HERE / "fixtures" / "lsl-definitions"
COMMIT = "0123456789abcdef0123456789abcdef01234567"


def fixture_files():
    return {path: (FIXTURE / path).read_text(encoding="utf-8") for path in tuple(upd.VERBATIM) + upd.SOURCES}


class BuildTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.outputs = upd.build_outputs(fixture_files(), COMMIT, "2026-01-02")
        cls.doc = json.loads(cls.outputs["slua_doc.json"])

    def test_files(self):
        self.assertEqual(sorted(self.outputs), ["VERSION.txt", "secondlife.d.luau", "secondlife_newsolver.d.luau", "slua_doc.json"])
        self.assertEqual(self.outputs["secondlife.d.luau"], fixture_files()["generated/secondlife.d.luau"])
        self.assertIn("Commit: " + COMMIT, self.outputs["VERSION.txt"])
        self.assertEqual((self.doc["format"], self.doc["commit"], self.doc["date"]), (1, COMMIT, "2026-01-02"))

    def test_ll_function_merges_the_lsl_facts(self):
        say = self.doc["functions"]["ll.Say"]
        self.assertEqual(say["signature"], "ll.Say(channel: number, msg: string)")
        self.assertEqual(say["args"][0], ["channel", "number", "Chat channel."])
        self.assertEqual((say["lsl"], say["energy"], say["url"]), ("llSay", 10.0, "https://wiki.secondlife.com/wiki/LlSay"))
        self.assertNotIn("sleep", say)
        email = self.doc["functions"]["ll.Email"]
        self.assertEqual((email["sleep"], email["requires-permission"]), (20.0, ["PERMISSION_DEBIT"]))

    def test_index_semantics(self):
        sub = self.doc["functions"]["ll.GetSubString"]
        self.assertEqual(sub["index-args"], [1, 2])
        self.assertTrue(sub["pure"] and sub["must-use"])
        find = self.doc["functions"]["ll.ListFindList"]
        self.assertTrue(find["index-return"])
        self.assertEqual(find["deprecated"], {"use": "table.find", "reason": "Prefer dictionaries."})
        self.assertEqual(find["return"], "number?")

    def test_removed(self):
        self.assertNotIn("ll.SetTimerEvent", self.doc["functions"])
        self.assertEqual(
            self.doc["removed"]["ll.SetTimerEvent"],
            {"kind": "function", "lsl": "llSetTimerEvent", "llcompat": "llcompat.SetTimerEvent", "tooltip": "Sets the timer."},
        )
        self.assertEqual(self.doc["functions"]["llcompat.SetTimerEvent"]["deprecated"], {})
        self.assertEqual(self.doc["removed"]["getfenv"]["kind"], "function")
        self.assertEqual(self.doc["removed"]["state_entry"]["kind"], "event")
        self.assertEqual(self.doc["removed"]["TRUE"]["kind"], "constant")
        self.assertNotIn("state_entry", self.doc["events"])

    def test_events(self):
        listen = self.doc["events"]["listen"]
        self.assertEqual(
            listen["signature"],
            'LLEvents:on("listen", function(channel: number, name: string, id: uuid, msg: string) end)',
        )
        self.assertEqual(listen["args"][2], ["id", "uuid", "UUID of the sender."])
        touch = self.doc["events"]["touch_start"]
        self.assertTrue(touch["multi"])
        self.assertEqual(touch["args"][0][:2], ["events", "{DetectedEvent}"])

    def test_classes_methods_and_types(self):
        self.assertEqual(self.doc["functions"]["DetectedEvent:getKey"]["signature"], "DetectedEvent:getKey(): uuid")
        self.assertNotIn("DetectedEvent:__tostring", self.doc["functions"])
        on = self.doc["functions"]["LLEvents:on"]
        self.assertEqual(on["overloads"], ["LLEvents:on(event: LLSingleEventName, callback: LLEventHandler): LLEventHandler"])
        self.assertEqual(self.doc["types"]["DetectedEvent"]["members"], ["index: number", "getKey()"])
        self.assertIn("method: string?", self.doc["types"]["HttpRequestParams"]["definition"])

    def test_constants(self):
        self.assertEqual(self.doc["constants"]["PUBLIC_CHANNEL"], {"type": "number", "value": "0", "tooltip": "The open chat channel."})
        self.assertEqual(self.doc["constants"]["OLD_FLAG"]["deprecated"], {"use": "NEW_FLAG"})
        self.assertEqual(self.doc["constants"]["lljson.null"]["type"], "any")
        self.assertTrue(self.doc["constants"]["DetectedEvent.index"]["property"])

    def test_constant_missing_from_the_generated_file(self):
        self.assertEqual(self.doc["constants"]["NEW_FLAG"], {"type": "number", "value": "32", "tooltip": "Only in the canonical file."})
        self.assertEqual(self.doc["constants"]["NEW_KEY"]["type"], "uuid")

    def test_private_names_are_left_out(self):
        self.assertNotIn("ll.PointAt", self.doc["functions"])
        self.assertNotIn("REZ_TORQUE", self.doc["constants"])

    def test_one_entry_per_line(self):
        lines = self.outputs["slua_doc.json"].splitlines()
        self.assertTrue(any(line.startswith('"ll.Say":{') for line in lines))
        self.assertTrue(self.outputs["slua_doc.json"].endswith("}\n"))


class SafetyTest(unittest.TestCase):
    def test_forbidden_characters(self):
        files = fixture_files()
        files["generated/secondlife.d.luau"] += "-- \u202e hidden\n"
        with self.assertRaisesRegex(ValueError, "forbidden character U\\+202E"):
            upd.build_outputs(files, COMMIT, "2026-01-02")

    def test_not_the_definitions(self):
        files = fixture_files()
        files["generated/secondlife.d.luau"] = "print('hello')\n"
        with self.assertRaisesRegex(ValueError, "does not look like"):
            upd.build_outputs(files, COMMIT, "2026-01-02")

    def test_format_change_is_noticed(self):
        files = fixture_files()
        files["generated/slua_definitions.yaml"] = files["generated/slua_definitions.yaml"].replace("- name: Say\n", "- name: Speak\n")
        with self.assertRaisesRegex(ValueError, "no longer contain ll.Say"):
            upd.build_outputs(files, COMMIT, "2026-01-02")

    def test_token_only_for_the_api_host(self):
        handler = upd._TokenStaysHome()
        request = upd.urllib.request.Request("https://api.github.com/x", headers={"Authorization": "Bearer t"})
        moved = handler.redirect_request(request, None, 302, "Found", {}, "https://elsewhere.example/x")
        self.assertFalse(moved.has_header("Authorization"))


class CommandTest(unittest.TestCase):
    def run_main(self, *argv):
        out = io.StringIO()
        with redirect_stdout(out):
            code = upd.main(list(argv))
        return code, out.getvalue()

    def test_write_then_check(self):
        original = upd.load_local
        upd.load_local = lambda directory: (fixture_files(), COMMIT, "2026-01-02")
        try:
            with tempfile.TemporaryDirectory() as tmp:
                code, text = self.run_main("--from-dir", str(FIXTURE), "--out", tmp, "--check")
                self.assertEqual(code, 1)
                self.assertIn("would change", text)
                self.assertEqual(os.listdir(tmp), [])
                code, text = self.run_main("--from-dir", str(FIXTURE), "--out", tmp)
                self.assertEqual(code, 0)
                self.assertIn("functions: 9 (+9 -0, 0 changed)", text)
                self.assertEqual(sorted(os.listdir(tmp)), ["VERSION.txt", "secondlife.d.luau", "secondlife_newsolver.d.luau", "slua_doc.json"])
                with open(os.path.join(tmp, "slua_doc.json"), "rb") as handle:
                    self.assertNotIn(b"\r", handle.read())
                code, text = self.run_main("--from-dir", str(FIXTURE), "--out", tmp, "--check")
                self.assertEqual(code, 0)
                self.assertIn("up to date", text)
        finally:
            upd.load_local = original


class CommittedDefinitionsTest(unittest.TestCase):
    """The files under definitions/ are generated: they must agree with each other."""

    def test_consistent(self):
        root = HERE.parent / "definitions"
        doc = json.loads((root / "slua_doc.json").read_text(encoding="utf-8"))
        version = (root / "VERSION.txt").read_text(encoding="utf-8")
        self.assertEqual(doc["format"], upd.DOC_FORMAT)
        self.assertIn("Commit: %s\n" % doc["commit"], version)
        self.assertRegex(doc["commit"], "^[0-9a-f]{40}$")
        for name in ("secondlife.d.luau", "secondlife_newsolver.d.luau"):
            text = (root / name).read_text(encoding="utf-8")
            self.assertIn("declare ll:", text)
            upd.check_text(name, text)
        for section, minimum in (("functions", 1000), ("events", 30), ("constants", 1000), ("types", 30)):
            self.assertGreater(len(doc[section]), minimum, section)
        # every ll function the type checker knows has its reference entry, and the other way round
        declared = set()
        inside = False
        for line in (root / "secondlife.d.luau").read_text(encoding="utf-8").splitlines():
            if line == "declare ll: {":
                inside = True
            elif inside and line == "}":
                break
            elif inside:
                declared.add("ll." + line.strip().split(":")[0])
        documented = {name for name in doc["functions"] if name.startswith("ll.")}
        self.assertEqual(declared, documented)
        # and every global it declares is documented or listed as removed
        import re
        text = (root / "secondlife.d.luau").read_text(encoding="utf-8")
        globals_declared = set(re.findall(r"^declare ([A-Za-z_][A-Za-z0-9_]*):", text, re.M))
        known = set(doc["constants"]) | set(doc["types"]) | set(doc["removed"])
        self.assertEqual(sorted(globals_declared - known), [])
        for name, entry in doc["functions"].items():
            for position in entry.get("index-args", []):
                self.assertLess(position, len(entry["args"]), name)


if __name__ == "__main__":
    unittest.main()
