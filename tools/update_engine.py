#!/usr/bin/env python3
"""Move the engine pin, engine/VERSION.txt, to a commit of secondlife/slua.

sluaint is built from the sources of the SLua compiler and virtual machine.
This script records which ones: the commit, its date, the Luau version it
carries and the SHA-256 of its source archive, which CMake checks before it
builds. It also checks engine/FACTS.json against the new sources: the facts
of the runtime that the rules of sluaint rely on.

    python tools/update_engine.py                 # the main branch of secondlife/slua
    python tools/update_engine.py --ref <sha>     # any git ref
    python tools/update_engine.py --check         # write nothing; exit 1 when the pin would move
    python tools/update_engine.py --facts DIR     # only check the facts against a checkout or an
                                                  # extracted archive of the pinned sources

After a move: rebuild, run the tests, refresh the .expected files and read
their diff (see AGENTS.md). Requires Python 3.8+, standard library only.
"""

import argparse
import hashlib
import io
import json
import os
import pathlib
import re
import subprocess
import sys
import tarfile
import tempfile
import urllib.request

import update_harness

REPO = "secondlife/slua"
GIT_URL = "https://github.com/%s" % REPO
HISTORY_DEPTH = 300       # commits read to find the Luau version and what changed since the previous pin
ROOT = pathlib.Path(__file__).resolve().parent.parent
VERSION_TXT = ROOT / "engine" / "VERSION.txt"
FACTS_JSON = ROOT / "engine" / "FACTS.json"
MAX_DOWNLOAD = 64 * 1024 * 1024
_MERGE_TAG = re.compile(r"Merge tag '(\d+\.\d+(?:\.\d+)?)'")


def _write(path, text):
    with open(path, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)


def fetch(url, limit=MAX_DOWNLOAD):
    request = urllib.request.Request(url, headers={"User-Agent": "sluaint-update-engine"})
    with urllib.request.urlopen(request, timeout=120) as resp:
        data = resp.read(limit + 1)
    if len(data) > limit:
        raise ValueError("download over %d bytes: %s" % (limit, url))
    return data


# --- the pin ------------------------------------------------------------------

def read_pin(path=None):
    pin = {}
    for line in pathlib.Path(path or VERSION_TXT).read_text(encoding="utf-8").splitlines():
        key, sep, value = line.partition(": ")
        if sep:
            pin[key] = value.strip()
    return pin


def render_pin(commit, date, luau, sha256):
    return (
        "Source: https://github.com/%s\nCommit: %s\nDate: %s\nLuau: %s\nSHA256: %s\n" % (REPO, commit, date, luau, sha256)
    )


def luau_version(messages, fallback):
    """The Luau version of the newest upstream merge among commit messages, newest first."""
    for message in messages:
        match = _MERGE_TAG.search(message)
        if match:
            return match.group(1)
    return fallback


def _git(directory, *args):
    done = subprocess.run(
        ("git", "-C", directory) + args, check=True, capture_output=True, text=True, env=dict(os.environ, TZ="UTC")
    )
    return done.stdout


def read_history(ref, old_commit):
    """(commit, date, commit messages newest first, subjects since old_commit oldest first), read with git.

    git alone is enough, and it is not rate limited: the last commits of the ref are fetched into a
    temporary repository, without their files.
    """
    with tempfile.TemporaryDirectory() as tmp:
        _git(tmp, "init", "--quiet", "--bare")
        _git(tmp, "fetch", "--quiet", "--depth", str(HISTORY_DEPTH), "--filter=blob:none", GIT_URL, ref)
        commit = _git(tmp, "rev-parse", "FETCH_HEAD").strip()
        if not re.fullmatch(r"[0-9a-f]{40}", commit):
            raise ValueError("unexpected commit id: %r" % commit)
        date = _git(tmp, "log", "-1", "--format=%cd", "--date=format-local:%Y-%m-%d", commit).strip()
        messages = [m.strip() for m in _git(tmp, "log", "--format=%B%x00", commit).split("\0") if m.strip()]
        subjects = []
        if old_commit and old_commit != commit:
            known = subprocess.run(("git", "-C", tmp, "cat-file", "-e", old_commit + "^{commit}"), capture_output=True)
            if known.returncode == 0:
                subjects = _git(tmp, "log", "--reverse", "--format=%s", "%s..%s" % (old_commit, commit)).splitlines()
            else:
                subjects = ["(more than %d commits since the previous pin, or it is no ancestor)" % HISTORY_DEPTH]
    return commit, date, messages, subjects


def resolve(ref, old):
    """(commit, date, luau version, archive bytes, upstream commit subjects since the old pin)."""
    commit, date, messages, subjects = read_history(ref, old.get("Commit"))
    luau = luau_version(messages, old.get("Luau", "unknown"))
    archive = fetch("https://github.com/%s/archive/%s.tar.gz" % (REPO, commit))
    return commit, date, luau, archive, subjects


# --- the facts ----------------------------------------------------------------

def _squeeze(text):
    """Whitespace is not significant when a fact is looked for."""
    return re.sub(r"\s+", "", text)


def load_facts(path=None):
    facts = json.loads(pathlib.Path(path or FACTS_JSON).read_text(encoding="utf-8"))["facts"]
    seen = set()
    for fact in facts:
        for key in ("id", "used-by", "statement", "file", "contains"):
            if not fact.get(key):
                raise ValueError("a fact lacks %r: %r" % (key, fact.get("id")))
        if fact["id"] in seen:
            raise ValueError("two facts named %s" % fact["id"])
        seen.add(fact["id"])
    return facts


def check_facts(read, facts=None):
    """The facts that no longer hold: [(fact, what is missing)]. read(path) gives a file's text or None."""
    failed = []
    for fact in facts if facts is not None else load_facts():
        text = read(fact["file"])
        if text is None:
            failed.append((fact, "the file %s is gone" % fact["file"]))
            continue
        squeezed = _squeeze(text)
        missing = [snippet for snippet in fact["contains"] if _squeeze(snippet) not in squeezed]
        if missing:
            failed.append((fact, "%s no longer contains: %s" % (fact["file"], " | ".join(missing))))
    return failed


def directory_reader(directory):
    directory = pathlib.Path(directory)

    def read(path):
        target = directory / path
        return target.read_text(encoding="utf-8", errors="replace") if target.is_file() else None

    return read


def archive_reader(archive):
    """Reads the files of a source archive of GitHub (one top folder) without unpacking it."""
    wanted = {}
    with tarfile.open(fileobj=io.BytesIO(archive), mode="r:gz") as tar:
        for member in tar:
            if member.isfile():
                wanted[member.name.split("/", 1)[-1]] = member
        cache = {}

        def load(path):
            if path not in cache:
                member = wanted.get(path)
                cache[path] = tar.extractfile(member).read().decode("utf-8", "replace") if member else None
            return cache[path]

        for path in [fact["file"] for fact in load_facts()] + list(update_harness.FILES.values()):
            load(path)
    return lambda path: cache.get(path)


def report_facts(failed):
    lines = []
    for fact, why in failed:
        lines.append("FACT CHANGED: %s (used by %s)" % (fact["id"], ", ".join(fact["used-by"])))
        lines.append("  was: %s" % fact["statement"])
        lines.append("  now: %s" % why)
    return lines


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--ref", default="main", help="git ref of %s (default: main)" % REPO)
    parser.add_argument("--check", action="store_true", help="write nothing; exit 1 when the pin would move")
    parser.add_argument("--facts", metavar="DIR", help="only check engine/FACTS.json against these sources")
    parser.add_argument("--summary", metavar="FILE", help="also write what happened as JSON (for the workflow)")
    args = parser.parse_args(argv)

    if args.facts:
        failed = check_facts(directory_reader(args.facts))
        print("\n".join(report_facts(failed)) if failed else "%d facts hold" % len(load_facts()))
        return 1 if failed else 0

    old = read_pin()
    commit, date, luau, archive, subjects = resolve(args.ref, old)
    moved = commit != old.get("Commit")
    read = archive_reader(archive)
    failed = check_facts(read)
    summary = {
        "old": old.get("Commit", ""), "new": commit, "date": date, "luau": luau, "old_luau": old.get("Luau", ""),
        "moved": moved, "commits": subjects, "facts_changed": [fact["id"] for fact, _why in failed],
    }
    if args.summary:
        _write(args.summary, json.dumps(summary, indent=2) + "\n")

    print("secondlife/slua %s (%s), Luau %s" % (commit[:12], date, luau))
    if not moved:
        print("the pin is up to date")
    else:
        print("the pin moves from %s (Luau %s): %d upstream commit(s)" % (old.get("Commit", "")[:12], old.get("Luau", "?"), len(subjects)))
        for subject in subjects[-40:]:
            print("  " + subject[:160])
    for line in report_facts(failed):
        print(line)
    if moved and update_harness.differs(read):
        print("note: the harness of these sources is not the one kept in src/harness; nothing depends on it (tools/update_harness.py)")
    if not failed:
        print("%d facts hold" % len(load_facts()))
    if args.check:
        return 1 if moved else 0
    if moved:
        _write(VERSION_TXT, render_pin(commit, date, luau, hashlib.sha256(archive).hexdigest()))
        print("written: engine/VERSION.txt")
    return 0


if __name__ == "__main__":
    sys.exit(main())
