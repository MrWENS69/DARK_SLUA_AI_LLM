// The checks that are about Second Life rather than about Luau. Each one states a fact that is
// read in the SLua VM sources or in Linden Lab's definitions; the comment on the rule says where.
#pragma once

#include "diagnostics.h"

#include <set>
#include <string>
#include <vector>

namespace Luau
{
struct SourceModule;
struct Module;
} // namespace Luau

namespace sluaint
{

struct RuleContext
{
    const Luau::SourceModule* source = nullptr;
    const Luau::Module* module = nullptr; // null when the script was not type checked
    // The globals the script assigns. `ll = llcompat` makes the indexes of ll the ones of LSL, and a
    // table put in the place of a library is the script's own.
    std::set<std::string> assignedGlobals;
};

// The findings of the rules that read the syntax tree and the inferred types.
void checkRules(const RuleContext& context, std::vector<Diagnostic>& out);

// The findings read from the bytecode of a script that compiled.
void checkBytecode(const std::string& bytecode, std::vector<Diagnostic>& out);

// A function that Luau's lint found unused and that is named like an event: the diagnostic that
// replaces the lint, or false when the name is no event.
bool unusedEventFunction(const std::string& name, Diagnostic& out);

} // namespace sluaint
