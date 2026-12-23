"""The release: the ChangeLog entry of the version, the notes and the package files made from it."""

import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
from sluaint import __version__  # noqa: E402

SH = shutil.which("sh")
PLATFORMS = ("linux64", "linux-arm64", "macos-arm64", "macos-x64", "win64")


class ChangeLogTest(unittest.TestCase):
    def test_the_version_has_its_entry_on_top(self):
        first = (ROOT / "ChangeLog").read_text(encoding="utf-8").splitlines()[0]
        self.assertRegex(first, r"^%s: \d{4}-\d{2}-\d{2}$" % __version__.replace(".", r"\."))

    def test_entries_are_tab_indented_items(self):
        for line in (ROOT / "ChangeLog").read_text(encoding="utf-8").splitlines():
            self.assertRegex(line, r"^(\d+\.\d+\.\d+: \d{4}-\d{2}-\d{2}|\t- \S.*|\t  \S.*|)$")

    def test_the_release_workflow_builds_what_the_launcher_asks_for(self):
        workflow = (ROOT / ".github" / "workflows" / "release.yml").read_text(encoding="utf-8")
        packaging = (ROOT / ".github" / "packaging.sh").read_text(encoding="utf-8")
        launcher = (ROOT / "sluaint" / "launcher.py").read_text(encoding="utf-8")
        for platform in PLATFORMS:
            self.assertIn("suffix: %s\n" % platform, workflow)
            self.assertIn('"%s"' % platform, launcher)
            self.assertIn("sum %s)" % platform, packaging)


@unittest.skipUnless(SH, "no sh on this machine")
class ScriptsTest(unittest.TestCase):
    def test_release_notes(self):
        done = subprocess.run([SH, ".github/release-notes.sh", __version__], cwd=str(ROOT), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.assertEqual(done.returncode, 0, done.stderr.decode())
        notes = done.stdout.decode("utf-8")
        self.assertTrue(notes.startswith("## sluaint %s\n\n- " % __version__))
        self.assertIn("\n### Downloads\n", notes)
        self.assertNotIn("\t", notes)
        missing = subprocess.run([SH, ".github/release-notes.sh", "99.0.0"], cwd=str(ROOT), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.assertEqual(missing.returncode, 3)

    def test_formula_and_manifest(self):
        with tempfile.TemporaryDirectory() as tmp:
            sums = pathlib.Path(tmp) / "SHA256SUMS.txt"
            lines = ["%s  sluaint_v1.2.3_%s.zip" % (("%x" % (index + 1)) * 64, platform) for index, platform in enumerate(PLATFORMS)]
            sums.write_text("\n".join(lines) + "\n", encoding="utf-8")
            # forward slashes: on Windows the script runs in the sh of Git
            arguments = [SH, ".github/packaging.sh", "v1.2.3", sums.as_posix(), pathlib.Path(tmp).as_posix()]
            done = subprocess.run(arguments, cwd=str(ROOT), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            self.assertEqual(done.returncode, 0, done.stderr.decode())
            formula = (pathlib.Path(tmp) / "sluaint-llm.rb").read_text(encoding="utf-8")
            self.assertIn('version "1.2.3"', formula)
            self.assertIn("/releases/download/v1.2.3/sluaint_v1.2.3_macos-arm64.zip", formula)
            self.assertIn('sha256 "%s"' % ("3" * 64), formula)
            self.assertEqual(formula.count("sha256 "), 4)
            manifest = json.loads((pathlib.Path(tmp) / "sluaint-llm.json").read_text(encoding="utf-8"))
            self.assertEqual(manifest["version"], "1.2.3")
            self.assertEqual(manifest["architecture"]["64bit"]["hash"], "5" * 64)
            self.assertEqual(manifest["bin"], "sluaint.exe")
            self.assertIn("v$version/sluaint_v$version_win64.zip", manifest["autoupdate"]["architecture"]["64bit"]["url"])
            sums.write_text(lines[0] + "\n", encoding="utf-8")
            incomplete = subprocess.run(arguments, cwd=str(ROOT), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            self.assertEqual(incomplete.returncode, 3)


if __name__ == "__main__":
    unittest.main()
