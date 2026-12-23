#!/usr/bin/env python3
"""Build the data of `sluaint --doc --examples` and `sluaint --doc --notes`.

    python tools/build_examples.py                    # the examples, from tests/corpus/
    python tools/build_examples.py --notes-from DIR   # and the notes, from a checkout of secondlife/create
    python tools/build_examples.py --check            # exit 1 when the examples are out of date

examples/slua_examples.json holds real uses of the functions and events of the
reference, taken from the third-party corpus: only from lines that sluaint
reports nothing about, each with the script it comes from. It only needs the
files of tests/corpus/, and tools/import_examples.py rewrites it with them.

examples/slua_notes.json holds the prose of Linden Lab's reference pages: the
introduction, the caveats and the notes of the page of each function and
event. The SLua pages are read first; while they are empty templates, the
page of the same function in the LSL reference is taken, and marked as such:
the function is the same in the simulator, the way LSL counts and answers is
not. It is rewritten when the corpus source `learn-lua`, which is the same
repository, is imported.

Standard library only, Python 3.8+.
"""

import argparse
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import import_examples  # noqa: E402

OUT = ROOT / "examples"
EXAMPLES = OUT / "slua_examples.json"
NOTES = OUT / "slua_notes.json"
REFERENCE = ROOT / "definitions" / "slua_doc.json"
FORMAT = 1

# The corpus folders examples are taken from, the most instructive first. The conformance scripts
# of the runtime are left out: they exercise a test harness, not what a script in Second Life does.
RANK = ("learn-lua", "suzanna-linn", "nexiitext5", "slua-text-on-prim", "read-notecard-sync", "read-from-notebook", "rezless")
PER_NAME = 3          # examples kept for one name
MAX_LINES = 14        # of one example
PAGES = "src/content/docs/script"
CC_BY_SA = "CC BY-SA 3.0"
CC_BY = "CC BY 4.0"
SKIPPED_SECTIONS = {"examples", "example", "see also", "helper functions", "useful snippets", "related events", "related functions"}
LEFT_OUT = "(code of the page left out: it is not SLua)"
PLACEHOLDER = re.compile(r"Add (example usage here|additional notes)|can be linked here|Add notes here")


def _write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)


def render(document):
    """One entry per line, so that a refresh reads as a diff."""
    lines = ["{", '"format": %d,' % document["format"]]
    for key in [key for key in document if key not in ("format",)]:
        value = document[key]
        if isinstance(value, dict) and value and all(isinstance(item, (dict, list)) for item in value.values()):
            lines.append("%s: {" % json.dumps(key))
            entries = sorted(value.items())
            for index, (name, entry) in enumerate(entries):
                comma = "," if index < len(entries) - 1 else ""
                lines.append("%s:%s%s" % (json.dumps(name), json.dumps(entry, ensure_ascii=False, separators=(",", ":"), sort_keys=True), comma))
            lines.append("},")
        else:
            lines.append("%s: %s," % (json.dumps(key), json.dumps(value, ensure_ascii=False, sort_keys=True)))
    lines[-1] = lines[-1].rstrip(",")
    lines.append("}")
    return "\n".join(lines) + "\n"


# --- the examples ------------------------------------------------------------------

def mask(source):
    """The source with the text of its comments and strings replaced by spaces, line breaks kept:
    what is found in it is code, at the same place as in the source."""
    out = list(source)
    length = len(source)
    index = 0

    def blank(start, end):
        for position in range(start, min(end, length)):
            if out[position] != "\n":
                out[position] = " "

    def long_bracket(start):
        """The end of a [[...]] or [=[...]=] that starts at `start`, or None when there is none."""
        match = re.compile(r"\[(=*)\[").match(source, start)
        if not match:
            return None
        close = source.find("]" + match.group(1) + "]", match.end())
        return length if close < 0 else close + len(match.group(1)) + 2

    while index < length:
        char = source[index]
        if source.startswith("--", index):
            end = long_bracket(index + 2)
            if end is None:
                end = source.find("\n", index)
                end = length if end < 0 else end
            blank(index, end)
            index = end
        elif char in "\"'`":
            end = index + 1
            while end < length and source[end] != char:
                if source[end] == "\\":
                    end += 1
                elif source[end] == "\n" and char != "`":
                    break
                end += 1
            blank(index + 1, end)
            index = end + 1
        elif char == "[" and long_bracket(index) is not None:
            end = long_bracket(index)
            blank(index, end)
            index = end
        else:
            index += 1
    return "".join(out)


def reported_lines(script):
    """The lines of a corpus script that its .expected report names, and whether it parses."""
    expected = pathlib.Path(str(script) + ".expected")
    lines, parses = set(), True
    if expected.is_file():
        for line in expected.read_text(encoding="utf-8", errors="replace").splitlines():
            match = re.match(r"^.*?:(\d+):\d+: (?:error|warning): \[([EW]\d{4})\]", line)
            if match:
                lines.add(int(match.group(1)))
                parses = parses and match.group(2) != "E1001"
    return lines, parses


def _names(reference):
    functions = reference["functions"]
    methods = {}
    for name in functions:
        if ":" in name:
            methods.setdefault(name.split(":")[1], []).append(name)
    # a method called on a value: only the ones that a single type has can be told from the text
    unique = {method: owners[0] for method, owners in methods.items() if len(owners) == 1 and owners[0].startswith("DetectedEvent:")}
    return functions, set(reference["events"]), unique


def uses(source, reference):
    """(name, offset in the source) of each use of a function or an event of the reference."""
    functions, events, methods = _names(reference)
    code = mask(source)
    found = []
    for match in re.finditer(r"(?<![\w.:])([A-Za-z_]\w*)\s*([.:])\s*([A-Za-z_]\w*)\s*\(", code):
        name = match.group(1) + match.group(2) + match.group(3)
        if name in functions:
            found.append((name, match.start()))
            if name in ("LLEvents:on", "LLEvents:once"):
                event = re.compile(r"\s*([\"'])(\w+)\1").match(source, match.end())
                if event and event.group(2) in events:
                    found.append((event.group(2), match.start()))
    for match in re.finditer(r":\s*([A-Za-z_]\w*)\s*\(", code):
        if match.group(1) in methods:
            found.append((methods[match.group(1)], code.rfind("\n", 0, match.start()) + 1))
    for match in re.finditer(r"(?:\bfunction\s+LLEvents\s*\.\s*(\w+)\s*\(|(?<![\w.:])LLEvents\s*\.\s*(\w+)\s*=[^=])", code):
        event = match.group(1) or match.group(2)
        if event in events:
            found.append((event, match.start()))
    return code, found


def excerpt(source, code, offset):
    """(first line, text, complete) of the statement around an offset: from the start of its line
    to the line where what it opens is closed, MAX_LINES at most."""
    lines = source.split("\n")
    masked = code.split("\n")
    first = code.count("\n", 0, offset)
    depth, last, complete = 0, first, False
    for number in range(first, min(first + MAX_LINES, len(lines))):
        text = masked[number]
        depth += sum(text.count(char) for char in "([{") - sum(text.count(char) for char in ")]}")
        # a function body or a block opened on these lines is closed by its `end`. An `if` only
        # opens a block as a statement, at the start of its line: `x = if a then b else c` has no `end`
        depth += len(re.findall(r"\b(?:function|do|repeat)\b", text)) - len(re.findall(r"\b(?:end|until)\b", text))
        if re.match(r"\s*if\b", text) and re.search(r"\bthen\b", text):
            depth += 1
        last = number
        if depth <= 0:
            complete = True
            break
    chosen = [line.expandtabs(4).rstrip() for line in lines[first:last + 1]]
    indent = min((len(line) - len(line.lstrip(" ")) for line in chosen if line.strip()), default=0)
    return first + 1, "\n".join(line[indent:] for line in chosen), complete


def usage_examples(corpus=None, reference=None):
    """name -> its examples, each {"source", "file", "line", "code"}."""
    corpus = pathlib.Path(corpus or import_examples.CORPUS)
    reference = reference or json.loads(REFERENCE.read_text(encoding="utf-8"))
    candidates = {}
    for rank, source in enumerate(RANK):
        folder = corpus / source
        if not folder.is_dir():
            continue
        for script in sorted(path for path in folder.iterdir() if path.suffix in import_examples.SCRIPT_SUFFIXES):
            reported, parses = reported_lines(script)
            if not parses:
                continue
            text = script.read_bytes().decode("utf-8", errors="replace").replace("\r\n", "\n")
            code, found = uses(text, reference)
            for name, offset in found:
                line, snippet, complete = excerpt(text, code, offset)
                count = snippet.count("\n") + 1
                if not complete or any(number in reported for number in range(line, line + count)):
                    continue        # nothing cut short, nothing sluaint has something to say about
                # the most telling first: a few lines rather than one call alone or a long block
                weight = (0 if 2 <= count <= 9 else 1, rank, count, script.name, line)
                candidates.setdefault(name, []).append((weight, {"source": source, "file": script.name, "line": line, "code": snippet}))
    examples = {}
    for name, found in candidates.items():
        kept, seen_code, seen_file = [], set(), set()
        for _weight, example in sorted(found, key=lambda item: item[0]):
            key = (example["source"], example["file"])
            if example["code"] in seen_code or key in seen_file:
                continue
            seen_code.add(example["code"])
            seen_file.add(key)
            kept.append(example)
            if len(kept) == PER_NAME:
                break
        examples[name] = kept
    return examples


def examples_document(corpus=None, reference=None):
    examples = usage_examples(corpus, reference)
    used = sorted({example["source"] for found in examples.values() for example in found})
    sources = {}
    for name in used:
        source = import_examples.SOURCES[name]
        commit, _date = import_examples.read_pin(name)
        sources[name] = {"repository": source["repo"], "commit": commit or "", "license": source["license"], "copyright": source["holder"]}
    return {"format": FORMAT, "sources": sources, "examples": examples}


# --- the notes ---------------------------------------------------------------------

def _plain(line):
    line = re.sub(r"!\[[^\]]*\]\([^)]*\)", "", line)                     # images
    line = re.sub(r"\[([^\]]+)\]\((?:[^()]|\([^)]*\))*\)", r"\1", line)  # links: their text
    line = re.sub(r"</?[A-Za-z][^>]*>", "", line)                        # HTML and components
    line = re.sub(r"\*\*([^*]+)\*\*", r"\1", line)
    line = re.sub(r"(?<![\w*])\*([^*\s][^*]*)\*(?![\w*])", r"\1", line)
    return line.replace("&lt;", "<").replace("&gt;", ">").replace("&amp;", "&").rstrip()


def page_sections(text):
    """The prose of a reference page: [{"heading", "text"}], without its code and its link lists.
    The part before the first heading is the section "Details"."""
    marker = "{/* DO NOT EDIT ABOVE THIS LINE */}"
    _before, found, body = text.partition(marker)
    if not found:
        front = re.match(r"---\n.*?\n---\n", text, re.S)
        body = text[front.end():] if front else text
    sections, heading, lines, fence = [], "Details", [], None

    def push():
        # Cut at the sub-headings. A part that only introduced code says nothing once the code is
        # gone: it goes with it. Where prose stays, a line says that code was there.
        # a line that only announced the code ("Simple usage:") goes with the code
        told = []
        for index, line in enumerate(lines):
            following = next((later for later in lines[index + 1:] if later.strip()), "")
            if line.rstrip().endswith(":") and not line.startswith("### ") and following == LEFT_OUT:
                continue
            if line == LEFT_OUT and (not told or not any(earlier.strip() for earlier in told) or told[-1] == LEFT_OUT):
                continue
            if line == LEFT_OUT:
                previous = next((earlier for earlier in reversed(lines[:index]) if earlier.strip()), "")
                if previous.rstrip().endswith(":") and not previous.startswith("### "):
                    continue
            told.append(line)
        parts, current = [], []
        for line in told:
            if line.startswith("### "):
                parts.append(current)
                current = [line[4:].strip() + ":"]
            else:
                current.append(line)
        parts.append(current)
        kept = []
        for index, part in enumerate(parts):
            prose = [line for line in part[1 if index else 0:] if line.strip() and line != LEFT_OUT]
            if prose:
                kept += part
        body_text = re.sub(r"\n{3,}", "\n\n", "\n".join(kept)).strip("\n")
        if body_text.strip() and heading.lower() not in SKIPPED_SECTIONS and not PLACEHOLDER.search(body_text):
            sections.append({"heading": heading, "text": body_text})

    for raw in body.split("\n"):
        stripped = raw.strip()
        if fence:
            if stripped.startswith(fence) and stripped.strip(fence[0]) == "":
                fence = None
                if not lines or lines[-1] != LEFT_OUT:
                    lines.append(LEFT_OUT)
            continue
        opening = re.match(r"^\s*(```+|~~~+)", raw)
        if opening:
            fence = opening.group(1)
            continue
        if re.match(r"^(import|export)\s.*;?\s*$", stripped) or re.match(r"^\{/\*.*\*/\}$", stripped) or stripped.startswith(":::"):
            continue
        title = re.match(r"^##\s+(.*?)\s*#*$", raw)
        if title:
            push()
            heading, lines = _plain(title.group(1)), []
            continue
        line = _plain(raw)
        if raw.strip() and not line.strip():
            continue                                   # a line that was only a component
        lines.append(line)
    push()
    return sections


def reference_notes(checkout, reference=None):
    """LSL name of a function or name of an event -> the notes of its page."""
    reference = reference or json.loads(REFERENCE.read_text(encoding="utf-8"))
    base = pathlib.Path(checkout) / PAGES
    wanted = sorted({("functions", entry["lsl"]) for entry in reference["functions"].values() if entry.get("lsl")}
                    | {("events", name) for name in reference["events"]})
    notes = {}
    for kind, name in wanted:
        entry = None
        for language, folder in (("SLua", "lua-reference"), ("LSL", "lsl-reference")):
            page = base / folder / kind / (name.lower() + ".mdx")
            if not page.is_file():
                continue
            text = page.read_text(encoding="utf-8", errors="replace")
            sections = page_sections(text)
            if sections:
                entry = {"page": "%s/%s/%s/%s.mdx" % (PAGES, folder, kind, name.lower()), "language": language,
                         "license": CC_BY_SA if "WikiAttribution" in text else CC_BY, "sections": sections}
                break                                   # the SLua page as soon as it says something
        if entry:
            notes[name] = entry
    return notes


def notes_document(checkout, commit, date, reference=None):
    return {
        "format": FORMAT,
        "source": {
            "repository": "secondlife/create", "commit": commit, "date": date,
            "attribution": "Documentation of Second Life by Linden Research, Inc. (create.secondlife.com). Pages marked %s are adapted "
                           "from the Second Life Wiki, copyright Linden Research, Inc. and its contributors; the others are under %s."
                           % (CC_BY_SA, CC_BY),
        },
        "notes": reference_notes(checkout, reference),
    }


def write_examples(check=False):
    text = render(examples_document())
    current = EXAMPLES.read_text(encoding="utf-8") if EXAMPLES.is_file() else ""
    if not check and current != text:
        _write(EXAMPLES, text)
    return current != text


def notes_changed(checkout):
    """Whether the pages of a checkout say something else than the notes that are written."""
    current = json.loads(NOTES.read_text(encoding="utf-8")).get("notes") if NOTES.is_file() else None
    return reference_notes(checkout) != current


def write_notes(checkout, commit, date):
    text = render(notes_document(checkout, commit, date))
    current = NOTES.read_text(encoding="utf-8") if NOTES.is_file() else ""
    if current != text:
        _write(NOTES, text)
    return current != text


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--notes-from", metavar="DIR", help="a checkout of secondlife/create: rewrite the notes from it")
    parser.add_argument("--check", action="store_true", help="write nothing; exit 1 when the examples are out of date")
    args = parser.parse_args(argv)
    changed = write_examples(check=args.check)
    document = json.loads(render(examples_document()))
    print("examples: %d names, %d examples%s" % (len(document["examples"]), sum(len(found) for found in document["examples"].values()),
                                               (", out of date" if changed else ", up to date") if args.check else ""))
    if args.notes_from and not args.check:
        commit, date = import_examples.describe(args.notes_from)
        write_notes(args.notes_from, commit, date)
        notes = json.loads(NOTES.read_text(encoding="utf-8"))["notes"]
        print("notes: %d pages, %d from the SLua reference" % (len(notes), sum(1 for entry in notes.values() if entry["language"] == "SLua")))
    return 1 if args.check and changed else 0


if __name__ == "__main__":
    sys.exit(main())
