"""The data of `sluaint --doc --examples` and `--notes`: how it is taken from the corpus and from the pages."""

import json
import pathlib
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import build_examples as bld  # noqa: E402
import import_examples  # noqa: E402

REFERENCE = {
    "functions": {"ll.Say": {}, "ll.Listen": {}, "lljson.decode": {}, "LLEvents:on": {}, "LLTimers:every": {}, "DetectedEvent:getKey": {},
                  "PrimParamSetterType:color": {}, "Other:color": {}, "string.format": {}},
    "events": {"touch_start": {}, "listen": {}},
}


class MaskTest(unittest.TestCase):
    def test_comments_and_strings_are_blanked_in_place(self):
        source = 'll.Say(0, "ll.Listen(1)") -- ll.Listen(2)\n--[[ ll.Listen(3)\n]] x = `ll.Listen({n})`\ny = [==[ ll.Listen(4) ]==] z = \'a\\\'b\'\n'
        masked = bld.mask(source)
        self.assertEqual(len(masked), len(source))
        self.assertEqual(masked.count("\n"), source.count("\n"))
        self.assertNotIn("Listen", masked)
        self.assertTrue(masked.startswith("ll.Say(0, "))
        self.assertIn(" x = `", masked)
        self.assertIn(" z = '", masked)

    def test_an_unfinished_string_or_comment_does_not_run_away(self):
        self.assertEqual(bld.mask('a = "b\nll.Say(0)'), 'a = " \nll.Say(0)')
        self.assertEqual(bld.mask("--[[ never closed\nll.Say(0)"), "                 \n         ")


class UsesTest(unittest.TestCase):
    def names(self, source):
        return sorted(name for name, _offset in bld.uses(source, REFERENCE)[1])

    def test_functions_methods_and_events(self):
        source = (
            'll.Say(0, "x")\nlocal t = lljson.decode(s)\nLLTimers:every(1, tick)\n'
            'LLEvents:on("touch_start", function(events)\n    print(events[1]:getKey())\nend)\n'
            "function LLEvents.listen(channel, name, id, text)\nend\nLLEvents.touch_start = handler\n"
        )
        self.assertEqual(self.names(source), ["DetectedEvent:getKey", "LLEvents:on", "LLTimers:every", "listen", "ll.Say", "lljson.decode",
                                              "touch_start", "touch_start"])

    def test_what_is_not_a_use(self):
        # another library, a member of something else, an unknown event, a method two types have, a comparison
        source = ('my.ll.Say(1)\nxll.Say(1)\nother.Say(1)\nLLEvents:on("no_such_event", f)\nsetter:color(c)\n'
                  'if LLEvents.touch_start == nil then end\n-- ll.Say(0)\nprint("ll.Say(0)")\n')
        self.assertEqual(self.names(source), ["LLEvents:on"])


class ExcerptTest(unittest.TestCase):
    def excerpt(self, source, needle):
        return bld.excerpt(source, bld.mask(source), source.index(needle))

    def test_the_whole_statement_dedented(self):
        source = "local function f()\n    LLEvents:on(\"listen\", function(c, n, id, m)\n        if m == \"x\" then\n            ll.Say(0, m)\n        end\n    end)\nend\n"
        line, text, complete = self.excerpt(source, "LLEvents")
        self.assertEqual((line, complete), (2, True))
        self.assertEqual(text, 'LLEvents:on("listen", function(c, n, id, m)\n    if m == "x" then\n        ll.Say(0, m)\n    end\nend)')

    def test_an_if_expression_opens_no_block(self):
        source = 'local s = if stored == "" then {} else lljson.decode(stored)\nnext_line()\n'
        self.assertEqual(self.excerpt(source, "lljson"), (1, 'local s = if stored == "" then {} else lljson.decode(stored)', True))

    def test_a_call_over_several_lines_and_one_too_long(self):
        source = "ll.Say(0,\n    \"a\" ..\n    \"b\"\n)\nrest()\n"
        self.assertEqual(self.excerpt(source, "ll.Say")[1:], ('ll.Say(0,\n    "a" ..\n    "b"\n)', True))
        long = "ll.Say(0,\n" + "    1,\n" * 30 + ")\n"
        self.assertFalse(self.excerpt(long, "ll.Say")[2], "cut short: not offered as an example")


class ExamplesTest(unittest.TestCase):
    def test_only_lines_the_reports_say_nothing_about(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = pathlib.Path(tmp) / "learn-lua"
            folder.mkdir()
            (folder / "a.luau").write_text('ll.Say(0, "clean")\nll.Listen(0)\nll.Say(1, "also clean")\n', encoding="utf-8")
            (folder / "a.luau.expected").write_text("tests/corpus/learn-lua/a.luau:2:1: warning: [W4003] no handler\n1 file(s)\n", encoding="utf-8")
            (folder / "broken.luau").write_text('ll.Say(0, "from a script that does not parse")\n', encoding="utf-8")
            (folder / "broken.luau.expected").write_text("tests/corpus/learn-lua/broken.luau:9:1: error: [E1001] no\n", encoding="utf-8")
            conformance = pathlib.Path(tmp) / "slua-conformance"
            conformance.mkdir()
            (conformance / "t.lua").write_text('ll.Say(0, "a test harness")\n', encoding="utf-8")
            examples = bld.usage_examples(tmp, REFERENCE)
        self.assertEqual(sorted(examples), ["ll.Say"])
        self.assertEqual([(e["source"], e["file"], e["line"], e["code"]) for e in examples["ll.Say"]],
                         [("learn-lua", "a.luau", 1, 'll.Say(0, "clean")')], "one per script, never a reported line, never the harness")

    def test_the_committed_examples_are_current_and_say_where_they_come_from(self):
        self.assertFalse(bld.write_examples(check=True), "run: python tools/build_examples.py")
        document = json.loads(bld.EXAMPLES.read_text(encoding="utf-8"))
        reference = json.loads(bld.REFERENCE.read_text(encoding="utf-8"))
        self.assertEqual(document["format"], 1)
        self.assertGreater(len(document["examples"]), 150)
        for name, found in document["examples"].items():
            self.assertTrue(name in reference["functions"] or name in reference["events"], name)
            self.assertTrue(1 <= len(found) <= bld.PER_NAME, name)
            for example in found:
                self.assertIn(example["source"], document["sources"], name)
                self.assertNotEqual(example["source"], "slua-conformance")
                script = import_examples.CORPUS / example["source"] / example["file"]
                lines = script.read_bytes().decode("utf-8", errors="replace").replace("\r\n", "\n").split("\n")
                first = example["code"].split("\n")[0].strip()
                self.assertEqual(lines[example["line"] - 1].expandtabs(4).strip(), first, "%s: %s" % (name, example["file"]))
                self.assertLessEqual(example["code"].count("\n") + 1, bld.MAX_LINES)
        for name, source in document["sources"].items():
            declared = import_examples.SOURCES[name]
            self.assertEqual((source["repository"], source["license"], source["copyright"]), (declared["repo"], declared["license"], declared["holder"]))
            self.assertEqual(source["commit"], import_examples.read_pin(name)[0])
            self.assertIn(source["license"], ("MIT", "CC0-1.0", "Apache-2.0"))


class NotesTest(unittest.TestCase):
    PAGE = (
        "---\ntitle: llThing\n---\n\nimport LSLFunction from '@components/LSLFunction.astro';\n\n<LSLFunction name=\"llThing\" />\n\n"
        "{/* DO NOT EDIT ABOVE THIS LINE */}\n\nimport WikiAttribution from '@components/WikiAttribution.astro';\n\n"
        "It does a thing, see [the other](/script/x/) one.\n\n### A usage\n\n```lsl\ndefault { }\n```\n\n"
        "## Caveats\n\n- **Never** above 10.\n- Like this:\n\n```lsl\nllThing(1);\n```\n\nBut mind the rest.\n\n"
        "```php\n<?php ?>\n```\n\n## Examples\n\n```lsl\nllThing(2);\n```\n\n## See Also\n\n- [llOther](/x/)\n\n<WikiAttribution page=\"LlThing\" />\n"
    )

    def test_prose_stays_code_goes(self):
        self.assertEqual(bld.page_sections(self.PAGE), [
            {"heading": "Details", "text": "It does a thing, see the other one."},
            {"heading": "Caveats", "text": "- Never above 10.\n\nBut mind the rest.\n\n" + bld.LEFT_OUT},
        ])

    def test_an_empty_template_says_nothing(self):
        page = ("---\ntitle: x\n---\n<SLuaFunction name=\"llThing\" />\n\n{/* DO NOT EDIT ABOVE THIS LINE */}\n\n## Examples\n\n"
                "Add example usage here showing SLua/Luau syntax.\n\n## Notes\n\nAdd additional notes, caveats, or tips.\n\n## See Also\n\n- x\n")
        self.assertEqual(bld.page_sections(page), [])

    def test_the_slua_page_is_read_first_then_the_lsl_one(self):
        reference = {"functions": {"ll.Thing": {"lsl": "llThing"}, "ll.Bare": {"lsl": "llBare"}, "llcompat.Thing": {"lsl": "llThing"}}, "events": {"listen": {}}}
        with tempfile.TemporaryDirectory() as tmp:
            base = pathlib.Path(tmp) / bld.PAGES
            for folder in ("lua-reference/functions", "lsl-reference/functions", "lsl-reference/events"):
                (base / folder).mkdir(parents=True)
            (base / "lsl-reference/functions/llthing.mdx").write_text(self.PAGE, encoding="utf-8")
            (base / "lsl-reference/functions/llbare.mdx").write_text("---\ntitle: x\n---\n## See Also\n\n- y\n", encoding="utf-8")
            (base / "lsl-reference/events/listen.mdx").write_text("---\ntitle: listen\n---\nHeard on a channel.\n", encoding="utf-8")
            notes = bld.reference_notes(tmp, reference)
            self.assertEqual(sorted(notes), ["listen", "llThing"])
            self.assertEqual((notes["llThing"]["language"], notes["llThing"]["license"]), ("LSL", "CC BY-SA 3.0"))
            self.assertEqual((notes["listen"]["language"], notes["listen"]["license"]), ("LSL", "CC BY 4.0"))
            self.assertEqual(notes["llThing"]["page"], bld.PAGES + "/lsl-reference/functions/llthing.mdx")
            (base / "lua-reference/functions/llthing.mdx").write_text("---\ntitle: x\n---\n## Notes\n\nIn SLua it counts from 1.\n", encoding="utf-8")
            notes = bld.reference_notes(tmp, reference)
            self.assertEqual((notes["llThing"]["language"], notes["llThing"]["sections"]),
                             ("SLua", [{"heading": "Notes", "text": "In SLua it counts from 1."}]))

    def test_the_committed_notes(self):
        document = json.loads(bld.NOTES.read_text(encoding="utf-8"))
        self.assertEqual(document["format"], 1)
        self.assertEqual(document["source"]["repository"], "secondlife/create")
        self.assertEqual(document["source"]["commit"], import_examples.read_pin("learn-lua")[0], "the notes and the guide are read at the same commit")
        self.assertGreater(len(document["notes"]), 300)
        for name, entry in document["notes"].items():
            self.assertIn(entry["language"], ("SLua", "LSL"), name)
            self.assertIn(entry["license"], ("CC BY-SA 3.0", "CC BY 4.0"), name)
            self.assertTrue(entry["sections"], name)
            for section in entry["sections"]:
                self.assertTrue(section["heading"] and section["text"].strip(), name)
                self.assertNotIn("```", section["text"], name)
                self.assertNotIn("WikiAttribution", section["text"], name)

    def test_render_is_one_entry_per_line_and_reads_back(self):
        document = {"format": 1, "source": {"b": 1, "a": "é"}, "notes": {"z": {"k": [1]}, "a": {"k": "x\ny"}}}
        text = bld.render(document)
        self.assertEqual(json.loads(text), document)
        self.assertEqual(text.split("\n")[4:6], ['"a":{"k":"x\\ny"},', '"z":{"k":[1]}'])
        self.assertIn("é", text)


if __name__ == "__main__":
    unittest.main()
