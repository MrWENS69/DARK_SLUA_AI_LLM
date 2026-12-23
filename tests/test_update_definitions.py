"""update_definitions.py on a reduced copy of lsl-definitions, and the committed definitions."""

import io
import json
import os
import pathlib
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from unittest import mock

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent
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
        self.assertEqual(email["mono-sleep"], 0.0, "0 is a delay too, when it is not the other one")
        self.assertNotIn("mono-sleep", say)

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

    def test_what_follows_a_flag_in_a_rule_list(self):
        constants = self.doc["constants"]
        self.assertEqual(constants["PRIM_COLOR"]["lists"], ["PrimParam", "PrimParamGet"])
        self.assertEqual(constants["PRIM_COLOR"]["rule"], {"values": [
            {"name": "face", "type": "integer", "access": "arg"},
            {"name": "color", "type": "vector", "min": [0, 0, 0], "max": [1, 1, 1]},
            {"name": "alpha", "type": "float", "min": 0, "max": 1},
        ]})
        self.assertEqual(constants["PRIM_NAME"]["rule"], {"values": [{"name": "value", "type": "string"}], "clearable": True})
        self.assertEqual(constants["PRIM_TYPE"]["rule"]["kinds"], ["PRIM_TYPE_BOX"])
        self.assertEqual(constants["PRIM_TYPE_BOX"]["rule"], {"values": [{"name": "hollow", "type": "float"}]})
        self.assertNotIn("rule", constants["PRIM_UNTOLD"], "nothing is invented when the source says nothing")
        self.assertNotIn("lists", constants["PUBLIC_CHANNEL"])
        self.assertEqual(self.doc["functions"]["ll.SetPrimitiveParams"]["writes"], [0, "PrimParam"])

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
                self.assertIn("functions: 10 (+10 -0, 0 changed)", text)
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


class PlausibleTest(unittest.TestCase):
    """A refresh that guts the reference is refused: the automatic sync must never publish one."""

    @classmethod
    def setUpClass(cls):
        cls.text = (ROOT / "definitions" / "slua_doc.json").read_text(encoding="utf-8")

    def changed(self, edit):
        doc = json.loads(self.text)
        edit(doc)
        return upd.implausible(self.text, json.dumps(doc))

    def test_the_committed_reference_measures_what_the_rules_read(self):
        measures = upd._measures(json.loads(self.text))
        self.assertGreater(measures["functions"], 1000)
        self.assertGreater(measures["functions with an index parameter"], 20)
        self.assertGreater(measures["events that carry several detections"], 5)
        self.assertGreater(measures["option tables"], 10)
        self.assertGreater(measures["flags of a rule list"], 200)
        self.assertEqual(upd.implausible(self.text, self.text), [])
        self.assertEqual(upd.implausible("", self.text), [])

    def test_names_come_and_go(self):
        def edit(doc):
            for name in list(doc["functions"])[:40]:
                del doc["functions"][name]
            doc["functions"]["ll.BrandNew"] = {"signature": "ll.BrandNew()"}
        self.assertEqual(self.changed(edit), [])

    def test_a_section_that_shrinks_is_refused(self):
        def edit(doc):
            for name in [name for name, entry in doc["constants"].items() if "rule" not in entry][:300]:
                del doc["constants"][name]
        self.assertEqual(len(self.changed(edit)), 1)
        self.assertIn("constants: ", self.changed(edit)[0])

    def test_losing_what_a_rule_reads_is_refused(self):
        def no_index(doc):
            for entry in doc["functions"].values():
                entry.pop("index-args", None)
        def no_multi(doc):
            for entry in doc["events"].values():
                entry.pop("multi", None)
        def no_rules(doc):
            for entry in doc["constants"].values():
                entry.pop("rule", None)
        def no_options(doc):
            for entry in doc["types"].values():
                if "definition" in entry:
                    entry["definition"] = "any"
        self.assertIn("functions with an index parameter: 0", self.changed(no_index)[0])
        self.assertIn("events that carry several detections: 0", self.changed(no_multi)[0])
        self.assertIn("option tables: 0", self.changed(no_options)[0])
        self.assertIn("flags of a rule list: 0", self.changed(no_rules)[0])

    def test_the_command_refuses_and_writes_nothing(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = pathlib.Path(tmp)
            doc = json.loads(self.text)
            for index in range(3000):
                doc["constants"]["EXTRA_%d" % index] = {"type": "number"}
            (out / "slua_doc.json").write_text(json.dumps(doc), encoding="utf-8")
            before = (out / "slua_doc.json").read_bytes()
            arguments = ["--from-dir", str(FIXTURE), "--out", str(out)]
            with mock.patch.object(upd, "load_local", lambda directory: (fixture_files(), COMMIT, "2026-01-02")):
                with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()) as err:
                    self.assertEqual(upd.main(arguments), 3)
                self.assertIn("REFUSED", err.getvalue())
                self.assertEqual((out / "slua_doc.json").read_bytes(), before)
                self.assertFalse((out / "secondlife.d.luau").exists())
                with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
                    self.assertEqual(upd.main(arguments + ["--force"]), 0)
                self.assertTrue((out / "secondlife.d.luau").exists())


if __name__ == "__main__":
    unittest.main()
