"""The slua-dev skill: its templates pass sluaint --strict, its code table is the binary's."""

import os
import pathlib
import re
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
SKILL = ROOT / "skills" / "slua-dev"
sys.path.insert(0, str(ROOT / "tools"))
import gen_error_codes  # noqa: E402

BINARY = gen_error_codes.find_sluaint(None)


class FilesTest(unittest.TestCase):
    def test_front_matter(self):
        text = (SKILL / "SKILL.md").read_text(encoding="utf-8")
        match = re.match(r"---\nname: slua-dev\ndescription: (.+)\n---\n", text)
        self.assertIsNotNone(match)
        self.assertLess(len(match.group(1)), 1024)

    def test_files_the_skill_names_exist(self):
        text = (SKILL / "SKILL.md").read_text(encoding="utf-8")
        for name in set(re.findall(r"`((?:references|templates)/[\w./-]*)`", text)):
            self.assertTrue((SKILL / name).exists(), name)
        templates = sorted(path.stem for path in (SKILL / "templates").glob("*.luau"))
        self.assertEqual(templates, ["door", "http_client", "http_server", "hud_attachment", "link_core", "link_menu", "linkset_storage",
                                     "menu", "notecard_config"])

    def test_codes_named_in_the_skill_exist(self):
        codes = set(re.findall(r"^\| `([EW]\d{4})` \|", (SKILL / "references" / "error-codes.md").read_text(encoding="utf-8"), re.M))
        self.assertGreater(len(codes), 40)
        for document in (SKILL / "SKILL.md", SKILL / "references" / "slua-for-ai.md", ROOT / "README.md"):
            named = set(re.findall(r"\b([EW]\d{4})\b", document.read_text(encoding="utf-8")))
            self.assertEqual(sorted(named - codes), [], document.name)


class BinaryTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if BINARY is None:
            if os.environ.get("SLUAINT_REQUIRED"):
                raise AssertionError("no sluaint binary: build it, or set SLUAINT")
            raise unittest.SkipTest("no sluaint binary: build it, or set SLUAINT")

    def test_templates_are_clean_under_strict(self):
        done = subprocess.run(
            [BINARY, "--strict", "skills/slua-dev/templates"], cwd=str(ROOT), stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=300
        )
        out = done.stdout.decode("utf-8")
        self.assertEqual(done.returncode, 0, out)
        self.assertRegex(out, r"^\d+ file\(s\), 0 error\(s\), 0 warning\(s\)\n$")

    def test_every_block_of_the_references_is_clean_under_strict(self):
        """patterns.md and testing.md promise that their SLua passes the checker: each block is linted."""
        for name, at_least in (("patterns.md", 12), ("testing.md", 1)):
            text = (SKILL / "references" / name).read_text(encoding="utf-8")
            blocks = re.findall(r"^```luau\n(.*?)^```", text, re.S | re.M)
            self.assertGreaterEqual(len(blocks), at_least, name)
            for block in blocks:
                if block.startswith("test.case("):
                    self.check_test_block(name, block)
                    continue
                self.assertTrue(block.startswith("--!strict\n"), "%s: a block without --!strict:\n%s" % (name, block[:120]))
                with tempfile.TemporaryDirectory() as tmp:
                    script = pathlib.Path(tmp) / "block.luau"
                    script.write_bytes(block.encode("utf-8"))
                    done = subprocess.run([BINARY, "--strict", str(script)], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
                self.assertEqual(done.returncode, 0, "%s:\n%s\n%s" % (name, block, done.stdout.decode("utf-8")))

    def check_test_block(self, name, block):
        """A block that is a test is run for real, next to the templates it loads, and must pass."""
        with tempfile.TemporaryDirectory() as tmp:
            for template in (SKILL / "templates").glob("*.luau"):
                (pathlib.Path(tmp) / template.name).write_bytes(template.read_bytes())
            (pathlib.Path(tmp) / "block.test.luau").write_bytes(block.encode("utf-8"))
            for arguments in (["--strict", "block.test.luau"], ["--test", "block.test.luau"]):
                done = subprocess.run([BINARY] + arguments, cwd=tmp, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
                self.assertEqual(done.returncode, 0, "%s, %s:\n%s\n%s" % (name, arguments[0], block, done.stdout.decode("utf-8")))

    def test_the_runtime_errors_quoted_are_the_ones_of_the_facts(self):
        """testing.md quotes what the runtime says: the same texts engine/FACTS.json checks against the sources."""
        facts = (ROOT / "engine" / "FACTS.json").read_text(encoding="utf-8")
        text = (SKILL / "references" / "testing.md").read_text(encoding="utf-8")
        for message in ("passed 0 when a 1-based index was expected", "is not a supported event name",
                        "Event handler defined with ':' syntax; use '.' instead", "DetectedEvent is no longer valid"):
            self.assertIn("`%s`" % message, text)
            self.assertIn(message, facts)

    def test_templates_ask_for_strict_type_checking(self):
        for template in sorted((SKILL / "templates").glob("*.luau")):
            self.assertTrue(template.read_text(encoding="utf-8").startswith("--!strict\n"), template.name)

    def test_the_example_of_the_readme_is_what_sluaint_prints(self):
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        shown = re.search(r"```\n\$ sluaint door\.luau\n(.*?)```", readme, re.S).group(1)
        done = subprocess.run(
            [BINARY, "door.luau"], cwd=str(ROOT / "tests" / "fixtures" / "readme"), stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60
        )
        self.assertEqual(done.stdout.decode("utf-8"), shown)
        script = (ROOT / "tests" / "fixtures" / "readme" / "door.luau").read_text(encoding="utf-8")
        self.assertIn("```luau\n%s```\n" % script, readme, "the script the report is about is shown above it")

    def test_the_readme_names_every_option_and_every_code(self):
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        usage = subprocess.run([BINARY, "--help"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60).stdout.decode("utf-8")
        options = set(re.findall(r"^  (?:-\w, )?(--[a-z-]+)", usage, re.M)) | {"--doc", "--test", "--run"}
        self.assertGreater(len(options), 12)
        for option in sorted(options):
            self.assertRegex(readme, r"(?m)^(  |sluaint ).*%s\b" % option, "the reference of the README lacks %s" % option)
        listed = subprocess.run([BINARY, "--codes", "--json"], stdout=subprocess.PIPE, timeout=60).stdout.decode("utf-8")
        for code in re.findall(r'"code": "(E\d{4}|W4\d{3})"', listed):
            self.assertIn("| `%s` |" % code, readme, "the tables of the README lack %s" % code)

    def test_code_table_is_up_to_date(self):
        self.assertEqual(gen_error_codes.main(["--check", "--sluaint", BINARY]), 0, "run: python tools/gen_error_codes.py")

    def test_what_the_skill_tells_to_look_up_exists(self):
        """Every `sluaint --doc NAME` written in the skill and the README finds something."""
        names = set()
        for document in (SKILL / "SKILL.md", SKILL / "references" / "slua-for-ai.md", ROOT / "README.md"):
            # the names that follow, separated by single spaces
            for line in re.findall(r"sluaint --doc ((?:[^\s`(#]+ ?)+)", document.read_text(encoding="utf-8")):
                for word in line.split():
                    if word.startswith("-"):
                        break                      # an option ends the names: what follows describes it
                    if word not in ("NAME", "NAME..."):
                        names.add(word)
        self.assertGreater(len(names), 5)
        for name in sorted(names):
            done = subprocess.run([BINARY, "--doc", name], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
            self.assertEqual(done.returncode, 0, name)


if __name__ == "__main__":
    unittest.main()
