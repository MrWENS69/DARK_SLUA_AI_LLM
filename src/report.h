// The reports: one GCC-style line per finding, or one JSON document.
#pragma once

#include "engine.h"

#include <string>
#include <vector>

namespace sluaint
{

struct Failure
{
    std::string path;
    std::string error;
};

struct Run
{
    std::vector<FileResult> files;
    std::vector<Failure> failures; // paths that could not be checked at all
    bool strict = false;

    unsigned errors() const;
    unsigned warnings() const;
    bool failed() const; // what the exit code says
};

std::string formatLine(const std::string& path, const Diagnostic& diagnostic);
std::string textReport(const Run& run, bool quiet);
std::string jsonReport(const Run& run, const Options& options);
std::string codesReport(bool json);

// Assertion markers: a comment holding $[E1101] on a line says that exactly this diagnostic is
// expected on that line. Returns the mismatches, one line each; empty when the script passes.
std::vector<std::string> checkMarkers(const FileResult& result, const std::string& source);

const char* versionString();
std::string longVersion();

} // namespace sluaint
