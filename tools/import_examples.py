#!/usr/bin/env python3
"""Refresh tests/corpus/, the real-world SLua code sluaint is tested on.

Each source is a public repository under a license that allows it (MIT or
CC0), pinned to one commit. The scripts are copied byte for byte, next to the
license of their repository and a SOURCE.txt that names the commit; every
script gets a NAME.expected file, the exact report of sluaint on it.

    python tools/import_examples.py                       # every source, at its pinned commit
    python tools/import_examples.py --source nexiitext5   # one source
    python tools/import_examples.py --from-dir nexiitext5=PATH   # a local checkout, offline
    python tools/import_examples.py --refresh-expected    # only rerun sluaint on what is there

The sluaint binary is looked up in --sluaint, the SLUAINT environment variable
and build/. Requires Python 3.8+, standard library only.
"""

import argparse
import os
import pathlib
import re
import subprocess
import sys
import urllib.parse
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
CORPUS = ROOT / "tests" / "corpus"
MAX_DOWNLOAD = 2000000

# name of the folder under tests/corpus -> where it comes from. A new commit is a new pin: change it
# here, run the script, read the diff of the .expected files.
SOURCES = {
    "slua-conformance": {
        "repo": "secondlife/slua",
        "commit": "4dcf1edddc97901f5abc67683461d96fca81eced",
        "date": "2026-12-20",
        "license": "MIT",
        "holder": "Linden Lab, Roblox Corporation, Lua.org and PUC-Rio",
        "license_file": "LICENSE.txt",
        "what": "the SLua scripts of the conformance tests of the SLua runtime",
        "files": [
            "tests/conformance/llbase64.lua",
            "tests/conformance/llcompat.lua",
            "tests/conformance/llevents.lua",
            "tests/conformance/llevents_interrupt.lua",
            "tests/conformance/lljson.lua",
            "tests/conformance/lljson_replacer.lua",
            "tests/conformance/lljson_typedjson.lua",
            "tests/conformance/llprim.lua",
            "tests/conformance/llprim_particle.lua",
            "tests/conformance/llrotation.lua",
            "tests/conformance/lltimers.lua",
        ],
    },
    "nexiitext5": {
        "repo": "Martin-Pitt/NexiiText5",
        "commit": "41e85a94f6e2d541aeb21660db7ba99907264471",
        "date": "2026-09-17",
        "license": "MIT",
        "holder": 'Martin "Nexii" Pitt',
        "license_file": "LICENSE",
        "what": "a text rendering library for prims",
        "files": ["Chatter.luau", "Example.luau", "NT5 Data Loader.luau", "NT5 Renderer.luau", "Test.luau", "Writer.luau"],
    },
    "slua-text-on-prim": {
        "repo": "LiamHoffen/slua-text-on-prim",
        "commit": "932237f6a3f3045667b8a698a280d33ead4a3159",
        "date": "2025-11-18",
        "license": "MIT",
        "holder": "Liam Hoffen",
        "license_file": "LICENSE",
        "what": "text on eight-face mesh prims",
        "files": ["text-on-8face-mesh.luau"],
    },
    "read-notecard-sync": {
        "repo": "A-Salyx/SLua-Read-Notecard-Sync-Prototype",
        "commit": "2bf2760c9a05184856b5a655cab15b7faeb7be31",
        "date": "2025-12-09",
        "license": "CC0-1.0",
        "holder": "dedicated to the public domain by its author",
        "license_file": "LICENSE",
        "what": "a notecard reader written with coroutines",
        "files": ["read_notecard.lua"],
    },
    "read-from-notebook": {
        "repo": "beachsoft02/read_from_notebook_slua",
        "commit": "39ae6aa6bb2fe8d45b73d048600fb54b44e02579",
        "date": "2025-11-16",
        "license": "MIT",
        "holder": "beachsoft02",
        "license_file": "LICENSE",
        "what": "a notecard reader written with coroutines",
        "files": ["read_all_contents_of_notebook.lua"],
    },
    "rezless": {
        "repo": "i-doll/rezless",
        "commit": "a7d5401ba85c57de173f9c1010c6d47042e9918a",
        "date": "2026-12-23",
        "license": "MIT",
        "holder": "Five",
        "license_file": "LICENSE",
        "what": "the SLua example scripts of a test framework for LSL and SLua",
        "files": [
            "examples/slua-coverage/voter.luau",
            "examples/slua-greeter/greeter.luau",
            "examples/slua-memory/guestbook.luau",
            "examples/slua-menu/menu.luau",
            "examples/slua-multi-script/counter.luau",
            "examples/slua-settings/settings.luau",
        ],
    },
}

_SAFE_PATH = re.compile(r"[A-Za-z0-9][A-Za-z0-9 ._-]*(/[A-Za-z0-9][A-Za-z0-9 ._-]*)*")
SCRIPT_SUFFIXES = (".luau", ".slua", ".lua")


def _write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "wb") as handle:
        handle.write(data)


def fetch(url):
    request = urllib.request.Request(url, headers={"User-Agent": "sluaint-import-examples"})
    with urllib.request.urlopen(request, timeout=60) as resp:
        data = resp.read(MAX_DOWNLOAD + 1)
    if len(data) > MAX_DOWNLOAD:
        raise ValueError("download over %d bytes: %s" % (MAX_DOWNLOAD, url))
    return data


def read_source(name, source, local):
    """{path in the repository: bytes} for the files of a source and its license."""
    wanted = list(source["files"]) + [source["license_file"]]
    out = {}
    for path in wanted:
        if not _SAFE_PATH.fullmatch(path) or ".." in path:
            raise ValueError("%s: unexpected path %r" % (name, path))
        if local:
            out[path] = (pathlib.Path(local) / path).read_bytes()
        else:
            url = "https://raw.githubusercontent.com/%s/%s/%s" % (source["repo"], source["commit"], urllib.parse.quote(path))
            out[path] = fetch(url)
    return out


def check_local_commit(name, source, local):
    """A local checkout must be at the pinned commit: SOURCE.txt would lie otherwise."""
    done = subprocess.run(["git", "-C", str(local), "rev-parse", "HEAD"], capture_output=True, text=True)
    if done.returncode == 0 and done.stdout.strip() != source["commit"]:
        raise ValueError("%s: %s is at %s, the pin is %s" % (name, local, done.stdout.strip()[:12], source["commit"][:12]))


def source_text(name, source):
    return (
        "Source: https://github.com/%s\n"
        "Commit: %s\n"
        "Date: %s\n"
        "License: %s (see LICENSE in this folder)\n"
        "Copyright: %s\n"
        "Content: %s, copied byte for byte.\n"
        % (source["repo"], source["commit"], source["date"], source["license"], source["holder"], source["what"])
    )


def import_source(name, source, local):
    folder = CORPUS / name
    files = read_source(name, source, local)
    kept = set()
    for path in source["files"]:
        target = folder / pathlib.PurePosixPath(path).name
        if target.name in kept:
            raise ValueError("%s: two files named %s" % (name, target.name))
        kept.add(target.name)
        _write(target, files[path])
    _write(folder / "LICENSE", files[source["license_file"]])
    _write(folder / "SOURCE.txt", source_text(name, source).encode("utf-8"))
    # a script that the source no longer has goes away, with its report
    for existing in folder.iterdir():
        stem = existing.name[: -len(".expected")] if existing.name.endswith(".expected") else existing.name
        if existing.suffix in SCRIPT_SUFFIXES + (".expected",) and stem not in kept:
            existing.unlink()
    return len(kept)


def find_sluaint(explicit):
    candidates = [explicit, os.environ.get("SLUAINT")]
    for folder in ("build", "build/Release"):
        for binary in ("sluaint", "sluaint.exe"):
            candidates.append(str(ROOT / folder / binary))
    for candidate in candidates:
        if candidate and os.path.isfile(candidate):
            return os.path.abspath(candidate)
    return None


def scripts():
    """Every corpus script, as a path relative to the repository root, with forward slashes."""
    found = []
    for path in sorted(CORPUS.rglob("*")):
        if path.is_file() and path.suffix in SCRIPT_SUFFIXES:
            found.append(path.relative_to(ROOT).as_posix())
    return found


def report(sluaint, script):
    """What sluaint prints about one script, run from the repository root."""
    done = subprocess.run([sluaint, script], cwd=str(ROOT), stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=300)
    if done.returncode not in (0, 1):
        raise RuntimeError("sluaint failed on %s: %s" % (script, done.stderr.decode("utf-8", "replace")))
    return done.stdout


def refresh_expected(sluaint):
    changed = 0
    for script in scripts():
        expected = ROOT / (script + ".expected")
        new = report(sluaint, script)
        if not expected.exists() or expected.read_bytes() != new:
            _write(expected, new)
            changed += 1
    return changed


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--source", action="append", choices=sorted(SOURCES), help="only this source (repeatable)")
    parser.add_argument("--from-dir", action="append", default=[], metavar="NAME=DIR",
                        help="a local checkout of a source, at its pinned commit, instead of a download")
    parser.add_argument("--refresh-expected", action="store_true", help="do not import, only rewrite the .expected files")
    parser.add_argument("--sluaint", help="the sluaint binary (also: SLUAINT)")
    args = parser.parse_args(argv)

    local = {}
    for item in args.from_dir:
        name, _, directory = item.partition("=")
        if name not in SOURCES or not directory:
            parser.error("--from-dir takes NAME=DIR, NAME being one of: %s" % ", ".join(sorted(SOURCES)))
        local[name] = directory

    if not args.refresh_expected:
        for name in args.source or sorted(SOURCES):
            if name in local:
                check_local_commit(name, SOURCES[name], local[name])
            count = import_source(name, SOURCES[name], local.get(name))
            print("%s: %d script(s) from %s at %s" % (name, count, SOURCES[name]["repo"], SOURCES[name]["commit"][:12]))

    sluaint = find_sluaint(args.sluaint)
    if not sluaint:
        print("no sluaint binary (build it, or set SLUAINT): the .expected files were not refreshed", file=sys.stderr)
        return 2
    changed = refresh_expected(sluaint)
    print("%d script(s), %d .expected file(s) rewritten" % (len(scripts()), changed))
    return 0


if __name__ == "__main__":
    sys.exit(main())
