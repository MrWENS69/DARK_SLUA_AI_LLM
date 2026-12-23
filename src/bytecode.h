// Facts read from the compiled script: what the line-number tables of its functions cost.
#pragma once

#include <string>
#include <vector>

namespace sluaint
{

struct LineTable
{
    std::string function; // empty for the main chunk
    int definedAt = 0;    // line of the function, 0 for the main chunk
    int instructions = 0;
    int gapFrom = 0;      // the widest jump between two consecutive instructions: from this line...
    int gapTo = 0;        // ...to this one
    int bytes = 0;        // what the table of base lines takes
    int bytesWithoutGap = 0; // what it would take if no two consecutive instructions were more than 255 lines apart
};

// The functions whose line table pays for a gap of more than 255 lines, from the bytecode of a
// script that compiled. Empty when there is none, or when the bytecode could not be loaded.
std::vector<LineTable> lineTablesWithGaps(const std::string& bytecode);

} // namespace sluaint
