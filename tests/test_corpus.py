"""The third-party corpus: sluaint must say about each script exactly what its .expected file holds."""

import hashlib
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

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
            commit, date = import_examples.read_pin(name)
            self.assertRegex(commit or "", "^[0-9a-f]{40}$", name)
            self.assertRegex(date or "", r"^\d{4}-\d{2}-\d{2}$", name)
            self.assertIn(source["license"], ("MIT", "CC0-1.0", "Apache-2.0"), name)
            self.assertEqual((folder / "SOURCE.txt").read_text(encoding="utf-8"), import_examples.source_text(name, source, commit, date))
            self.assertGreater(len((folder / "LICENSE").read_bytes()), 500, name)
            found = sorted(path.name for path in folder.iterdir() if path.suffix in import_examples.SCRIPT_SUFFIXES)
            wanted = []
            for path in source.get("files", []):
                base = pathlib.PurePosixPath(path)
                wanted.append(base.stem + source["suffix"] if source.get("suffix") else base.name)
            if source.get("blocks"):
                self.assertGreater(len(found), 20, name)
                for script in found:           # a block is named after its page and the hash of its text
                    digest = hashlib.sha256((folder / script).read_bytes()).hexdigest()[:8]
                    self.assertTrue(script.endswith("-%s.luau" % digest), script)
            else:
                self.assertEqual(found, sorted(wanted), name)
            for script in found:
                self.assertTrue((folder / (script + ".expected")).is_file(), script)

    def test_the_readme_and_the_notice_list_every_source(self):
        for document in (import_examples.CORPUS / "README.md", ROOT / "NOTICE.md"):
            text = document.read_text(encoding="utf-8")
            for name, source in import_examples.SOURCES.items():
                self.assertIn("`%s/`" % name, text, document.name)
                self.assertIn("https://github.com/" + source["repo"], text, document.name)

    def test_code_blocks(self):
        page = (
            "Text\n\n```luau\nlocal a = 1\n```\n\n```lsl\ninteger a = 1;\n```\n\n"
            "<Fragment slot=\"Lua\">\n  ```lua\n  if a then\n      print(a)\n  end\n  ```\n</Fragment>\n\n"
            "````luau\nprint(\"```\")\n````\n\n```luau\n\n```\n```\nno language\n```\n"
        )
        self.assertEqual(
            import_examples.code_blocks(page),
            ["local a = 1\n", "if a then\n    print(a)\nend\n", 'print("```")\n'],
        )

    def test_collect_names_files_blocks_and_candidates(self):
        with tempfile.TemporaryDirectory() as tmp:
            tree = pathlib.Path(tmp)
            (tree / "docs").mkdir()
            (tree / "docs" / "ONE.txt").write_bytes(b"print(1)\n")
            (tree / "docs" / "TWO.txt").write_bytes(b"print(2)\n")
            (tree / "docs" / "page.one.md").write_text("```luau\nprint(3)\n```\n", encoding="utf-8")
            source = {"files": ["docs/ONE.txt"], "suffix": ".luau", "candidates": "docs/*.txt", "blocks": ["docs/*.md"]}
            scripts, candidates = import_examples.collect("test", source, tree)
            digest = hashlib.sha256(b"print(3)\n").hexdigest()[:8]
            self.assertEqual(scripts, {"ONE.luau": b"print(1)\n", "page-%s.luau" % digest: b"print(3)\n"})
            self.assertEqual(candidates, ["docs/TWO.txt"])
            for bad in ("../outside.luau", "/etc/passwd", "a/../../b"):
                with self.assertRaises(ValueError):
                    import_examples.collect("test", {"files": [bad]}, tree)

    def test_a_source_without_a_pin_must_be_given_one(self):
        with mock.patch.object(import_examples, "read_pin", lambda name: (None, None)):
            with self.assertRaisesRegex(ValueError, "has no pin yet"):
                import_examples.import_source("nexiitext5", import_examples.SOURCES["nexiitext5"], None, None, False)

    def test_latest_moves_the_pin_only_when_a_script_changed(self):
        name = "read-notecard-sync"
        source = import_examples.SOURCES[name]
        with tempfile.TemporaryDirectory() as tmp:
            corpus = pathlib.Path(tmp) / "corpus"
            shutil.copytree(import_examples.CORPUS / name, corpus / name)
            upstream = pathlib.Path(tmp) / "upstream"
            upstream.mkdir()
            (upstream / "LICENSE").write_bytes(b"the license")
            (upstream / "read_notecard.lua").write_bytes((corpus / name / "read_notecard.lua").read_bytes())
            (upstream / "another.lua").write_bytes(b"print(1)\n")
            before = (corpus / name / "SOURCE.txt").read_bytes()
            head = ("f" * 40, "2030-01-02")
            with mock.patch.object(import_examples, "CORPUS", corpus), \
                    mock.patch.object(import_examples, "describe", lambda directory: head):
                line = import_examples.import_source(name, source, None, str(upstream), True)
                self.assertIn("unchanged at", line)
                self.assertIn("upstream files not in the corpus: another.lua", line)
                self.assertEqual((corpus / name / "SOURCE.txt").read_bytes(), before)

                (upstream / "read_notecard.lua").write_bytes(b"print(2)\n")
                (corpus / name / "gone.lua").write_bytes(b"print(3)\n")
                (corpus / name / "gone.lua.expected").write_bytes(b"report\n")
                line = import_examples.import_source(name, source, None, str(upstream), True)
                self.assertIn("1 script(s) from %s at ffffffffffff (was " % source["repo"], line)
                self.assertEqual(import_examples.read_pin(name), head)
                self.assertEqual((corpus / name / "read_notecard.lua").read_bytes(), b"print(2)\n")
                self.assertEqual((corpus / name / "LICENSE").read_bytes(), b"the license")
                self.assertFalse((corpus / name / "gone.lua").exists())
                self.assertFalse((corpus / name / "gone.lua.expected").exists())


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


class ThanksTest(unittest.TestCase):
    def test_every_source_is_thanked_and_has_its_notice(self):
        """What is taken from somebody is said: no source of scripts without its author in the README."""
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        thanks = readme[readme.index("\n## Special thanks\n"):readme.index("\n## License\n")]
        notice = (ROOT / "NOTICE.md").read_text(encoding="utf-8")
        sources = (ROOT / "wiki" / "Sources.md").read_text(encoding="utf-8")
        found = 0
        for source in sorted(import_examples.CORPUS.glob("*/SOURCE.txt")):
            url = re.search(r"(?m)^Source: (https://github\.com/\S+)$", source.read_text(encoding="utf-8")).group(1)
            self.assertIn("(%s)" % url, notice, source.parent.name)
            self.assertIn("(%s)" % url, thanks, source.parent.name)
            self.assertIn("(%s)" % url, sources, source.parent.name)
            found += 1
        self.assertGreater(found, 5)

    def test_the_c_library_of_the_linux_binaries_is_declared(self):
        notice = (ROOT / "NOTICE.md").read_text(encoding="utf-8")
        self.assertIn("GNU Lesser General Public License, version 2.1", " ".join(notice.replace("*", "").split()))
        self.assertIn("Version 2.1, February 1999", (ROOT / "licenses" / "LGPL-2.1.txt").read_text(encoding="utf-8"))
        workflow = (ROOT / ".github" / "workflows" / "release-platform.yml").read_text(encoding="utf-8")
        self.assertIn("cp licenses/LGPL-2.1.txt stage/", workflow)
        self.assertIn("sh .github/libraries.sh > stage/LIBRARIES.txt", workflow)


if __name__ == "__main__":
    unittest.main()
