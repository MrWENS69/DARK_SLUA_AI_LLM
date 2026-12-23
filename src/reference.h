// The Second Life reference embedded in the binary: definitions/slua_doc.json,
// generated from Linden Lab's lsl-definitions. Parsed on first use.
#pragma once

#include "json.h"

#include <map>
#include <set>
#include <string>
#include <vector>

namespace sluaint
{

struct Reference
{
    // The whole document; null members when it failed to parse (see error).
    static const Reference& get();

    std::string error; // empty when the reference loaded
    Json document;

    const Json* functions = nullptr;
    const Json* events = nullptr;
    const Json* constants = nullptr;
    const Json* types = nullptr;
    const Json* removed = nullptr;

    // "ll.GetSubString" -> the positions (from 0) of its parameters that are 1-based indexes
    std::map<std::string, std::vector<int>> indexArguments;
    std::set<std::string> indexResults; // the functions that return such an index, or nil
    // "ll.HTTPRequest" -> for each parameter position, the option names its dictionary form accepts
    std::map<std::string, std::map<int, std::set<std::string>>> optionArguments;
    // the option type of that parameter, for the messages
    std::map<std::string, std::map<int, std::string>> optionTypes;
    std::set<std::string> eventNames;
    std::set<std::string> multiEvents; // their handler receives a table of DetectedEvent

    const Json* function(const std::string& name) const;
};

// What to write instead of a function SLua removed from ll ("SetTimerEvent"), or null.
const char* removedHint(const std::string& member);

} // namespace sluaint
