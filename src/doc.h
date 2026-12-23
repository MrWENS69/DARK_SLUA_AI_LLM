// sluaint --doc: the offline reference of functions, events, constants and types.
#pragma once

#include <string>
#include <vector>

namespace sluaint
{

// Prints what the reference holds about each name, as text or as JSON. Returns the exit status:
// 0 every name found, 1 at least one name matched nothing, 2 the reference could not be read.
int showDoc(const std::vector<std::string>& names, bool json);

} // namespace sluaint
