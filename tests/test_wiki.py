"""The pages of wiki/: they link to each other, say what the checker does, and their SLua passes it."""

import os
import pathlib
import re
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
WIKI = ROOT / "wiki"
sys.path.insert(0, str(ROOT / "tools"))
import gen_error_codes  # noqa: E402

BINARY = gen_error_codes.find_sluaint(None)
REQUIRED = bool(os.environ.get("SLUAINT_REQUIRED"))

# An LSL habit as it would be written in an SLua file, and a code sluaint reports on it.
# The page From-LSL-to-SLua names these codes: each claim is checked here.
HABITS = (
    ('llSay(0, "Hi")', "E1101"),
    ("local on = TRUE", "E1101"),
    ('print(ll.GetSubString("abc", 0, 2))', "E1104"),
    ("local items = { 1, 2 }\nfor i = 0, #items - 1 do\n    print(items[i])\nend", "W4005"),
    ("if ll.GetNumberOfPrims() then\n    print(1)\nend", "W4004"),
    ("if ll.GetOwner() then\n    print(1)\nend", "W4004"),
    ("if bit32.band(ll.GetAgentInfo(ll.GetOwner()), AGENT_FLYING) then\n    print(1)\nend", "W4004"),
    ("function touch_start(total)\n    print(total)\nend", "W4006"),
    ("function LLEvents.state_entry()\n    print(1)\nend", "E1106"),
    ('LLEvents:on("touch_start", function(total)\n    for i = 1, total do\n        print(i)\n    end\nend)', "W4007"),
    ('LLEvents:on("touch_start", function(events)\n    print(ll.DetectedKey(0))\nend)', "W3022"),
    ("for face = 1, ll.GetNumberOfSides() do\n    ll.SetAlpha(1, face)\nend", "W4009"),
    ("ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_COLOR, 0, vector(1, 0, 0) })", "W4008"),
    ("ll.SetTimerEvent(5.0)", "E1103"),
    ('ll.Listen(0, "", NULL_KEY, "")', "W4003"),
    ("local items = { 1, 2 }\nif ll.ListFindList(items, { 2 }) ~= -1 then\n    print(1)\nend", "W3022"),
    ("local a = 1\nif a != 2 then\n    print(a)\nend", "E1001"),
    ("// comment", "E1001"),
    ('local s = "a" + "b"\nprint(s)', "W2001"),
    ('ll.OwnerSay("x")', "W3022"),
    ('ll.HTTPRequest("https://example.org", { methd = "POST" }, "")', "W4002"),
    ("print(count)\ncount = 1", "E1105"),
    ("function LLEvents:touch_start(events)\n    print(events)\nend", "E1107"),
    ('LLEvents:on("touch_start", function(_events)\n    LLTimers:every(5, function() print(1) end)\nend)', "W4010"),
    ("_G.count = 1", "E1108"),
    ('LLEvents:on("link_message", function(_sender, num, text, id)\n    ll.MessageLinked(LINK_THIS, num, text, id)\nend)', "W4011"),
)


def pages():
    return sorted(path for path in WIKI.glob("*.md"))


def run(source, *options):
    with tempfile.TemporaryDirectory() as tmp:
        script = pathlib.Path(tmp) / "page.luau"
        script.write_bytes(source.encode("utf-8"))
        done = subprocess.run([BINARY] + list(options) + [str(script)], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        return done.returncode, done.stdout.decode("utf-8")


class PagesTest(unittest.TestCase):
    def test_names(self):
        names = [path.name for path in pages()]
        for needed in ("Home.md", "_Sidebar.md", "_Footer.md", "Installation.md", "Diagnostic-codes.md"):
            self.assertIn(needed, names)
        for name in names:
            self.assertRegex(name, r"^_?[A-Za-z0-9][A-Za-z0-9-]*\.md$")
        self.assertEqual([path.name for path in WIKI.iterdir() if path.suffix != ".md"], [], "the folder is the wiki: pages only")

    def test_links_between_pages_resolve(self):
        names = {path.stem for path in pages()}
        for path in pages():
            for target in re.findall(r"\]\(([^)\s]+)\)", path.read_text(encoding="utf-8")):
                if re.match(r"^[a-z][a-z0-9+.-]*:", target):
                    self.assertTrue(target.startswith("https://"), "%s: %s" % (path.name, target))
                    continue
                self.assertIn(target.split("#")[0], names, "%s links to a page that does not exist: %s" % (path.name, target))

    def test_every_page_is_in_the_sidebar_and_on_the_home_page(self):
        for index in ("_Sidebar.md", "Home.md"):
            text = (WIKI / index).read_text(encoding="utf-8")
            for path in pages():
                if not path.name.startswith("_") and path.name != "Home.md":
                    self.assertIn("](%s)" % path.stem, text, "%s does not link to %s" % (index, path.stem))

    def test_pages_are_plain(self):
        for path in pages():
            data = path.read_bytes()
            self.assertNotIn(b"\r", data, path.name)
            self.assertNotIn(b"\t", data, path.name)
            self.assertTrue(data.endswith(b"\n"), path.name)
            data.decode("utf-8")

    def test_the_workflow_publishes_the_folder(self):
        workflow = (ROOT / ".github" / "workflows" / "wiki.yml").read_text(encoding="utf-8")
        self.assertIn("      - wiki/**\n", workflow)
        self.assertIn("cp wiki/*.md published/", workflow)
        self.assertIn("\n  gollum:", workflow, "a page saved in the wiki must bring the pages of the repository back")
        self.assertIn("ref: ${{ github.event.repository.default_branch }}", workflow)
        # a sync merged by the workflow starts no workflow by itself: the one that merges starts this one
        self.assertIn("wiki.yml", (ROOT / ".github" / "sync-automerge.sh").read_text(encoding="utf-8"))

    def test_the_install_command_is_the_one_of_the_readme(self):
        command = "uvx --from git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM sluaint"
        self.assertIn(command, (ROOT / "README.md").read_text(encoding="utf-8"))
        for name in ("Installation.md", "AI-assistants.md"):
            self.assertIn(command, (WIKI / name).read_text(encoding="utf-8"), name)
        launcher = (ROOT / "sluaint" / "launcher.py").read_text(encoding="utf-8")
        for variable in re.findall(r"`(SLUAINT_[A-Z_]+)`", (WIKI / "Installation.md").read_text(encoding="utf-8")):
            self.assertIn(variable, launcher)


@unittest.skipUnless(BINARY or REQUIRED, "no sluaint binary: build it, or set SLUAINT")
class CheckerTest(unittest.TestCase):
    """What the pages say about the checker, asked to the checker."""

    def setUp(self):
        self.assertTrue(BINARY, "no sluaint binary: build it, or set SLUAINT")

    def test_the_slua_of_the_pages_passes_strict(self):
        count = 0
        for path in pages():
            if path.name == "Testing-scripts.md":
                continue                               # its blocks are tests: see the next test
            for block in re.findall(r"^```luau\n(.*?)^```", path.read_text(encoding="utf-8"), re.S | re.M):
                code, report = run(block, "--strict")
                self.assertEqual(code, 0, "%s:\n%s\n%s" % (path.name, block, report))
                count += 1
        self.assertGreater(count, 0)

    def test_the_test_of_the_page_passes_as_the_page_shows(self):
        """The first test of Testing-scripts is run for real, on the template it is about."""
        page = (WIKI / "Testing-scripts.md").read_text(encoding="utf-8")
        block = re.search(r"^```luau\n(.*?)^```", page, re.S | re.M).group(1)
        shown = re.search(r"^```\n\$ sluaint --test door\.test\.luau\n(.*?)^```", page, re.S | re.M).group(1)
        with tempfile.TemporaryDirectory() as tmp:
            (pathlib.Path(tmp) / "door.test.luau").write_bytes(block.encode("utf-8"))
            (pathlib.Path(tmp) / "door.luau").write_bytes((ROOT / "skills" / "slua-dev" / "templates" / "door.luau").read_bytes())
            done = subprocess.run([BINARY, "--test", "door.test.luau"], cwd=tmp, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            self.assertEqual(done.stdout.decode("utf-8"), shown)
            self.assertEqual(done.returncode, 0)
            checked = subprocess.run([BINARY, "--strict", "door.test.luau"], cwd=tmp, stdout=subprocess.PIPE)
            self.assertEqual(checked.returncode, 0, checked.stdout.decode("utf-8"))

    def test_the_codes_named_for_the_lsl_habits_are_the_ones_reported(self):
        page = (WIKI / "From-LSL-to-SLua.md").read_text(encoding="utf-8")
        for source, expected in HABITS:
            _code, report = run(source + "\n")
            self.assertIn("[%s]" % expected, report, "%s\n%s" % (source, report))
            self.assertIn("`%s`" % expected, page, expected)
        known = {code for _source, code in HABITS}
        named = set(re.findall(r"`([EW]\d{4})`", page))
        self.assertEqual(named - known, set(), "codes the page names that no habit above shows")

    def test_every_option_is_documented(self):
        done = subprocess.run([BINARY, "--help"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        options = set(re.findall(r"^  (?:-\w, )?(--[a-z-]+)", done.stdout.decode("utf-8"), re.M)) - {"--help"}
        self.assertGreater(len(options), 8)
        page = (WIKI / "Using-sluaint.md").read_text(encoding="utf-8")
        for option in sorted(options | {"--doc"}):
            self.assertIn("`%s" % option, page, "Using-sluaint.md does not document %s" % option)

    def test_the_version_report_has_the_shape_the_page_shows(self):
        done = subprocess.run([BINARY, "-V"], stdout=subprocess.PIPE)
        lines = done.stdout.decode("utf-8").splitlines()
        self.assertRegex(lines[1], r"^engine: secondlife/slua [0-9a-f]{40} \(Luau [\d.]+\)$")
        self.assertRegex(lines[2], r"^definitions: secondlife/lsl-definitions [0-9a-f]{40}$")
        page = (WIKI / "Staying-current.md").read_text(encoding="utf-8")
        self.assertIn("\nengine: secondlife/slua ", page)
        self.assertIn("\ndefinitions: secondlife/lsl-definitions ", page)

    def test_the_page_of_the_codes_is_current(self):
        self.assertEqual(gen_error_codes.main(["--check", "--sluaint", BINARY]), 0, "run: python tools/gen_error_codes.py")


if __name__ == "__main__":
    unittest.main()
