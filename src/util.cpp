#include "util.h"

#include <algorithm>
#include <cctype>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <sstream>

namespace fs = std::filesystem;

namespace sluaint
{

std::optional<std::string> readFile(const std::string& path)
{
    std::ifstream file(fs::u8path(path), std::ios::binary);
    if (!file)
        return std::nullopt;
    std::ostringstream content;
    content << file.rdbuf();
    if (file.bad())
        return std::nullopt;
    return content.str();
}

std::string readAll(FILE* stream)
{
    std::string content;
    char buffer[65536];
    size_t count;
    while ((count = fread(buffer, 1, sizeof(buffer), stream)) > 0)
        content.append(buffer, count);
    return content;
}

bool isDirectory(const std::string& path)
{
    std::error_code error;
    return fs::is_directory(fs::u8path(path), error);
}

bool isRegularFile(const std::string& path)
{
    std::error_code error;
    return fs::is_regular_file(fs::u8path(path), error);
}

bool hasScriptExtension(const std::string& path)
{
    std::string extension = fs::u8path(path).extension().u8string();
    std::transform(extension.begin(), extension.end(), extension.begin(), [](unsigned char c) { return char(std::tolower(c)); });
    return extension == ".luau" || extension == ".slua" || extension == ".lua";
}

std::vector<std::string> findScripts(const std::string& directory)
{
    std::vector<std::string> found;
    std::error_code error;
    fs::recursive_directory_iterator it(fs::u8path(directory), fs::directory_options::skip_permission_denied, error);
    fs::recursive_directory_iterator end;
    while (!error && it != end)
    {
        const fs::path& path = it->path();
        std::string name = path.filename().u8string();
        std::error_code ignored;
        if (it->is_directory(ignored))
        {
            // version control, dependencies and build output are not scripts to lint
            if (name == ".git" || name == "node_modules" || name == "luau_modules" || name == "lua_modules")
                it.disable_recursion_pending();
        }
        else if (it->is_regular_file(ignored) && hasScriptExtension(name) && name.find(".d.") == std::string::npos)
            found.push_back(path.generic_u8string());
        it.increment(error);
    }
    std::sort(found.begin(), found.end());
    return found;
}

std::string siblingPath(const std::string& file, const std::string& relative)
{
    fs::path base = fs::u8path(file).parent_path();
    return (base / fs::u8path(relative)).lexically_normal().generic_u8string();
}

std::string fileName(const std::string& path)
{
    return fs::u8path(path).filename().generic_u8string();
}

std::string namedLike(const std::string& path, const std::string& like)
{
    std::error_code error;
    fs::path here = fs::current_path(error);
    if (error || fs::u8path(like).is_absolute())
        return path;
    fs::path relative = fs::u8path(path).lexically_relative(here);
    return relative.empty() ? path : relative.generic_u8string();
}

std::vector<std::string> foldersAbove(const std::string& file, int most)
{
    std::vector<std::string> folders;
    std::error_code error;
    fs::path folder = fs::absolute(fs::u8path(file), error).lexically_normal().parent_path();
    while (!error && int(folders.size()) < most)
    {
        std::string name = folder.generic_u8string();
        while (!name.empty() && name.back() == '/')
            name.pop_back(); // the root: "" + "/.luaurc"
        folders.push_back(name);
        if (folder == folder.parent_path())
            break;
        folder = folder.parent_path();
    }
    return folders;
}

size_t utf8Sequence(std::string_view text)
{
    if (text.empty())
        return 0;
    unsigned char lead = static_cast<unsigned char>(text[0]);
    if (lead < 0x80)
        return 1;
    size_t length = lead >= 0xF0 ? 4 : lead >= 0xE0 ? 3 : lead >= 0xC2 ? 2 : 0;
    if (length == 0 || lead > 0xF4 || text.size() < length)
        return 0;
    for (size_t i = 1; i < length; ++i)
        if ((static_cast<unsigned char>(text[i]) & 0xC0) != 0x80)
            return 0;
    unsigned char second = static_cast<unsigned char>(text[1]);
    // overlong forms, UTF-16 surrogates and code points above U+10FFFF are not UTF-8
    if ((lead == 0xE0 && second < 0xA0) || (lead == 0xED && second > 0x9F) || (lead == 0xF0 && second < 0x90) ||
        (lead == 0xF4 && second > 0x8F))
        return 0;
    return length;
}

bool stripByteOrderMark(std::string& text)
{
    if (text.compare(0, 3, "\xEF\xBB\xBF") != 0)
        return false;
    text.erase(0, 3);
    return true;
}

std::string oneLine(std::string_view text, size_t limit)
{
    std::string out;
    out.reserve(text.size());
    bool space = false;
    for (size_t i = 0; i < text.size();)
    {
        unsigned char c = static_cast<unsigned char>(text[i]);
        if (c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\v' || c == '\f')
        {
            space = !out.empty();
            ++i;
            continue;
        }
        if (space)
            out += ' ';
        space = false;
        size_t length = utf8Sequence(text.substr(i));
        if (length == 0 || c < 0x20 || c == 0x7f)
        {
            out += '?';
            ++i;
        }
        else
        {
            out.append(text.substr(i, length));
            i += length;
        }
    }
    if (out.size() > limit)
    {
        size_t cut = limit;
        while (cut > 0 && (static_cast<unsigned char>(out[cut]) & 0xC0) == 0x80) // not in the middle of a sequence
            --cut;
        out.resize(cut);
        out += "...";
    }
    return out;
}

size_t editDistance(std::string_view a, std::string_view b)
{
    std::vector<size_t> previous(b.size() + 1), current(b.size() + 1);
    for (size_t j = 0; j <= b.size(); ++j)
        previous[j] = j;
    for (size_t i = 1; i <= a.size(); ++i)
    {
        current[0] = i;
        for (size_t j = 1; j <= b.size(); ++j)
        {
            size_t substitution = previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
            current[j] = std::min({previous[j] + 1, current[j - 1] + 1, substitution});
            // two letters swapped count as one mistake
            if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1])
                current[j] = std::min(current[j], previous[j - 1]);
        }
        std::swap(previous, current);
    }
    return previous[b.size()];
}

static std::string lower(std::string_view text)
{
    std::string out(text);
    std::transform(out.begin(), out.end(), out.begin(), [](unsigned char c) { return char(std::tolower(c)); });
    return out;
}

std::optional<std::string> closest(std::string_view name, const std::vector<std::string>& candidates)
{
    if (name.size() < 3)
        return std::nullopt;
    std::string wanted = lower(name);
    size_t limit = name.size() <= 5 ? 1 : (name.size() <= 10 ? 2 : 3);
    size_t best = limit + 1;
    const std::string* found = nullptr;
    bool tie = false;
    for (const std::string& candidate : candidates)
    {
        if (candidate.size() + limit < name.size() || name.size() + limit < candidate.size())
            continue;
        std::string other = lower(candidate);
        size_t distance = other == wanted ? 0 : editDistance(wanted, other);
        if (distance < best)
        {
            best = distance;
            found = &candidate;
            tie = false;
        }
        else if (distance == best && found && *found != candidate)
            tie = true;
    }
    if (!found || best > limit || (tie && best > 0))
        return std::nullopt;
    return *found;
}

std::string jsonString(std::string_view text)
{
    std::string out = "\"";
    for (size_t i = 0; i < text.size();)
    {
        unsigned char c = static_cast<unsigned char>(text[i]);
        size_t length = utf8Sequence(text.substr(i));
        if (length == 0)
        {
            out += "\\ufffd";
            ++i;
            continue;
        }
        if (length > 1)
        {
            out.append(text.substr(i, length));
            i += length;
            continue;
        }
        ++i;
        switch (c)
        {
        case '"':
            out += "\\\"";
            break;
        case '\\':
            out += "\\\\";
            break;
        case '\n':
            out += "\\n";
            break;
        case '\r':
            out += "\\r";
            break;
        case '\t':
            out += "\\t";
            break;
        default:
            if (c < 0x20 || c == 0x7f)
            {
                char buffer[8];
                snprintf(buffer, sizeof(buffer), "\\u%04x", c);
                out += buffer;
            }
            else
                out += char(c);
        }
    }
    out += '"';
    return out;
}

} // namespace sluaint
