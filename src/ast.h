// What the rules share to read the syntax tree and the inferred types.
#pragma once

#include "Luau/Ast.h"
#include "Luau/Type.h"

#include <unordered_map>

namespace sluaint
{

// The expression without its parentheses and type assertions.
Luau::AstExpr* unwrap(Luau::AstExpr* expr);

// `library.member` (or `library:member`) on a global: the library, or null.
const char* globalMember(Luau::AstExpr* expr, const char*& member, char* op = nullptr);

enum class ValueKind
{
    Unknown,
    Boolean,
    Number,
    String,
    Uuid,
    Vector,
    Quaternion,
};

// What a value of that type is for sure; Unknown when it may be nil or something else.
ValueKind valueKind(Luau::TypeId type);

// What each local that nothing assigns again was given when it was declared.
using InitialValues = std::unordered_map<const Luau::AstLocal*, Luau::AstExpr*>;

} // namespace sluaint
