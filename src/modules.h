// Scripts split in several files. SLua has no module loader in-world: the editor extension of
// Linden Lab writes the modules a script requires into it before upload. See modules.cpp.
#pragma once

#include <optional>
#include <string>
#include <vector>

namespace sluaint
{

// The file `require(wanted)` names in the file `from`, or nothing with the reason in `error`.
std::optional<std::string> resolveRequire(const std::string& from, const std::string& wanted, std::string& error);

// A line of an assembled script: the file it comes from, and its line there (0: written by the
// assembly).
struct Place
{
    std::string file;
    int line = 0;
};

struct Assembled
{
    std::string source;
    std::vector<Place> places; // for each line of the source; empty when the script requires nothing
};

// The script with its modules, as it is uploaded. Nothing, with the reason in `error` ("file:line:
// message"), when a file does not parse, is not found, or requires itself.
std::optional<Assembled> assemble(const std::string& path, const std::string& source, std::string& error);

} // namespace sluaint
