"""The YAML subset reader against the constructs the lsl-definitions files use."""

import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
import miniyaml  # noqa: E402


class MiniYamlTest(unittest.TestCase):
    def test_mapping_sequence_and_types(self):
        text = (
            "%YAML 1.2\n---\n# comment\n"
            "name: ll  # trailing comment\n"
            "count: 3\nratio: 0.5\nhex: 0x10\nflag: true\nnothing:\nquoted: '1'\n"
            "items:\n- a\n- b: 1\n  c: two\n-\n  d: 3\n"
        )
        self.assertEqual(
            miniyaml.load(text),
            {
                "name": "ll", "count": 3, "ratio": 0.5, "hex": 16, "flag": True, "nothing": None, "quoted": "1",
                "items": ["a", {"b": 1, "c": "two"}, {"d": 3}],
            },
        )

    def test_untyped_keeps_the_text(self):
        self.assertEqual(miniyaml.load("a: 0x10\nb: true\nc:\n", typed=False), {"a": "0x10", "b": "true", "c": ""})

    def test_plain_scalar_folds_over_lines(self):
        text = "tooltip: Returns the index\n  of the first match\n  (nil if not found).\nnext: 1\n"
        self.assertEqual(miniyaml.load(text), {"tooltip": "Returns the index of the first match (nil if not found).", "next": 1})

    def test_quoted_scalars(self):
        text = (
            "single: 'it''s'\n"
            'double: "a\\tb \\u00e9 \\x41 \\\\ \\" end"\n'
            'continued: "one\\\n  \\ two"\n'
            'folded: "first\n  second"\n'
            "'TRUE': 1\n"
        )
        self.assertEqual(
            miniyaml.load(text),
            {"single": "it's", "double": 'a\tb \u00e9 A \\ " end', "continued": "one two", "folded": "first second", "TRUE": 1},
        )

    def test_block_scalars(self):
        text = "literal: |\n  line one\n    indented\n  line three\nfolded: >-\n  one\n  two\n\n  three\nafter: x\n"
        self.assertEqual(
            miniyaml.load(text),
            {"literal": "line one\n  indented\nline three\n", "folded": "one two\nthree", "after": "x"},
        )

    def test_flow_sequences(self):
        text = "a: [one, 'two, three', \"four\"]\nb: []\nc: {}\nd:\n  [x,\n   y]\n"
        self.assertEqual(miniyaml.load(text), {"a": ["one", "two, three", "four"], "b": [], "c": {}, "d": ["x", "y"]})

    def test_sequence_at_the_indentation_of_its_key(self):
        self.assertEqual(miniyaml.load("key:\n- 1\n- 2\nother: 3\n"), {"key": [1, 2], "other": 3})

    def test_refuses_what_it_does_not_read(self):
        for text in ("a: &anchor 1\n", "a: *alias\n", "a: !tag 1\n", "a: {b: 1}\n", "a: 1\n---\nb: 2\n", "a: 1\na: 2\n", "\ta: 1\n"):
            with self.assertRaises(ValueError, msg=text):
                miniyaml.load(text)

    @unittest.skipUnless(os.environ.get("LSL_DEFINITIONS_DIR"), "set LSL_DEFINITIONS_DIR to a checkout of secondlife/lsl-definitions")
    def test_same_result_as_pyyaml_on_the_real_files(self):
        try:
            import yaml
        except ImportError:
            self.skipTest("PyYAML is not installed")
        root = os.environ["LSL_DEFINITIONS_DIR"]
        for name in ("lsl_definitions.yaml", os.path.join("generated", "slua_definitions.yaml")):
            with open(os.path.join(root, name), encoding="utf-8") as handle:
                text = handle.read()
            self.assertEqual(miniyaml.load(text), yaml.safe_load(text), name)


if __name__ == "__main__":
    unittest.main()
