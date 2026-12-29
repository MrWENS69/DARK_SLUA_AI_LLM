"""src/harness/: a copy of the SLua harness that the updates of the engine leave alone."""

import pathlib
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
import io

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import update_harness as harness  # noqa: E402


def original(name):
    """The file as secondlife/slua has it: the copy without what sluaint changed."""
    header = harness.HEADER % harness.FILES[name]
    text = (harness.KEPT / name).read_text(encoding="utf-8")
    assert text.startswith(header), "%s does not say where it comes from" % name
    text = text[len(header):]
    for only, old, new in harness.CHANGES:
        if only in (None, name):
            text = text.replace(new, old)
    return text


class HarnessTest(unittest.TestCase):
    def sources(self, change=""):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        for name, path in harness.FILES.items():
            target = pathlib.Path(tmp.name) / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes((original(name) + change).encode("utf-8"))
        return tmp.name

    def run_main(self, *argv):
        with redirect_stdout(io.StringIO()) as out:
            status = harness.main(list(argv))
        return status, out.getvalue()

    def test_the_copy_is_the_harness_in_a_namespace_of_its_own(self):
        for name in harness.FILES:
            self.assertEqual(harness.adapt(name, original(name)), (harness.KEPT / name).read_text(encoding="utf-8"), name)
            self.assertNotIn("Kept", original(name))
        self.assertEqual(self.run_main("--check", self.sources())[0], 0)

    def test_the_copy_says_whose_it_is(self):
        self.assertEqual(
            sorted(path.name for path in harness.KEPT.iterdir()), ["Harness.cpp", "Harness.h", "LICENSE.txt", "SOURCE.txt"]
        )
        self.assertRegex((harness.KEPT / "SOURCE.txt").read_text(encoding="utf-8"), r"(?m)^Commit: [0-9a-f]{40}$")
        self.assertIn("Copyright (c) 2025 Linden Lab", (harness.KEPT / "LICENSE.txt").read_text(encoding="utf-8"))
        for document in ("README.md", "NOTICE.md"):
            self.assertIn("src/harness/", (ROOT / document).read_text(encoding="utf-8"), document)

    def test_the_harness_of_the_pinned_sources_is_never_included(self):
        for path in sorted((ROOT / "src").rglob("*")):
            if path.suffix in (".cpp", ".h"):
                self.assertNotIn('#include "Luau/Harness.h"', path.read_text(encoding="utf-8"), str(path))

    def test_a_harness_that_moved_is_told_and_changes_nothing(self):
        before = {name: (harness.KEPT / name).read_bytes() for name in harness.FILES}
        self.assertEqual(self.run_main("--check", self.sources("// rewritten\n"))[0], 1)
        self.assertTrue(harness.differs(lambda path: None), "gone upstream")
        self.assertTrue(harness.differs(lambda path: "another file altogether"))
        self.assertEqual(before, {name: (harness.KEPT / name).read_bytes() for name in harness.FILES})

    def test_a_file_that_cannot_be_adapted_is_refused(self):
        with self.assertRaises(ValueError):
            harness.adapt("Harness.cpp", "namespace elsewhere {}\n")

    def test_no_fact_of_the_engine_is_about_the_harness(self):
        facts = (ROOT / "engine" / "FACTS.json").read_text(encoding="utf-8")
        for path in harness.FILES.values():
            self.assertNotIn(path, facts, "the copy does not move by itself: such a fact would only stop an update")


if __name__ == "__main__":
    unittest.main()
