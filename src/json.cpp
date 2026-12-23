#include "json.h"

#include "util.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>

namespace sluaint
{

const Json* Json::get(std::string_view key) const
{
    if (kind != Kind::Object)
        return nullptr;
    for (const auto& [name, value] : object)
        if (name == key)
            return &value;
    return nullptr;
}

std::string Json::text(std::string_view key, std::string_view fallback) const
{
    const Json* value = get(key);
    return value && value->kind == Kind::String ? value->string : std::string(fallback);
}

bool Json::flag(std::string_view key) const
{
    const Json* value = get(key);
    return value && value->kind == Kind::Bool && value->boolean;
}

namespace
{

struct Parser
{
    std::string_view text;
    size_t at = 0;
    std::string error;
    int depth = 0;

    bool fail(const char* what)
    {
        if (error.empty())
            error = std::string(what) + " at byte " + std::to_string(at);
        return false;
    }

    void skipSpace()
    {
        while (at < text.size() && (text[at] == ' ' || text[at] == '\n' || text[at] == '\r' || text[at] == '\t'))
            ++at;
    }

    static void appendUtf8(std::string& out, unsigned code)
    {
        if (code < 0x80)
            out += char(code);
        else if (code < 0x800)
        {
            out += char(0xC0 | (code >> 6));
            out += char(0x80 | (code & 0x3F));
        }
        else if (code < 0x10000)
        {
            out += char(0xE0 | (code >> 12));
            out += char(0x80 | ((code >> 6) & 0x3F));
            out += char(0x80 | (code & 0x3F));
        }
        else
        {
            out += char(0xF0 | (code >> 18));
            out += char(0x80 | ((code >> 12) & 0x3F));
            out += char(0x80 | ((code >> 6) & 0x3F));
            out += char(0x80 | (code & 0x3F));
        }
    }

    bool hex4(unsigned& code)
    {
        if (at + 4 > text.size())
            return fail("truncated \\u escape");
        code = 0;
        for (int i = 0; i < 4; ++i)
        {
            char c = text[at++];
            code <<= 4;
            if (c >= '0' && c <= '9')
                code |= unsigned(c - '0');
            else if (c >= 'a' && c <= 'f')
                code |= unsigned(c - 'a' + 10);
            else if (c >= 'A' && c <= 'F')
                code |= unsigned(c - 'A' + 10);
            else
                return fail("bad \\u escape");
        }
        return true;
    }

    bool string(std::string& out)
    {
        if (at >= text.size() || text[at] != '"')
            return fail("expected a string");
        ++at;
        while (at < text.size())
        {
            char c = text[at++];
            if (c == '"')
                return true;
            if (c != '\\')
            {
                out += c;
                continue;
            }
            if (at >= text.size())
                break;
            char escape = text[at++];
            switch (escape)
            {
            case '"':
            case '\\':
            case '/':
                out += escape;
                break;
            case 'b':
                out += '\b';
                break;
            case 'f':
                out += '\f';
                break;
            case 'n':
                out += '\n';
                break;
            case 'r':
                out += '\r';
                break;
            case 't':
                out += '\t';
                break;
            case 'u':
            {
                unsigned code = 0;
                if (!hex4(code))
                    return false;
                if (code >= 0xD800 && code < 0xDC00 && at + 1 < text.size() && text[at] == '\\' && text[at + 1] == 'u')
                {
                    at += 2;
                    unsigned low = 0;
                    if (!hex4(low))
                        return false;
                    code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00);
                }
                appendUtf8(out, code);
                break;
            }
            default:
                return fail("unknown escape");
            }
        }
        return fail("unterminated string");
    }

    bool value(Json& out)
    {
        skipSpace();
        if (at >= text.size())
            return fail("unexpected end");
        if (++depth > 64)
            return fail("nested too deeply");
        char c = text[at];
        bool ok = true;
        if (c == '{')
        {
            out.kind = Json::Kind::Object;
            ++at;
            skipSpace();
            if (at < text.size() && text[at] == '}')
                ++at;
            else
                while (ok)
                {
                    skipSpace();
                    std::string key;
                    if (!string(key))
                        return false;
                    skipSpace();
                    if (at >= text.size() || text[at] != ':')
                        return fail("expected ':'");
                    ++at;
                    out.object.emplace_back(std::move(key), Json());
                    if (!value(out.object.back().second))
                        return false;
                    skipSpace();
                    if (at < text.size() && text[at] == ',')
                        ++at;
                    else if (at < text.size() && text[at] == '}')
                    {
                        ++at;
                        break;
                    }
                    else
                        return fail("expected ',' or '}'");
                }
        }
        else if (c == '[')
        {
            out.kind = Json::Kind::Array;
            ++at;
            skipSpace();
            if (at < text.size() && text[at] == ']')
                ++at;
            else
                while (ok)
                {
                    out.array.emplace_back();
                    if (!value(out.array.back()))
                        return false;
                    skipSpace();
                    if (at < text.size() && text[at] == ',')
                        ++at;
                    else if (at < text.size() && text[at] == ']')
                    {
                        ++at;
                        break;
                    }
                    else
                        return fail("expected ',' or ']'");
                }
        }
        else if (c == '"')
        {
            out.kind = Json::Kind::String;
            ok = string(out.string);
        }
        else if (text.compare(at, 4, "true") == 0)
        {
            out.kind = Json::Kind::Bool;
            out.boolean = true;
            at += 4;
        }
        else if (text.compare(at, 5, "false") == 0)
        {
            out.kind = Json::Kind::Bool;
            at += 5;
        }
        else if (text.compare(at, 4, "null") == 0)
            at += 4;
        else
        {
            size_t start = at;
            while (at < text.size() && (text[at] == '-' || text[at] == '+' || text[at] == '.' || text[at] == 'e' || text[at] == 'E' ||
                                        (text[at] >= '0' && text[at] <= '9')))
                ++at;
            if (at == start)
                return fail("unexpected character");
            out.kind = Json::Kind::Number;
            out.number = strtod(std::string(text.substr(start, at - start)).c_str(), nullptr);
        }
        --depth;
        return ok;
    }
};

} // namespace

bool parseJson(std::string_view text, Json& out, std::string& error)
{
    Parser parser;
    parser.text = text;
    if (!parser.value(out))
    {
        error = parser.error;
        return false;
    }
    parser.skipSpace();
    if (parser.at != text.size())
    {
        error = "content after the document at byte " + std::to_string(parser.at);
        return false;
    }
    return true;
}

std::string dumpJson(const Json& value)
{
    switch (value.kind)
    {
    case Json::Kind::Null:
        return "null";
    case Json::Kind::Bool:
        return value.boolean ? "true" : "false";
    case Json::Kind::Number:
    {
        char buffer[40];
        if (value.number == std::floor(value.number) && std::fabs(value.number) < 1e15)
            snprintf(buffer, sizeof(buffer), "%.0f", value.number);
        else
            snprintf(buffer, sizeof(buffer), "%.17g", value.number);
        return buffer;
    }
    case Json::Kind::String:
        return jsonString(value.string);
    case Json::Kind::Array:
    {
        std::string out = "[";
        for (size_t i = 0; i < value.array.size(); ++i)
            out += (i ? ", " : "") + dumpJson(value.array[i]);
        return out + "]";
    }
    case Json::Kind::Object:
    {
        std::string out = "{";
        bool first = true;
        for (const auto& [key, member] : value.object)
        {
            out += (first ? "" : ", ") + jsonString(key) + ": " + dumpJson(member);
            first = false;
        }
        return out + "}";
    }
    }
    return "null";
}

} // namespace sluaint
