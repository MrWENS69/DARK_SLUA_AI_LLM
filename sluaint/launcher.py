"""Find the native sluaint binary, fetch it when there is none, and run it.

    uvx --from git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM sluaint script.luau

Every argument goes to the binary unchanged, and its exit status is the
launcher's. The binary is looked up in this order:

1. SLUAINT_BINARY, when set: final, a wrong path is an error;
2. build/ next to this package, in a checkout that was built;
3. the download cache;
4. the latest GitHub release, for this platform, checked against the
   SHA256SUMS.txt of the release before it is installed in the cache.

While a binary is cached, the latest release is looked up at most once a day
and replaces it when it is another one. SLUAINT_NO_DOWNLOAD=1, or the option
--no-download (the launcher's own, not passed on), turns off both the
download and that look. Standard library only, Python 3.8+.
"""

import hashlib
import io
import json
import os
import platform
import re
import shutil
import stat
import subprocess
import sys
import time
import urllib.request
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.environ.get("SLUAINT_REPO", "MrWENS69/DARK_SLUA_AI_LLM")
BINARY = "sluaint.exe" if os.name == "nt" else "sluaint"
CHECK_EVERY = 24 * 3600   # seconds between two looks at the latest release while a binary is cached
CLOCK_SKEW = 60           # seconds a stamp may be ahead of the clock and still count as recent
MAX_DOWNLOAD = 64 * 1024 * 1024
EXIT_NO_BINARY = 2        # the status of the binary itself for "the check could not be done"


def log(text):
    sys.stderr.write("sluaint: %s\n" % text)


def cache_dir():
    if os.name == "nt":
        base = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
    else:
        base = os.environ.get("XDG_CACHE_HOME") or os.path.join(os.path.expanduser("~"), ".cache")
    return os.path.join(base, "sluaint")


def platform_asset(system=None, machine=None):
    """Suffix of the release asset for this machine, or None when there is no binary for it."""
    system = system or platform.system()
    machine = (machine or platform.machine()).lower()
    intel = machine in ("x86_64", "amd64")
    arm = machine in ("arm64", "aarch64")
    if system == "Windows" and (intel or arm):
        return "win64"                      # Windows on ARM runs the x64 binary
    if system == "Linux" and intel:
        return "linux64"
    if system == "Linux" and arm:
        return "linux-arm64"
    if system == "Darwin" and arm:
        return "macos-arm64"
    if system == "Darwin" and intel:
        return "macos-x64"
    return None


def local_binary():
    """The binary of a checkout that was built, next to this package."""
    root = os.path.dirname(HERE)
    for folder in ("build", os.path.join("build", "Release")):
        path = os.path.join(root, folder, BINARY)
        if os.path.isfile(path):
            return path
    return None


def cached_binary():
    """Newest binary in the download cache, or None."""
    root = cache_dir()
    if not os.path.isdir(root):
        return None
    candidates = []
    for tag in os.listdir(root):
        path = os.path.join(root, tag, BINARY)
        if os.path.isfile(path):
            candidates.append((os.path.getmtime(path), path))
    return max(candidates)[1] if candidates else None


def fetch(url):
    request = urllib.request.Request(url, headers={"User-Agent": "sluaint-launcher"})
    with urllib.request.urlopen(request, timeout=60) as resp:
        data = resp.read(MAX_DOWNLOAD + 1)
    if len(data) > MAX_DOWNLOAD:
        raise ValueError("download over %d bytes" % MAX_DOWNLOAD)
    return data


def latest_release():
    """The latest release of REPO, or None when it cannot be read."""
    try:
        return json.loads(fetch("https://api.github.com/repos/%s/releases/latest" % REPO))
    except Exception as exc:  # network, 404 when there is no release yet, bad JSON
        log("cannot query the releases of %s: %s" % (REPO, exc))
        return None


def newest_release_for(suffix, but):
    """The newest release that has a binary for this platform, without the one tagged `but`, or None.

    The binary of each platform joins a release when it is built and tested: macOS ones sometimes
    hours after the others, for lack of a machine at GitHub. Until then the release before serves.
    """
    try:
        releases = json.loads(fetch("https://api.github.com/repos/%s/releases?per_page=20" % REPO))
    except Exception as exc:
        log("cannot query the releases of %s: %s" % (REPO, exc))
        return None
    def version(release):
        return tuple(int(part) for part in re.findall(r"\d+", release.get("tag_name", "")))
    usable = [release for release in releases
              if not release.get("draft") and not release.get("prerelease") and release.get("tag_name", "") != but
              and any(asset["name"].endswith("_%s.zip" % suffix) for asset in release.get("assets", []))]
    return max(usable, key=version) if usable else None


def download_binary(release=None, last=False):
    """Download the binary of a release (the latest by default) for this platform into the cache.

    When that release has none for this platform yet, or not its checksum, the newest other one
    that has it is taken; `last` says that this is that one."""
    suffix = platform_asset()
    if not suffix:
        log("no prebuilt binary for %s %s: build it from the sources and set SLUAINT_BINARY" % (platform.system(), platform.machine()))
        return None
    release = release or latest_release()
    if not release:
        return None
    tag = release.get("tag_name", "")
    assets = {a["name"]: a["browser_download_url"] for a in release.get("assets", [])}
    def not_yet(what):
        log("release %s has no %s for %s yet" % (tag, what, suffix))
        older = None if last else newest_release_for(suffix, tag)
        return download_binary(older, last=True) if older else None
    wanted = [name for name in assets if name.endswith("_%s.zip" % suffix)]
    if not wanted:
        return not_yet("binary")
    name = wanted[0]
    if cached_binary() and os.path.basename(os.path.dirname(cached_binary())) == tag:
        return cached_binary()   # already there
    if "SHA256SUMS.txt" not in assets:
        return not_yet("checksum")   # never an unverified binary
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,63}", tag) or ".." in tag:
        log("release tag %r is not a safe directory name" % tag)
        return None
    log("downloading sluaint %s (%s)" % (tag, name))
    try:
        blob = fetch(assets[name])
        sums = fetch(assets["SHA256SUMS.txt"]).decode("utf-8")
    except Exception as exc:
        log("download failed: %s" % exc)
        return None
    expected = {}
    for entry in sums.splitlines():
        parts = entry.split()
        if len(parts) == 2:
            expected[parts[1].lstrip("*")] = parts[0].lower()
    if name not in expected:
        return not_yet("checksum")
    if expected[name] != hashlib.sha256(blob).hexdigest():
        log("checksum mismatch for %s, refusing to use it" % name)
        return None
    target_dir = os.path.join(cache_dir(), tag)
    os.makedirs(target_dir, exist_ok=True)
    with zipfile.ZipFile(io.BytesIO(blob)) as archive:
        members = [m for m in archive.namelist() if os.path.basename(m) == BINARY]
        if not members:
            log("%s does not contain %s" % (name, BINARY))
            return None
        target = os.path.join(target_dir, BINARY)
        partial = "%s.%d.part" % (target, os.getpid())   # two runs at once never share a file
        with archive.open(members[0]) as src, open(partial, "wb") as dst:
            shutil.copyfileobj(src, dst)
    os.chmod(partial, os.stat(partial).st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    os.replace(partial, target)   # an interrupted download never leaves a truncated binary behind
    log("installed %s" % target)
    return target


def refresh_cached(cached):
    """The cached binary, or the latest release's binary when another release is the latest.

    The latest release is looked up at most once every CHECK_EVERY seconds, the
    time of the last look being the modification time of a stamp file in the
    cache (no tag can be named like it). Offline, when the download or the
    install fails, or when the cache cannot be written, the cached binary is kept.
    """
    stamp = os.path.join(cache_dir(), ".last-check")
    try:
        # A stamp may be a moment ahead of the clock (file times and time() do not tick together,
        # seen on Windows); one far in the future is not trusted.
        if -CLOCK_SKEW <= time.time() - os.path.getmtime(stamp) < CHECK_EVERY:
            return cached
    except OSError:
        pass  # never looked yet
    try:
        with open(stamp, "w"):
            pass  # stamped before the look: an unreachable GitHub costs one try a day, not one per run
        os.utime(stamp, None)
    except OSError:
        return cached  # a read-only cache could not take a new binary anyway
    release = latest_release()
    if not release or release.get("tag_name") == os.path.basename(os.path.dirname(cached)):
        return cached
    try:
        return download_binary(release) or cached
    except (OSError, zipfile.BadZipFile) as exc:
        log("cannot install sluaint %s: %s" % (release.get("tag_name"), exc))
        return cached


def find_binary(allow_download):
    explicit = os.environ.get("SLUAINT_BINARY")
    if explicit:
        # An explicit choice is final: a typo must not fall back to another binary.
        if os.path.isfile(explicit):
            return explicit
        log("SLUAINT_BINARY: no such file: %s" % explicit)
        return None
    found = local_binary()
    if found:
        return found
    found = cached_binary()
    if found:
        return refresh_cached(found) if allow_download else found
    if allow_download:
        try:
            return download_binary()
        except (OSError, zipfile.BadZipFile) as exc:
            log("cannot install sluaint: %s" % exc)
    return None


def main(argv=None):
    argv = sys.argv[1:] if argv is None else list(argv)
    # --no-download is the launcher's own option, like SLUAINT_NO_DOWNLOAD=1: it is not passed on.
    # After --doc every argument is a name to look up, and after -- a path: left alone there.
    offline = bool(os.environ.get("SLUAINT_NO_DOWNLOAD"))
    for index, argument in enumerate(argv):
        if argument in ("--", "--doc"):
            break
        if argument == "--no-download":
            offline = True
            del argv[index]
            break
    binary = find_binary(not offline)
    if not binary:
        log("no sluaint binary (set SLUAINT_BINARY, or build it: see the README)")
        return EXIT_NO_BINARY
    try:
        return subprocess.call([binary] + argv)
    except OSError as exc:
        log("cannot run %s: %s" % (binary, exc))
        return EXIT_NO_BINARY
    except KeyboardInterrupt:
        return 130
