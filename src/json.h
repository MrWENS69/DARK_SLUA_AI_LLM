// A small JSON reader, enough for the reference data embedded in the binary.
#pragma once

#include <map>
#include <memory>
#include <string>
#include <string_view>
#include <vector>

namespace sluaint
{

struct Json
{
    enum class Kind
    {
        Null,
        Bool,
        Number,
        String,
        Array,
        Object,
    };

    Kind kind = Kind::Null;
    bool boolean = false;
    double number = 0;
    std::string string;
    std::vector<Json> array;
    std::vector<std::pair<std::string, Json>> object; // in the order of the document

    // The member of an object, or null when it is absent or this is not an object.
    const Json* get(std::string_view key) const;

    bool isObject() const
    {
        return kind == Kind::Object;
    }
    bool isArray() const
    {
        return kind == Kind::Array;
    }
    bool isString() const
    {
        return kind == Kind::String;
    }
    // Convenience readers with a default.
    std::string text(std::string_view key, std::string_view fallback = "") const;
    bool flag(std::string_view key) const;
};

// Parses a whole document. On failure returns false and says where in `error`.
bool parseJson(std::string_view text, Json& out, std::string& error);

// The value written back as compact JSON.
std::string dumpJson(const Json& value);

} // namespace sluaint
