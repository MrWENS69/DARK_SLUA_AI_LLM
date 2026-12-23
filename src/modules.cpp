#include "modules.h"

#include "json.h"
#include "util.h"

#include "Luau/Ast.h"
#include "Luau/Lexer.h"
#include "Luau/Parser.h"

#include <algorithm>
#include <cstddef>
#include <map>
#include <utility>

// What the script preprocessor of the extension of Linden Lab does (secondlife/sl-vscode-plugin,
// packages/sl-script-preprocessor, version 1.0.9): src/includeprocessor.ts finds the file of a
// module, src/parser.ts writes it into the script (prependRequireFunction). The guide of that
// package describes an older form, in which a module was run at each require.

namespace sluaint
{

namespace
{

constexpr int kDeepest = 5;   // levels of modules, the default of the extension
constexpr int kFolders = 25;  // folders searched upwards for .luaurc files

// The file itself, with an extension, or the init file of the folder.
std::optional<std::string> fileOf(const std::string& path)
{
    for (const char* suffix : {"", ".luau", ".slua", ".lua", "/init.luau", "/init.lua"})
        if (isRegularFile(path + suffix))
            return path + suffix;
    return std::nullopt;
}

// The folder an alias stands for, from the .luaurc files of the folder of the script and above.
// When two define it the outer one wins, as in the extension.
std::optional<std::string> aliasFolder(const std::string& from, const std::string& alias)
{
    std::optional<std::string> found;
    for (const std::string& folder : foldersAbove(from, kFolders))
    {
        std::string error;
        Json settings;
        std::string file = folder + "/.luaurc";
        if (std::optional<std::string> text = readFile(file))
            if (parseJson(*text, settings, error))
                if (const Json* aliases = settings.get("aliases"))
                    if (const Json* target = aliases->get(alias))
                        if (target->isString())
                            found = siblingPath(file, target->string);
    }
    return found;
}

struct Requires : Luau::AstVisitor
{
    std::vector<std::pair<Luau::Location, std::string>> found;

    bool visit(Luau::AstExprCall* node) override
    {
        Luau::AstExprGlobal* function = node->func->as<Luau::AstExprGlobal>();
        Luau::AstExprConstantString* name = node->args.size == 1 ? node->args.data[0]->as<Luau::AstExprConstantString>() : nullptr;
        if (function && name && function->name == "require")
            found.emplace_back(node->location, std::string(name->value.data, name->value.size));
        return true;
    }
};

std::vector<std::string> linesOf(const std::string& text)
{
    std::vector<std::string> lines;
    size_t from = 0;
    for (size_t end = text.find('\n'); end != std::string::npos; end = text.find('\n', from))
    {
        lines.push_back(text.substr(from, end - from));
        from = end + 1;
    }
    lines.push_back(text.substr(from));
    return lines;
}

struct Assembler
{
    std::map<std::string, int> ids;                                                // the file of a module -> its number
    std::vector<std::pair<std::string, std::vector<std::string>>> modules;         // by number, from 0
    std::vector<std::string> stack;                                                // the files being read
    std::string error;

    // The lines of a file, each require("name") replaced by require(number). The number of lines stays.
    std::optional<std::vector<std::string>> read(const std::string& path, const std::string& source)
    {
        Luau::Allocator allocator;
        Luau::AstNameTable names(allocator);
        Luau::ParseResult parsed = Luau::Parser::parse(source.data(), source.size(), names, allocator);
        if (!parsed.errors.empty())
        {
            const Luau::ParseError& first = parsed.errors.front();
            error = path + ":" + std::to_string(first.getLocation().begin.line + 1) + ": " + first.what();
            return std::nullopt;
        }
        Requires calls;
        parsed.root->visit(&calls);
        std::vector<std::string> lines = linesOf(source);
        // from the last one: a replacement does not move what is before it
        std::vector<std::pair<Luau::Location, int>> numbered;
        for (const auto& [location, wanted] : calls.found)
        {
            std::optional<int> id = module(path, wanted, int(location.begin.line) + 1);
            if (!id)
                return std::nullopt;
            numbered.emplace_back(location, *id);
        }
        std::sort(
            numbered.begin(), numbered.end(),
            [](const auto& a, const auto& b)
            {
                return b.first.begin < a.first.begin;
            }
        );
        for (const auto& [location, id] : numbered)
        {
            std::string& first = lines[location.begin.line];
            std::string after = lines[location.end.line].substr(location.end.column);
            std::string call = "require(" + std::to_string(id) + ")";
            if (location.begin.line == location.end.line)
                first = first.substr(0, location.begin.column) + call + after;
            else
            {
                first = first.substr(0, location.begin.column) + call;
                for (unsigned line = location.begin.line + 1; line < location.end.line; ++line)
                    lines[line].clear();
                lines[location.end.line] = after;
            }
        }
        return lines;
    }

    std::optional<int> module(const std::string& from, const std::string& wanted, int line)
    {
        std::string where = from + ":" + std::to_string(line) + ": ";
        std::string reason;
        if (int(stack.size()) > kDeepest)
        {
            error = where + "require(\"" + wanted + "\") is more than " + std::to_string(kDeepest) + " levels deep";
            return std::nullopt;
        }
        std::optional<std::string> path = resolveRequire(from, wanted, reason);
        if (!path)
        {
            error = where + reason;
            return std::nullopt;
        }
        if (std::find(stack.begin(), stack.end(), *path) != stack.end())
        {
            error = where + "require(\"" + wanted + "\") goes round in a circle: " + *path + " is being read";
            return std::nullopt;
        }
        auto known = ids.find(*path);
        if (known != ids.end())
            return known->second;
        std::optional<std::string> source = readFile(*path);
        if (!source)
        {
            error = where + *path + " cannot be read";
            return std::nullopt;
        }
        stripByteOrderMark(*source);
        int id = int(modules.size()) + 1;
        ids[*path] = id;
        modules.emplace_back(*path, std::vector<std::string>());
        stack.push_back(*path);
        std::optional<std::vector<std::string>> lines = read(*path, *source);
        stack.pop_back();
        if (!lines)
            return std::nullopt;
        modules[id - 1].second = std::move(*lines);
        return id;
    }
};

} // namespace

std::optional<std::string> resolveRequire(const std::string& from, const std::string& wanted, std::string& error)
{
    if (wanted.empty() || wanted.find('\0') != std::string::npos)
    {
        error = "require names no file";
        return std::nullopt;
    }
    if (wanted[0] != '@')
    {
        if (std::optional<std::string> path = fileOf(siblingPath(from, wanted)))
            return path;
        error = "require(\"" + wanted + "\"): no such file next to " + from;
        return std::nullopt;
    }
    size_t slash = std::min(wanted.find_first_of("/\\"), wanted.size());
    std::string alias = wanted.substr(1, slash - 1);
    std::string rest = slash < wanted.size() ? wanted.substr(slash + 1) : "";
    std::optional<std::string> folder = aliasFolder(from, alias);
    if (!folder)
    {
        error = "require(\"" + wanted + "\"): no .luaurc defines the alias @" + alias;
        return std::nullopt;
    }
    while (!folder->empty() && folder->back() == '/')
        folder->pop_back();
    std::optional<std::string> path = fileOf(rest.empty() ? *folder : siblingPath(*folder + "/.luaurc", rest));
    if (!path || path->compare(0, folder->size() + 1, *folder + "/") != 0) // an alias does not lead out of its folder
    {
        error = "require(\"" + wanted + "\"): no such file in " + *folder;
        return std::nullopt;
    }
    return namedLike(*path, from);
}

std::optional<Assembled> assemble(const std::string& path, const std::string& source, std::string& error)
{
    Assembled out;
    if (source.find("require") == std::string::npos)
    {
        out.source = source;
        return out;
    }
    Assembler assembler;
    assembler.stack.push_back(siblingPath(path, fileName(path)));
    std::optional<std::vector<std::string>> script = assembler.read(path, source);
    if (!script)
    {
        error = assembler.error;
        return std::nullopt;
    }
    if (assembler.modules.empty())
    {
        out.source = source;
        return out;
    }

    auto add = [&out](const std::string& line, const std::string& file = "", int number = 0)
    {
        out.source += line + "\n";
        out.places.push_back({file, number});
    };
    add("(function()");
    add("    local modules = {");
    for (size_t index = 0; index < assembler.modules.size(); ++index)
    {
        const auto& [file, lines] = assembler.modules[index];
        add("-- @module " + std::to_string(index + 1) + " " + oneLine(file));
        add("(function()");
        for (size_t line = 0; line < lines.size(); ++line)
            add(lines[line], file, int(line) + 1);
        add("end),");
    }
    for (const char* line : {"    }", "    local cache = {}", "    function require(mod)", "        if not cache[mod] then",
             "            if not modules[mod] then", "                error(`unknown module '{mod}'`)", "            end",
             "            cache[mod] = dangerouslyexecuterequiredmodule(modules[mod])", "        end", "        return cache[mod]", "    end", "end)()"})
        add(line);
    for (size_t line = 0; line < script->size(); ++line)
        add((*script)[line], path, int(line) + 1);
    return out;
}

} // namespace sluaint
