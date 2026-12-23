"""The third-party corpus: sluaint must say about each script exactly what its .expected file holds."""

import os
import pathlib
import subprocess
import sys
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import import_examples  # noqa: E402

BINARY = import_examples.find_sluaint(None)


class SourcesTest(unittest.TestCase):
    """What can be checked without the binary: the folders match what the importer declares."""

    def test_every_source_is_imported_as_declared(self):
        folders = sorted(path.name for path in import_examples.CORPUS.iterdir() if path.is_dir())
        self.assertEqual(folders, sorted(import_examples.SOURCES))
        for name, source in import_examples.SOURCES.items():
            folder = import_examples.CORPUS / name
            self.assertRegex(source["commit"], "^[0-9a-f]{40}$")
            self.assertIn(source["license"], ("MIT", "CC0-1.0", "Apache-2.0"), name)
            self.assertEqual((folder / "SOURCE.txt").read_text(encoding="utf-8"), import_examples.source_text(name, source))
            self.assertGreater(len((folder / "LICENSE").read_bytes()), 500, name)
            wanted = sorted(pathlib.PurePosixPath(path).name for path in source["files"])
            found = sorted(path.name for path in folder.iterdir() if path.suffix in import_examples.SCRIPT_SUFFIXES)
            self.assertEqual(found, wanted, name)
            for script in wanted:
                self.assertTrue((folder / (script + ".expected")).is_file(), script)

    def test_the_readme_and_the_notice_list_every_source(self):
        for document in (import_examples.CORPUS / "README.md", ROOT / "NOTICE.md"):
            text = document.read_text(encoding="utf-8")
            for name, source in import_examples.SOURCES.items():
                self.assertIn("`%s/`" % name, text, document.name)
                self.assertIn("https://github.com/" + source["repo"], text, document.name)

    def test_unsafe_paths_are_refused(self):
        source = dict(import_examples.SOURCES["nexiitext5"], files=["../outside.luau"])
        with self.assertRaises(ValueError):
            import_examples.read_source("nexiitext5", source, str(ROOT))


class ExpectedTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if BINARY is None:
            if os.environ.get("SLUAINT_REQUIRED"):
                raise AssertionError("no sluaint binary: build it, or set SLUAINT")
            raise unittest.SkipTest("no sluaint binary: build it, or set SLUAINT")

    def test_reports(self):
        scripts = import_examples.scripts()
        self.assertGreater(len(scripts), 20)
        for script in scripts:
            with self.subTest(script=script):
                expected = (ROOT / (script + ".expected")).read_bytes().decode("utf-8")
                actual = import_examples.report(BINARY, script).decode("utf-8")
                self.assertEqual(actual, expected, "run: python tools/import_examples.py --refresh-expected, and read the diff")

    def test_no_script_makes_sluaint_fail(self):
        done = subprocess.run([BINARY, "-q", "tests/corpus"], cwd=str(ROOT), stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=300)
        self.assertIn(done.returncode, (0, 1), done.stderr.decode("utf-8", "replace"))
        self.assertRegex(done.stdout.decode("utf-8"), r"^%d file\(s\), \d+ error\(s\), \d+ warning\(s\)" % len(import_examples.scripts()))


if __name__ == "__main__":
    unittest.main()
