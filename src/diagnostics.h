// Diagnostics: what sluaint reports about a script, and the table of their codes.
#pragma once

#include <string>
#include <string_view>
#include <vector>

namespace sluaint
{

enum class Severity
{
    Error,   // the script cannot work as written: it does not compile, or the line fails when it runs
    Warning, // it compiles and runs, but very likely does not do what was meant
};

struct Diagnostic
{
    Severity severity = Severity::Error;
    std::string code;      // "E1001": stable, never renumbered
    unsigned line = 0;     // 1-based
    unsigned column = 0;   // 1-based, in bytes
    unsigned endLine = 0;
    unsigned endColumn = 0;
    std::string message;   // one line
};

struct CodeInfo
{
    const char* code;
    const char* name;
    Severity severity;
    const char* summary;
};

// Every code sluaint can print, in numeric order.
const std::vector<CodeInfo>& allCodes();
const CodeInfo* findCode(std::string_view code);

// The code of a Luau lint warning: W30NN, NN being Luau's own stable lint number.
std::string lintCode(int luauLintCode);

const char* severityName(Severity severity);

} // namespace sluaint
