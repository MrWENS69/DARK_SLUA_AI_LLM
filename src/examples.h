// The data of `sluaint --doc --examples` and `--notes`, embedded in the binary: real uses of the
// functions and events taken from the third-party corpus (examples/slua_examples.json) and the
// prose of Linden Lab's reference pages (examples/slua_notes.json). Parsed on first use.
#pragma once

#include "json.h"

#include <string>

namespace sluaint
{

struct Examples
{
    static const Examples& get();

    std::string error; // empty when both documents loaded
    Json examples;
    Json notes;

    // The examples of a function ("ll.HTTPRequest") or of an event ("listen"): an array, or null.
    const Json* examplesOf(const std::string& name) const;
    // Where an example comes from: {"repository", "commit", "license", "copyright"}, or null.
    const Json* sourceOf(const std::string& source) const;
    // The notes of the page of an LSL function name ("llHTTPRequest") or of an event, or null.
    const Json* notesOf(const std::string& page) const;
};

} // namespace sluaint
