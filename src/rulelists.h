// The lists of flags and values of the ll functions: ll.SetLinkPrimitiveParamsFast(2, { PRIM_COLOR, 0,
// vector(1, 0, 0), 1 }). What each flag is followed by comes from Linden Lab's definitions.
#pragma once

#include "ast.h"
#include "reference.h"

#include "Luau/Ast.h"
#include "Luau/Module.h"

#include <optional>
#include <set>
#include <string>

namespace sluaint
{

struct RuleListProblem
{
    Luau::Location location;
    std::string message;
};

// The first thing that is wrong in a list written on the spot, if any. Reading stops without a word
// at the first element that is not known from the source: what follows cannot be placed.
std::optional<RuleListProblem> checkRuleList(
    const std::string& function, const RuleListParameter& parameter, const Luau::AstExprTable& table, const Luau::Module* module,
    const InitialValues& initial, const std::set<std::string>& assignedGlobals
);

// What follows a flag, for the reference: "face: number, color: vector (<0, 0, 0> to <1, 1, 1>)".
std::string ruleShape(const Json& rule);

} // namespace sluaint
