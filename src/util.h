// Small helpers: files, paths and strings.
#pragma once

#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace sluaint
{

std::optional<std::string> readFile(const std::string& path);
std::string readAll(FILE* stream);

bool isDirectory(const std::string& path);
bool isRegularFile(const std::string& path);

// The SLua scripts under a directory (.luau, .slua, .lua), sorted, with forward slashes.
std::vector<std::string> findScripts(const std::string& directory);
bool hasScriptExtension(const std::string& path);

// "dir/name" joined with a forward slash, for the files a script requires.
std::string siblingPath(const std::string& file, const std::string& relative);

// All whitespace runs become one space, the ends are trimmed, and the result is cut to `limit` bytes.
std::string oneLine(std::string_view text, size_t limit = 400);

size_t editDistance(std::string_view a, std::string_view b);

// The candidate closest to `name`, when it is close enough to be a likely typo. Case differences count for little.
std::optional<std::string> closest(std::string_view name, const std::vector<std::string>& candidates);

std::string jsonString(std::string_view text);

} // namespace sluaint
