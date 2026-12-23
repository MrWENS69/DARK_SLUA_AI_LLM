"""The release: the ChangeLog entry of the version, the notes and the package files made from it."""

import hashlib
import json
import os
import pathlib
import re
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

    def test_a_build_follows_the_version_of_the_file(self):
        """The cache of a build directory only holds a version that was asked for."""
        cmake = (ROOT / "CMakeLists.txt").read_text(encoding="utf-8")
        self.assertIn('set(SLUAINT_VERSION "" CACHE STRING', cmake)
        self.assertIn('CMAKE_CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/sluaint/_version.py"', cmake)
        self.assertIn('"SLUAINT_VERSION=\\"${reported_version}\\""', cmake)

    def test_the_release_workflow_builds_what_the_launcher_asks_for(self):
        workflow = (ROOT / ".github" / "workflows" / "release.yml").read_text(encoding="utf-8")
        packaging = (ROOT / ".github" / "packaging.sh").read_text(encoding="utf-8")
        launcher = (ROOT / "sluaint" / "launcher.py").read_text(encoding="utf-8")
        for platform in PLATFORMS:
            self.assertEqual(workflow.count('{"suffix": "%s", ' % platform), 1)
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
            # a release is out before its macOS binaries: the manifest is there, the formula is not yet
            for ready in ([], ["macos-x64"]):
                for name in ("sluaint-llm.rb", "sluaint-llm.json"):
                    if (pathlib.Path(tmp) / name).exists():
                        (pathlib.Path(tmp) / name).unlink()
                sums.write_text("".join(line + "\n" for line in lines if "_macos-" not in line or any(part in line for part in ready)), encoding="utf-8")
                partial = subprocess.run(arguments, cwd=str(ROOT), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
                self.assertEqual(partial.returncode, 0, partial.stderr.decode())
                self.assertTrue((pathlib.Path(tmp) / "sluaint-llm.json").exists())
                self.assertFalse((pathlib.Path(tmp) / "sluaint-llm.rb").exists())
            sums.write_text(lines[0] + "\n", encoding="utf-8")
            incomplete = subprocess.run(arguments, cwd=str(ROOT), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            self.assertEqual(incomplete.returncode, 3)


@unittest.skipUnless(SH and shutil.which("git"), "no sh or no git on this machine")
class NextReleaseTest(unittest.TestCase):
    """.github/next-release.sh in a repository of its own: which commit of main gets which tag."""

    DATA = ("definitions/secondlife.d.luau", "definitions/secondlife_newsolver.d.luau", "definitions/slua_doc.json",
            "definitions/VERSION.txt", "engine/VERSION.txt")

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.repo = pathlib.Path(self.tmp.name)
        self.git("init", "--quiet", "--initial-branch", "main")
        for name in (".github/next-release.sh", ".github/release-notes.sh"):
            self.write(name, (ROOT / name).read_bytes().decode("utf-8"))
        for name in self.DATA:
            self.write(name, "first\n")
        self.write("definitions/slua_doc.json", '{\n"format": 1,\n"commit": "aaaa",\n"date": "2026-01-01",\n"functions": {}\n}\n')
        self.write("definitions/VERSION.txt", "Commit: %s\nDate: 2026-01-01\n" % ("a" * 40))
        self.write("engine/VERSION.txt", "Commit: %s\nDate: 2026-01-02\nLuau: 0.700\n" % ("b" * 40))
        self.write("sluaint/_version.py", '__version__ = "1.2.0"\n')
        self.write("ChangeLog", "1.1.0: 2026-01-01\n\t- older\n")
        self.commit("start")

    def git(self, *args):
        done = subprocess.run(
            ("git", "-c", "user.name=test", "-c", "user.email=test@example.org", "-c", "core.autocrlf=false", "-c", "commit.gpgsign=false",
             "-c", "tag.gpgsign=false") + args,
            cwd=str(self.repo), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.assertEqual(done.returncode, 0, done.stderr.decode())
        return done.stdout.decode()

    def write(self, name, text):
        path = self.repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(text.encode("utf-8"))

    def commit(self, message):
        self.git("add", "-A")
        self.git("commit", "--quiet", "-m", message)

    def decide(self):
        done = subprocess.run([SH, ".github/next-release.sh"], cwd=str(self.repo), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.assertEqual(done.returncode, 0, done.stderr.decode())
        lines = done.stdout.decode().split()
        return dict(line.split("=", 1) for line in lines), done.stderr.decode()

    def test_a_version_waits_for_its_changelog_entry_then_is_tagged(self):
        decision, why = self.decide()
        self.assertEqual(decision, {"release": "false"})
        self.assertIn("ChangeLog has no entry for 1.2.0", why)
        self.write("ChangeLog", "1.2.0: 2026-02-01\n\t- new\n\n1.1.0: 2026-01-01\n\t- older\n")
        self.commit("release 1.2.0")
        self.assertEqual(self.decide()[0], {"release": "true", "name": "v1.2.0", "kind": "version", "previous": ""})

    def test_a_sync_is_the_next_patch_version(self):
        self.write("ChangeLog", "1.2.0: 2026-02-01\n\t- new\n")
        self.commit("release 1.2.0")
        self.git("tag", "-a", "v1.2.0", "-m", "1.2.0")
        self.assertEqual(self.decide()[0], {"release": "false"})

        self.write("src/main.cpp", "// code alone is released by a release pull request\n")
        self.commit("a feature")
        decision, why = self.decide()
        self.assertEqual(decision, {"release": "false"})
        self.assertIn("the definitions and the engine are those of v1.2.0", why)

        # the commit and the date of the reference alone are no change
        self.write("definitions/slua_doc.json", '{\n"format": 1,\n"commit": "bbbb",\n"date": "2026-03-01",\n"functions": {}\n}\n')
        self.commit("same definitions, newer commit")
        self.assertEqual(self.decide()[0], {"release": "false"})

        self.write("definitions/slua_doc.json", '{\n"format": 1,\n"commit": "cccc",\n"date": "2026-03-02",\n"functions": {"ll.New":{}}\n}\n')
        self.write("definitions/VERSION.txt", "Commit: %s\nDate: 2026-03-02\n" % ("c" * 40))
        self.commit("definitions: sync")
        self.assertEqual(self.decide()[0], {"release": "true", "name": "v1.2.1", "kind": "sync", "previous": "v1.2.0"})
        notes = subprocess.run([SH, ".github/release-notes.sh", "--sync", "1.2.1", "v1.2.0"], cwd=str(self.repo), stdout=subprocess.PIPE)
        text = notes.stdout.decode("utf-8")
        self.assertTrue(text.startswith("## sluaint 1.2.1\n\nAutomatic release: Linden Lab changed SLua"), text)
        self.assertIn("at `cccccccccccc` (2026-03-02) **(moved)**;", text)
        self.assertIn("at `bbbbbbbbbbbb` (2026-01-02), Luau 0.700.", text)
        self.assertIn("everything merged since v1.2.0", text)
        self.assertIn("\n### Downloads\n", text)

        self.git("tag", "-a", "v1.2.1", "-m", "1.2.1")
        self.assertEqual(self.decide()[0], {"release": "false"})

        # a better generator writes another reference from the same commit: Linden Lab changed nothing, and the notes say so
        reference = (self.repo / "definitions" / "slua_doc.json").read_text(encoding="utf-8")
        self.write("definitions/slua_doc.json", reference.replace('"ll.New":{}', '"ll.New":{"mono-sleep": 0.2}'))
        self.commit("definitions: regenerated")
        self.assertEqual(self.decide()[0]["name"], "v1.2.2")
        notes = subprocess.run([SH, ".github/release-notes.sh", "--sync", "1.2.2", "v1.2.1"], cwd=str(self.repo), stdout=subprocess.PIPE)
        text = notes.stdout.decode("utf-8")
        self.assertNotIn("Linden Lab changed", text)
        self.assertIn("takes more from the same definitions", text)
        self.assertIn("at `cccccccccccc` (2026-03-02) **(regenerated from the same commit)**;", text)
        self.write("definitions/slua_doc.json", reference)
        self.commit("definitions: as before")
        self.write("engine/VERSION.txt", "Commit: %s\nDate: 2026-03-03\nLuau: 0.760\n" % ("d" * 40))
        self.commit("engine: move")
        self.assertEqual(self.decide()[0], {"release": "true", "name": "v1.2.2", "kind": "sync", "previous": "v1.2.1"})

        # a release pull request takes over from the automatic ones
        self.write("sluaint/_version.py", '__version__ = "1.3.0"\n')
        self.write("ChangeLog", "1.3.0: 2026-04-01\n\t- newer\n\n1.2.0: 2026-02-01\n\t- new\n")
        self.commit("release 1.3.0")
        self.assertEqual(self.decide()[0], {"release": "true", "name": "v1.3.0", "kind": "version", "previous": "v1.2.1"})

    def test_a_number_taken_by_an_automatic_release_is_said(self):
        def decide():
            done = subprocess.run([SH, ".github/next-release.sh"], cwd=str(self.repo), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            return done.returncode, done.stdout.decode("utf-8"), done.stderr.decode("utf-8")
        self.write("sluaint/_version.py", '__version__ = "1.2.0"\n')
        self.write("ChangeLog", "1.2.0: 2026-01-10\n\t- first\n")
        self.commit("release 1.2.0")
        self.git("tag", "-a", "v1.2.0", "-m", "1.2.0")
        self.write("definitions/slua_doc.json", '{\n"format": 1,\n"commit": "cccc",\n"date": "2026-03-02",\n"functions": {"ll.New":{}}\n}\n')
        self.commit("definitions: sync")
        self.git("tag", "-a", "v1.2.1", "-m", "1.2.1")
        self.assertEqual(decide()[0], 0)
        # a release pull request opened before that sync took the same number
        self.write("sluaint/_version.py", '__version__ = "1.2.1"\n')
        self.write("ChangeLog", "1.2.1: 2026-03-03\n\t- a feature\n\n1.2.0: 2026-01-10\n\t- first\n")
        self.commit("release 1.2.1")
        code, out, err = decide()
        self.assertEqual((code, out), (1, ""))
        self.assertIn("v1.2.1 was already taken by an automatic release: give this one the number after v1.2.1", err)
        self.write("sluaint/_version.py", '__version__ = "1.2.2"\n')
        self.write("ChangeLog", "1.2.2: 2026-03-03\n\t- a feature\n\n1.2.0: 2026-01-10\n\t- first\n")
        self.commit("release 1.2.2")
        self.assertIn("name=v1.2.2\nkind=version\n", decide()[1])

    def test_the_workflow_runs_for_what_the_script_looks_at(self):
        workflow = (ROOT / ".github" / "workflows" / "release.yml").read_text(encoding="utf-8")
        for path in ("sluaint/_version.py", "ChangeLog", "definitions/**", "engine/VERSION.txt"):
            self.assertIn("      - %s\n" % path, workflow)
        self.assertIn("sh .github/next-release.sh", workflow)
        self.assertIn('release-notes.sh --sync "${TAG#v}" "$PREVIOUS"', workflow)


@unittest.skipUnless(shutil.which("sh") and os.name != "nt", "needs sh, and a PATH that takes a script named gh")
class AttachMacosTest(unittest.TestCase):
    """.github/attach-macos.sh: each macOS binary joins the release when it is ready, the formula when both are."""

    # keeps the files of the release in $STORE, as GitHub does
    GH = r"""#!/bin/sh
echo "$*" >> "$STORE/log"
case "$1 $2" in
  "release download") while [ "$1" != --dir ]; do shift; done; cp "$STORE/files/SHA256SUMS.txt" "$2/" ;;
  "release upload") shift 3; for file in "$@"; do case "$file" in --*) ;; *) cp "$file" "$STORE/files/" ;; esac; done ;;
  "release view") cat "$STORE/notes" ;;
  "release edit") cp "$5" "$STORE/notes" ;;
esac
"""
    WAITING = "The macOS binaries are on their way."
    OTHERS = "".join("%s  sluaint_v1.2.3_%s.zip\n" % (character * 64, platform)
                     for character, platform in (("a", "linux64"), ("b", "linux-arm64"), ("c", "win64")))

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.store = pathlib.Path(tmp.name)
        (self.store / "files").mkdir()
        (self.store / "dist").mkdir()
        (self.store / "files" / "SHA256SUMS.txt").write_text(self.OTHERS, encoding="utf-8")
        (self.store / "notes").write_text("## Notes\n\n%s\n\nmore\n" % self.WAITING, encoding="utf-8")
        gh = self.store / "gh"
        gh.write_bytes(self.GH.encode("utf-8"))
        gh.chmod(0o755)
        self.env = dict(os.environ, PATH=tmp.name + os.pathsep + os.environ["PATH"], STORE=tmp.name, WAITING=self.WAITING, GH_TOKEN="t", GH_REPO="o/n")

    def attach(self, *ready):
        for path in (self.store / "dist").iterdir():
            path.unlink()
        for suffix in ready:
            (self.store / "dist" / ("sluaint_v1.2.3_%s.zip" % suffix)).write_bytes(suffix.encode())
        done = subprocess.run(["sh", str(ROOT / ".github" / "attach-macos.sh"), "v1.2.3", str(self.store / "dist")],
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=self.env)
        self.assertEqual(done.returncode, 0, done.stdout.decode())
        return sorted(path.name for path in (self.store / "files").iterdir())

    def sums(self):
        lines = (self.store / "files" / "SHA256SUMS.txt").read_text(encoding="utf-8").splitlines()
        self.assertEqual(len(lines), len(set(line.split()[1] for line in lines)), "one line for each archive")
        return dict(reversed(line.split()) for line in lines)

    def test_nothing_is_ready(self):
        self.assertEqual(self.attach(), ["SHA256SUMS.txt"])
        self.assertFalse((self.store / "log").exists(), "the release is not touched")

    def test_one_then_the_other(self):
        self.assertEqual(self.attach("macos-x64"), ["SHA256SUMS.txt", "sluaint_v1.2.3_macos-x64.zip"])
        self.assertEqual(len(self.sums()), 4)
        self.assertIn(self.WAITING, (self.store / "notes").read_text(encoding="utf-8"))
        # the next attempt has both: the first one is the same file again
        files = self.attach("macos-arm64", "macos-x64")
        self.assertEqual(files, ["SHA256SUMS.txt", "sluaint-llm.rb", "sluaint_v1.2.3_macos-arm64.zip", "sluaint_v1.2.3_macos-x64.zip"])
        sums = self.sums()
        self.assertEqual(sorted(sums), sorted("sluaint_v1.2.3_%s.zip" % platform for platform in PLATFORMS))
        self.assertEqual(sums["sluaint_v1.2.3_macos-arm64.zip"], hashlib.sha256(b"macos-arm64").hexdigest())
        self.assertIn(sums["sluaint_v1.2.3_macos-x64.zip"], (self.store / "files" / "sluaint-llm.rb").read_text(encoding="utf-8"))
        self.assertEqual((self.store / "notes").read_text(encoding="utf-8"), "## Notes\n\n\nmore\n")

    def test_what_a_file_refers_to_is_there_before_it(self):
        self.attach("macos-arm64", "macos-x64")
        uploads = [line for line in (self.store / "log").read_text(encoding="utf-8").splitlines() if line.startswith("release upload")]
        self.assertEqual([re.search(r"(_macos-\w+\.zip|SHA256SUMS\.txt|sluaint-llm\.rb)", line).group(1) for line in uploads],
                         ["_macos-arm64.zip", "_macos-x64.zip", "SHA256SUMS.txt", "sluaint-llm.rb"])

    def test_the_release_does_not_wait_for_macos(self):
        workflow = (ROOT / ".github" / "workflows" / "release.yml").read_text(encoding="utf-8")
        publish = workflow[workflow.index("\n  publish:\n"):workflow.index("\n  publish-macos:\n")]
        self.assertIn("needs: [tag, build]\n", publish)
        self.assertNotIn("build-macos", publish)
        self.assertIn('"$WAITING" >> release-notes.md', publish)
        self.assertIn("needs: [tag, publish, build-macos]\n", workflow)
        self.assertNotIn("\nconcurrency:", workflow, "a release that waits for macOS must not hold the next one up")

    def test_a_tagged_version_can_come_out_later_with_the_scripts_of_today(self):
        workflow = (ROOT / ".github" / "workflows" / "release.yml").read_text(encoding="utf-8")
        self.assertIn("AGAIN: ${{ inputs.tag }}\n", workflow)
        self.assertNotIn("${{ inputs.tag }}\"", workflow, "what a person typed goes through the environment, never into a script")
        publish = workflow[workflow.index("\n  publish:\n"):]
        self.assertNotIn("ref: ${{ needs.tag.outputs.name }}", publish, "the scripts are the ones of the workflow, not of the tag")


@unittest.skipUnless(shutil.which("sh") and os.name != "nt", "needs sh and sort -V")
class LatestReleaseTest(unittest.TestCase):
    """.github/is-latest.sh: a release that comes out late does not take the place of a newer one."""

    def latest(self, tag, *published):
        done = subprocess.run(["sh", str(ROOT / ".github" / "is-latest.sh"), tag], input="".join(name + "\n" for name in published).encode(),
                              stdout=subprocess.PIPE, check=True)
        return done.stdout.decode().strip()

    def test_versions_are_compared_not_dates(self):
        self.assertEqual(self.latest("v0.1.0"), "true")
        self.assertEqual(self.latest("v0.3.0", "v0.2.0", "v0.1.1"), "true")
        self.assertEqual(self.latest("v0.2.0", "v0.3.0", "v0.1.1"), "false")
        self.assertEqual(self.latest("v0.10.0", "v0.9.0"), "true")
        self.assertEqual(self.latest("v0.2.10", "v0.2.9", "not-a-version"), "true")
        self.assertEqual(self.latest("v0.2.0", "v0.2.0"), "true", "the same release published again")

    def test_the_release_workflow_asks(self):
        workflow = (ROOT / ".github" / "workflows" / "release.yml").read_text(encoding="utf-8")
        self.assertIn('sh .github/is-latest.sh "$TAG" < published.txt', workflow)
        self.assertIn("make_latest: ${{ steps.latest.outputs.latest }}", workflow)


@unittest.skipUnless(shutil.which("sh") and os.name != "nt", "needs sh, and a PATH that takes a script named gh")
class RetryReleaseTest(unittest.TestCase):
    """.github/retry-release.sh: a release that found no machine starts again, a real failure does not."""

    GH = r"""#!/bin/sh
echo "$*" >> "$GH_ANSWERS/log"
case "$*" in
  *" -X POST "*|"api -X POST "*) ;;
  *"/release.yml/runs?"*) cat "$GH_ANSWERS/runs" ;;
  *"/jobs?"*) run=$(echo "$2" | sed 's|.*/runs/||; s|/.*||'); cat "$GH_ANSWERS/jobs-$run" ;;
  *"/annotations "*) job=$(echo "$2" | sed 's|.*/check-runs/||; s|/.*||'); cat "$GH_ANSWERS/why-$job" ;;
esac
"""
    NO_MACHINE = "The job was not acquired by Runner of type hosted even after multiple attempts\n"

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.answers = pathlib.Path(tmp.name)
        gh = self.answers / "gh"
        gh.write_bytes(self.GH.encode("utf-8"))
        gh.chmod(0o755)
        self.env = dict(os.environ, PATH=tmp.name + os.pathsep + os.environ["PATH"], GH_ANSWERS=tmp.name, GH_REPO="owner/name",
                        GH_TOKEN="t", SINCE="2026-01-01")

    def answer(self, **files):
        for name, text in files.items():
            (self.answers / name.replace("_", "-")).write_text(text, encoding="utf-8")

    def retry(self):
        done = subprocess.run(["sh", str(ROOT / ".github" / "retry-release.sh")], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=self.env)
        started = [line for line in (self.answers / "log").read_text(encoding="utf-8").splitlines() if "POST" in line]
        return done.returncode, done.stdout.decode("utf-8"), started

    def test_nothing_stopped(self):
        self.answer(runs="")
        self.assertEqual(self.retry(), (0, "no release stopped since 2026-01-01\n", []))

    def test_a_build_without_a_machine_is_started_again(self):
        self.answer(runs="11 1\n", jobs_11="5 Build macos-arm64\n6 Build macos-x64\n", why_5=self.NO_MACHINE, why_6=self.NO_MACHINE)
        code, out, started = self.retry()
        self.assertEqual((code, out), (0, "release run 11 started again, attempt 2: Build macos-arm64, Build macos-x64\n"))
        self.assertEqual(started, ["api -X POST repos/owner/name/actions/runs/11/rerun-failed-jobs"])

    def test_a_real_failure_is_left_alone(self):
        self.answer(runs="11 1\n", jobs_11="5 Build macos-arm64\n6 Build win64\n", why_5=self.NO_MACHINE, why_6="Process completed with exit code 1.\n")
        code, out, started = self.retry()
        self.assertEqual((code, started), (0, []))
        self.assertIn("::warning::release run 11 failed, and not for lack of a machine: Build win64\n", out)

    def test_a_run_somebody_cancelled_is_not_asked_for(self):
        script = (ROOT / ".github" / "retry-release.sh").read_text(encoding="utf-8")
        self.assertIn("""--jq '.workflow_runs[] | select(.conclusion == "failure") | """, script)

    def test_it_gives_up_before_github_does(self):
        self.answer(runs="11 45\n", jobs_11="5 Build macos-arm64\n", why_5=self.NO_MACHINE)
        code, out, started = self.retry()
        self.assertEqual((code, started), (0, []))
        self.assertIn("::error::release run 11 found no machine in 45 attempts: Build macos-arm64", out)

    def test_each_stopped_release_is_looked_at(self):
        self.answer(runs="11 2\n12 1\n", jobs_11="5 Build macos-x64\n", why_5=self.NO_MACHINE, jobs_12="7 publish\n", why_7="refused\n")
        _, out, started = self.retry()
        self.assertEqual(len(started), 1)
        self.assertIn("release run 11 started again, attempt 3", out)
        self.assertIn("release run 12 failed", out)


if __name__ == "__main__":
    unittest.main()
