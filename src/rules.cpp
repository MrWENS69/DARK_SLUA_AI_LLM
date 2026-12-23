#include "rules.h"

#include "ast.h"
#include "bytecode.h"
#include "reference.h"
#include "rulelists.h"
#include "util.h"

#include "Luau/Ast.h"
#include "Luau/Module.h"
#include "Luau/Type.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <map>
#include <optional>
#include <set>
#include <unordered_map>
#include <unordered_set>

namespace sluaint
{

Luau::AstExpr* unwrap(Luau::AstExpr* expr)
{
    while (expr)
    {
        if (Luau::AstExprGroup* group = expr->as<Luau::AstExprGroup>())
            expr = group->expr;
        else if (Luau::AstExprTypeAssertion* assertion = expr->as<Luau::AstExprTypeAssertion>())
            expr = assertion->expr;
        else
            break;
    }
    return expr;
}

// `library.member` (or `library:member`) on a global: the library, or null.
const char* globalMember(Luau::AstExpr* expr, const char*& member, char* op)
{
    Luau::AstExprIndexName* index = expr ? expr->as<Luau::AstExprIndexName>() : nullptr;
    if (!index)
        return nullptr;
    Luau::AstExprGlobal* global = index->expr->as<Luau::AstExprGlobal>();
    if (!global)
        return nullptr;
    member = index->index.value;
    if (op)
        *op = index->op;
    return global->name.value;
}

ValueKind valueKind(Luau::TypeId type)
{
    type = Luau::follow(type);
    if (const Luau::PrimitiveType* primitive = Luau::get<Luau::PrimitiveType>(type))
    {
        if (primitive->type == Luau::PrimitiveType::Number)
            return ValueKind::Number;
        if (primitive->type == Luau::PrimitiveType::String)
            return ValueKind::String;
        if (primitive->type == Luau::PrimitiveType::Boolean)
            return ValueKind::Boolean;
    }
    else if (const Luau::SingletonType* singleton = Luau::get<Luau::SingletonType>(type))
    {
        if (Luau::get<Luau::StringSingleton>(singleton))
            return ValueKind::String;
        if (Luau::get<Luau::BooleanSingleton>(singleton))
            return ValueKind::Boolean;
    }
    else if (const Luau::ExternType* object = Luau::get<Luau::ExternType>(type))
    {
        if (object->name == "uuid")
            return ValueKind::Uuid;
        if (object->name == "vector")
            return ValueKind::Vector;
        if (object->name == "quaternion")
            return ValueKind::Quaternion;
    }
    return ValueKind::Unknown;
}

namespace
{

// A line table that wastes less than this many bytes is not worth a warning.
const int kLineTableWaste = 256;

struct Request
{
    const char* function;      // member of ll and of llcompat
    const char* events[2];     // one of them must have a handler
};

// The requests whose answer is an event of the same script. Left out on purpose, as in lslint -e:
// HTTP and dataserver requests (their events reach the other scripts of the prim as well),
// ll.RequestPermissions (a script may poll ll.GetPermissions) and ll.TakeControls (taken to keep
// running where scripts are disabled).
const Request kRequests[] = {
    {"Listen", {"listen", nullptr}},
    {"Sensor", {"sensor", "no_sensor"}},
    {"SensorRepeat", {"sensor", "no_sensor"}},
    {"RequestURL", {"http_request", nullptr}},
    {"RequestSecureURL", {"http_request", nullptr}},
    {"Target", {"at_target", "not_at_target"}},
    {"RotTarget", {"at_rot_target", "not_at_rot_target"}},
    {"SetTimerEvent", {"timer", nullptr}}, // llcompat only: ll has LLTimers instead
};

std::string literal(Luau::AstExpr* expr, bool& isLiteral)
{
    Luau::AstExprConstantString* text = expr ? unwrap(expr)->as<Luau::AstExprConstantString>() : nullptr;
    isLiteral = text != nullptr;
    return text ? std::string(text->value.data, text->value.size) : std::string();
}

// The tables of the library, which no script can write to. LLEvents and LLTimers are not tables, and
// take fields of their own.
bool isLibraryTable(const char* name)
{
    static const std::set<std::string> tables = {"_G", "bit32", "buffer", "coroutine", "debug", "ll", "llbase64", "llcompat", "lljson", "llprim",
        "math", "os", "quaternion", "rotation", "string", "table", "utf8", "uuid", "vector"};
    return tables.count(name) != 0;
}

bool isArrayType(Luau::TypeId type)
{
    const Luau::TableType* table = Luau::get<Luau::TableType>(Luau::follow(type));
    if (!table || !table->indexer || !table->props.empty())
        return false;
    const Luau::PrimitiveType* index = Luau::get<Luau::PrimitiveType>(Luau::follow(table->indexer->indexType));
    return index && index->type == Luau::PrimitiveType::Number;
}

struct Rules : Luau::AstVisitor
{
    const RuleContext& context;
    const Reference& reference;
    std::vector<Diagnostic>& out;

    // events
    std::set<std::string> handled;                                    // events the script registers a handler for
    bool dynamicHandlers = false;                                     // a registration sluaint cannot name
    std::unordered_set<const Luau::AstExprGlobal*> understoodEvents;  // uses of LLEvents that were read
    std::vector<const Luau::AstExprGlobal*> eventsUses;               // every use of the global LLEvents
    std::map<std::string, std::pair<std::string, Luau::Location>> requests; // event key -> (function, first call)

    // handlers added by a handler, reported when the script removes none (see piles)
    std::vector<std::pair<Luau::Location, std::string>> piles;
    bool removesHandlers = false;

    // arrays
    std::unordered_set<const Luau::AstLocal*> arrays; // locals that hold an array for sure
    std::unordered_set<const Luau::AstLocal*> reassigned;
    InitialValues initial;

    Rules(const RuleContext& context, std::vector<Diagnostic>& out)
        : context(context)
        , reference(Reference::get())
        , out(out)
    {
    }

    void report(const char* code, const Luau::Location& location, std::string message)
    {
        Diagnostic diagnostic;
        diagnostic.code = code;
        if (const CodeInfo* info = findCode(code))
            diagnostic.severity = info->severity;
        diagnostic.line = location.begin.line + 1;
        diagnostic.column = location.begin.column + 1;
        diagnostic.endLine = location.end.line + 1;
        diagnostic.endColumn = location.end.column + 1;
        diagnostic.message = std::move(message);
        out.push_back(std::move(diagnostic));
    }

    const Luau::TypeId* typeOf(const Luau::AstExpr* expr) const
    {
        return context.module ? context.module->astTypes.find(expr) : nullptr;
    }

    // --- events -----------------------------------------------------------

    // E1106. LLEvents refuses a name it does not know: "'%s' is not a supported event name"
    // (secondlife/slua, VM/src/lllevents.cpp).
    bool knownEvent(const std::string& name, const Luau::Location& location)
    {
        if (reference.eventNames.count(name))
            return true;
        std::string message = "'" + name + "' is not an SLua event";
        if (name == "state_entry" || name == "state_exit")
            message += ": SLua has no states, the top-level code of the script runs when it starts";
        else
        {
            std::vector<std::string> names(reference.eventNames.begin(), reference.eventNames.end());
            if (std::optional<std::string> near = closest(name, names))
                message += "; did you mean '" + *near + "'?";
        }
        report("E1106", location, std::move(message));
        return false;
    }

    // W4007. The handler of a touch, collision, sensor or damage event receives a table of
    // DetectedEvent (LLMultiEventHandler in the definitions), where LSL passed a count.
    void checkDetectedParameter(const std::string& event, Luau::AstExpr* handler)
    {
        Luau::AstExprFunction* function = handler ? unwrap(handler)->as<Luau::AstExprFunction>() : nullptr;
        if (!function || !reference.multiEvents.count(event) || function->args.size == 0)
            return;

        struct NumberUse : Luau::AstVisitor
        {
            const Luau::AstLocal* parameter;
            const Luau::AstExpr* found = nullptr;

            bool is(Luau::AstExpr* expr) const
            {
                Luau::AstExprLocal* local = expr ? unwrap(expr)->as<Luau::AstExprLocal>() : nullptr;
                return local && local->local == parameter;
            }
            void note(Luau::AstExpr* expr)
            {
                if (!found && is(expr))
                    found = expr;
            }
            bool visit(Luau::AstExprBinary* node) override
            {
                switch (node->op)
                {
                case Luau::AstExprBinary::Add:
                case Luau::AstExprBinary::Sub:
                case Luau::AstExprBinary::Mul:
                case Luau::AstExprBinary::Div:
                case Luau::AstExprBinary::FloorDiv:
                case Luau::AstExprBinary::Mod:
                case Luau::AstExprBinary::Pow:
                case Luau::AstExprBinary::CompareLt:
                case Luau::AstExprBinary::CompareLe:
                case Luau::AstExprBinary::CompareGt:
                case Luau::AstExprBinary::CompareGe:
                    note(node->left);
                    note(node->right);
                    break;
                default:
                    break;
                }
                return true;
            }
            bool visit(Luau::AstStatFor* node) override
            {
                note(node->from);
                note(node->to);
                return true;
            }
        } use;
        use.parameter = function->args.data[0];
        function->body->visit(&use);
        if (use.found)
        {
            std::string name = use.parameter->name.value;
            report(
                "W4007", use.found->location,
                "the handler of '" + event + "' receives a table of DetectedEvent, not a count: '" + name +
                    "' is used as a number here. Use #" + name + " for the count and " + name + "[i]:getKey() for the details"
            );
        }
    }

    // Whether a statement may leave the function before what follows it.
    static bool mayReturn(Luau::AstStat* statement)
    {
        struct Returns : Luau::AstVisitor
        {
            bool found = false;
            bool visit(Luau::AstStatReturn*) override
            {
                found = true;
                return false;
            }
            bool visit(Luau::AstExprFunction*) override
            {
                return false;
            }
        } returns;
        statement->visit(&returns);
        return returns.found;
    }

    // What a handler does every time it is called: the calls that are statements of its body, up to
    // the first statement that may return.
    //
    // W4010. LLEvents:on and LLTimers:every add to the end of a list, whatever it holds already
    // (llevents_on, VM/src/lllevents.cpp; lltimers_on, VM/src/llltimers.cpp), and only the function
    // itself removes it. A function written on the spot whose value is not kept is there for good.
    // Linden Lab's guides list both among the common pitfalls.
    //
    // W4011. LINK_THIS and LINK_SET include the script that sends: "This causes an infinite loop with
    // link_message" (Linden Lab's guide of the events).
    void checkEveryTime(const std::string& event, Luau::AstExpr* handler)
    {
        // answers that a script asks for, often once
        static const std::set<std::string> answers = {"dataserver", "http_response", "run_time_permissions", "experience_permissions",
            "experience_permissions_denied"};
        Luau::AstExprFunction* function = handler ? unwrap(handler)->as<Luau::AstExprFunction>() : nullptr;
        if (!function)
            return;
        for (Luau::AstStat* statement : function->body->body)
        {
            if (mayReturn(statement))
                return;
            Luau::AstStatExpr* expression = statement->as<Luau::AstStatExpr>();
            Luau::AstExprCall* call = expression ? expression->expr->as<Luau::AstExprCall>() : nullptr;
            const char* member = nullptr;
            char op = '.';
            const char* library = call ? globalMember(call->func, member, &op) : nullptr;
            if (!library)
                continue;
            std::string each = event == "timer" ? std::string("each tick of this timer") : "each '" + event + "'";
            bool adds = strcmp(library, "LLEvents") == 0 && strcmp(member, "on") == 0, starts = strcmp(library, "LLTimers") == 0 && strcmp(member, "every") == 0;
            if (op == ':' && (adds || starts) && !answers.count(event) && call->args.size == 2 && unwrap(call->args.data[1])->is<Luau::AstExprFunction>())
            {
                bool isLiteral = false;
                std::string name = literal(call->args.data[0], isLiteral);
                piles.push_back(
                    {call->location, adds ? each + " adds one more handler" + (isLiteral ? " for '" + name + "'" : std::string()) +
                                                ", and nothing can remove it: register it once, outside of this handler"
                                          : each + " starts one more timer, and nothing can stop it: keep it, timer = LLTimers:every(...), and call "
                                                   "LLTimers:off(timer) before the next one"}
                );
            }
            bool isLibrary = strcmp(library, "ll") == 0 || strcmp(library, "llcompat") == 0;
            if (event == "link_message" && op == '.' && isLibrary && strcmp(member, "MessageLinked") == 0 && call->args.size > 0)
            {
                Luau::AstExprGlobal* target = unwrap(call->args.data[0])->as<Luau::AstExprGlobal>();
                if (target && (target->name == "LINK_THIS" || target->name == "LINK_SET"))
                    report(
                        "W4011", call->location,
                        std::string(target->name.value) + " includes this script: its own message calls this handler again, without end. Test the message "
                                                          "before answering it, or send to LINK_ALL_OTHERS, the other prims"
                    );
            }
        }
    }

    void registered(const std::string& event, const Luau::Location& nameLocation, Luau::AstExpr* handler)
    {
        if (knownEvent(event, nameLocation))
        {
            handled.insert(event);
            checkDetectedParameter(event, handler);
            checkEveryTime(event, handler);
        }
    }

    // --- calls ------------------------------------------------------------

    bool visit(Luau::AstExprGlobal* node) override
    {
        if (strcmp(node->name.value, "LLEvents") == 0)
            eventsUses.push_back(node);
        return true;
    }

    bool visit(Luau::AstExprCall* node) override
    {
        const char* member = nullptr;
        char op = '.';
        const char* library = globalMember(node->func, member, &op);
        if (!library)
            return true;

        if (op == ':' && (strcmp(library, "LLEvents") == 0 || strcmp(library, "LLTimers") == 0))
        {
            if (strcmp(member, "off") == 0 || strcmp(member, "listeners") == 0)
                removesHandlers = true;
            if (strcmp(library, "LLTimers") == 0 && strcmp(member, "every") == 0 && node->args.size > 1)
                checkEveryTime("timer", node->args.data[1]);
        }

        if (strcmp(library, "LLEvents") == 0 && op == ':')
        {
            const Luau::AstExprGlobal* events = node->func->as<Luau::AstExprIndexName>()->expr->as<Luau::AstExprGlobal>();
            bool isLiteral = false;
            std::string event = node->args.size > 0 ? literal(node->args.data[0], isLiteral) : std::string();
            bool registers = strcmp(member, "on") == 0 || strcmp(member, "once") == 0;
            if (registers || strcmp(member, "off") == 0 || strcmp(member, "listeners") == 0)
            {
                understoodEvents.insert(events);
                if (!isLiteral)
                    dynamicHandlers = dynamicHandlers || registers;
                else if (registers)
                    registered(event, node->args.data[0]->location, node->args.size > 1 ? node->args.data[1] : nullptr);
                else
                    knownEvent(event, node->args.data[0]->location);
            }
            else if (strcmp(member, "eventNames") == 0)
                understoodEvents.insert(events);
            return true;
        }

        bool isLl = strcmp(library, "ll") == 0, isCompat = strcmp(library, "llcompat") == 0;
        if ((!isLl && !isCompat) || op != '.')
            return true;
        std::string name = std::string(library) + "." + member;

        // E1104. An ll function with index semantics raises "passed 0 when a 1-based index was
        // expected" (luaSL_checkindexlike, secondlife/slua VM/src/llsl.cpp). llcompat keeps LSL's
        // indexes, and so does `ll` once the script has assigned llcompat to it.
        if (isLl && !context.assignedGlobals.count("ll"))
        {
            auto indexes = reference.indexArguments.find(name);
            if (indexes != reference.indexArguments.end())
                for (int position : indexes->second)
                {
                    if (size_t(position) >= node->args.size)
                        continue;
                    Luau::AstExprConstantNumber* number = unwrap(node->args.data[position])->as<Luau::AstExprConstantNumber>();
                    if (number && number->value == 0.0)
                        report(
                            "E1104", number->location,
                            "index 0 does not exist: " + name + " counts from 1 in SLua (1 is the first element, -1 the last)"
                        );
                }
        }

        // W4002. A dictionary given for a list parameter is read option by option (slua_ruleset_serialize,
        // secondlife/slua VM/src/llruleset_builder.cpp): a key that is no option is never looked at.
        auto options = reference.optionArguments.find(name);
        if (options != reference.optionArguments.end())
            for (const auto& [position, fields] : options->second)
            {
                if (size_t(position) >= node->args.size)
                    continue;
                Luau::AstExprTable* table = unwrap(node->args.data[position])->as<Luau::AstExprTable>();
                if (!table)
                    continue;
                const std::string& type = reference.optionTypes.at(name).at(position);
                std::vector<std::string> names(fields.begin(), fields.end());
                for (const Luau::AstExprTable::Item& item : table->items)
                {
                    if (item.kind == Luau::AstExprTable::Item::Kind::List)
                        break; // an LSL-style list of flags and values
                    bool isLiteral = false;
                    std::string key = literal(item.key, isLiteral);
                    if (!isLiteral || fields.count(key))
                        continue;
                    std::string message = "'" + key + "' is not an option of " + name + " (" + type + "): it is ignored without an error";
                    if (std::optional<std::string> near = closest(key, names))
                        message += "; did you mean '" + *near + "'?";
                    report("W4002", item.key->location, std::move(message));
                }
            }

        // W4008. The definitions say which flags a list takes and what follows each of them ("lists" and
        // "rule" of slua_doc.json, from member-of, values and value-type of lsl-definitions).
        auto rules = reference.ruleLists.find(name);
        if (rules != reference.ruleLists.end() && size_t(rules->second.position) < node->args.size)
            if (Luau::AstExprTable* table = unwrap(node->args.data[rules->second.position])->as<Luau::AstExprTable>())
                if (std::optional<RuleListProblem> problem = checkRuleList(name, rules->second, *table, context.module, initial, context.assignedGlobals))
                    report("W4008", problem->location, std::move(problem->message));

        for (const Request& request : kRequests)
            if (strcmp(member, request.function) == 0 && (isCompat || strcmp(member, "SetTimerEvent") != 0))
            {
                std::string key = request.events[0];
                if (!requests.count(key))
                    requests[key] = {name, node->location};
            }
        return true;
    }

    // --- the library is read-only -----------------------------------------

    // The fields an enclosing `if` asks about, as "library.field": a field that is added only when it
    // is missing (`if not ll.New then ll.New = ... end`) may never be assigned in-world.
    std::vector<std::string> asked;

    struct Fields : Luau::AstVisitor
    {
        std::vector<std::string>& names;

        explicit Fields(std::vector<std::string>& names)
            : names(names)
        {
        }

        bool visit(Luau::AstExprIndexName* node) override
        {
            if (Luau::AstExprGlobal* global = node->expr->as<Luau::AstExprGlobal>())
                names.push_back(std::string(global->name.value) + "." + node->index.value);
            return true;
        }
    };

    // E1108. The SLua machine calls luaL_sandbox on the environment of the scripts
    // (Executor/src/Executor.cpp): "set all libraries to read-only" (VM/src/linit.cpp). Writing a field
    // raises "attempt to modify a readonly table", for a field that exists as for a new one.
    void writes(Luau::AstExpr* target)
    {
        Luau::AstExpr* owner = nullptr;
        std::string field;
        if (Luau::AstExprIndexName* named = target->as<Luau::AstExprIndexName>())
        {
            owner = named->expr;
            field = named->index.value;
        }
        else if (Luau::AstExprIndexExpr* indexed = target->as<Luau::AstExprIndexExpr>())
        {
            owner = indexed->expr;
            bool isLiteral = false;
            field = literal(indexed->index, isLiteral);
        }
        Luau::AstExprGlobal* global = owner ? unwrap(owner)->as<Luau::AstExprGlobal>() : nullptr;
        if (!global || !isLibraryTable(global->name.value) || context.assignedGlobals.count(global->name.value))
            return;
        std::string library = global->name.value;
        if (std::find(asked.begin(), asked.end(), library + "." + field) != asked.end())
            return;
        std::string message = library + " is read-only in SLua, this always raises an error: ";
        if (library == "_G")
            message += field.empty() ? "assign the global by its name" : "write " + field + " = ...";
        else
            message += "write to a table of your own, local my = setmetatable({}, { __index = " + library + " })";
        report("E1108", target->location, std::move(message));
    }

    bool visit(Luau::AstStatCompoundAssign* node) override
    {
        writes(node->var);
        return true;
    }

    // --- handlers written as fields of LLEvents ---------------------------

    bool visit(Luau::AstStatFunction* node) override
    {
        const char* member = nullptr;
        char op = '.';
        const char* library = globalMember(node->name, member, &op);
        writes(node->name);
        if (library && strcmp(library, "LLEvents") == 0)
        {
            understoodEvents.insert(node->name->as<Luau::AstExprIndexName>()->expr->as<Luau::AstExprGlobal>());
            // E1107. "Event handler defined with ':' syntax; use '.' instead" (VM/src/lllevents.cpp).
            if (op == ':')
                report(
                    "E1107", node->name->location,
                    std::string("an event handler cannot be defined with ':', LLEvents refuses it: write function LLEvents.") + member + "(...)"
                );
            else
                registered(member, node->name->as<Luau::AstExprIndexName>()->indexLocation, node->func);
        }
        return true;
    }

    bool visit(Luau::AstStatAssign* node) override
    {
        for (size_t i = 0; i < node->vars.size; ++i)
        {
            writes(node->vars.data[i]);
            const char* member = nullptr;
            char op = '.';
            const char* library = globalMember(node->vars.data[i], member, &op);
            if (!library || strcmp(library, "LLEvents") != 0)
                continue;
            Luau::AstExprIndexName* index = node->vars.data[i]->as<Luau::AstExprIndexName>();
            understoodEvents.insert(index->expr->as<Luau::AstExprGlobal>());
            Luau::AstExpr* value = i < node->values.size ? node->values.data[i] : nullptr;
            if (value && unwrap(value)->is<Luau::AstExprConstantNil>())
            {
                knownEvent(member, index->indexLocation); // a handler removed
                removesHandlers = true;
            }
            else
                registered(member, index->indexLocation, value);
        }
        return true;
    }

    // --- conditions -------------------------------------------------------

    // W4004. In Lua only nil and false are false: 0, "" and NULL_KEY are true (the uuid type has
    // an `istruthy` property for the LSL meaning, VM/src/llsl.cpp).
    void checkCondition(Luau::AstExpr* condition)
    {
        Luau::AstExpr* expr = unwrap(condition);
        if (!expr)
            return;
        if (Luau::AstExprBinary* binary = expr->as<Luau::AstExprBinary>())
        {
            if (binary->op == Luau::AstExprBinary::And || binary->op == Luau::AstExprBinary::Or)
            {
                checkCondition(binary->left);
                checkCondition(binary->right);
                return;
            }
            if (binary->op > Luau::AstExprBinary::Concat)
                return; // a comparison
        }
        if (Luau::AstExprUnary* unary = expr->as<Luau::AstExprUnary>())
            if (unary->op == Luau::AstExprUnary::Op::Not)
            {
                checkCondition(unary->expr);
                return;
            }
        // Only what is computed on the spot: the result of a call, of an operator or of `#`. A
        // variable or a table field may be nil whatever its declared type says (`if cache[key] then`),
        // and a literal says what it means (`while 1 do`).
        bool computed = expr->is<Luau::AstExprCall>() || expr->is<Luau::AstExprUnary>();
        if (Luau::AstExprBinary* operation = expr->as<Luau::AstExprBinary>())
            computed = operation->op <= Luau::AstExprBinary::Concat;
        if (!computed)
            return;
        const Luau::TypeId* type = typeOf(expr);
        if (!type)
            return;
        const char* what = nullptr;
        switch (valueKind(*type))
        {
        case ValueKind::Number:
            what = "a number is never false in Lua, 0 included: compare it, `~= 0`";
            break;
        case ValueKind::String:
            what = "a string is never false in Lua, \"\" included: compare it, `~= \"\"`";
            break;
        case ValueKind::Uuid:
            what = "a uuid is never false in Lua, NULL_KEY included: test its .istruthy, or compare it with NULL_KEY";
            break;
        case ValueKind::Vector:
            what = "a vector is never false in Lua, ZERO_VECTOR included: compare it with the value you mean";
            break;
        case ValueKind::Quaternion:
            what = "a rotation is never false in Lua: compare it with the value you mean";
            break;
        case ValueKind::Boolean:
        case ValueKind::Unknown:
            return;
        }
        report("W4004", expr->location, std::string("this test is always true: ") + what);
    }

    bool visit(Luau::AstStatIf* node) override
    {
        checkCondition(node->condition);
        size_t before = asked.size();
        Fields fields(asked);
        node->condition->visit(&fields);
        node->condition->visit(this);
        node->thenbody->visit(this);
        if (node->elsebody)
            node->elsebody->visit(this);
        asked.resize(before);
        return false;
    }

    bool visit(Luau::AstStatWhile* node) override
    {
        checkCondition(node->condition);
        return true;
    }

    bool visit(Luau::AstStatRepeat* node) override
    {
        checkCondition(node->condition);
        return true;
    }

    bool visit(Luau::AstExprIfElse* node) override
    {
        checkCondition(node->condition);
        return true;
    }

    // --- arrays -----------------------------------------------------------

    static std::string spelled(Luau::AstExpr* expr)
    {
        expr = unwrap(expr);
        if (Luau::AstExprLocal* local = expr->as<Luau::AstExprLocal>())
            return local->local->name.value;
        if (Luau::AstExprGlobal* global = expr->as<Luau::AstExprGlobal>())
            return global->name.value;
        return "";
    }

    static bool sameVariable(Luau::AstExpr* a, Luau::AstExpr* b)
    {
        a = unwrap(a);
        b = unwrap(b);
        Luau::AstExprLocal* localA = a->as<Luau::AstExprLocal>();
        Luau::AstExprLocal* localB = b->as<Luau::AstExprLocal>();
        if (localA && localB)
            return localA->local == localB->local;
        Luau::AstExprGlobal* globalA = a->as<Luau::AstExprGlobal>();
        Luau::AstExprGlobal* globalB = b->as<Luau::AstExprGlobal>();
        return globalA && globalB && globalA->name == globalB->name;
    }

    // The call of ll.GetNumberOfSides or ll.GetLinkNumberOfSides an expression is, through a local.
    Luau::AstExprCall* sidesCall(Luau::AstExpr* expr) const
    {
        expr = unwrap(expr);
        if (Luau::AstExprLocal* local = expr->as<Luau::AstExprLocal>())
        {
            auto given = initial.find(local->local);
            if (given == initial.end())
                return nullptr;
            expr = given->second;
        }
        Luau::AstExprCall* call = expr->as<Luau::AstExprCall>();
        const char* member = nullptr;
        const char* library = call ? globalMember(call->func, member) : nullptr;
        bool isLibrary = library && (strcmp(library, "ll") == 0 || strcmp(library, "llcompat") == 0);
        return isLibrary && (strcmp(member, "GetNumberOfSides") == 0 || strcmp(member, "GetLinkNumberOfSides") == 0) ? call : nullptr;
    }

    // W4009. The faces of a prim count from 0 in SLua as in LSL: the definitions give the index
    // semantics that ll functions shift by one to no parameter named face, and SLua's own tests of
    // llprim color face 0 (tests/conformance/llprim.lua).
    void checkFaces(Luau::AstStatFor* node)
    {
        Luau::AstExprConstantNumber* from = unwrap(node->from)->as<Luau::AstExprConstantNumber>();
        if (!from || node->step || (from->value != 0.0 && from->value != 1.0))
            return;
        Luau::AstExpr* to = unwrap(node->to);
        bool last = false; // the loop ends at the last face, sides - 1
        if (Luau::AstExprBinary* minus = to->as<Luau::AstExprBinary>())
        {
            Luau::AstExprConstantNumber* one = minus->op == Luau::AstExprBinary::Sub ? unwrap(minus->right)->as<Luau::AstExprConstantNumber>() : nullptr;
            if (!one || one->value != 1.0)
                return;
            to = minus->left;
            last = true;
        }
        if (!sidesCall(to) || (from->value == 0.0 && last))
            return;

        struct FaceUse : Luau::AstVisitor
        {
            const Reference& reference;
            const Luau::AstLocal* counter;
            bool found = false;

            FaceUse(const Reference& reference, const Luau::AstLocal* counter)
                : reference(reference)
                , counter(counter)
            {
            }
            bool is(Luau::AstExpr* expr) const
            {
                Luau::AstExprLocal* local = unwrap(expr)->as<Luau::AstExprLocal>();
                return local && local->local == counter;
            }
            // the value that follows a flag whose first value is a face
            void list(Luau::AstExprTable* table)
            {
                for (size_t i = 0; i + 1 < table->items.size; ++i)
                {
                    Luau::AstExprGlobal* flag = unwrap(table->items.data[i].value)->as<Luau::AstExprGlobal>();
                    const Json* entry = flag ? reference.constants->get(flag->name.value) : nullptr;
                    const Json* rule = entry ? entry->get("rule") : nullptr;
                    const Json* values = rule ? rule->get("values") : nullptr;
                    if (values && !values->array.empty() && values->array[0].text("name") == "face" && is(table->items.data[i + 1].value))
                        found = true;
                }
            }
            bool visit(Luau::AstExprTable* table) override
            {
                list(table);
                return true;
            }
            bool visit(Luau::AstExprCall* call) override
            {
                const char* member = nullptr;
                const char* library = globalMember(call->func, member);
                auto faces = library ? reference.faceArguments.find(std::string(library) + "." + member) : reference.faceArguments.end();
                if (faces != reference.faceArguments.end())
                    for (int position : faces->second)
                        found = found || (size_t(position) < call->args.size && is(call->args.data[position]));
                return true;
            }
        } use(reference, node->var);
        node->body->visit(&use);
        if (!use.found)
            return;
        std::string wrong = from->value == 0.0 ? "asks for one face too many"
            : last                             ? "misses face 0"
                                               : "misses face 0 and asks for one that does not exist";
        report(
            "W4009", node->from->location,
            "the faces of a prim count from 0 in SLua too: this loop " + wrong + ". Write `for " + std::string(node->var->name.value) +
                " = 0, sides - 1`, where sides is their number"
        );
    }

    // W4005. Arrays count from 1 (ll functions included, see E1104): `for i = 0, #t - 1` with t[i]
    // in its body reads t[0], which is nil, and never reaches the last element.
    bool visit(Luau::AstStatFor* node) override
    {
        checkFaces(node);
        Luau::AstExprConstantNumber* from = unwrap(node->from)->as<Luau::AstExprConstantNumber>();
        Luau::AstExprBinary* to = unwrap(node->to)->as<Luau::AstExprBinary>();
        if (!from || from->value != 0.0 || node->step || !to || to->op != Luau::AstExprBinary::Sub)
            return true;
        Luau::AstExprUnary* length = unwrap(to->left)->as<Luau::AstExprUnary>();
        Luau::AstExprConstantNumber* one = unwrap(to->right)->as<Luau::AstExprConstantNumber>();
        if (!length || length->op != Luau::AstExprUnary::Op::Len || !one || one->value != 1.0 || spelled(length->expr).empty())
            return true;

        struct DirectIndex : Luau::AstVisitor
        {
            Luau::AstExpr* array;
            const Luau::AstLocal* counter;
            bool found = false;
            bool visit(Luau::AstExprIndexExpr* index) override
            {
                Luau::AstExprLocal* local = unwrap(index->index)->as<Luau::AstExprLocal>();
                if (local && local->local == counter && sameVariable(index->expr, array))
                    found = true;
                return true;
            }
        } direct;
        direct.array = length->expr;
        direct.counter = node->var;
        node->body->visit(&direct);
        if (direct.found)
        {
            std::string name = spelled(length->expr);
            report(
                "W4005", node->from->location,
                "arrays start at 1 in SLua: this loop reads " + name + "[0], which is nil, and stops before the last element. Write `for " +
                    std::string(node->var->name.value) + " = 1, #" + name + "`"
            );
        }
        return true;
    }

    bool visit(Luau::AstStatLocal* node) override
    {
        for (size_t i = 0; i < node->vars.size && i < node->values.size; ++i)
        {
            Luau::AstExpr* value = unwrap(node->values.data[i]);
            if (!reassigned.count(node->vars.data[i]))
                initial[node->vars.data[i]] = value;
            bool array = false;
            if (Luau::AstExprTable* table = value->as<Luau::AstExprTable>())
            {
                array = table->items.size > 0;
                for (const Luau::AstExprTable::Item& item : table->items)
                    array = array && item.kind == Luau::AstExprTable::Item::Kind::List;
            }
            else if (value->is<Luau::AstExprCall>())
            {
                // the value of the call itself: in nonstrict mode the local that receives it is `any`
                const Luau::TypeId* type = typeOf(value);
                array = type && isArrayType(*type);
            }
            if (array)
                arrays.insert(node->vars.data[i]);
        }
        return true;
    }

    bool visit(Luau::AstExprIndexExpr* node) override
    {
        Luau::AstExprConstantNumber* index = unwrap(node->index)->as<Luau::AstExprConstantNumber>();
        if (!index || index->value != 0.0)
            return true;
        Luau::AstExpr* target = unwrap(node->expr);
        Luau::AstExprLocal* local = target->as<Luau::AstExprLocal>();
        bool array = local && arrays.count(local->local);
        if (!array)
        {
            const Luau::TypeId* type = typeOf(target);
            array = type && isArrayType(*type);
        }
        if (array)
        {
            std::string name = spelled(target);
            report(
                "W4005", node->index->location,
                (name.empty() ? std::string("index 0") : name + "[0]") + " is nil: arrays start at 1 in SLua, the first element is " +
                    (name.empty() ? std::string("at index 1") : name + "[1]")
            );
        }
        return true;
    }

    // --- after the walk ---------------------------------------------------

    // W4003. A request whose answer is an event that no handler of the script receives.
    void finish()
    {
        if (!removesHandlers)
            for (const auto& [location, message] : piles)
                report("W4010", location, message);
        for (const Luau::AstExprGlobal* use : eventsUses)
            if (!understoodEvents.count(use))
                dynamicHandlers = true; // LLEvents handed to something else: handlers may be added anywhere
        if (dynamicHandlers)
            return;
        for (const Request& request : kRequests)
        {
            auto asked = requests.find(request.events[0]);
            if (asked == requests.end() || asked->second.first.empty())
                continue;
            if (handled.count(request.events[0]) || (request.events[1] && handled.count(request.events[1])))
                continue;
            std::string wanted = std::string("'") + request.events[0] + "'";
            if (request.events[1])
                wanted += std::string(" or '") + request.events[1] + "'";
            report(
                "W4003", asked->second.second,
                asked->second.first + " is called but the script has no handler for " + wanted + ": add LLEvents:on(\"" +
                    request.events[0] + "\", ...)"
            );
            asked->second.first.clear(); // one report for the two functions that share an event
        }
    }
};

} // namespace

void checkRules(const RuleContext& context, std::vector<Diagnostic>& out)
{
    if (!context.source || !context.source->root || !Reference::get().error.empty())
        return;
    struct Assigned : Luau::AstVisitor
    {
        std::unordered_set<const Luau::AstLocal*>& locals;

        explicit Assigned(std::unordered_set<const Luau::AstLocal*>& locals)
            : locals(locals)
        {
        }
        bool visit(Luau::AstStatAssign* node) override
        {
            for (Luau::AstExpr* target : node->vars)
                if (Luau::AstExprLocal* local = target->as<Luau::AstExprLocal>())
                    locals.insert(local->local);
            return true;
        }
    };
    Rules rules(context, out);
    Assigned assigned(rules.reassigned);
    context.source->root->visit(&assigned);
    context.source->root->visit(&rules);
    rules.finish();
}

// W4001. The compiler keeps, per function, one 4-byte base line for each group of instructions and
// one byte per instruction; a group cannot span more than 255 lines and the group size is the same
// for the whole function (BytecodeBuilder::writeLineInfo, secondlife/slua). Two consecutive
// instructions more than 255 lines apart, around a long comment, a long string or a nested function,
// therefore shrink the groups of every instruction of the function, down to one base line each.
void checkBytecode(const std::string& bytecode, std::vector<Diagnostic>& out)
{
    for (const LineTable& table : lineTablesWithGaps(bytecode))
    {
        int waste = table.bytes - table.bytesWithoutGap;
        if (waste < kLineTableWaste)
            continue;
        Diagnostic diagnostic;
        diagnostic.code = "W4001";
        diagnostic.severity = Severity::Warning;
        diagnostic.line = diagnostic.endLine = unsigned(std::max(table.gapFrom, 1));
        diagnostic.column = diagnostic.endColumn = 1;
        std::string who = table.function.empty()
            ? (table.definedAt == 0 ? std::string("the top-level code") : "the function at line " + std::to_string(table.definedAt))
            : "function '" + table.function + "'";
        diagnostic.message = who + " has no instruction between lines " + std::to_string(table.gapFrom) + " and " +
                             std::to_string(table.gapTo) + ": a gap of more than 255 lines makes its line table take " +
                             std::to_string(table.bytes) + " bytes of script memory instead of " + std::to_string(table.bytesWithoutGap) +
                             ". Move the code of " + (table.function.empty() && table.definedAt == 0 ? "the top level" : "this function") +
                             " into functions of its own, or the long comment, string or nested function out of it";
        out.push_back(std::move(diagnostic));
    }
}

bool unusedEventFunction(const std::string& name, Diagnostic& out)
{
    const Reference& reference = Reference::get();
    if (!reference.eventNames.count(name))
        return false;
    out.code = "W4006";
    out.severity = Severity::Warning;
    out.message = "function '" + name + "' is never called: SLua does not call a function because of its name. Register it: " +
                  (name == "timer" ? "LLTimers:every(seconds, timer)" : "LLEvents:on(\"" + name + "\", " + name + ")");
    return true;
}

} // namespace sluaint
