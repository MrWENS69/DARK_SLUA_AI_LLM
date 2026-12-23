"""A reader for the YAML subset that Linden Lab's lsl-definitions files use.

Standard library only. It understands block mappings and sequences, plain,
single-quoted and double-quoted scalars (folded over continuation lines),
literal and folded block scalars, flow sequences of scalars, empty flow
collections and comments. Anchors, aliases, tags, flow mappings with content
and multiple documents are refused with a ValueError: a file that starts using
them must fail loudly here rather than be misread.

load(text) returns dicts, lists and scalars typed by the YAML 1.2 core schema
(true/false, null, integers, floats, everything else a string).
load(text, typed=False) keeps every scalar as the string that was written.
"""

import json
import re

_DQ = re.compile(r'"((?:[^"\\]|\\.)*)"\s*(?:#.*)?$')
_SQ = re.compile(r"'((?:[^']|'')*)'\s*(?:#.*)?$")
_INT = re.compile(r"[-+]?(?:0|[1-9][0-9]*)$")
_HEX = re.compile(r"0x[0-9a-fA-F]+$")
_FLOAT = re.compile(r"[-+]?(?:\.[0-9]+|[0-9]+(?:\.[0-9]*)?)(?:[eE][-+]?[0-9]+)?$")
_KEY = re.compile(r"""(?P<key>"(?:[^"\\]|\\.)*"|'(?:[^']|'')*'|[^\s'"#\[\]{},&*!|>%@`-][^#]*?|-[^\s#][^#]*?)\s*:(?:\s+(?P<rest>.*))?$""")


class _Quoted(str):
    """A scalar that was written between quotes: never typed, never a null."""


def _lines(text):
    """(indent, stripped text, is_content, raw line) for every line of the document."""
    out = []
    for raw in text.splitlines():
        if "\t" in raw[: len(raw) - len(raw.lstrip())]:
            raise ValueError("tab in indentation: %r" % raw)
        stripped = raw.strip()
        content = bool(stripped) and not stripped.startswith("#")
        out.append((len(raw) - len(raw.lstrip(" ")), stripped, content, raw))
    return out


def _strip_comment(text):
    """A plain scalar without its trailing comment (` #` starts one)."""
    match = re.search(r"(?:^|\s)#", text)
    return (text[: match.start()] if match else text).strip()


_ESCAPES = {
    "0": "\0", "a": "\a", "b": "\b", "t": "\t", "\t": "\t", "n": "\n", "v": "\v", "f": "\f", "r": "\r",
    "e": "\x1b", " ": " ", '"': '"', "/": "/", "\\": "\\", "N": "\x85", "_": "\xa0", "L": "\u2028", "P": "\u2029",
}
_HEX_ESCAPES = {"x": 2, "u": 4, "U": 8}


def _unescape(body, where):
    """The text of a double-quoted scalar, its YAML escapes decoded."""
    out, i = [], 0
    while i < len(body):
        char = body[i]
        if char != "\\":
            out.append(char)
            i += 1
            continue
        code = body[i + 1: i + 2]
        if code in _ESCAPES:
            out.append(_ESCAPES[code])
            i += 2
        elif code in _HEX_ESCAPES:
            digits = body[i + 2: i + 2 + _HEX_ESCAPES[code]]
            if len(digits) != _HEX_ESCAPES[code] or not re.fullmatch(r"[0-9a-fA-F]+", digits):
                raise ValueError("bad \\%s escape in a double-quoted scalar at line %d" % (code, where))
            out.append(chr(int(digits, 16)))
            i += 2 + len(digits)
        else:
            raise ValueError("unsupported escape \\%s in a double-quoted scalar at line %d" % (code, where))
    return "".join(out)


def _unquote(text, where):
    match = _DQ.match(text)
    if match:
        return _Quoted(_unescape(match.group(1), where))
    match = _SQ.match(text)
    if match:
        return _Quoted(match.group(1).replace("''", "'"))
    return None


def _flow(text, where):
    """A flow sequence of scalars, or an empty flow mapping."""
    text = _strip_flow_comment(text)
    if text == "{}":
        return {}
    if not (text.startswith("[") and text.endswith("]")):
        raise ValueError("unsupported flow collection at line %d: %r" % (where, text))
    items, current, quote, depth = [], "", None, 0
    for char in text[1:-1]:
        if quote:
            current += char
            if char == quote:
                quote = None
        elif char in "'\"":
            quote = char
            current += char
        elif char in "[{":
            depth += 1
            current += char
        elif char in "]}":
            depth -= 1
            current += char
        elif char == "," and depth == 0:
            items.append(current.strip())
            current = ""
        else:
            current += char
    if current.strip():
        items.append(current.strip())
    result = []
    for item in items:
        if item.startswith(("[", "{")):
            raise ValueError("nested flow collection at line %d: %r" % (where, text))
        quoted = _unquote(item, where)
        result.append(item if quoted is None else quoted)
    return result


def _strip_flow_comment(text):
    quote = None
    for index, char in enumerate(text):
        if quote:
            if char == quote:
                quote = None
        elif char in "'\"":
            quote = char
        elif char == "#" and index and text[index - 1].isspace():
            return text[:index].strip()
    return text.strip()


class _Parser:
    def __init__(self, text):
        self.lines = _lines(text)

    def next_content(self, i):
        while i < len(self.lines) and not self.lines[i][2]:
            i += 1
        return i

    def scalar(self, i, indent, rest):
        """The scalar starting with `rest` on line i, whose parent key sits at `indent`."""
        where = i + 1
        if rest[0] in "[{":
            text, j = rest, i + 1
            while _strip_flow_comment(text)[-1:] not in "]}" or text.count("[") > text.count("]"):
                if j >= len(self.lines):
                    raise ValueError("unterminated flow collection at line %d" % where)
                text += " " + self.lines[j][1]
                j += 1
            return _flow(text, where), j
        if rest[0] in "'\"":
            text, j = rest, i + 1
            while _unquote(text, where) is None:
                if j >= len(self.lines):
                    raise ValueError("unterminated quoted scalar at line %d" % where)
                following = self.lines[j][1]
                escaped_break = rest[0] == '"' and (len(text) - len(text.rstrip("\\"))) % 2 == 1
                if escaped_break:
                    text = text[:-1] + following            # a backslash at the end of a line joins the next one
                elif not following:
                    text += "\n"                            # a blank line inside quotes is a line break
                elif text.endswith("\n"):
                    text += following
                else:
                    text += " " + following                 # any other line break folds to one space
                j += 1
            return _unquote(text, where), j
        if re.match(r"[|>][-+]?\s*(?:#.*)?$", rest):
            block, j = [], i + 1
            while j < len(self.lines) and (not self.lines[j][1] or self.lines[j][0] > indent):
                block.append(self.lines[j])
                j += 1
            while block and not block[-1][1]:
                block.pop()
            base = min((b[0] for b in block if b[1]), default=0)
            texts = [b[3][base:] if b[1] else "" for b in block]
            keep = "" if rest[1:2] == "-" else "\n"
            if rest[0] == "|":
                return _Quoted("\n".join(texts) + (keep if texts else "")), j
            folded, previous_blank = "", True
            for line in texts:
                if not line:
                    folded += "\n"
                    previous_blank = True
                else:
                    folded += ("" if previous_blank else " ") + line
                    previous_blank = False
            return _Quoted(folded + (keep if texts else "")), j
        if rest[0] in "&*!%@`" or rest.startswith(("? ", "- ")):
            raise ValueError("unsupported YAML syntax at line %d: %r" % (where, rest))
        parts, j = [_strip_comment(rest)], i + 1
        while j < len(self.lines):
            line_indent, text, content, _raw = self.lines[j]
            if not text:
                k = self.next_content(j)          # a blank line inside a plain scalar is a line break
                if k < len(self.lines) and self.lines[k][0] > indent and not self.lines[k][1].startswith("#"):
                    parts.append("\n")
                    j = k
                    continue
                break
            if not content or line_indent <= indent:
                break
            parts.append(_strip_comment(text))
            j += 1
        out = ""
        for part in parts:
            if part == "\n":
                out += "\n"
            elif out and not out.endswith("\n"):
                out += " " + part
            else:
                out += part
        return out, j

    def block(self, i, indent):
        """The mapping or sequence whose entries sit at column >= indent."""
        i = self.next_content(i)
        if i >= len(self.lines) or self.lines[i][0] < indent:
            return None, i
        text = self.lines[i][1]
        if text == "-" or text.startswith("- "):
            return self.sequence(i, self.lines[i][0])
        if _KEY.match(text):
            return self.mapping(i, self.lines[i][0])
        return self.scalar(i, indent - 1, text)

    def mapping(self, i, indent):
        result = {}
        while True:
            i = self.next_content(i)
            if i >= len(self.lines) or self.lines[i][0] != indent:
                if i < len(self.lines) and self.lines[i][0] > indent:
                    raise ValueError("unexpected indentation at line %d" % (i + 1))
                return result, i
            text = self.lines[i][1]
            if text == "-" or text.startswith("- "):
                return result, i
            match = _KEY.match(text)
            if not match:
                raise ValueError("unexpected YAML line %d: %r" % (i + 1, text))
            key = match.group("key").strip()
            quoted = _unquote(key, i + 1)
            key = str(key if quoted is None else quoted)
            if key in result:
                raise ValueError("duplicate key %r at line %d" % (key, i + 1))
            rest = (match.group("rest") or "").strip()
            if rest and not rest.startswith("#"):
                result[key], i = self.scalar(i, indent, rest)
                continue
            j = self.next_content(i + 1)
            if j < len(self.lines) and self.lines[j][0] > indent:
                result[key], i = self.block(j, self.lines[j][0])
            elif j < len(self.lines) and self.lines[j][0] == indent and (
                self.lines[j][1] == "-" or self.lines[j][1].startswith("- ")
            ):
                result[key], i = self.sequence(j, indent)       # a sequence at its key's own indentation
            else:
                result[key], i = None, i + 1

    def sequence(self, i, indent):
        result = []
        while True:
            i = self.next_content(i)
            if i >= len(self.lines) or self.lines[i][0] != indent:
                return result, i
            text = self.lines[i][1]
            if not (text == "-" or text.startswith("- ")):
                return result, i
            rest = text[1:].lstrip()
            if not rest or rest.startswith("#"):
                value, i = self.block(i + 1, indent + 1)
                result.append(value)
                continue
            item_indent = indent + len(text) - len(rest)
            if rest == "-" or rest.startswith("- "):
                raise ValueError("nested sequence on one line at line %d" % (i + 1))
            if rest[0] not in "'\"[{|>" and _KEY.match(rest):
                # the first key of a mapping sits on the dash line
                self.lines[i] = (item_indent, rest, True, " " * item_indent + rest)
                value, i = self.mapping(i, item_indent)
                result.append(value)
            else:
                value, i = self.scalar(i, indent, rest)
                result.append(value)


def _typed(value):
    if isinstance(value, dict):
        return {key: _typed(item) for key, item in value.items()}
    if isinstance(value, list):
        return [_typed(item) for item in value]
    if value is None or isinstance(value, _Quoted):
        return None if value is None else str(value)
    if value in ("null", "Null", "NULL", "~", ""):
        return None
    if value in ("true", "True", "TRUE"):
        return True
    if value in ("false", "False", "FALSE"):
        return False
    if _INT.match(value):
        return int(value)
    if _HEX.match(value):
        return int(value, 16)
    if _FLOAT.match(value):
        return float(value)
    return value


def _plain(value):
    if isinstance(value, dict):
        return {key: _plain(item) for key, item in value.items()}
    if isinstance(value, list):
        return [_plain(item) for item in value]
    return "" if value is None else str(value)


def load(text, typed=True):
    """The document as dicts, lists and scalars."""
    if text.startswith("\ufeff"):
        text = text[1:]
    parser = _Parser(text)
    start = parser.next_content(0)
    if start < len(parser.lines) and re.match(r"%YAML 1\.[12]$", parser.lines[start][1]):
        parser.lines[start] = (0, "", False, "")        # the version directive of a single document
        start = parser.next_content(start)
    if start < len(parser.lines) and parser.lines[start][1] == "---":
        parser.lines[start] = (0, "", False, "")        # and its start marker
    for indent, stripped, content, _raw in parser.lines:
        if content and indent == 0 and (stripped in ("---", "...") or stripped.startswith(("--- ", "%"))):
            raise ValueError("several documents and other directives are not supported")
    value, i = parser.block(0, 0)
    i = parser.next_content(i)
    if i < len(parser.lines):
        raise ValueError("unexpected content at line %d: %r" % (i + 1, parser.lines[i][1]))
    return _typed(value) if typed else _plain(value)
