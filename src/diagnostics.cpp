#include "diagnostics.h"

#include <cstdio>

namespace sluaint
{

// Codes are a contract with the people and the programs that read the reports:
// append, never renumber, never reuse. Errors are 1xxx, type checker findings
// 2xxx, Luau lints 30NN (Luau's own lint number), Second Life rules 4xxx.
static const std::vector<CodeInfo> kCodes = {
    {"E1001", "SyntaxError", Severity::Error, "The script does not parse: Second Life refuses to save it."},
    {"E1002", "CompileError", Severity::Error, "The script parses but the compiler rejects it."},
    {"E1101", "UndefinedGlobal", Severity::Error, "A name that nothing defines: it is nil when the line runs."},
    {"E1102", "UnknownMember", Severity::Error, "A function or field that the library does not have: calling it fails."},
    {"E1103", "RemovedFromSLua", Severity::Error, "An LSL function that SLua removed from the ll table."},
    {"E1104", "ZeroIndex", Severity::Error, "0 passed to an ll function that counts from 1: it raises an error."},
    {"E1105", "GlobalUsedBeforeAssignment", Severity::Error, "Top-level code reads a global before the line that assigns it."},
    {"E1106", "UnknownEvent", Severity::Error, "LLEvents is given a name that is no SLua event: it raises an error."},
    {"E1107", "MethodStyleHandler", Severity::Error, "An event handler defined with ':' instead of '.': LLEvents refuses it."},
    {"E1108", "ReadonlyLibrary", Severity::Error, "A field of a library table is assigned: these tables are read-only, it raises an error."},

    {"W2000", "TypeError", Severity::Warning, "A type error that has no code of its own."},
    {"W2001", "TypeMismatch", Severity::Warning, "A value of one type where another is expected."},
    {"W2002", "ArgumentCount", Severity::Warning, "A call with too few or too many arguments, or a wrong number of results."},
    {"W2003", "UnknownProperty", Severity::Warning, "A key that the table or type does not have."},
    {"W2004", "OptionalValue", Severity::Warning, "A value that can be nil is used as if it never were."},
    {"W2005", "NotCallable", Severity::Warning, "A call to something that is not a function."},
    {"W2006", "MissingProperties", Severity::Warning, "A table that lacks fields its type requires."},
    {"W2007", "UnknownRequire", Severity::Warning, "A require() that cannot be resolved."},
    {"W2008", "MissingReturn", Severity::Warning, "A function that must return a value can end without one."},
    {"W2009", "InvalidOperation", Severity::Warning, "An operator applied to types that do not support it."},
    {"W2010", "NotATable", Severity::Warning, "A value used as a table that is not one."},
    {"W2011", "MethodCallStyle", Severity::Warning, "A method called with '.' or a function called with ':'."},
    {"W2012", "UnknownType", Severity::Warning, "A type annotation that names no known type."},
    {"W2099", "AnalysisIncomplete", Severity::Warning, "The type checker gave up on part of the script."},

    {"W3001", "UnknownGlobal", Severity::Warning, "Luau lint: use of an unknown global."},
    {"W3002", "DeprecatedGlobal", Severity::Warning, "Luau lint: use of a deprecated global."},
    {"W3003", "GlobalUsedAsLocal", Severity::Warning, "Luau lint: a global only used in one function should be local."},
    {"W3004", "LocalShadow", Severity::Warning, "Luau lint: a local hides another local, a global or a builtin."},
    {"W3005", "SameLineStatement", Severity::Warning, "Luau lint: two statements on one line without a separator."},
    {"W3006", "MultiLineStatement", Severity::Warning, "Luau lint: a statement spans lines in a misleading way."},
    {"W3007", "LocalUnused", Severity::Warning, "Luau lint: a local variable is never used."},
    {"W3008", "FunctionUnused", Severity::Warning, "Luau lint: a local function is never used."},
    {"W3009", "ImportUnused", Severity::Warning, "Luau lint: a required module is never used."},
    {"W3010", "BuiltinGlobalWrite", Severity::Warning, "Luau lint: assignment to a builtin global."},
    {"W3011", "PlaceholderRead", Severity::Warning, "Luau lint: the placeholder variable _ is read."},
    {"W3012", "UnreachableCode", Severity::Warning, "Luau lint: code that can never run."},
    {"W3013", "UnknownType", Severity::Warning, "Luau lint: a type name that typeof or type can never return."},
    {"W3014", "ForRange", Severity::Warning, "Luau lint: a numeric for loop whose range looks wrong."},
    {"W3015", "UnbalancedAssignment", Severity::Warning, "Luau lint: an assignment with more variables than values."},
    {"W3016", "ImplicitReturn", Severity::Warning, "Luau lint: a function returns a value on some paths only."},
    {"W3017", "DuplicateLocal", Severity::Warning, "Luau lint: a local or parameter declared twice."},
    {"W3018", "FormatString", Severity::Warning, "Luau lint: an invalid format, pattern or date string."},
    {"W3019", "TableLiteral", Severity::Warning, "Luau lint: a table literal with a duplicate key."},
    {"W3020", "UninitializedLocal", Severity::Warning, "Luau lint: a local read before it is assigned."},
    {"W3021", "DuplicateFunction", Severity::Warning, "Luau lint: a function defined twice."},
    {"W3022", "DeprecatedApi", Severity::Warning, "Luau lint: a deprecated function or field; the message says what replaces it."},
    {"W3023", "TableOperations", Severity::Warning, "Luau lint: a table library call that does not do what it looks like."},
    {"W3024", "DuplicateCondition", Severity::Warning, "Luau lint: the same condition twice in an if or a logical expression."},
    {"W3025", "MisleadingAndOr", Severity::Warning, "Luau lint: `a and false or c` always gives c."},
    {"W3026", "CommentDirective", Severity::Warning, "Luau lint: an unknown or misplaced --! comment."},
    {"W3027", "IntegerParsing", Severity::Warning, "Luau lint: a number literal that loses precision."},
    {"W3028", "ComparisonPrecedence", Severity::Warning, "Luau lint: `not a == b` compares `not a` with b."},
    {"W3029", "RedundantNativeAttribute", Severity::Warning, "Luau lint: @native on a function of a native module."},

    {"W4001", "LineTableMemory", Severity::Warning, "A gap of more than 255 lines inside a function inflates its line table in script memory."},
    {"W4002", "UnknownOption", Severity::Warning, "A key that is no option of the dictionary parameter: it is ignored without an error."},
    {"W4003", "MissingEventHandler", Severity::Warning, "A request whose answering event has no handler in the script."},
    {"W4004", "AlwaysTrue", Severity::Warning, "A test on a number, string, uuid or vector: in Lua it is always true."},
    {"W4005", "ZeroBasedArray", Severity::Warning, "An array read at index 0 or walked from 0: SLua arrays start at 1."},
    {"W4006", "UnregisteredHandler", Severity::Warning, "A function named like an event that nothing registers: it is never called."},
    {"W4007", "DetectedCount", Severity::Warning, "The parameter of a touch, collision or sensor handler used as a count: it is a table of DetectedEvent."},
    {"W4008", "ParameterList", Severity::Warning, "A list of flags and values that does not follow the definitions: a value is missing, has another type, or the flag belongs to another function."},
    {"W4009", "FaceFromOne", Severity::Warning, "A loop over the faces of a prim that starts at 1 or ends after the last one: they count from 0."},
    {"W4010", "HandlerPilesUp", Severity::Warning, "A handler or a timer added every time an event comes, that nothing can remove."},
    {"W4011", "MessageLoop", Severity::Warning, "A link_message handler that sends a link message to itself: it never ends."},
};

const std::vector<CodeInfo>& allCodes()
{
    return kCodes;
}

const CodeInfo* findCode(std::string_view code)
{
    for (const CodeInfo& info : kCodes)
        if (code == info.code)
            return &info;
    return nullptr;
}

std::string lintCode(int luauLintCode)
{
    char buffer[16];
    snprintf(buffer, sizeof(buffer), "W30%02d", luauLintCode);
    return buffer;
}

const char* severityName(Severity severity)
{
    return severity == Severity::Error ? "error" : "warning";
}

} // namespace sluaint
