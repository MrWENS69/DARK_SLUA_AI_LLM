#include "doc.h"

#include "examples.h"

#include "reference.h"
#include "rulelists.h"
#include "util.h"

#include <algorithm>
#include <cctype>
#include <cstdio>

namespace sluaint
{

namespace
{

const size_t kMaxPrefixMatches = 60;

struct Entry
{
    std::string name;
    const char* kind; // function, event, constant, type, removed
    const Json* data;
};

std::string lower(std::string text)
{
    std::transform(text.begin(), text.end(), text.begin(), [](unsigned char c) { return char(std::tolower(c)); });
    return text;
}

// "LLEvents:on" and "LLEvents.on" are the same name to look up.
std::string key(const std::string& name)
{
    std::string out = lower(name);
    std::replace(out.begin(), out.end(), ':', '.');
    return out;
}

std::vector<Entry> allEntries(const Reference& reference)
{
    std::vector<Entry> entries;
    const std::pair<const Json*, const char*> sections[] = {
        {reference.functions, "function"}, {reference.events, "event"},     {reference.constants, "constant"},
        {reference.types, "type"},         {reference.removed, "removed"},
    };
    for (const auto& [section, kind] : sections)
        for (const auto& [name, data] : section->object)
            entries.push_back({name, kind, &data});
    return entries;
}

// The ways a name may have been meant: as written, the LSL spelling llSay for ll.Say, a bare
// member of ll.
std::vector<std::string> spellings(const std::string& query)
{
    std::vector<std::string> out = {key(query)};
    bool qualified = query.find('.') != std::string::npos || query.find(':') != std::string::npos;
    if (!qualified && query.size() > 2 && query[0] == 'l' && query[1] == 'l' && std::isupper(static_cast<unsigned char>(query[2])))
        out.push_back("ll." + lower(query.substr(2)));
    if (!qualified)
        out.push_back("ll." + lower(query));
    return out;
}

std::string argumentLine(const Json& arg)
{
    if (!arg.isArray() || arg.array.size() < 3)
        return "";
    std::string line = "  " + arg.array[0].string;
    if (!arg.array[1].string.empty())
        line += ": " + arg.array[1].string;
    if (!arg.array[2].string.empty())
        line += " - " + arg.array[2].string;
    return line + "\n";
}

std::string number(double value)
{
    char buffer[32];
    snprintf(buffer, sizeof(buffer), "%g", value);
    return buffer;
}

std::string deprecation(const Json& data)
{
    const Json* deprecated = data.get("deprecated");
    if (!deprecated)
        return "";
    std::string line = "  deprecated";
    std::string use = deprecated->text("use"), reason = deprecated->text("reason");
    if (!use.empty())
        line += ": use " + use;
    if (!reason.empty())
        line += (use.empty() ? ": " : ". ") + reason;
    return line + "\n";
}

// The option types a signature names, so that the card of ll.HTTPRequest shows the options.
std::string optionTypes(const Reference& reference, const Json& data)
{
    std::string out;
    const Json* args = data.get("args");
    if (!args)
        return out;
    for (const Json& arg : args->array)
    {
        if (!arg.isArray() || arg.array.size() < 2)
            continue;
        const std::string& type = arg.array[1].string;
        size_t at = 0;
        while (at < type.size())
        {
            size_t start = at;
            while (at < type.size() && (std::isalnum(static_cast<unsigned char>(type[at])) || type[at] == '_'))
                ++at;
            if (at > start)
            {
                std::string word = type.substr(start, at - start);
                const Json* alias = reference.types->get(word);
                // a table of named fields: the options of a dictionary parameter, the fields of a result
                if (alias && alias->text("kind") == "type" && alias->text("definition").compare(0, 2, "{\n") == 0 &&
                    out.find("  " + word + " = ") == std::string::npos)
                    out += "  " + word + " = " + oneLine(alias->text("definition"), 1200) + "\n";
            }
            else
                ++at;
        }
    }
    return out;
}

std::string card(const Reference& reference, const Entry& entry)
{
    const Json& data = *entry.data;
    std::string out;
    std::string kind = entry.kind;

    if (kind == "function")
    {
        out += data.text("signature") + "\n";
        if (const Json* overloads = data.get("overloads"))
            for (const Json& overload : overloads->array)
                out += overload.string + "\n";
        if (!data.text("tooltip").empty())
            out += "  " + data.text("tooltip") + "\n";
        if (const Json* args = data.get("args"))
            for (const Json& arg : args->array)
                out += argumentLine(arg);
        out += optionTypes(reference, data);
        if (const Json* positions = data.get("index-args"))
        {
            std::string names;
            const Json* args = data.get("args");
            for (const Json& position : positions->array)
                if (args && size_t(position.number) < args->array.size())
                    names += (names.empty() ? "" : ", ") + args->array[size_t(position.number)].array[0].string;
            out += "  index: " + names + " count" + (positions->array.size() == 1 ? "s" : "") +
                   " from 1 (0 is an error, -1 is the last)\n";
        }
        if (data.flag("index-return"))
            out += "  result: an index counted from 1, nil when nothing is found\n";
        std::string facts;
        const Json* sleep = data.get("sleep");
        // two delays where Linden Lab gives two: which one SLua applies is not said
        if (const Json* mono = data.get("mono-sleep"))
            facts += "delay: " + number(sleep ? sleep->number : 0) + " s in LSL, " + number(mono->number) + " s in LSL compiled to Mono (not known for SLua)";
        else if (sleep)
            facts += "delay: " + number(sleep->number) + " s";
        if (const Json* energy = data.get("energy"))
            facts += std::string(facts.empty() ? "" : ", ") + "energy: " + number(energy->number);
        if (!facts.empty())
            out += "  " + facts + "\n";
        if (const Json* permissions = data.get("requires-permission"))
        {
            std::string names;
            for (const Json& permission : permissions->array)
                names += (names.empty() ? "" : ", ") + permission.string;
            out += "  requires: " + names + "\n";
        }
        if (data.flag("experience"))
            out += "  needs an experience\n";
        if (data.flag("god-mode"))
            out += "  god mode only\n";
        if (data.flag("must-use"))
            out += "  the result must be used: the call has no other effect\n";
        out += deprecation(data);
        if (!data.text("lsl").empty())
            out += "  LSL: " + data.text("lsl") + "\n";
    }
    else if (kind == "event")
    {
        out += entry.name + " (event)\n";
        out += "  " + data.text("signature") + "\n";
        if (!data.text("tooltip").empty())
            out += "  " + data.text("tooltip") + "\n";
        if (const Json* args = data.get("args"))
            for (const Json& arg : args->array)
                out += argumentLine(arg);
    }
    else if (kind == "constant")
    {
        out += entry.name;
        if (!data.text("type").empty())
            out += ": " + data.text("type");
        if (const Json* value = data.get("value"))
            out += " = " + value->string;
        out += data.flag("property") ? " (property)\n" : " (constant)\n";
        if (!data.text("tooltip").empty())
            out += "  " + data.text("tooltip") + "\n";
        if (const Json* rule = data.get("rule"))
            out += "  followed in a list by " + ruleShape(*rule) + "\n";
        out += deprecation(data);
    }
    else if (kind == "type")
    {
        out += entry.name + " (" + data.text("kind", "type") + ")\n";
        if (!data.text("definition").empty())
            out += "  " + entry.name + " = " + oneLine(data.text("definition"), 2000) + "\n";
        if (!data.text("tooltip").empty())
            out += "  " + data.text("tooltip") + "\n";
        if (const Json* members = data.get("members"))
        {
            std::string names;
            for (const Json& member : members->array)
                names += (names.empty() ? "" : ", ") + member.string;
            out += "  members: " + names + "\n";
        }
        if (data.text("kind") == "library")
            out += "  list its functions with: sluaint --doc " + entry.name + ".\n";
    }
    else
    {
        out += entry.name + " (removed from SLua, " + data.text("kind") + ")\n";
        if (!data.text("tooltip").empty())
            out += "  In LSL: " + data.text("tooltip") + "\n";
        if (entry.name.compare(0, 3, "ll.") == 0)
            if (const char* hint = removedHint(entry.name.substr(3)))
                out += std::string("  Instead: ") + hint + "\n";
        if (entry.name == "TRUE" || entry.name == "FALSE")
            out += "  Instead: true and false\n";
        if (entry.name == "state_entry" || entry.name == "state_exit")
            out += "  Instead: SLua has no states, the top-level code of the script runs when it starts\n";
        if (!data.text("llcompat").empty())
            out += "  Still there for ported scripts: " + data.text("llcompat") + "\n";
    }
    if (!data.text("url").empty())
        out += "  " + data.text("url") + "\n";
    return out;
}

// The page of Linden Lab's reference that the notes of an entry are read from: the LSL name of a
// function, the name of an event.
std::string notesPage(const Entry& entry)
{
    std::string kind = entry.kind;
    if (kind == "event")
        return entry.name;
    return kind == "function" ? entry.data->text("lsl") : std::string();
}

std::string indented(const std::string& text, const char* margin)
{
    std::string out;
    size_t start = 0;
    while (start <= text.size())
    {
        size_t end = text.find('\n', start);
        std::string line = text.substr(start, end == std::string::npos ? std::string::npos : end - start);
        out += line.empty() ? "\n" : margin + line + "\n";
        if (end == std::string::npos)
            break;
        start = end + 1;
    }
    return out;
}

// What LSL says differently: said above notes that were written for the LSL function.
const char kLslNotes[] = "The function is the same in the simulator, but the page was written for LSL: what it says about "
                         "counting from 0, TRUE and FALSE, -1 for \"not found\", lists and LSL types is not how SLua does it.";

// The lines added to a card: the examples, the notes, or one line that says there are some.
std::string extras(const Entry& entry, const DocOptions& options)
{
    const Examples& data = Examples::get();
    if (!data.error.empty())
        return std::string();
    const Json* examples = data.examplesOf(entry.name);
    std::string page = notesPage(entry);
    const Json* notes = page.empty() ? nullptr : data.notesOf(page);
    std::string out;

    if (options.examples)
    {
        if (!examples)
            out += "  examples: none in the published scripts sluaint is tested on\n";
        else
        {
            out += "  examples, from published scripts (lines sluaint reports nothing about):\n";
            for (const Json& example : examples->array)
            {
                const Json* source = data.sourceOf(example.text("source"));
                const Json* line = example.get("line");
                out += "    " + example.text("source") + "/" + example.text("file") + ":" + number(line ? line->number : 0);
                if (source)
                    out += " (" + source->text("repository") + ", " + source->text("license") + ")";
                out += "\n" + indented(example.text("code"), "      ");
            }
        }
    }
    if (options.notes)
    {
        if (!notes)
            out += "  notes: none on Linden Lab's reference page\n";
        else
        {
            bool lsl = notes->text("language") != "SLua";
            out += "  notes, from Linden Lab's " + notes->text("language") + " reference page of " + page + " (" + notes->text("license") + ")";
            out += lsl ? std::string(". ") + kLslNotes + "\n" : std::string(":\n");
            for (const Json& section : notes->get("sections")->array)
                out += "    " + section.text("heading") + "\n" + indented(section.text("text"), "      ");
        }
    }
    if (!options.examples && !options.notes && (examples || notes))
    {
        out += "  more:";
        if (examples)
            out += " " + number(double(examples->array.size())) + " example" + (examples->array.size() == 1 ? "" : "s") + " with --examples";
        if (notes)
        {
            out += examples ? ", " : " ";
            for (size_t i = 0; i < notes->get("sections")->array.size(); ++i)
                out += std::string(i ? ", " : "") + lower(notes->get("sections")->array[i].text("heading"));
            out += " with --notes";
        }
        out += "\n";
    }
    return out;
}

std::string shortLine(const Entry& entry)
{
    std::string kind = entry.kind;
    if (kind == "function" || kind == "event")
        return entry.data->text("signature");
    if (kind == "constant")
    {
        std::string line = entry.name + ": " + entry.data->text("type");
        if (const Json* value = entry.data->get("value"))
            line += " = " + oneLine(value->string, 60);
        return line;
    }
    if (kind == "type")
        return entry.name + " (" + entry.data->text("kind", "type") + ")";
    return entry.name + " (removed from SLua)";
}

std::string entryJson(const Entry& entry, const DocOptions& options)
{
    std::string out = "{\"name\": " + jsonString(entry.name) + ", \"kind\": " + jsonString(entry.kind);
    for (const auto& [name, value] : entry.data->object)
    {
        // the kind of a type or of a removed name would collide with the kind of the entry
        std::string field = name == "kind" ? (std::string(entry.kind) == "type" ? "type-kind" : "was") : name;
        out += ", " + jsonString(field) + ": " + dumpJson(value);
    }
    const Examples& data = Examples::get();
    if (options.examples && data.error.empty())
    {
        if (const Json* examples = data.examplesOf(entry.name))
        {
            out += ", \"examples\": [";
            for (size_t i = 0; i < examples->array.size(); ++i)
            {
                // each example carries where it comes from: it must not travel without it
                const Json& example = examples->array[i];
                std::string item = dumpJson(example);
                if (const Json* source = data.sourceOf(example.text("source")))
                    for (const char* field : {"repository", "commit", "license", "copyright"})
                        item.insert(item.size() - 1, ", " + jsonString(field) + ": " + jsonString(source->text(field)));
                out += (i ? ", " : "") + item;
            }
            out += "]";
        }
    }
    if (options.notes && data.error.empty())
    {
        std::string page = notesPage(entry);
        if (const Json* notes = page.empty() ? nullptr : data.notesOf(page))
            out += ", \"notes\": " + dumpJson(*notes);
    }
    return out + "}";
}

} // namespace

int showDoc(const std::vector<std::string>& names, const DocOptions& options)
{
    const bool json = options.json;
    const Reference& reference = Reference::get();
    if (!reference.error.empty())
    {
        fprintf(stderr, "sluaint: %s\n", reference.error.c_str());
        return 2;
    }
    std::vector<Entry> entries = allEntries(reference);
    std::sort(entries.begin(), entries.end(), [](const Entry& a, const Entry& b) { return a.name < b.name; });

    bool missing = false;
    std::string text;
    std::string results;
    for (const std::string& query : names)
    {
        std::vector<const Entry*> matches;
        bool exact = false;
        for (const std::string& spelling : spellings(query))
        {
            for (const Entry& entry : entries)
                if (key(entry.name) == spelling)
                    matches.push_back(&entry);
            if (!matches.empty())
            {
                exact = true;
                break;
            }
        }
        // TRUE and true are two names: when one is spelled exactly, it is the one that was asked
        if (std::any_of(matches.begin(), matches.end(), [&](const Entry* entry) { return entry->name == query; }))
            matches.erase(
                std::remove_if(matches.begin(), matches.end(), [&](const Entry* entry) { return entry->name != query; }), matches.end()
            );
        if (!exact)
        {
            // a prefix of the whole name ("ll.GetSub", "PRIM_"), or of the member ("GetSub")
            std::string wanted = key(query);
            for (const Entry& entry : entries)
            {
                std::string name = key(entry.name);
                size_t dot = name.find('.');
                bool member = dot != std::string::npos && name.compare(dot + 1, wanted.size(), wanted) == 0 &&
                              name.compare(0, 9, "llcompat.") != 0;
                if (name.compare(0, wanted.size(), wanted) == 0 || member)
                    matches.push_back(&entry);
            }
        }
        missing = missing || matches.empty();

        if (json)
        {
            results += std::string(results.empty() ? "" : ",\n") + "    {\"query\": " + jsonString(query) + ", \"exact\": " +
                       (exact ? "true" : "false") + ", \"matches\": [";
            for (size_t i = 0; i < matches.size(); ++i)
                results += std::string(i ? ",\n      " : "\n      ") + entryJson(*matches[i], options);
            results += matches.empty() ? "]}" : "\n    ]}";
            continue;
        }
        if (matches.empty())
            text += query + ": no function, event, constant or type with that name or prefix\n";
        else if (exact)
            for (const Entry* match : matches)
                text += (text.empty() ? "" : "\n") + card(reference, *match) + extras(*match, options);
        else
        {
            text += (text.empty() ? "" : "\n") + query + ": " + std::to_string(matches.size()) + " name" +
                    (matches.size() == 1 ? "" : "s") + "\n";
            for (size_t i = 0; i < matches.size() && i < kMaxPrefixMatches; ++i)
                text += "  " + shortLine(*matches[i]) + "\n";
            if (matches.size() > kMaxPrefixMatches)
                text += "  ... " + std::to_string(matches.size() - kMaxPrefixMatches) + " more, narrow the prefix\n";
        }
    }
    if (json)
    {
        text = "{\n  \"source\": " + jsonString(reference.document.text("source")) + ",\n  \"commit\": " +
               jsonString(reference.document.text("commit")) + ",\n  \"date\": " + jsonString(reference.document.text("date"));
        if (options.notes)
            if (const Json* source = Examples::get().notes.get("source"))
                text += ",\n  \"notes_source\": " + dumpJson(*source);
        text += ",\n  \"results\": [\n" + results + "\n  ]\n}\n";
    }
    fwrite(text.data(), 1, text.size(), stdout);
    return missing ? 1 : 0;
}

} // namespace sluaint
