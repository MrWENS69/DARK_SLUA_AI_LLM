// sluaint --doc: the offline reference of functions, events, constants and types.
#pragma once

#include <string>
#include <vector>

namespace sluaint
{

struct DocOptions
{
    bool json = false;
    bool examples = false; // real uses of the name, from the third-party corpus
    bool notes = false;    // the introduction, caveats and notes of Linden Lab's page
};

// Prints what the reference holds about each name, as text or as JSON. Returns the exit status:
// 0 every name found, 1 at least one name matched nothing, 2 the reference could not be read.
int showDoc(const std::vector<std::string>& names, const DocOptions& options);

} // namespace sluaint
