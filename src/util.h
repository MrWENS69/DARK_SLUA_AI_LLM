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
// The name of a file without its folder.
std::string fileName(const std::string& path);
// An absolute path named as `like` is: from the current folder when `like` is relative. One file then
// has one name, however it was found.
std::string namedLike(const std::string& path, const std::string& like);
// The folder of a file and the ones above it, absolute, the nearest first, `most` at most.
std::vector<std::string> foldersAbove(const std::string& file, int most);

// All whitespace runs become one space, the ends are trimmed, control characters and bytes that are
// not UTF-8 become '?', and the result is cut to `limit` bytes.
std::string oneLine(std::string_view text, size_t limit = 400);

// The length in bytes of the UTF-8 sequence at the start of `text`, or 0 when it is not one.
size_t utf8Sequence(std::string_view text);

// Removes the UTF-8 byte order mark some editors put at the start of a file. True when there was one.
bool stripByteOrderMark(std::string& text);

size_t editDistance(std::string_view a, std::string_view b);

// The candidate closest to `name`, when it is close enough to be a likely typo. Case differences count for little.
std::optional<std::string> closest(std::string_view name, const std::vector<std::string>& candidates);

// A JSON string. Bytes that are not UTF-8 are written as U+FFFD: the document stays valid.
std::string jsonString(std::string_view text);

} // namespace sluaint
