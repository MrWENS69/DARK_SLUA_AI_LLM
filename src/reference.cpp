#include "reference.h"

#include "definitions.h"

#include <cctype>
#include <cstring>

namespace sluaint
{

namespace
{

// The names of the fields of `{\n  accept: {string}?,\n  method: string?,\n}`.
std::set<std::string> fieldsOf(const std::string& definition)
{
    std::set<std::string> fields;
    int depth = 0;
    size_t i = 0;
    while (i < definition.size())
    {
        char c = definition[i];
        if (c == '{' || c == '(' || c == '[' || c == '<')
            ++depth;
        else if (c == '}' || c == ')' || c == ']' || c == '>')
            --depth;
        else if (depth == 1 && (isalpha(static_cast<unsigned char>(c)) || c == '_'))
        {
            size_t start = i;
            while (i < definition.size() && (isalnum(static_cast<unsigned char>(definition[i])) || definition[i] == '_'))
                ++i;
            size_t after = i;
            while (after < definition.size() && definition[after] == ' ')
                ++after;
            if (after < definition.size() && definition[after] == ':')
                fields.insert(definition.substr(start, i - start));
            // skip the rest of this field: up to the comma that closes it
            int inner = 0;
            while (i < definition.size())
            {
                char d = definition[i];
                if (d == '{' || d == '(' || d == '[' || d == '<')
                    ++inner;
                else if (d == '}' || d == ')' || d == ']' || d == '>')
                {
                    if (inner == 0)
                        break;
                    --inner;
                }
                else if (d == ',' && inner == 0)
                    break;
                ++i;
            }
            continue;
        }
        ++i;
    }
    return fields;
}

// `list | HttpRequestParams` -> "HttpRequestParams" when it is the dictionary form of a list parameter.
std::string optionType(const std::string& type)
{
    static const char prefix[] = "list | ";
    if (type.compare(0, sizeof(prefix) - 1, prefix) != 0)
        return "";
    std::string name = type.substr(sizeof(prefix) - 1);
    for (char c : name)
        if (!isalnum(static_cast<unsigned char>(c)) && c != '_')
            return "";
    return name;
}

} // namespace

const char* removedHint(const std::string& member)
{
    static const std::pair<const char*, const char*> hints[] = {
        {"SetTimerEvent", "use LLTimers:every(seconds, handler) or LLTimers:once(seconds, handler)"},
        {"ResetTime", "keep your own start time, from ll.GetTime() or os.clock()"},
        {"GetAndResetTime", "keep your own start time, from ll.GetTime() or os.clock()"},
        {"SetMemoryLimit", "an SLua script cannot change its memory limit"},
    };
    for (const auto& [name, hint] : hints)
        if (member == name)
            return hint;
    return nullptr;
}

const Json* Reference::function(const std::string& name) const
{
    return functions ? functions->get(name) : nullptr;
}

const Reference& Reference::get()
{
    static const Reference instance = []
    {
        Reference reference;
        if (!parseJson(definitionReference(), reference.document, reference.error))
        {
            reference.error = "the reference (slua_doc.json) is not valid JSON: " + reference.error;
            return reference;
        }
        // the layout of the reference this binary was written for: another one would be misread
        const Json* format = reference.document.get("format");
        if (!format || format->kind != Json::Kind::Number || int(format->number) != 1)
        {
            reference.error = "the reference (slua_doc.json) is not in format 1, the one this sluaint reads: take a sluaint as recent as the definitions";
            return reference;
        }
        reference.functions = reference.document.get("functions");
        reference.events = reference.document.get("events");
        reference.constants = reference.document.get("constants");
        reference.types = reference.document.get("types");
        reference.removed = reference.document.get("removed");
        if (!reference.functions || !reference.events || !reference.constants || !reference.types || !reference.removed)
        {
            reference.error = "the reference (slua_doc.json) lacks a section";
            return reference;
        }

        for (const auto& [name, entry] : reference.events->object)
        {
            reference.eventNames.insert(name);
            if (entry.flag("multi"))
                reference.multiEvents.insert(name);
        }
        for (const auto& [name, entry] : reference.functions->object)
        {
            if (const Json* positions = entry.get("index-args"))
                for (const Json& position : positions->array)
                    reference.indexArguments[name].push_back(int(position.number));
            if (entry.flag("index-return"))
                reference.indexResults.insert(name);
            if (name.compare(0, 3, "ll.") != 0 && name.compare(0, 9, "llcompat.") != 0)
                continue;
            for (const char* use : {"writes", "reads"})
            {
                const Json* list = entry.get(use);
                if (list && list->array.size() == 2)
                    reference.ruleLists[name] = {int(list->array[0].number), list->array[1].string, strcmp(use, "reads") == 0};
            }
            const Json* args = entry.get("args");
            if (!args)
                continue;
            for (size_t i = 0; i < args->array.size(); ++i)
            {
                const Json& arg = args->array[i];
                if (arg.array.size() < 2)
                    continue;
                if (arg.array[0].string == "face")
                    reference.faceArguments[name].push_back(int(i));
                std::string alias = optionType(arg.array[1].string);
                const Json* type = alias.empty() ? nullptr : reference.types->get(alias);
                if (!type)
                    continue;
                std::set<std::string> fields = fieldsOf(type->text("definition"));
                if (fields.empty())
                    continue;
                reference.optionArguments[name][int(i)] = std::move(fields);
                reference.optionTypes[name][int(i)] = alias;
            }
        }
        return reference;
    }();
    return instance;
}

} // namespace sluaint
