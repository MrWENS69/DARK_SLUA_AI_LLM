#!/usr/bin/env python3
"""Refresh definitions/ from Linden Lab's secondlife/lsl-definitions.

Everything sluaint knows about Second Life comes from that repository (MIT
license): the type definitions the checker loads, and the reference behind
`sluaint --doc` and the Second Life specific rules.

    python tools/update_definitions.py                 # main branch
    python tools/update_definitions.py --ref <sha>     # any git ref
    python tools/update_definitions.py --from-dir DIR  # a local checkout, offline
    python tools/update_definitions.py --check         # exit 1 when a refresh would change a file

Files written, all under definitions/:

    secondlife.d.luau            verbatim, for the old Luau type solver
    secondlife_newsolver.d.luau  verbatim, for the new Luau type solver
    slua_doc.json                generated: functions, events, constants, types
    VERSION.txt                  the source commit

Requires Python 3.8+, standard library only.
"""

import argparse
import json
import os
import pathlib
import re
import subprocess
import sys
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import miniyaml  # noqa: E402  (same folder)

REPO = "secondlife/lsl-definitions"
ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "definitions"
MAX_DOWNLOAD = 8000000
DOC_FORMAT = 1

# path in lsl-definitions -> file kept verbatim in definitions/
VERBATIM = {
    "generated/secondlife.d.luau": "secondlife.d.luau",
    "generated/secondlife_newsolver.d.luau": "secondlife_newsolver.d.luau",
}
# read to build slua_doc.json, not kept
SOURCES = ("generated/slua_definitions.yaml", "lsl_definitions.yaml", "generated/secondlife.docs.json")

# control characters and the Unicode characters that reorder or hide text: none belongs in a definition
_FORBIDDEN = re.compile("[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f\u2028\u2029\u202a-\u202e\u2066-\u2069\ufeff]")

MULTI_EVENT_ARG = "One DetectedEvent per touch, collision, damage or sensed object."
LL_MODULES = ("ll", "llcompat")
# LSL type names as SLua spells them
LSL_TYPES = {"integer": "number", "float": "number", "key": "uuid", "rotation": "quaternion", "list": "list"}


def _write(path, text):
    """LF line endings on every platform."""
    with open(path, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)


class _TokenStaysHome(urllib.request.HTTPRedirectHandler):
    """A redirect to another host does not carry the GitHub token along."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        new = urllib.request.HTTPRedirectHandler.redirect_request(self, req, fp, code, msg, headers, newurl)
        if new is not None and urllib.parse.urlsplit(newurl).netloc != urllib.parse.urlsplit(req.full_url).netloc:
            new.remove_header("Authorization")
        return new


_OPENER = urllib.request.build_opener(_TokenStaysHome())


def fetch(url, limit=MAX_DOWNLOAD):
    """The body of url, at most limit bytes."""
    headers = {"User-Agent": "sluaint-update-definitions"}
    token = os.environ.get("GITHUB_TOKEN")
    if token and url.startswith("https://api.github.com/"):
        headers["Authorization"] = "Bearer " + token          # 5000 requests an hour instead of 60
    with _OPENER.open(urllib.request.Request(url, headers=headers), timeout=60) as resp:
        data = resp.read(limit + 1)
    if len(data) > limit:
        raise ValueError("download over %d bytes: %s" % (limit, url))
    return data


def check_text(name, text):
    """Refuse a file with characters that have no business in a definition."""
    match = _FORBIDDEN.search(text)
    if match:
        line = text.count("\n", 0, match.start()) + 1
        raise ValueError("%s: forbidden character U+%04X at line %d" % (name, ord(match.group()), line))
    return text


def load_remote(ref):
    """(files, commit, date) from GitHub at ref."""
    info = json.loads(fetch("https://api.github.com/repos/%s/commits/%s" % (REPO, urllib.parse.quote(ref, safe=""))))
    commit = info["sha"]
    if not re.fullmatch(r"[0-9a-f]{40}", commit):
        raise ValueError("unexpected commit id: %r" % commit)
    date = info["commit"]["committer"]["date"][:10]
    files = {}
    for path in tuple(VERBATIM) + SOURCES:
        url = "https://raw.githubusercontent.com/%s/%s/%s" % (REPO, commit, path)
        files[path] = fetch(url).decode("utf-8")
    return files, commit, date


def load_local(directory):
    """(files, commit, date) from a checkout of lsl-definitions."""
    directory = pathlib.Path(directory)
    files = {}
    for path in tuple(VERBATIM) + SOURCES:
        files[path] = (directory / path).read_text(encoding="utf-8")

    def git(*args):
        return subprocess.run(
            ("git", "-C", str(directory)) + args, check=True, capture_output=True, text=True,
            env=dict(os.environ, TZ="UTC"),
        ).stdout.strip()

    commit = git("rev-parse", "HEAD")
    date = git("log", "-1", "--format=%cd", "--date=format-local:%Y-%m-%d")
    return files, commit, date


# --- building slua_doc.json ------------------------------------------------

def _text(value):
    """A tooltip on one line, with single spaces."""
    return " ".join(str(value or "").split())


def _signature(name, parameters, ret, method=False):
    shown = [p for p in parameters if not (method and p.get("name") == "self")]
    parts = []
    for param in shown:
        if param.get("type"):
            parts.append("%s: %s" % (param["name"], param["type"]))
        else:
            parts.append(param["name"])
    return "%s(%s)%s" % (name, ", ".join(parts), ": " + ret if ret else "")


def _deprecated(value):
    if not value:
        return None
    if value is True:
        return {}
    out = {}
    for key in ("use", "reason"):
        if value.get(key):
            out[key] = _text(value[key])
    return out


def _function(qualified, func, method=False):
    """The doc entry of one function or method of generated/slua_definitions.yaml."""
    params = func.get("parameters") or []
    ret = _text(func.get("return-type"))
    entry = {
        "signature": _signature(qualified, params, ret, method),
        "args": [
            [p["name"], _text(p.get("type")), _text(p.get("comment"))]
            for p in params if not (method and p.get("name") == "self")
        ],
        "return": ret,
        "tooltip": _text(func.get("comment")),
    }
    overloads = func.get("overloads") or []
    if overloads:
        entry["overloads"] = [
            _signature(qualified, o.get("parameters") or [], _text(o.get("return-type")), method) for o in overloads
        ]
    deprecated = _deprecated(func.get("deprecated"))
    if deprecated is not None:
        entry["deprecated"] = deprecated
    if func.get("must-use"):
        entry["must-use"] = True
    return entry


def _split_params(text):
    """`a: T, b: {x: U}` split on the commas outside brackets."""
    parts, current, depth = [], "", 0
    for char in text:
        if char in "({[<":
            depth += 1
        elif char in ")}]>":
            depth -= 1
        if char == "," and depth == 0:
            parts.append(current.strip())
            current = ""
        else:
            current += char
    if current.strip():
        parts.append(current.strip())
    return parts


_HANDLER = re.compile(r"\(\((?P<params>.*)\) -> \(\)\)\?$")


def _event(name, prop, lsl_event):
    """The doc entry of one event, from its typed LLEvents property."""
    kind = _text(prop.get("type"))
    tooltips = {}
    for arg in (lsl_event or {}).get("arguments") or []:
        for arg_name, arg_data in arg.items():
            tooltips[arg_name] = _text((arg_data or {}).get("tooltip"))
    if kind == "LLMultiEventHandler?":
        args = [["events", "{DetectedEvent}", MULTI_EVENT_ARG]]
        multi = True
    else:
        match = _HANDLER.match(kind)
        if not match:
            raise ValueError("event %s: unexpected handler type %r" % (name, kind))
        args = []
        for part in _split_params(match.group("params")):
            arg_name, _sep, arg_type = part.partition(":")
            args.append([arg_name.strip(), arg_type.strip(), tooltips.get(arg_name.strip(), "")])
        multi = False
    params = ", ".join("%s: %s" % (a[0], a[1]) for a in args)
    entry = {
        "signature": 'LLEvents:on("%s", function(%s) end)' % (name, params),
        "args": args,
        "tooltip": _text(prop.get("comment")),
    }
    if multi:
        entry["multi"] = True
    return entry


def _bound(value):
    """A limit of a rule value: a number, or the text "<0,0,0>" of a vector as a list."""
    if isinstance(value, str):
        return [float(part) for part in value.strip().strip("<>").split(",")]
    return float(value)


def _rule_value(source, name):
    """One value that follows a flag in a rule list: {name, type} with what is known of it."""
    value = {"name": name, "type": str(source["value-type"])}
    limits = source.get("range")
    if limits:
        value["min"], value["max"] = _bound(limits[0]), _bound(limits[1])
    # "arg": given when the parameter is read too, like the face; "read": only there when it is read
    if source.get("access"):
        value["access"] = str(source["access"])
    return value


def _rule(name, source, enums, lsl_constants):
    """What follows a flag such as PRIM_COLOR in the lists that take it; None when it is not told."""
    if source.get("values"):
        values = [_rule_value(value, str(value["name"])) for value in source["values"]]
    elif source.get("value-type"):
        values = [_rule_value(source, "value")]
    else:
        return None
    rule = {"values": values}
    # the kinds of a parameter whose values depend on the first one: PRIM_TYPE, then PRIM_TYPE_BOX...
    kind = source.get("enum")
    if kind and (enums.get(kind) or {}).get("type") == "enum":
        kinds = sorted(other for other, data in lsl_constants.items() if kind in _groups(data) and data.get("values"))
        if kinds:
            rule["kinds"] = kinds
    return rule


def _groups(source):
    groups = source.get("member-of") or []
    return [groups] if isinstance(groups, str) else list(groups)


def _add_rules(constants, lsl):
    """The rule lists: which flags each one takes, and the values that follow a flag."""
    enums = lsl.get("enums") or {}
    lsl_constants = lsl.get("constants") or {}
    lists = {name for name, data in enums.items() if data.get("type") in ("param-list", "param-dict")}
    kinds = set()
    for name, source in lsl_constants.items():
        entry = constants.get(name)
        groups = sorted(lists.intersection(_groups(source)))
        if entry is None or not groups:
            continue
        entry["lists"] = groups
        rule = _rule(name, source, enums, lsl_constants)
        if rule:
            entry["rule"] = rule
            kinds.update(rule.get("kinds") or [])
    for name in kinds:
        constants[name]["rule"] = _rule(name, lsl_constants[name], enums, lsl_constants)
    # the flags whose values may be "", which clears them
    for ruleset in (lsl.get("builder-rulesets") or {}).values():
        prefix = (enums.get(ruleset.get("enum")) or {}).get("prefix") or ""
        rules = ruleset.get("rules")
        for name, rule in (rules.items() if isinstance(rules, dict) else ()):
            if (rule or {}).get("nullable") and (constants.get(prefix + name) or {}).get("rule"):
                constants[prefix + name]["rule"]["clearable"] = True


def build_doc(slua, lsl, links, commit, date):
    """slua_doc.json as a dict, from the three parsed source files."""
    functions, constants, types, events, removed = {}, {}, {}, {}, {}

    def link(qualified):
        return (links.get("@sl-slua/global/" + qualified) or {}).get("learn_more_link", "")

    def add_function(qualified, func, method=False):
        entry = _function(qualified, func, method)
        url = link(qualified)
        if url:
            entry["url"] = url
        if qualified in functions:
            raise ValueError("duplicate function %s" % qualified)
        functions[qualified] = entry
        return entry

    lsl_functions = lsl.get("functions") or {}
    lsl_events = lsl.get("events") or {}

    for func in slua.get("functions") or []:
        if func.get("slua-removed"):
            removed[func["name"]] = {"kind": "function", "tooltip": _text(func.get("comment"))}
            continue
        add_function(func["name"], func)

    for module in slua.get("modules") or []:
        name = module["name"]
        if module.get("comment"):
            types[name] = {"kind": "library", "tooltip": _text(module["comment"])}
        for const in module.get("constants") or []:
            entry = {"type": _text(const.get("type")), "tooltip": _text(const.get("comment"))}
            if const.get("value") is not None:
                entry["value"] = str(const["value"])
            constants["%s.%s" % (name, const["name"])] = entry
        for func in module.get("functions") or []:
            source = lsl_functions.get("ll" + func["name"]) if name in LL_MODULES else None
            if source is not None and source.get("private"):
                continue                      # not offered to scripts, and absent from the type definitions
            entry = add_function("%s.%s" % (name, func["name"]), func)
            if source is None:
                continue
            entry["lsl"] = "ll" + func["name"]
            if source.get("sleep"):
                entry["sleep"] = float(source["sleep"])
            # Linden Lab gives a second delay for scripts compiled to Mono where it is not the same, and
            # does not say which one SLua applies: both are kept, --doc shows both.
            if source.get("mono-sleep") is not None and float(source["mono-sleep"]) != float(source.get("sleep") or 0):
                entry["mono-sleep"] = float(source["mono-sleep"])
            if source.get("energy") is not None:
                entry["energy"] = float(source["energy"])
            for flag in ("pure", "experience", "linden-experience", "god-mode"):
                if source.get(flag):
                    entry[flag] = True
            if source.get("requires-permission"):
                entry["requires-permission"] = list(source["requires-permission"])
            # the parameter (from 0) that is a list of flags, and which flags: to write, or to read
            for position, arg in enumerate(source.get("arguments") or []):
                for arg_data in arg.values():
                    for key, semantics in (("writes", "param-semantics"), ("reads", "param-get-semantics")):
                        if (arg_data or {}).get(semantics):
                            entry[key] = [position, str(arg_data[semantics])]
            if name == "ll":
                # positions (from 0) of the parameters that take a 1-based index in SLua
                names = [p["name"] for p in func.get("parameters") or []]
                index_args = []
                for arg in source.get("arguments") or []:
                    for arg_name, arg_data in arg.items():
                        if (arg_data or {}).get("index-semantics"):
                            if arg_name not in names:
                                raise ValueError("ll.%s: index parameter %s not found" % (func["name"], arg_name))
                            index_args.append(names.index(arg_name))
                if index_args:
                    entry["index-args"] = index_args
                if source.get("index-semantics"):
                    entry["index-return"] = True

    for lsl_name, source in sorted(lsl_functions.items()):
        if source.get("slua-removed") and lsl_name.startswith("ll"):
            short = lsl_name[2:]
            entry = {"kind": "function", "lsl": lsl_name, "tooltip": _text(source.get("tooltip"))}
            if "llcompat." + short in functions:
                entry["llcompat"] = "llcompat." + short
            removed["ll." + short] = entry
            functions.pop("ll." + short, None)

    for group in ("base-classes", "classes"):
        for cls in slua.get(group) or []:
            name = cls["name"]
            members = []
            is_events = name == "LLEvents"
            for prop in cls.get("properties") or []:
                if is_events:
                    if (lsl_events.get(prop["name"]) or {}).get("slua-removed"):
                        continue
                    events[prop["name"]] = _event(prop["name"], prop, lsl_events.get(prop["name"]))
                    continue
                members.append("%s: %s" % (prop["name"], _text(prop.get("type"))))
                constants["%s.%s" % (name, prop["name"])] = {
                    "type": _text(prop.get("type")), "tooltip": _text(prop.get("comment")), "property": True,
                }
            for method in (cls.get("methods") or []) + (cls.get("functions") or []):
                if method["name"].startswith("__"):
                    continue
                is_method = any(p.get("name") == "self" for p in method.get("parameters") or [])
                qualified = "%s%s%s" % (name, ":" if is_method else ".", method["name"])
                add_function(qualified, method, method=is_method)
                members.append(method["name"] + "()")
            entry = {"kind": "class", "tooltip": _text(cls.get("comment"))}
            if members:
                entry["members"] = members
            types[name] = entry

    for name, source in sorted(lsl_events.items()):
        if source.get("slua-removed"):
            removed[name] = {"kind": "event", "tooltip": _text(source.get("tooltip"))}

    for alias in slua.get("type-aliases") or []:
        entry = {"kind": "type", "definition": str(alias.get("definition") or "").strip()}
        if alias.get("comment"):
            entry["tooltip"] = _text(alias["comment"])
        types[alias["name"]] = entry

    for variable in slua.get("global-variables") or []:
        constants[variable["name"]] = {
            "type": _text(variable.get("type")), "tooltip": _text(variable.get("comment")), "global": True,
        }

    lsl_constants = lsl.get("constants") or {}
    for group in ("constants", "builtin-constants"):
        for const in slua.get(group) or []:
            source = lsl_constants.get(const["name"]) or {}
            if source.get("private"):
                continue                      # absent from the type definitions too
            entry = {"type": _text(const.get("type")), "tooltip": _text(const.get("comment"))}
            if const.get("value") is not None:
                entry["value"] = str(const["value"])
            deprecated = source.get("slua-deprecated") or source.get("deprecated")
            if deprecated:
                entry["deprecated"] = _deprecated(deprecated if isinstance(deprecated, dict) else True)
            constants[const["name"]] = entry

    for name, source in sorted(lsl_constants.items()):
        if source.get("private") or name in constants:
            continue
        if source.get("slua-removed"):
            removed[name] = {"kind": "constant", "tooltip": _text(source.get("tooltip"))}
            continue
        # the generated SLua file can lag behind the canonical one: take the constant from there
        lsl_type = str(source.get("slua-type") or source.get("type") or "")
        entry = {"type": LSL_TYPES.get(lsl_type, lsl_type), "tooltip": _text(source.get("tooltip"))}
        if source.get("value") is not None:
            entry["value"] = str(source["value"])
        deprecated = source.get("slua-deprecated") or source.get("deprecated")
        if deprecated:
            entry["deprecated"] = _deprecated(deprecated if isinstance(deprecated, dict) else True)
        constants[name] = entry

    _add_rules(constants, lsl)

    for required, found in (("ll.Say", functions), ("listen", events), ("PUBLIC_CHANNEL", constants),
                            ("HttpRequestParams", types), ("ll.SetTimerEvent", removed)):
        if required not in found:
            raise ValueError("the definitions no longer contain %s: the format changed" % required)

    return {
        "format": DOC_FORMAT,
        "source": "https://github.com/" + REPO,
        "commit": commit,
        "date": date,
        "functions": functions,
        "events": events,
        "constants": constants,
        "types": types,
        "removed": removed,
    }


def render_doc(doc):
    """One entry per line, sorted: small diffs when the definitions change."""
    lines = ["{"]
    for key in ("format", "source", "commit", "date"):
        lines.append("%s: %s," % (json.dumps(key), json.dumps(doc[key])))
    sections = ("functions", "events", "constants", "types", "removed")
    for index, section in enumerate(sections):
        lines.append("%s: {" % json.dumps(section))
        names = sorted(doc[section])
        for position, name in enumerate(names):
            body = json.dumps(doc[section][name], ensure_ascii=False, sort_keys=True, separators=(",", ":"))
            lines.append("%s:%s%s" % (json.dumps(name), body, "," if position + 1 < len(names) else ""))
        lines.append("}" + ("," if index + 1 < len(sections) else ""))
    lines.append("}")
    return "\n".join(lines) + "\n"


def render_version(commit, date):
    return "Source: https://github.com/%s\nCommit: %s\nDate: %s\n" % (REPO, commit, date)


def build_outputs(files, commit, date):
    """{file name under definitions/: content}."""
    for path, text in files.items():
        check_text(path, text)
    outputs = {}
    for path, name in VERBATIM.items():
        text = files[path]
        if "declare ll:" not in text or "declare LLEvents:" not in text:
            raise ValueError("%s does not look like the Second Life definitions" % path)
        outputs[name] = text if text.endswith("\n") else text + "\n"
    slua = miniyaml.load(files["generated/slua_definitions.yaml"])
    lsl = miniyaml.load(files["lsl_definitions.yaml"])
    links = json.loads(files["generated/secondlife.docs.json"])
    outputs["slua_doc.json"] = render_doc(build_doc(slua, lsl, links, commit, date))
    outputs["VERSION.txt"] = render_version(commit, date)
    return outputs


def summary(old_text, new_text):
    """What changed between two slua_doc.json texts, in a few lines."""
    try:
        old = json.loads(old_text) if old_text else {}
    except ValueError:
        old = {}
    new = json.loads(new_text)
    lines = []
    for section in ("functions", "events", "constants", "types", "removed"):
        before, after = old.get(section) or {}, new.get(section) or {}
        added = sorted(set(after) - set(before))
        gone = sorted(set(before) - set(after))
        changed = sorted(name for name in set(before) & set(after) if before[name] != after[name])
        lines.append("%s: %d (+%d -%d, %d changed)" % (section, len(after), len(added), len(gone), len(changed)))
        for label, names in (("added", added), ("removed", gone)):
            if names:
                shown = ", ".join(names[:20]) + (", ..." if len(names) > 20 else "")
                lines.append("  %s: %s" % (label, shown))
    return "\n".join(lines)


def _measures(doc):
    """The sizes that tell whether a reference still holds what the rules of sluaint read in it."""
    functions = doc.get("functions") or {}
    events = doc.get("events") or {}
    types = doc.get("types") or {}
    return {
        "functions": len(functions),
        "events": len(events),
        "constants": len(doc.get("constants") or {}),
        "types": len(types),
        "functions with an index parameter": sum(1 for entry in functions.values() if entry.get("index-args")),
        "events that carry several detections": sum(1 for entry in events.values() if entry.get("multi")),
        "flags of a rule list": sum(1 for entry in (doc.get("constants") or {}).values() if entry.get("rule")),
        "option tables": sum(1 for entry in types.values() if str(entry.get("definition") or "").startswith("{")),
    }


def implausible(old_text, new_text):
    """Why the new reference looks gutted next to the committed one; nothing when it does not.

    Linden Lab adds to the library and now and then removes a name. A refresh that loses more than
    a tenth of anything, or all of what a rule reads, means the format of the definitions changed
    under this script: it must be read by a person, not published.
    """
    try:
        old = _measures(json.loads(old_text)) if old_text else {}
    except ValueError:
        old = {}
    new = _measures(json.loads(new_text))
    reasons = []
    for name, after in new.items():
        before = old.get(name, 0)
        if before and after * 10 < before * 9:
            reasons.append("%s: %d, there were %d" % (name, after, before))
    return reasons


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--ref", default="main", help="git ref of %s (default: main)" % REPO)
    parser.add_argument("--force", action="store_true",
                        help="write the files even when the new definitions hold much less than the current ones")
    parser.add_argument("--from-dir", metavar="DIR", help="a local checkout of %s instead of a download" % REPO)
    parser.add_argument("--check", action="store_true", help="write nothing; exit 1 when a file would change")
    parser.add_argument("--out", default=str(OUT), metavar="DIR",
                        help="write the files to DIR instead of definitions/, to try them with sluaint --definitions=DIR")
    args = parser.parse_args(argv)
    out = pathlib.Path(args.out)

    files, commit, date = load_local(args.from_dir) if args.from_dir else load_remote(args.ref)
    outputs = build_outputs(files, commit, date)

    old_doc = (out / "slua_doc.json").read_text(encoding="utf-8") if (out / "slua_doc.json").exists() else ""
    changed = []
    for name, text in sorted(outputs.items()):
        path = out / name
        if not path.exists() or path.read_text(encoding="utf-8") != text:
            changed.append(name)
    print("lsl-definitions %s (%s)" % (commit[:12], date))
    print(summary(old_doc, outputs["slua_doc.json"]))
    if args.check:
        print("up to date" if not changed else "would change: " + ", ".join(changed))
        return 1 if changed else 0
    reasons = implausible(old_doc, outputs["slua_doc.json"])
    if reasons and not args.force:
        print("REFUSED: the new definitions hold much less than the current ones (%s)." % "; ".join(reasons), file=sys.stderr)
        print("Read what changed in %s, then fix this script or run it again with --force." % REPO, file=sys.stderr)
        return 3
    out.mkdir(parents=True, exist_ok=True)
    for name in changed:
        _write(out / name, outputs[name])
    print("written: " + (", ".join(changed) if changed else "nothing, already up to date"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
