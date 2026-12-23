"""The engine pin and the facts behind the rules."""

import hashlib
import io
import json
import os
import pathlib
import re
import sys
import tarfile
import tempfile
import unittest
from contextlib import redirect_stdout
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import update_engine as upd  # noqa: E402

OLD = "1" * 40
NEW = "2" * 40


def engine_sources():
    """The pinned SLua sources when they are at hand: SLUA_SOURCE_DIR, or where CMake put them."""
    for candidate in (os.environ.get("SLUA_SOURCE_DIR"), ROOT / "build" / "_deps" / "slua-src"):
        if candidate and (pathlib.Path(candidate) / "VM" / "src" / "llsl.cpp").is_file():
            return pathlib.Path(candidate)
    return None


def fake_archive(files, top="slua-" + NEW):
    blob = io.BytesIO()
    with tarfile.open(fileobj=blob, mode="w:gz") as tar:
        for name, text in files.items():
            data = text.encode("utf-8")
            info = tarfile.TarInfo("%s/%s" % (top, name))
            info.size = len(data)
            tar.addfile(info, io.BytesIO(data))
    return blob.getvalue()


class PinTest(unittest.TestCase):
    def test_committed_pin(self):
        pin = upd.read_pin()
        self.assertEqual(pin["Source"], "https://github.com/secondlife/slua")
        self.assertRegex(pin["Commit"], "^[0-9a-f]{40}$")
        self.assertRegex(pin["SHA256"], "^[0-9a-f]{64}$")
        self.assertRegex(pin["Date"], r"^\d{4}-\d{2}-\d{2}$")
        self.assertRegex(pin["Luau"], r"^\d+\.\d+")
        text = upd.render_pin(pin["Commit"], pin["Date"], pin["Luau"], pin["SHA256"])
        self.assertEqual(text, upd.VERSION_TXT.read_text(encoding="utf-8"))

    def test_luau_version_is_the_newest_upstream_merge(self):
        messages = ["Fix a typo", "Merge tag '0.751'\n\nmore", "Sync to upstream/release/751 (#3207)", "Merge tag '0.750'"]
        self.assertEqual(upd.luau_version(messages, "0.1"), "0.751")
        self.assertEqual(upd.luau_version(["nothing here"], "0.749"), "0.749")


class FactsTest(unittest.TestCase):
    def test_facts_are_well_formed_and_name_real_codes(self):
        facts = upd.load_facts()
        self.assertGreaterEqual(len(facts), 10)
        codes = set(re.findall(r'\{"([EW]\d{4})"', (ROOT / "src" / "diagnostics.cpp").read_text(encoding="utf-8")))
        for fact in facts:
            self.assertRegex(fact["id"], "^[a-z0-9-]+$")
            for user in fact["used-by"]:
                if re.fullmatch(r"[EW]\d{4}", user):
                    self.assertIn(user, codes, fact["id"])
                else:
                    path = user.split(":")[0]
                    self.assertTrue((ROOT / path).exists(), "%s: %s" % (fact["id"], path))

    def test_every_rule_about_the_runtime_has_its_fact(self):
        """The codes whose rule quotes the SLua sources are the ones FACTS.json covers."""
        covered = {user for fact in upd.load_facts() for user in fact["used-by"]}
        for code in ("E1104", "E1106", "E1107", "W4001", "W4002", "W4004"):
            self.assertIn(code, covered)

    def test_a_changed_fact_is_named(self):
        facts = [
            {"id": "kept", "used-by": ["E1104"], "statement": "s", "file": "a.cpp", "contains": ["int f(int x)", "return  x;"]},
            {"id": "changed", "used-by": ["E1106"], "statement": "it raises", "file": "a.cpp", "contains": ["raise(\"old text\")"]},
            {"id": "gone", "used-by": ["W4002"], "statement": "s", "file": "b.cpp", "contains": ["x"]},
        ]
        sources = {"a.cpp": "int f(int x)\n{\n    return x;\n}\nraise(\"new text\");\n"}
        failed = upd.check_facts(sources.get, facts)
        self.assertEqual([fact["id"] for fact, _why in failed], ["changed", "gone"])
        report = "\n".join(upd.report_facts(failed))
        self.assertIn("FACT CHANGED: changed (used by E1106)", report)
        self.assertIn('a.cpp no longer contains: raise("old text")', report)
        self.assertIn("the file b.cpp is gone", report)

    def test_archive_reader(self):
        fact = upd.load_facts()[0]
        read = upd.archive_reader(fake_archive({fact["file"]: "text of the file", "other.txt": "x"}))
        self.assertEqual(read(fact["file"]), "text of the file")
        self.assertIsNone(read("missing.cpp"))

    def test_facts_hold_for_the_pinned_sources(self):
        sources = engine_sources()
        if sources is None:
            if os.environ.get("SLUAINT_REQUIRED"):
                self.fail("no SLua sources: build with CMake, or set SLUA_SOURCE_DIR")
            self.skipTest("no SLua sources: build with CMake, or set SLUA_SOURCE_DIR")
        failed = upd.check_facts(upd.directory_reader(sources))
        self.assertEqual(upd.report_facts(failed), [], "a rule of sluaint relies on each of these: review it")


class CommandTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.pin = pathlib.Path(self.tmp.name) / "VERSION.txt"
        self.pin.write_text(upd.render_pin(OLD, "2026-01-01", "0.700", "a" * 64), encoding="utf-8")
        facts = upd.load_facts()
        self.sources = {}
        for fact in facts:
            self.sources[fact["file"]] = self.sources.get(fact["file"], "") + "\n".join(fact["contains"]) + "\n"
        patches = (
            mock.patch.object(upd, "VERSION_TXT", self.pin),
            mock.patch.object(upd, "read_history", lambda ref, old: (self.head, "2026-02-03", ["Merge tag '0.760'"], ["first", "second"])),
            mock.patch.object(upd, "fetch", lambda url, limit=None: fake_archive(self.sources)),
        )
        for patch in patches:
            patch.start()
            self.addCleanup(patch.stop)
        self.head = NEW

    def run_main(self, *argv):
        out = io.StringIO()
        with redirect_stdout(out):
            code = upd.main(list(argv))
        return code, out.getvalue()

    def test_move(self):
        summary = pathlib.Path(self.tmp.name) / "summary.json"
        code, out = self.run_main("--summary", str(summary))
        self.assertEqual(code, 0)
        self.assertIn("the pin moves from 111111111111 (Luau 0.700): 2 upstream commit(s)", out)
        self.assertIn("facts hold", out)
        pin = upd.read_pin()
        self.assertEqual((pin["Commit"], pin["Date"], pin["Luau"]), (NEW, "2026-02-03", "0.760"))
        self.assertEqual(pin["SHA256"], hashlib.sha256(fake_archive(self.sources)).hexdigest())
        data = json.loads(summary.read_text(encoding="utf-8"))
        self.assertEqual((data["moved"], data["old"], data["new"], data["luau"], data["commits"], data["facts_changed"]),
                         (True, OLD, NEW, "0.760", ["first", "second"], []))

    def test_check_writes_nothing(self):
        before = self.pin.read_text(encoding="utf-8")
        code, _out = self.run_main("--check")
        self.assertEqual(code, 1)
        self.assertEqual(self.pin.read_text(encoding="utf-8"), before)

    def test_up_to_date(self):
        self.head = OLD
        code, out = self.run_main()
        self.assertEqual(code, 0)
        self.assertIn("the pin is up to date", out)
        self.assertEqual(self.run_main("--check")[0], 0)

    def test_a_changed_fact_is_reported_and_the_pin_still_moves(self):
        first = upd.load_facts()[0]
        self.sources[first["file"]] = "rewritten upstream\n"
        summary = pathlib.Path(self.tmp.name) / "summary.json"
        code, out = self.run_main("--summary", str(summary))
        self.assertEqual(code, 0)
        self.assertIn("FACT CHANGED: " + first["id"], out)
        self.assertIn(first["id"], json.loads(summary.read_text(encoding="utf-8"))["facts_changed"])
        self.assertEqual(upd.read_pin()["Commit"], NEW)


if __name__ == "__main__":
    unittest.main()
