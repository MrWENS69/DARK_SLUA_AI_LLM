// The analysis of one script: syntax, compilation, types and lints, through
// Linden Lab's SLua front end with the official definitions loaded.
#pragma once

#include "diagnostics.h"

#include <memory>
#include <set>
#include <string>
#include <vector>

namespace sluaint
{

enum class TypeMode
{
    NoCheck,   // syntax, compilation and lints only
    Nonstrict, // Luau's default: report what is wrong for sure
    Strict,    // every inferred type must fit
};

struct Options
{
    bool newSolver = false;              // the old solver is what the official editor tooling runs
    TypeMode mode = TypeMode::Nonstrict; // default of a script without a --!strict / --!nonstrict / --!nocheck comment
    bool lint = true;
    bool rules = true;                   // the Second Life specific checks (codes 4xxx and the errors they add)
    std::set<std::string> disabled;      // codes never reported
};

struct FileResult
{
    std::string path;
    std::vector<Diagnostic> diagnostics; // ordered by position
    unsigned errors = 0;
    unsigned warnings = 0;
};

class Engine
{
public:
    explicit Engine(const Options& options);
    ~Engine();

    // Empty when the embedded definitions loaded; otherwise why they did not.
    const std::string& startupError() const;

    FileResult check(const std::string& path, const std::string& source);

private:
    struct Impl;
    std::unique_ptr<Impl> impl;
};

} // namespace sluaint
