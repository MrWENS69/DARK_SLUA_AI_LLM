#!/usr/bin/env python3
"""Refresh src/harness/, the copy of the SLua harness that `sluaint --test` runs on.

The harness of secondlife/slua is the bench Linden Lab tries scripts on, not
part of the language: it is young and it is rewritten often, and each time an
update of the engine that had nothing else to it was stopped. sluaint keeps
the copy it was tested with, so that the engine moves without it. The machine
itself (the compiler, the VM, the executor) always comes from the pinned
sources.

    python tools/update_harness.py DIR       # from a checkout or an extracted archive of secondlife/slua
    python tools/update_harness.py --check DIR    # write nothing; exit 1 when the copy differs

By default CMake leaves the pinned sources in build/_deps/slua-src; name the
commit of other ones with --commit. The copy is not the work of this project:
each file says where it comes from, next to the license of its repository and
SOURCE.txt, which names the commit. After a
refresh: rebuild, run the tests, and adapt src/runner.cpp, src/bridge.cpp and
runner/sluatest.luau. Requires Python 3.8+, standard library only.
"""

import argparse
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
KEPT = ROOT / "src" / "harness"
FILES = {"Harness.h": "Executor/include/Luau/Harness.h", "Harness.cpp": "Executor/src/Harness.cpp"}
LICENSE = "LICENSE.txt"
HEADER = """// This file is not part of the code of sluaint: it is Linden Lab's, copied from
// https://github.com/secondlife/slua (%s)
// under the MIT License, see LICENSE.txt in this folder. Changed here: the namespace
// Kept around it, and the #include that finds this copy.
// Written by tools/update_harness.py, never edited by hand.

"""
SOURCE = """Source: https://github.com/secondlife/slua
Commit: %s
License: MIT (LICENSE.txt)
Files: Executor/include/Luau/Harness.h, Executor/src/Harness.cpp
"""

# A namespace of its own: the library of the executor still holds the harness of the pinned
# sources, and two classes of the same name would be one to the linker.
CHANGES = (
    ("Harness.cpp", '#include "Luau/Harness.h"\n', '#include "Harness.h"\n'),
    (None, "namespace Luau\n{\nnamespace Executor\n{\n", "namespace Luau\n{\nnamespace Executor\n{\nnamespace Kept\n{\n"),
    (None, "} // namespace Executor\n} // namespace Luau\n", "} // namespace Kept\n} // namespace Executor\n} // namespace Luau\n"),
)


def adapt(name, text):
    """The text of a file of the harness as src/harness/ holds it."""
    text = text.replace("\r\n", "\n")
    for only, old, new in CHANGES:
        if only in (None, name):
            if text.count(old) != 1:
                raise ValueError("%s: expected once, found %d times: %r" % (name, text.count(old), old))
            text = text.replace(old, new)
    return HEADER % FILES[name] + text


def differs(read):
    """Whether the harness of other sources is not the one kept here. read(path) gives a file's text or None."""
    for name, path in FILES.items():
        text = read(path)
        try:
            if text is None or adapt(name, text) != (KEPT / name).read_text(encoding="utf-8"):
                return True
        except ValueError:
            return True
    return False


def pinned_commit():
    for line in (ROOT / "engine" / "VERSION.txt").read_text(encoding="utf-8").splitlines():
        if line.startswith("Commit: "):
            return line[len("Commit: "):].strip()
    raise ValueError("no commit in engine/VERSION.txt")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("sources", metavar="DIR", help="the sources of secondlife/slua")
    parser.add_argument("--check", action="store_true", help="write nothing; exit 1 when the copy differs")
    parser.add_argument("--commit", help="the commit of these sources (default: the one of engine/VERSION.txt)")
    args = parser.parse_args(argv)

    sources = pathlib.Path(args.sources)
    if args.check:
        moved = differs(lambda path: (sources / path).read_text(encoding="utf-8") if (sources / path).is_file() else None)
        print("the harness of these sources is %s the one kept in src/harness" % ("not" if moved else "still"))
        return 1 if moved else 0
    commit = args.commit or pinned_commit()
    if len(commit) != 40 or commit.strip("0123456789abcdef"):
        parser.error("not the full id of a commit: %s" % commit)
    texts = {name: adapt(name, (sources / path).read_text(encoding="utf-8")) for name, path in FILES.items()}
    texts[LICENSE] = (sources / LICENSE).read_text(encoding="utf-8").replace("\r\n", "\n")
    texts["SOURCE.txt"] = SOURCE % commit
    for name, text in texts.items():
        with open(KEPT / name, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(text)
        print("written: src/harness/%s" % name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
