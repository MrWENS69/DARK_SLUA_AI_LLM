"""The Python launcher: where it finds the binary, and what it refuses to install."""

import hashlib
import io
import os
import pathlib
import stat
import sys
import tempfile
import time
import unittest
import zipfile
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
from sluaint import __version__, launcher  # noqa: E402


def archive(name=None, content=b"binary"):
    blob = io.BytesIO()
    with zipfile.ZipFile(blob, "w") as zipped:
        zipped.writestr(name or launcher.BINARY, content)
        zipped.writestr("NOTICE.md", "notices")
    return blob.getvalue()


def release(tag="v1.2.3", blob=None, sums=None, suffix=None):
    """(release description, {url: bytes}) of a fake release for this platform."""
    suffix = suffix or launcher.platform_asset() or "linux64"
    blob = archive() if blob is None else blob
    name = "sluaint_%s_%s.zip" % (tag, suffix)
    if sums is None:
        sums = "%s  %s\n" % (hashlib.sha256(blob).hexdigest(), name)
    base = "https://example.invalid/%s/" % tag
    urls = {base + name: blob, base + "SHA256SUMS.txt": sums.encode("utf-8")}
    description = {
        "tag_name": tag,
        "assets": [{"name": os.path.basename(url), "browser_download_url": url} for url in urls],
    }
    return description, urls


class LauncherTestCase(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.logged = []
        for patch in (
            mock.patch.object(launcher, "cache_dir", lambda: os.path.join(self.tmp.name, "cache")),
            mock.patch.object(launcher, "log", self.logged.append),
            mock.patch.object(launcher, "local_binary", lambda: None),
            mock.patch.object(launcher, "platform_asset", lambda *a: "linux64"),
            mock.patch.dict(os.environ, {}, clear=False),
        ):
            patch.start()
            self.addCleanup(patch.stop)
        for name in ("SLUAINT_BINARY", "SLUAINT_NO_DOWNLOAD"):
            os.environ.pop(name, None)

    def serve(self, urls, latest=None, releases=()):
        def fetch(url):
            if "/releases?" in url:
                import json
                return json.dumps(list(releases)).encode("utf-8")
            if url.startswith("https://api.github.com/"):
                if latest is None:
                    raise OSError("offline")
                import json
                return json.dumps(latest).encode("utf-8")
            return urls[url]
        patch = mock.patch.object(launcher, "fetch", fetch)
        patch.start()
        self.addCleanup(patch.stop)

    def cached(self, tag, age=0):
        path = os.path.join(launcher.cache_dir(), tag, launcher.BINARY)
        os.makedirs(os.path.dirname(path))
        with open(path, "wb") as handle:
            handle.write(tag.encode())
        stamp = time.time() - age
        os.utime(path, (stamp, stamp))
        return path


class PlatformTest(unittest.TestCase):
    def test_assets(self):
        cases = {
            ("Linux", "x86_64"): "linux64", ("Linux", "aarch64"): "linux-arm64", ("Darwin", "arm64"): "macos-arm64",
            ("Darwin", "x86_64"): "macos-x64", ("Windows", "AMD64"): "win64", ("Windows", "ARM64"): "win64",
            ("Linux", "riscv64"): None, ("FreeBSD", "amd64"): None,
        }
        for (system, machine), expected in cases.items():
            self.assertEqual(launcher.platform_asset(system, machine), expected, (system, machine))

    def test_version_is_the_one_cmake_reads(self):
        text = (ROOT / "sluaint" / "_version.py").read_text(encoding="utf-8")
        self.assertIn('\n__version__ = "%s"\n' % __version__, text)
        self.assertRegex(__version__, r"^\d+\.\d+\.\d+$")


class DownloadTest(LauncherTestCase):
    def test_install_from_the_latest_release(self):
        description, urls = release()
        self.serve(urls, latest=description)
        path = launcher.find_binary(True)
        self.assertEqual(path, os.path.join(launcher.cache_dir(), "v1.2.3", launcher.BINARY))
        with open(path, "rb") as handle:
            self.assertEqual(handle.read(), b"binary")
        if os.name != "nt":
            self.assertTrue(os.stat(path).st_mode & stat.S_IXUSR)
        self.assertEqual(os.listdir(os.path.dirname(path)), [launcher.BINARY])

    def test_checksum_mismatch_is_refused(self):
        description, urls = release(sums="%s  sluaint_v1.2.3_linux64.zip\n" % ("0" * 64))
        self.serve(urls, latest=description)
        self.assertIsNone(launcher.find_binary(True))
        self.assertTrue(any("checksum mismatch" in line for line in self.logged))
        self.assertFalse(os.path.exists(os.path.join(launcher.cache_dir(), "v1.2.3", launcher.BINARY)))

    def test_release_without_checksums_is_refused(self):
        description, urls = release()
        description["assets"] = [a for a in description["assets"] if a["name"] != "SHA256SUMS.txt"]
        self.serve(urls, latest=description, releases=[description])
        self.assertIsNone(launcher.find_binary(True))
        self.assertTrue(any("has no checksum for linux64 yet" in line for line in self.logged))

    def test_a_binary_whose_checksum_is_not_there_yet_leaves_the_one_before(self):
        """An archive joins a release a moment before its line in the checksums."""
        previous, urls = release(tag="v1.9.0")
        for listed in (None, "0" * 64 + "  sluaint_v1.10.0_win64.zip\n"):
            latest, more = release(tag="v1.10.0")
            for asset in list(latest["assets"]):
                if asset["name"] == "SHA256SUMS.txt":
                    if listed is None:
                        latest["assets"].remove(asset)
                    else:
                        more[asset["browser_download_url"]] = listed.encode()
            self.serve(dict(urls, **more), latest=latest, releases=[latest, previous])
            self.assertEqual(launcher.download_binary(), os.path.join(launcher.cache_dir(), "v1.9.0", launcher.BINARY))
            self.assertTrue(any("release v1.10.0 has no checksum for linux64 yet" in line for line in self.logged))

    def test_release_without_this_platform(self):
        description, urls = release(suffix="macos-arm64")
        self.serve(urls, latest=description)
        self.assertIsNone(launcher.find_binary(True))
        self.assertTrue(any("no binary for linux64" in line for line in self.logged))

    def test_a_release_whose_binary_is_not_there_yet_leaves_the_one_before(self):
        """The macOS binaries join a release hours after the others: meanwhile the previous version serves."""
        latest, _ = release(tag="v1.10.0", suffix="macos-arm64")
        previous, urls = release(tag="v1.9.0")
        oldest, _ = release(tag="v1.2.0")
        draft = dict(release(tag="v2.0.0")[0], draft=True)
        self.serve(urls, latest=latest, releases=[draft, latest, oldest, previous])
        path = os.path.join(launcher.cache_dir(), "v1.9.0", launcher.BINARY)
        self.assertEqual(launcher.find_binary(True), path)
        self.assertTrue(any("release v1.10.0 has no binary for linux64 yet" in line for line in self.logged))
        # the next look finds the same state: what is installed is not downloaded again
        os.remove(os.path.join(launcher.cache_dir(), ".last-check")) if os.path.exists(os.path.join(launcher.cache_dir(), ".last-check")) else None
        self.serve({}, latest=latest, releases=[latest, previous])
        self.assertEqual(launcher.find_binary(True), path)
        self.assertFalse(any("download failed" in line for line in self.logged))

    def test_archive_without_the_binary(self):
        description, urls = release(blob=archive(name="other"))
        self.serve(urls, latest=description)
        self.assertIsNone(launcher.find_binary(True))

    def test_unsafe_tags_are_refused(self):
        for tag in ("../evil", "v1/2", "", "a" * 80, ".hidden"):
            description, urls = release(tag="v1")
            description["tag_name"] = tag
            self.serve(urls, latest=description)
            self.assertIsNone(launcher.download_binary(description), tag)

    def test_offline_without_a_cache(self):
        self.serve({}, latest=None)
        self.assertIsNone(launcher.find_binary(True))

    def test_no_download_when_turned_off(self):
        description, urls = release()
        self.serve(urls, latest=description)
        self.assertIsNone(launcher.find_binary(False))


class CacheTest(LauncherTestCase):
    def test_explicit_binary_is_final(self):
        self.cached("v1.0.0")
        os.environ["SLUAINT_BINARY"] = os.path.join(self.tmp.name, "missing")
        self.assertIsNone(launcher.find_binary(True))
        self.assertTrue(any("no such file" in line for line in self.logged))
        real = os.path.join(self.tmp.name, "mine")
        open(real, "w").close()
        os.environ["SLUAINT_BINARY"] = real
        self.assertEqual(launcher.find_binary(True), real)

    def test_newest_cached_binary(self):
        self.cached("v1.0.0", age=1000)
        newest = self.cached("v1.1.0", age=10)
        self.assertEqual(launcher.cached_binary(), newest)

    def test_a_recent_look_stays_offline(self):
        cached = self.cached("v1.0.0")
        open(os.path.join(launcher.cache_dir(), ".last-check"), "w").close()
        self.serve({}, latest=None)
        self.assertEqual(launcher.find_binary(True), cached)
        self.assertEqual(self.logged, [])

    def test_a_look_just_ahead_of_the_clock_is_recent_and_one_far_ahead_is_not(self):
        cached = self.cached("v1.0.0")
        stamp = os.path.join(launcher.cache_dir(), ".last-check")
        open(stamp, "w").close()
        self.serve({}, latest=None)
        os.utime(stamp, (time.time() + 2, time.time() + 2))
        self.assertEqual(launcher.find_binary(True), cached)
        self.assertEqual(self.logged, [])
        os.utime(stamp, (time.time() + 7 * 24 * 3600, time.time() + 7 * 24 * 3600))
        self.assertEqual(launcher.find_binary(True), cached)
        self.assertTrue(any("cannot query the releases" in line for line in self.logged))

    def test_another_latest_release_replaces_the_cached_binary(self):
        self.cached("v1.0.0", age=1000)
        description, urls = release(tag="v1.1.0")
        self.serve(urls, latest=description)
        self.assertEqual(launcher.find_binary(True), os.path.join(launcher.cache_dir(), "v1.1.0", launcher.BINARY))
        # and the next run does not look again
        self.serve({}, latest=None)
        self.assertEqual(launcher.find_binary(True), os.path.join(launcher.cache_dir(), "v1.1.0", launcher.BINARY))

    def test_same_release_or_offline_keeps_the_cached_binary(self):
        cached = self.cached("v1.0.0")
        description, urls = release(tag="v1.0.0")
        self.serve(urls, latest=description)
        self.assertEqual(launcher.find_binary(True), cached)
        os.remove(os.path.join(launcher.cache_dir(), ".last-check"))
        self.serve({}, latest=None)
        self.assertEqual(launcher.find_binary(True), cached)

    def test_a_failed_install_keeps_the_cached_binary(self):
        cached = self.cached("v1.0.0")
        description, urls = release(tag="v1.1.0", blob=b"not a zip")
        urls["https://example.invalid/SHA256SUMS.txt"] = ("%s  sluaint_v1.1.0_linux64.zip\n" % hashlib.sha256(b"not a zip").hexdigest()).encode()
        self.serve(urls, latest=description)
        self.assertEqual(launcher.find_binary(True), cached)


class RunTest(LauncherTestCase):
    def test_arguments_and_status_go_through(self):
        script = os.path.join(self.tmp.name, "fake.py")
        with open(script, "w", encoding="utf-8") as handle:
            handle.write("import sys\nsys.stdout.write('|'.join(sys.argv[1:]))\nsys.exit(len(sys.argv) - 1)\n")
        with mock.patch.object(launcher, "find_binary", lambda allow: sys.executable):
            with mock.patch.object(launcher.subprocess, "call", lambda command: (self.logged.append(command), 3)[1]):
                self.assertEqual(launcher.main([script, "--strict", "a b.luau"]), 3)
        self.assertEqual(self.logged, [[sys.executable, script, "--strict", "a b.luau"]])

    def test_no_download_is_the_launchers_own_option(self):
        seen = []
        with mock.patch.object(launcher, "find_binary", lambda allow: (seen.append(allow), "sluaint")[1]):
            with mock.patch.object(launcher.subprocess, "call", lambda command: (self.logged.append(command), 0)[1]):
                self.assertEqual(launcher.main(["--no-download", "--strict", "a.luau"]), 0)
                self.assertEqual(launcher.main(["--strict", "a.luau", "--no-download"]), 0)
                self.assertEqual(launcher.main(["a.luau"]), 0)
                # after --doc a name is looked up, after -- a path is checked: neither is the option
                self.assertEqual(launcher.main(["--doc", "--no-download"]), 0)
                self.assertEqual(launcher.main(["--", "--no-download"]), 0)
        self.assertEqual(seen, [False, False, True, True, True])
        self.assertEqual(self.logged, [["sluaint", "--strict", "a.luau"], ["sluaint", "--strict", "a.luau"], ["sluaint", "a.luau"],
                                       ["sluaint", "--doc", "--no-download"], ["sluaint", "--", "--no-download"]])

    def test_no_binary(self):
        os.environ["SLUAINT_NO_DOWNLOAD"] = "1"
        self.assertEqual(launcher.main(["script.luau"]), 2)
        self.assertTrue(any("no sluaint binary" in line for line in self.logged))


if __name__ == "__main__":
    unittest.main()
