// The Second Life definitions sluaint checks against: the files of definitions/ embedded when it
// was built, or the same files read from a directory given with --definitions.
#pragma once

#include <string>
#include <string_view>

namespace sluaint
{

// Linden Lab's type definitions, for the old or for the new solver.
std::string_view definitionTypes(bool newSolver);

// slua_doc.json, the reference generated from them.
std::string_view definitionReference();

// The directory given with --definitions; empty when the embedded definitions are used.
const std::string& definitionsDirectory();

// The commit of lsl-definitions they come from.
std::string definitionsCommit();

// Reads the files of a directory written by `tools/update_definitions.py --out DIR`; they replace
// the embedded ones for the rest of the run. Must be called before anything reads the definitions.
// False, with the reason, when a file cannot be read.
bool useDefinitionsDirectory(const std::string& directory, std::string& error);

} // namespace sluaint
