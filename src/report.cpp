#include "report.h"

#include "definitions.h"

#include "util.h"

#include <algorithm>
#include <map>

namespace sluaint
{

unsigned Run::errors() const
{
    unsigned total = 0;
    for (const FileResult& file : files)
        total += file.errors;
    return total;
}

unsigned Run::warnings() const
{
    unsigned total = 0;
    for (const FileResult& file : files)
        total += file.warnings;
    return total;
}

bool Run::failed() const
{
    return errors() > 0 || (strict && warnings() > 0) || !failures.empty();
}

std::string formatLine(const std::string& path, const Diagnostic& diagnostic)
{
    return path + ":" + std::to_string(diagnostic.line) + ":" + std::to_string(diagnostic.column) + ": " +
           severityName(diagnostic.severity) + ": [" + diagnostic.code + "] " + diagnostic.message;
}

std::string textReport(const Run& run, bool quiet)
{
    std::string out;
    if (!quiet)
        for (const FileResult& file : run.files)
            for (const Diagnostic& diagnostic : file.diagnostics)
                out += formatLine(file.path, diagnostic) + "\n";
    for (const Failure& failure : run.failures)
        out += failure.path + ": error: " + failure.error + "\n";
    out += std::to_string(run.files.size()) + " file(s), " + std::to_string(run.errors()) + " error(s), " +
           std::to_string(run.warnings()) + " warning(s)" + (run.failed() ? " -> FAIL" : "") + "\n";
    return out;
}

static const char* modeName(TypeMode mode)
{
    return mode == TypeMode::Strict ? "strict" : mode == TypeMode::NoCheck ? "nocheck" : "nonstrict";
}

std::string jsonReport(const Run& run, const Options& options)
{
    std::string out = "{\n";
    out += "  \"sluaint\": " + jsonString(versionString()) + ",\n";
    out += "  \"engine\": {\"source\": \"secondlife/slua\", \"commit\": " + jsonString(SLUAINT_ENGINE_COMMIT) +
           ", \"luau\": " + jsonString(SLUAINT_LUAU_VERSION) + "},\n";
    out += "  \"definitions\": {\"source\": \"secondlife/lsl-definitions\", \"commit\": " + jsonString(definitionsCommit()) +
           (definitionsDirectory().empty() ? "" : ", \"directory\": " + jsonString(definitionsDirectory())) + "},\n";
    out += "  \"options\": {\"mode\": " + jsonString(modeName(options.mode)) + ", \"solver\": " +
           jsonString(options.newSolver ? "new" : "old") + ", \"lint\": " + (options.lint ? "true" : "false") +
           ", \"rules\": " + (options.rules ? "true" : "false") + ", \"strict\": " + (run.strict ? "true" : "false") + ", \"disabled\": [";
    bool first = true;
    for (const std::string& code : options.disabled)
    {
        out += (first ? "" : ", ") + jsonString(code);
        first = false;
    }
    out += "]},\n  \"files\": [";
    first = true;
    for (const FileResult& file : run.files)
    {
        out += first ? "\n" : ",\n";
        first = false;
        out += "    {\"path\": " + jsonString(file.path) + ", \"errors\": " + std::to_string(file.errors) +
               ", \"warnings\": " + std::to_string(file.warnings) + ", \"messages\": [";
        bool firstMessage = true;
        for (const Diagnostic& diagnostic : file.diagnostics)
        {
            const CodeInfo* info = findCode(diagnostic.code);
            out += firstMessage ? "\n" : ",\n";
            firstMessage = false;
            out += "      {\"level\": " + jsonString(severityName(diagnostic.severity)) + ", \"code\": " + jsonString(diagnostic.code) +
                   ", \"name\": " + jsonString(info ? info->name : "") + ", \"line\": " + std::to_string(diagnostic.line) +
                   ", \"col\": " + std::to_string(diagnostic.column) + ", \"end_line\": " + std::to_string(diagnostic.endLine) +
                   ", \"end_col\": " + std::to_string(diagnostic.endColumn) + ", \"message\": " + jsonString(diagnostic.message) + "}";
        }
        out += firstMessage ? "]}" : "\n    ]}";
    }
    out += first ? "],\n" : "\n  ],\n";
    out += "  \"failures\": [";
    first = true;
    for (const Failure& failure : run.failures)
    {
        out += std::string(first ? "" : ", ") + "{\"path\": " + jsonString(failure.path) + ", \"error\": " + jsonString(failure.error) + "}";
        first = false;
    }
    out += "],\n";
    out += "  \"total\": {\"files\": " + std::to_string(run.files.size()) + ", \"errors\": " + std::to_string(run.errors()) +
           ", \"warnings\": " + std::to_string(run.warnings()) + "},\n";
    out += std::string("  \"ok\": ") + (run.failed() ? "false" : "true") + "\n}\n";
    return out;
}

std::string codesReport(bool json)
{
    std::string out;
    if (json)
    {
        out = "{\"codes\": [\n";
        bool first = true;
        for (const CodeInfo& info : allCodes())
        {
            out += first ? "" : ",\n";
            first = false;
            out += std::string("  {\"code\": ") + jsonString(info.code) + ", \"name\": " + jsonString(info.name) + ", \"level\": " +
                   jsonString(severityName(info.severity)) + ", \"summary\": " + jsonString(info.summary) + "}";
        }
        out += "\n]}\n";
        return out;
    }
    for (const CodeInfo& info : allCodes())
        out += std::string(info.code) + "  " + severityName(info.severity) + (info.severity == Severity::Error ? "    " : "  ") +
               info.name + ": " + info.summary + "\n";
    return out;
}

std::vector<std::string> checkMarkers(const FileResult& result, const std::string& source)
{
    // line -> the codes expected there, repeated when expected several times
    std::map<unsigned, std::vector<std::string>> expected;
    unsigned line = 1;
    for (size_t i = 0; i < source.size(); ++i)
    {
        if (source[i] == '\n')
            ++line;
        else if (source[i] == '$' && i + 7 < source.size() && source[i + 1] == '[' && source[i + 7] == ']' &&
                 (source[i + 2] == 'E' || source[i + 2] == 'W'))
        {
            std::string code = source.substr(i + 2, 5);
            if (std::all_of(code.begin() + 1, code.end(), [](unsigned char c) { return c >= '0' && c <= '9'; }))
                expected[line].push_back(code);
        }
    }

    std::vector<std::string> problems;
    for (const Diagnostic& diagnostic : result.diagnostics)
    {
        std::vector<std::string>& wanted = expected[diagnostic.line];
        auto it = std::find(wanted.begin(), wanted.end(), diagnostic.code);
        if (it != wanted.end())
            wanted.erase(it);
        else
            problems.push_back("unexpected: " + formatLine(result.path, diagnostic));
    }
    for (const auto& [where, codes] : expected)
        for (const std::string& code : codes)
            problems.push_back("missing: " + result.path + ":" + std::to_string(where) + ": [" + code + "] was expected on this line");
    return problems;
}

const char* versionString()
{
    return SLUAINT_VERSION;
}

std::string longVersion()
{
    return std::string("sluaint ") + SLUAINT_VERSION + "\n" + "engine: secondlife/slua " + SLUAINT_ENGINE_COMMIT + " (Luau " +
           SLUAINT_LUAU_VERSION + ")\n" + "definitions: secondlife/lsl-definitions " + definitionsCommit() +
           (definitionsDirectory().empty() ? "" : " (from " + definitionsDirectory() + ")") + "\n";
}

} // namespace sluaint
