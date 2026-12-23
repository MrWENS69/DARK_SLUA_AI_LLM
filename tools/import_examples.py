#!/usr/bin/env python3
"""Refresh tests/corpus/, the real-world SLua code sluaint is tested on.

Each source is a public repository under a license that allows it (MIT or
CC0), pinned to one commit in the SOURCE.txt of its folder. The scripts are
copied byte for byte next to the license of their repository; every script
gets a NAME.expected file, the exact report of sluaint on it.

    python tools/import_examples.py                       # every source, at its pinned commit
    python tools/import_examples.py --latest              # move each source to the head of its repository
    python tools/import_examples.py --source nexiitext5   # one source (repeatable)
    python tools/import_examples.py --ref nexiitext5=<sha>
    python tools/import_examples.py --from-dir nexiitext5=PATH   # a local checkout, offline
    python tools/import_examples.py --refresh-expected    # only rerun sluaint on what is there

With --latest a source only moves when one of its scripts changed: a new
commit that does not touch them leaves the pin where it is.

A source lists its files by name, so that a script that stops parsing shows
in its report instead of vanishing from the corpus. Files that appeared
upstream next to them are named in the output, to be added by hand. A source
can also take the code blocks of Markdown pages; a block is named after its
page and the hash of its text.

The repositories are read with git; the sluaint binary is looked up in
--sluaint, the SLUAINT environment variable and build/. Requires Python 3.8+,
standard library only.
"""

import argparse
import fnmatch
import hashlib
import os
import pathlib
import re
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
CORPUS = ROOT / "tests" / "corpus"

# name of the folder under tests/corpus -> where it comes from.
#   files       paths of the repository, copied under their base name
#   suffix      the extension the copies get, when upstream has another one
#   candidates  where new scripts would appear upstream (reported, never imported by themselves)
#   blocks      Markdown pages whose ```luau and ```lua code blocks are taken
SOURCES = {
    "slua-conformance": {
        "repo": "secondlife/slua",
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
        "candidates": "tests/conformance/ll*.lua",
    },
    "learn-lua": {
        "notes": True,          # the reference pages of this repository are the notes of `sluaint --doc --notes`
        "repo": "secondlife/create",
        "license": "CC0-1.0",
        "holder": "Linden Research, Inc., which dedicates the code examples of its documentation to the public domain",
        "license_file": "LICENSE.md",
        "what": "the SLua code examples of Linden Lab's guide (create.secondlife.com/script/learn-lua), one file per code block",
        "blocks": ["src/content/docs/script/learn-lua/*.md", "src/content/docs/script/learn-lua/*.mdx"],
    },
    "suzanna-linn": {
        "repo": "Suzanna-Linn/slua",
        "license": "MIT",
        "holder": "Suzanna Linn",
        "license_file": "LICENSE.md",
        "what": "the example scripts of Suzanna Linn's SLua guide (suzanna-linn.github.io/slua)",
        "suffix": ".luau",
        "files": [],          # SUZANNA_SCRIPTS, below
        "candidates": "docs/files/*.txt",
        # an HTML page kept among the scripts of the guide
        "not_scripts": ["docs/files/WEBSITELAYOUT.txt"],
    },
    "nexiitext5": {
        "repo": "Martin-Pitt/NexiiText5",
        "license": "MIT",
        "holder": 'Martin "Nexii" Pitt',
        "license_file": "LICENSE",
        "what": "a text rendering library for prims",
        "files": ["Chatter.luau", "Example.luau", "NT5 Data Loader.luau", "NT5 Renderer.luau", "Test.luau", "Writer.luau"],
        "candidates": "*.luau",
    },
    "slua-text-on-prim": {
        "repo": "LiamHoffen/slua-text-on-prim",
        "license": "MIT",
        "holder": "Liam Hoffen",
        "license_file": "LICENSE",
        "what": "text on eight-face mesh prims",
        "files": ["text-on-8face-mesh.luau"],
        "candidates": "*.luau",
    },
    "read-notecard-sync": {
        "repo": "A-Salyx/SLua-Read-Notecard-Sync-Prototype",
        "license": "CC0-1.0",
        "holder": "dedicated to the public domain by its author",
        "license_file": "LICENSE",
        "what": "a notecard reader written with coroutines",
        "files": ["read_notecard.lua"],
        "candidates": "*.lua",
    },
    "read-from-notebook": {
        "repo": "beachsoft02/read_from_notebook_slua",
        "license": "MIT",
        "holder": "beachsoft02",
        "license_file": "LICENSE",
        "what": "a notecard reader written with coroutines",
        "files": ["read_all_contents_of_notebook.lua"],
        "candidates": "*.lua",
    },
    "rezless": {
        "repo": "i-doll/rezless",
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
        "candidates": "examples/slua-*/*.luau",
    },
}

# docs/files/NAME.txt of Suzanna-Linn/slua
SUZANNA_SCRIPTS = (
    "ADVENT ADVENT2 ADVENT3 BALL BOOKS CLOCK COLORSBULB COLORSCOMPLEMENTARY COLORSHSV COLORSNAME COLORSRGB CONTACT1 "
    "CONTACT2 CONTACT3 CONTACT4 DOORS1A DOORS1B EDITOR GHOST INFO LAUNCHER M1SCRIPT1 M1SCRIPT2 M1SCRIPT3 M2SCRIPT1 "
    "M2SCRIPT2A M2SCRIPT2B M2SCRIPT3 M3SCRIPT1 M3SCRIPT2 M3SCRIPT3 M4SCRIPT1A M4SCRIPT1B M4SCRIPT1C M4SCRIPT2 "
    "M5SCRIPT1 M5SCRIPT2 M6SCRIPT1 M6SCRIPT2 M7SCRIPT1 M7SCRIPT2 M7SCRIPT3 M7SCRIPT4 M8SCRIPT1 M9SCRIPT1 M9SCRIPT2 "
    "MULTIEVENTS ORBIT POD POLL1 POLL2A POLL2B POLL3 POLL3M PUMPKIN1 PUMPKIN2 REZZER S11PCALL S12ERROR S13ERROR "
    "S14DEBUGINFO S15DEBUGTRACEBACK S16ASSERT S17ASSERT S18XPCALL S19XPCALL S20LLERROR S21YIELDABILITY1 "
    "S22YIELDABILITY2 S23YIELDABILITY3 S24ERRORTYPE S25ASSERTCOROUTINE SLIDER SLIDER2A SLIDER2B SLIDER2C TELEPORT "
    "TELEPORT2 TEXT TIMERS1 TIMERS2 TIPJAR1 TIPJAR2 TIPJAR3 TIPJAR4 TIPJAR5 TIPJAR6 TIPJAR7 TIPJAR8 TOUCH VISITCOUNT "
    "WEBSITE ZOOM1 ZOOM2"
).split()
SOURCES["suzanna-linn"]["files"] = ["docs/files/%s.txt" % script for script in SUZANNA_SCRIPTS]

_SAFE_PATH = re.compile(r"[A-Za-z0-9][A-Za-z0-9 ._-]*(/[A-Za-z0-9][A-Za-z0-9 ._-]*)*")
_SAFE_NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9 ._-]*")
_FENCE = re.compile(r"^([ \t]*)(```+|~~~+)[ \t]*([A-Za-z0-9_+-]*)[^\n]*$")
SCRIPT_SUFFIXES = (".luau", ".slua", ".lua")
BLOCK_LANGUAGES = ("luau", "lua", "slua")


def _write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "wb") as handle:
        handle.write(data)


def _git(directory, *args):
    done = subprocess.run(
        ("git", "-C", str(directory)) + args, check=True, capture_output=True, text=True, env=dict(os.environ, TZ="UTC")
    )
    return done.stdout.strip()


# --- the pin of a source: the SOURCE.txt of its folder ----------------------------------

def source_text(name, source, commit, date):
    return (
        "Source: https://github.com/%s\n"
        "Commit: %s\n"
        "Date: %s\n"
        "License: %s (see LICENSE in this folder)\n"
        "Copyright: %s\n"
        "Content: %s, copied byte for byte.\n"
        % (source["repo"], commit, date, source["license"], source["holder"], source["what"])
    )


def read_pin(name):
    """(commit, date) recorded in tests/corpus/NAME/SOURCE.txt, or (None, None)."""
    path = CORPUS / name / "SOURCE.txt"
    if not path.is_file():
        return None, None
    text = path.read_text(encoding="utf-8")
    commit = re.search(r"^Commit: ([0-9a-f]{40})$", text, re.M)
    date = re.search(r"^Date: (\d{4}-\d{2}-\d{2})$", text, re.M)
    return (commit.group(1) if commit else None), (date.group(1) if date else None)


# --- reading a repository ----------------------------------------------------------

def checkout(repo, commit, directory):
    """The tree of repo at commit (None: the head of its default branch) in directory; returns (commit, date)."""
    url = "https://github.com/%s" % repo
    _git(directory, "init", "--quiet")
    _git(directory, "fetch", "--quiet", "--depth", "1", url, commit or "HEAD")
    _git(directory, "-c", "advice.detachedHead=false", "checkout", "--quiet", "FETCH_HEAD")
    return describe(directory)


def describe(directory):
    commit = _git(directory, "rev-parse", "HEAD")
    date = _git(directory, "log", "-1", "--format=%cd", "--date=format-local:%Y-%m-%d")
    return commit, date


def code_blocks(text):
    """The luau / lua code blocks of a Markdown page, each as the text between its fences."""
    blocks, current, fence, indent, wanted = [], [], None, "", False
    for line in text.splitlines():
        match = _FENCE.match(line)
        if fence is None:
            if match:
                indent, fence = match.group(1), match.group(2)
                wanted = match.group(3).lower() in BLOCK_LANGUAGES
                current = []
        elif match and match.group(2).startswith(fence) and not match.group(3):
            if wanted and any(part.strip() for part in current):
                blocks.append("\n".join(current) + "\n")
            fence = None
        else:
            current.append(line[len(indent):] if line.startswith(indent) else line.lstrip())
    return blocks


def collect(name, source, tree):
    """({file name in the corpus: bytes}, [upstream files that look like scripts and are not taken])."""
    tree = pathlib.Path(tree)
    scripts = {}

    def add(target, data):
        if not _SAFE_NAME.fullmatch(target):
            raise ValueError("%s: unexpected file name %r" % (name, target))
        if target in scripts:
            raise ValueError("%s: two files named %s" % (name, target))
        scripts[target] = data

    for path in source.get("files", []):
        if not _SAFE_PATH.fullmatch(path) or ".." in path:
            raise ValueError("%s: unexpected path %r" % (name, path))
        base = pathlib.PurePosixPath(path)
        target = (base.stem + source["suffix"]) if source.get("suffix") else base.name
        add(target, (tree / path).read_bytes())

    for pattern in source.get("blocks", []):
        folder, _, glob = pattern.rpartition("/")
        for page in sorted((tree / folder).glob(glob)):
            stem = re.sub(r"[^A-Za-z0-9_-]", "-", page.name.split(".")[0])
            for block in code_blocks(page.read_text(encoding="utf-8")):
                data = block.encode("utf-8")
                add("%s-%s.luau" % (stem, hashlib.sha256(data).hexdigest()[:8]), data)

    candidates = []
    pattern = source.get("candidates")
    if pattern:
        folder, _, glob = pattern.rpartition("/")
        taken = set(source.get("files", [])) | set(source.get("not_scripts", []))
        for match in sorted(tree.glob(pattern)):
            relative = match.relative_to(tree).as_posix()
            if match.is_file() and relative not in taken and fnmatch.fnmatch(relative, pattern):
                candidates.append(relative)
    return scripts, candidates


def current_scripts(name):
    folder = CORPUS / name
    if not folder.is_dir():
        return {}
    return {path.name: path.read_bytes() for path in folder.iterdir() if path.suffix in SCRIPT_SUFFIXES}


def import_source(name, source, commit, local, latest):
    """Brings one folder of the corpus to a commit. Returns a line that says what happened."""
    pinned, _pinned_date = read_pin(name)
    wanted = None if latest else (commit or pinned)
    if not latest and not wanted and not local:
        raise ValueError("%s has no pin yet: import it with --latest or --ref %s=<sha>" % (name, name))

    with tempfile.TemporaryDirectory() as tmp:
        if local:
            tree = pathlib.Path(local)
            found, date = describe(tree)
            if wanted and found != wanted:
                raise ValueError("%s: %s is at %s, not at %s" % (name, local, found[:12], wanted[:12]))
        else:
            tree = pathlib.Path(tmp)
            found, date = checkout(source["repo"], wanted, tree)
        scripts, candidates = collect(name, source, tree)
        license_text = (tree / source["license_file"]).read_bytes()
        notes_changed = False
        if source.get("notes"):
            import build_examples
            notes_changed = build_examples.notes_changed(tree) if latest else build_examples.write_notes(tree, found, date)

    note = ""
    if candidates:
        note = "; upstream files not in the corpus: " + ", ".join(candidates[:12]) + (", ..." if len(candidates) > 12 else "")
    if latest and pinned and scripts == current_scripts(name) and not notes_changed:
        return "%s: unchanged at %s%s" % (name, pinned[:12], note)       # the head moved, the scripts did not

    folder = CORPUS / name
    if latest and source.get("notes"):
        import build_examples
        with tempfile.TemporaryDirectory() as again:      # the checkout is gone: the notes are written from a new one
            checkout(source["repo"], found, again)
            build_examples.write_notes(again, found, date)
    for target, data in scripts.items():
        _write(folder / target, data)
    _write(folder / "LICENSE", license_text)
    _write(folder / "SOURCE.txt", source_text(name, source, found, date).encode("utf-8"))
    # a script that the source no longer has goes away, with its report
    for existing in folder.iterdir():
        stem = existing.name[: -len(".expected")] if existing.name.endswith(".expected") else existing.name
        if existing.suffix in SCRIPT_SUFFIXES + (".expected",) and stem not in scripts:
            existing.unlink()
    moved = "" if found == pinned else " (was %s)" % (pinned[:12] if pinned else "not imported")
    return "%s: %d script(s) from %s at %s%s%s" % (name, len(scripts), source["repo"], found[:12], moved, note)


# --- the reports -------------------------------------------------------------------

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


def _pairs(parser, items, option):
    out = {}
    for item in items:
        name, _, value = item.partition("=")
        if name not in SOURCES or not value:
            parser.error("%s takes NAME=VALUE, NAME being one of: %s" % (option, ", ".join(sorted(SOURCES))))
        out[name] = value
    return out


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--source", action="append", choices=sorted(SOURCES), help="only this source (repeatable)")
    parser.add_argument("--latest", action="store_true", help="move each source to the head of its repository when its scripts changed")
    parser.add_argument("--ref", action="append", default=[], metavar="NAME=SHA", help="the commit to bring a source to")
    parser.add_argument("--from-dir", action="append", default=[], metavar="NAME=DIR",
                        help="a local checkout of a source instead of a download")
    parser.add_argument("--refresh-expected", action="store_true", help="do not import, only rewrite the .expected files")
    parser.add_argument("--sluaint", help="the sluaint binary (also: SLUAINT)")
    args = parser.parse_args(argv)
    refs = _pairs(parser, args.ref, "--ref")
    local = _pairs(parser, args.from_dir, "--from-dir")

    if not args.refresh_expected:
        for name in args.source or sorted(SOURCES):
            print(import_source(name, SOURCES[name], refs.get(name), local.get(name), args.latest and name not in refs))

    sluaint = find_sluaint(args.sluaint)
    if not sluaint:
        print("no sluaint binary (build it, or set SLUAINT): the .expected files were not refreshed", file=sys.stderr)
        return 2
    changed = refresh_expected(sluaint)
    print("%d script(s), %d .expected file(s) rewritten" % (len(scripts()), changed))
    # the examples of `sluaint --doc --examples` are taken from the lines these reports say nothing about
    import build_examples
    if build_examples.write_examples():
        print("examples/slua_examples.json rewritten")
    return 0


if __name__ == "__main__":
    sys.exit(main())
