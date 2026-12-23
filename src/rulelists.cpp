#include "rulelists.h"

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <map>
#include <vector>

namespace sluaint
{

namespace
{

// How a value-type of the definitions is written in SLua; null for the ones whose place in a list is
// not fixed (the headers of HTTP_CUSTOM_HEADER) or that this version does not know.
const char* wanted(const std::string& type)
{
    static const std::map<std::string, const char*> words = {{"integer", "a number"}, {"float", "a number"}, {"boolean", "true or false"},
        {"string", "a string"}, {"string-csv", "a string"}, {"vector", "a vector"}, {"rotation", "a quaternion"}, {"key", "a uuid"},
        {"asset", "the name or the uuid of an item"}};
    auto found = words.find(type);
    return found == words.end() ? nullptr : found->second;
}

const char* described(ValueKind kind)
{
    switch (kind)
    {
    case ValueKind::Boolean:
        return "a boolean";
    case ValueKind::Number:
        return "a number";
    case ValueKind::String:
        return "a string";
    case ValueKind::Uuid:
        return "a uuid";
    case ValueKind::Vector:
        return "a vector";
    case ValueKind::Quaternion:
        return "a quaternion";
    case ValueKind::Unknown:
        break;
    }
    return "this";
}

// "This function will return an error if given data of the wrong type" (Linden Lab's page of
// llSetLinkPrimitiveParamsFast). Only what cannot pass for the other: a boolean is a number in LSL, a
// string may hold a key, and a number given for a string is left alone.
bool mismatch(const std::string& type, ValueKind kind)
{
    bool number = kind == ValueKind::Number, boolean = kind == ValueKind::Boolean;
    bool text = kind == ValueKind::String || kind == ValueKind::Uuid;
    bool vector = kind == ValueKind::Vector, quaternion = kind == ValueKind::Quaternion;
    if (kind == ValueKind::Unknown)
        return false;
    if (type == "integer" || type == "float" || type == "boolean")
        return text || vector || quaternion;
    if (type == "vector")
        return !vector;
    if (type == "rotation")
        return !quaternion;
    if (type == "string" || type == "string-csv")
        return vector || quaternion;
    if (type == "key" || type == "asset")
        return number || boolean || vector || quaternion;
    return false;
}

struct ListReader
{
    const std::string& function;
    const RuleListParameter& parameter;
    const Luau::AstExprTable& table;
    const Luau::Module* module;
    const InitialValues& initial;
    const std::set<std::string>& assignedGlobals;
    const Reference& reference = Reference::get();

    size_t index = 0;
    std::string before = {}; // the flag read last

    // The global constant of the library an element is, or null.
    const char* constant(Luau::AstExpr* expr) const
    {
        Luau::AstExprGlobal* global = unwrap(expr)->as<Luau::AstExprGlobal>();
        if (!global || assignedGlobals.count(global->name.value) || !reference.constants->get(global->name.value))
            return nullptr;
        return global->name.value;
    }

    bool isFlag(const char* name) const
    {
        if (!name)
            return false;
        // PRIM_LINK_TARGET "used to get or set properties for multiple linked prims"
        if (parameter.reading && strcmp(name, "PRIM_LINK_TARGET") == 0 && parameter.list == "PrimParamGet")
            return true;
        const Json* lists = reference.constants->get(name)->get("lists");
        return lists && std::any_of(lists->array.begin(), lists->array.end(), [&](const Json& list) { return list.string == parameter.list; });
    }

    ValueKind kindOf(Luau::AstExpr* expr) const
    {
        expr = unwrap(expr);
        if (expr->is<Luau::AstExprConstantNumber>())
            return ValueKind::Number;
        if (expr->is<Luau::AstExprConstantString>())
            return ValueKind::String;
        if (expr->is<Luau::AstExprConstantBool>())
            return ValueKind::Boolean;
        const Luau::TypeId* type = module ? module->astTypes.find(expr) : nullptr;
        ValueKind kind = type ? valueKind(*type) : ValueKind::Unknown;
        // without --!strict a local has no type of its own: what it was given has one
        if (Luau::AstExprLocal* local = kind == ValueKind::Unknown ? expr->as<Luau::AstExprLocal>() : nullptr)
        {
            auto given = initial.find(local->local);
            if (given != initial.end() && !given->second->is<Luau::AstExprLocal>())
                return kindOf(given->second);
        }
        return kind;
    }

    // A call at the end of a table gives all its results: one for sure only when it is one of these.
    bool single(Luau::AstExpr* expr) const
    {
        if (expr->is<Luau::AstExprVarargs>())
            return false;
        Luau::AstExprCall* call = expr->as<Luau::AstExprCall>(); // in parentheses it gives one
        if (!call)
            return true;
        if (Luau::AstExprGlobal* global = call->func->as<Luau::AstExprGlobal>())
        {
            static const std::set<std::string> builders = {"vector", "quaternion", "rotation", "uuid", "tostring", "tonumber", "tovector",
                "toquaternion", "torotation"};
            return builders.count(global->name.value) && !assignedGlobals.count(global->name.value);
        }
        const char* member = nullptr;
        const char* library = globalMember(call->func, member);
        const Json* entry = library ? reference.function(std::string(library) + "." + member) : nullptr;
        return entry && !entry->text("return").empty() && (strcmp(library, "ll") == 0 || strcmp(library, "llcompat") == 0);
    }

    // The element at the current place: null when the list ends there, `known` false when the
    // number of elements from there on is not known.
    Luau::AstExpr* element(bool& known) const
    {
        known = true;
        if (index >= table.items.size)
            return nullptr;
        Luau::AstExpr* expr = table.items.data[index].value;
        if (index + 1 == table.items.size && !single(expr))
            known = false;
        if (unwrap(expr)->is<Luau::AstExprConstantNil>())
            known = false;
        return expr;
    }

    static std::string shape(const std::vector<const Json*>& values)
    {
        if (values.size() == 1 && values[0]->text("name") == "value")
            return wanted(values[0]->text("type"));
        std::string out;
        for (const Json* value : values)
            out += (out.empty() ? "" : ", ") + value->text("name");
        return out;
    }

    // Reads the values of a flag. False when the reading stops, with a problem or without.
    bool values(const std::string& flag, const Json& rule, const Luau::Location& flagLocation, std::optional<RuleListProblem>& problem)
    {
        std::vector<const Json*> expected;
        if (const Json* all = rule.get("values"))
            for (const Json& value : all->array)
            {
                std::string access = value.text("access");
                if (parameter.reading ? access != "arg" : access == "read")
                    continue;
                if (!wanted(value.text("type")))
                    return false;
                expected.push_back(&value);
            }
        for (const Json* value : expected)
        {
            bool known = true;
            Luau::AstExpr* expr = element(known);
            if (!known)
                return false;
            const char* name = expr ? constant(expr) : nullptr;
            std::string what = value->text("name") == "value" ? "it" : "its " + value->text("name");
            if (!expr || isFlag(name))
            {
                problem = RuleListProblem{expr ? expr->location : flagLocation, flag + " takes " + shape(expected) + " in the list of " + function + ": " +
                    what + " is missing" + (name ? std::string(" before ") + name : " at the end of the list")};
                return false;
            }
            ValueKind kind = kindOf(expr);
            Luau::AstExprConstantString* text = unwrap(expr)->as<Luau::AstExprConstantString>();
            bool cleared = rule.flag("clearable") && kind == ValueKind::String && (!text || text->value.size == 0);
            if (!cleared && mismatch(value->text("type"), kind))
            {
                std::string takes = shape(expected);
                problem = RuleListProblem{expr->location, flag + " takes " + takes + " in the list of " + function + ": " +
                    (value->text("name") == "value" ? std::string("this") : value->text("name")) + " is " + described(kind) +
                    (value->text("name") == "value" ? std::string() : std::string(", not ") + wanted(value->text("type")))};
                return false;
            }
            ++index;
        }
        return true;
    }

    std::optional<RuleListProblem> read()
    {
        std::optional<RuleListProblem> problem;
        for (const Luau::AstExprTable::Item& item : table.items)
            if (item.kind != Luau::AstExprTable::Item::Kind::List)
                return problem; // a dictionary: W4002
        while (index < table.items.size)
        {
            bool known = true;
            Luau::AstExpr* expr = element(known);
            if (!known)
                return problem;
            const char* name = constant(expr);
            if (!isFlag(name))
            {
                const Json* lists = name ? reference.constants->get(name)->get("lists") : nullptr;
                ValueKind kind = kindOf(expr);
                if (lists)
                    problem = RuleListProblem{expr->location, std::string(name) + " is not a parameter that " + function + (parameter.reading ? " reads" : " takes")};
                else if (kind != ValueKind::Unknown && kind != ValueKind::Number)
                    problem = RuleListProblem{expr->location, std::string("the list of ") + function + " has " + described(kind) +
                        " where a parameter starts" + (before.empty() ? std::string() : ": check the values of " + before + " before it")};
                return problem;
            }
            const Json* rule = reference.constants->get(name)->get("rule");
            if (!rule)
                return problem;
            before = name;
            ++index;
            Luau::AstExpr* first = index < table.items.size ? table.items.data[index].value : nullptr;
            if (!values(name, *rule, expr->location, problem))
                return problem;
            // PRIM_TYPE, PRIM_TYPE_BOX...: the first value says what comes next
            if (const Json* kinds = parameter.reading ? nullptr : rule->get("kinds"))
            {
                const char* chosen = first ? constant(first) : nullptr;
                bool listed = chosen && std::any_of(kinds->array.begin(), kinds->array.end(), [&](const Json& kind) { return kind.string == chosen; });
                const Json* more = listed ? reference.constants->get(chosen)->get("rule") : nullptr;
                if (!more || !values(chosen, *more, first->location, problem))
                    return problem;
            }
        }
        return problem;
    }
};

std::string limit(const Json& value)
{
    char text[96];
    if (value.isArray() && value.array.size() == 3)
        std::snprintf(text, sizeof(text), "<%g, %g, %g>", value.array[0].number, value.array[1].number, value.array[2].number);
    else
        std::snprintf(text, sizeof(text), "%g", value.number);
    return text;
}

} // namespace

std::optional<RuleListProblem> checkRuleList(
    const std::string& function, const RuleListParameter& parameter, const Luau::AstExprTable& table, const Luau::Module* module,
    const InitialValues& initial, const std::set<std::string>& assignedGlobals
)
{
    return ListReader{function, parameter, table, module, initial, assignedGlobals}.read();
}

std::string ruleShape(const Json& rule)
{
    static const std::map<std::string, std::string> types = {{"integer", "number"}, {"float", "number"}, {"rotation", "quaternion"}, {"key", "uuid"},
        {"asset", "string | uuid"}, {"string-csv", "string"}, {"string-multi", "string, once or more"}, {"string-map", "string, a name then its value"}};
    std::string out;
    if (const Json* values = rule.get("values"))
        for (const Json& value : values->array)
        {
            auto type = types.find(value.text("type"));
            out += (out.empty() ? "" : ", ") + value.text("name") + ": " + (type == types.end() ? value.text("type") : type->second);
            const Json *low = value.get("min"), *high = value.get("max");
            if (low && high)
                out += " (" + limit(*low) + " to " + limit(*high) + ")";
            if (value.text("access") == "read")
                out += " (read only)";
        }
    return out;
}

} // namespace sluaint
