#include "engine.h"

#include "rules.h"
#include "util.h"

#include "Luau/Ast.h"
#include "Luau/BuiltinDefinitions.h"
#include "Luau/BytecodeBuilder.h"
#include "Luau/Common.h"
#include "Luau/Compiler.h"
#include "Luau/Config.h"
#include "Luau/Error.h"
#include "Luau/ExperimentalFlags.h"
#include "Luau/FileResolver.h"
#include "Luau/Frontend.h"
#include "Luau/Linter.h"
#include "Luau/Module.h"
#include "Luau/ParseResult.h"
#include "Luau/Scope.h"
#include "Luau/ToString.h"
#include "Luau/Type.h"

#include "luacode.h"

#include <algorithm>
#include <cctype>
#include <cstring>
#include <map>
#include <optional>
#include <tuple>
#include <unordered_map>
#include <unordered_set>

extern const unsigned char sluaint_definitions[];
extern const std::size_t sluaint_definitions_size;
extern const unsigned char sluaint_definitions_newsolver[];
extern const std::size_t sluaint_definitions_newsolver_size;

namespace sluaint
{

namespace
{

// The globals whose members are fixed by Second Life: a member that is not there is nil.
const char* const kLibraries[] = {
    "ll", "llcompat", "lljson", "llbase64", "llprim", "LLEvents", "LLTimers", "string", "table", "math", "bit32",
    "buffer", "os", "utf8", "vector", "quaternion", "rotation", "coroutine", "debug", "uuid",
};

// What to write instead of the functions SLua removed from ll (they survive in llcompat).
const std::pair<const char*, const char*> kRemovedHints[] = {
    {"SetTimerEvent", "use LLTimers:every(seconds, handler) or LLTimers:once(seconds, handler)"},
    {"ResetTime", "keep your own start time, from ll.GetTime() or os.clock()"},
    {"GetAndResetTime", "keep your own start time, from ll.GetTime() or os.clock()"},
    {"SetMemoryLimit", "an SLua script cannot change its memory limit"},
};

struct ScriptResolver : Luau::FileResolver
{
    std::unordered_map<std::string, std::string> sources; // the script being checked, by name

    std::optional<Luau::SourceCode> readSource(const Luau::ModuleName& name) override
    {
        auto it = sources.find(name);
        if (it != sources.end())
            return Luau::SourceCode{it->second, Luau::SourceCode::Script};
        if (std::optional<std::string> content = readFile(name))
            return Luau::SourceCode{*content, Luau::SourceCode::Module};
        return std::nullopt;
    }

    // require("./helper") names a file next to the script; in-world there is no require, the editor
    // tooling inlines such files before upload.
    std::optional<Luau::ModuleInfo> resolveModule(const Luau::ModuleInfo* context, Luau::AstExpr* node, const Luau::TypeCheckLimits&) override
    {
        Luau::AstExprConstantString* literal = node->as<Luau::AstExprConstantString>();
        if (!context || !literal)
            return std::nullopt;
        std::string wanted(literal->value.data, literal->value.size);
        if (wanted.empty() || wanted.find('\0') != std::string::npos)
            return std::nullopt;
        for (const char* suffix : {"", ".luau", ".slua", ".lua"})
        {
            std::string candidate = siblingPath(context->name, wanted + suffix);
            if (isRegularFile(candidate))
                return Luau::ModuleInfo{candidate};
        }
        return std::nullopt;
    }

    std::string getHumanReadableModuleName(const Luau::ModuleName& name) const override
    {
        return name;
    }
};

struct FixedConfig : Luau::ConfigResolver
{
    Luau::Config config;

    const Luau::Config& getConfig(const Luau::ModuleName&, const Luau::TypeCheckLimits&) const override
    {
        return config;
    }
};

// What the conversion of the type checker's findings needs to know about the script itself.
struct ScriptFacts : Luau::AstVisitor
{
    struct GlobalWrite
    {
        Luau::Location location;
        bool topLevel;
    };

    struct GlobalRead
    {
        std::string name;
        Luau::Location location;
    };

    std::vector<Luau::Location> functions;                          // every function body
    std::unordered_map<std::string, std::vector<GlobalWrite>> globalWrites;
    std::vector<GlobalRead> topLevelReads;                          // globals read outside every function
    std::vector<Luau::AstExprIndexName*> memberReads;
    std::vector<Luau::AstExprCall*> globalCalls;                    // calls of a global: `vector(...)`

    bool insideFunction(const Luau::Location& location) const
    {
        for (const Luau::Location& function : functions)
            if (function.encloses(location))
                return true;
        return false;
    }

    void recordWrite(Luau::AstExpr* target)
    {
        if (Luau::AstExprGlobal* global = target->as<Luau::AstExprGlobal>())
        {
            pending.push_back({global->name.value, global->location});
            targets.insert(global);
        }
    }

    // The first top-level assignment of a global, or null when only functions assign it.
    const GlobalWrite* firstTopLevelWrite(const std::string& name) const
    {
        const GlobalWrite* first = nullptr;
        auto written = globalWrites.find(name);
        if (written != globalWrites.end())
            for (const GlobalWrite& write : written->second)
                if (write.topLevel && (!first || write.location.begin < first->location.begin))
                    first = &write;
        return first;
    }

    void finish()
    {
        for (const auto& [name, location] : pending)
            globalWrites[name].push_back({location, !insideFunction(location)});
        pending.clear();
        std::vector<GlobalRead> kept;
        for (GlobalRead& read : reads)
            if (!insideFunction(read.location))
                kept.push_back(std::move(read));
        topLevelReads = std::move(kept);
        reads.clear();
    }

    bool visit(Luau::AstExprGlobal* node) override
    {
        if (!targets.count(node))
            reads.push_back({node->name.value, node->location});
        return true;
    }

    bool visit(Luau::AstExprFunction* node) override
    {
        functions.push_back(node->body->location); // the body only: the name of `function f()` is outside
        return true;
    }

    bool visit(Luau::AstStatAssign* node) override
    {
        for (Luau::AstExpr* target : node->vars)
            recordWrite(target);
        return true;
    }

    bool visit(Luau::AstStatCompoundAssign* node) override
    {
        recordWrite(node->var);
        return true;
    }

    bool visit(Luau::AstStatFunction* node) override
    {
        recordWrite(node->name);
        return true;
    }

    bool visit(Luau::AstExprIndexName* node) override
    {
        memberReads.push_back(node);
        return true;
    }

    bool visit(Luau::AstExprCall* node) override
    {
        if (node->func->is<Luau::AstExprGlobal>())
            globalCalls.push_back(node);
        return true;
    }

private:
    std::vector<std::pair<std::string, Luau::Location>> pending;
    std::vector<GlobalRead> reads;
    std::unordered_set<const Luau::AstExprGlobal*> targets;
};

std::string typeName(Luau::TypeId type)
{
    Luau::ToStringOptions options;
    options.maxTableLength = 6;
    options.maxTypeLength = 120;
    options.useLineBreaks = false;
    std::string text = oneLine(Luau::toString(type, options), 160);
    static const char truncated[] = "... *TRUNCATED*";
    for (size_t at = text.find(truncated); at != std::string::npos; at = text.find(truncated, at))
        text.replace(at, sizeof(truncated) - 1, "...");
    return text;
}

std::vector<std::string> propertyNames(Luau::TypeId type)
{
    std::vector<std::string> names;
    type = Luau::follow(type);
    if (const Luau::TableType* table = Luau::get<Luau::TableType>(type))
        for (const auto& [name, property] : table->props)
            names.push_back(name);
    else if (const Luau::ExternType* object = Luau::get<Luau::ExternType>(type))
        for (const auto& [name, property] : object->props)
            names.push_back(name);
    else if (const Luau::IntersectionType* both = Luau::get<Luau::IntersectionType>(type))
        for (Luau::TypeId part : both->parts) // a callable library: `vector(...)` and `vector.zero`
            for (std::string& name : propertyNames(part))
                names.push_back(std::move(name));
    std::sort(names.begin(), names.end());
    return names;
}

bool isStringType(Luau::TypeId type)
{
    type = Luau::follow(type);
    if (const Luau::PrimitiveType* primitive = Luau::get<Luau::PrimitiveType>(type))
        return primitive->type == Luau::PrimitiveType::String;
    if (const Luau::SingletonType* singleton = Luau::get<Luau::SingletonType>(type))
        return Luau::get<Luau::StringSingleton>(singleton) != nullptr;
    return false;
}

bool isUuidType(Luau::TypeId type)
{
    const Luau::ExternType* object = Luau::get<Luau::ExternType>(Luau::follow(type));
    return object && object->name == "uuid";
}

} // namespace

struct Engine::Impl
{
    Options options;
    ScriptResolver resolver;
    FixedConfig config;
    std::unique_ptr<Luau::Frontend> frontend;
    std::string startupError;

    std::map<std::string, std::vector<std::string>> libraryMembers; // library -> sorted member names
    std::vector<std::string> globalNames;

    explicit Impl(const Options& options)
        : options(options)
    {
        // The flags the Luau command line tools turn on: everything that is not experimental.
        for (Luau::FValue<bool>* flag = Luau::FValue<bool>::list; flag; flag = flag->next)
            if (strncmp(flag->name, "Luau", 4) == 0 && !Luau::isAnalysisFlagExperimental(flag->name))
                flag->value = true;
        // An assertion of the analyzer must not abort the run: the file is reported and the next one checked.
        Luau::assertHandler() = [](const char*, const char*, int, const char*) -> int
        {
            return 0;
        };

        config.config.mode = options.mode == TypeMode::Strict     ? Luau::Mode::Strict
                             : options.mode == TypeMode::NoCheck ? Luau::Mode::NoCheck
                                                                 : Luau::Mode::Nonstrict;
        config.config.enabledLint.setDefaults();

        Luau::FrontendOptions frontendOptions;
        frontendOptions.runLintChecks = options.lint;
        frontendOptions.retainFullTypeGraphs = true;
        frontendOptions.moduleTimeLimitSec = 60.0;
        frontend = std::make_unique<Luau::Frontend>(
            options.newSolver ? Luau::SolverMode::New : Luau::SolverMode::Old, &resolver, &config, frontendOptions
        );
        Luau::registerBuiltinGlobals(*frontend, frontend->globals);

        std::string_view definitions = options.newSolver
            ? std::string_view(reinterpret_cast<const char*>(sluaint_definitions_newsolver), sluaint_definitions_newsolver_size)
            : std::string_view(reinterpret_cast<const char*>(sluaint_definitions), sluaint_definitions_size);
        Luau::LoadDefinitionFileResult loaded =
            frontend->loadDefinitionFile(frontend->globals, frontend->globals.globalScope, definitions, "@sl-slua", false);
        if (!loaded.success)
        {
            startupError = "the Second Life definitions did not load";
            if (!loaded.parseResult.errors.empty())
                startupError += std::string(": ") + loaded.parseResult.errors.front().what();
            else if (loaded.module && !loaded.module->errors.empty())
                startupError += ": " + oneLine(Luau::toString(loaded.module->errors.front()));
            return;
        }
        Luau::freeze(frontend->globals.globalTypes);

        for (const auto& [symbol, binding] : frontend->globals.globalScope->bindings)
            globalNames.push_back(symbol.c_str());
        std::sort(globalNames.begin(), globalNames.end());
        for (const char* library : kLibraries)
            if (std::optional<Luau::Binding> binding = frontend->globals.globalScope->linearSearchForBinding(library, false))
                libraryMembers[library] = propertyNames(binding->typeId);
    }

    bool hasMember(const char* library, const std::string& member) const
    {
        auto it = libraryMembers.find(library);
        return it != libraryMembers.end() && std::binary_search(it->second.begin(), it->second.end(), member);
    }

    std::string removedMessage(const std::string& member) const
    {
        std::string message = "ll." + member + " was removed from SLua";
        for (const auto& [name, hint] : kRemovedHints)
            if (member == name)
                return message + ": " + hint + " (llcompat." + member + " keeps the LSL behaviour)";
        return message + ": it only exists as llcompat." + member + ", the LSL compatibility library";
    }

    // A name the script reads and that is no global the checker knows.
    std::optional<Diagnostic> undefinedGlobal(const std::string& name, const Luau::Location& location, const ScriptFacts& facts) const
    {
        // The script assigns it somewhere: the checker only knows the textual order. What can be said
        // for sure, a top-level read above the assignment, is reported by readBeforeAssignment.
        if (facts.globalWrites.count(name))
            return std::nullopt;

        Diagnostic diagnostic;
        diagnostic.code = "E1101";
        diagnostic.message = "'" + name + "' is not defined";
        if (name.size() > 2 && name[0] == 'l' && name[1] == 'l' && isupper(static_cast<unsigned char>(name[2])))
        {
            std::string member = name.substr(2);
            if (hasMember("ll", member))
                diagnostic.message += ": SLua functions live in the ll table, write ll." + member;
            else if (hasMember("llcompat", member))
            {
                diagnostic.code = "E1103";
                diagnostic.message += ": " + removedMessage(member);
            }
            else if (std::optional<std::string> near = closest(member, libraryMembers.count("ll") ? libraryMembers.at("ll") : std::vector<std::string>{}))
                diagnostic.message += ": SLua functions live in the ll table; did you mean ll." + *near + "?";
            else
                diagnostic.message += ": SLua functions live in the ll table (ll.Say, ll.GetOwner...), and there is no ll." + member;
        }
        else if (name == "TRUE" || name == "FALSE")
            diagnostic.message += ": SLua has no TRUE and FALSE, write true or false";
        else if (std::optional<std::string> near = closest(name, globalNames))
            diagnostic.message += "; did you mean '" + *near + "'?";
        else
            diagnostic.message += ": it is nil when this line runs";
        return diagnostic;
    }

    // Top-level code that reads a global of the script above the line that assigns it. The type
    // checker declares global functions ahead of the code, so it does not see these.
    void readBeforeAssignment(const ScriptFacts& facts, std::vector<Diagnostic>& out) const
    {
        for (const ScriptFacts::GlobalRead& read : facts.topLevelReads)
        {
            if (std::binary_search(globalNames.begin(), globalNames.end(), read.name))
                continue;
            const ScriptFacts::GlobalWrite* first = facts.firstTopLevelWrite(read.name);
            if (!first || !(read.location.begin < first->location.begin))
                continue;
            Diagnostic diagnostic;
            diagnostic.code = "E1105";
            diagnostic.message = "global '" + read.name + "' is read here before line " + std::to_string(first->location.begin.line + 1) +
                                 " assigns it: it is still nil";
            place(diagnostic, read.location);
            out.push_back(std::move(diagnostic));
        }
    }

    // `library.member` where the library has no such member.
    std::optional<Diagnostic> unknownMember(const std::string& key, const Luau::Location& location, const ScriptFacts& facts) const
    {
        for (Luau::AstExprIndexName* read : facts.memberReads)
        {
            // the finding sits on `library.member`, or on the whole call for `library:member(...)`
            if (!(read->location.begin == location.begin) || key != read->index.value)
                continue;
            Luau::AstExprGlobal* global = read->expr->as<Luau::AstExprGlobal>();
            if (!global)
                break;
            auto library = libraryMembers.find(global->name.value);
            if (library == libraryMembers.end())
                break;
            const std::string& name = library->first;
            char separator = read->op;
            Diagnostic diagnostic;
            if (name == "ll" && hasMember("llcompat", key))
            {
                diagnostic.code = "E1103";
                diagnostic.message = removedMessage(key);
                return diagnostic;
            }
            diagnostic.code = "E1102";
            diagnostic.message = name + separator + key + " does not exist";
            std::string stripped = key.size() > 2 && key.compare(0, 2, "ll") == 0 ? key.substr(2) : std::string();
            if (name == "ll" && !stripped.empty() && hasMember("ll", stripped))
                diagnostic.message += ": the ll table already carries the prefix, write ll." + stripped;
            else if (std::optional<std::string> near = closest(key, library->second))
                diagnostic.message += "; did you mean " + name + separator + *near + "?";
            return diagnostic;
        }
        return std::nullopt;
    }

    void convert(const Luau::TypeError& error, const ScriptFacts& facts, std::vector<Diagnostic>& out) const
    {
        Diagnostic diagnostic;
        diagnostic.severity = Severity::Warning;
        diagnostic.code = "W2000";

        if (const Luau::SyntaxError* syntax = Luau::get<Luau::SyntaxError>(error))
        {
            diagnostic.code = "E1001";
            diagnostic.message = oneLine(syntax->message);
        }
        else if (Luau::get<Luau::ExtraInformation>(error))
            return; // the continuation of the previous finding ("other overloads are not viable either")
        else if (const Luau::UnknownSymbol* symbol = Luau::get<Luau::UnknownSymbol>(error))
        {
            if (symbol->context == Luau::UnknownSymbol::Type)
            {
                diagnostic.code = "W2012";
                diagnostic.message = "unknown type '" + symbol->name + "'";
            }
            else if (std::optional<Diagnostic> found = undefinedGlobal(symbol->name, error.location, facts))
                diagnostic = *found;
            else
                return;
        }
        else if (const Luau::UnknownProperty* property = Luau::get<Luau::UnknownProperty>(error))
        {
            if (std::optional<Diagnostic> found = unknownMember(property->key, error.location, facts))
                diagnostic = *found;
            else
            {
                diagnostic.code = "W2003";
                diagnostic.message = "key '" + property->key + "' not found in " + typeName(property->table);
            }
        }
        else if (const Luau::UnknownPropButFoundLikeProp* like = Luau::get<Luau::UnknownPropButFoundLikeProp>(error))
        {
            if (std::optional<Diagnostic> found = unknownMember(like->key, error.location, facts))
                diagnostic = *found;
            else
            {
                diagnostic.code = "W2003";
                diagnostic.message = "key '" + like->key + "' not found in " + typeName(like->table);
                if (!like->candidates.empty())
                    diagnostic.message += "; did you mean '" + *like->candidates.begin() + "'?";
            }
        }
        else if (const Luau::TypeMismatch* mismatch = Luau::get<Luau::TypeMismatch>(error))
        {
            // SLua converts a string given for a uuid parameter (luaSL_checkuuid): not a mistake.
            if (mismatch->wantedType && mismatch->givenType && isUuidType(mismatch->wantedType) && isStringType(mismatch->givenType))
                return;
            diagnostic.code = "W2001";
            if (mismatch->wantedType && mismatch->givenType)
            {
                // the commonest case after a port from LSL: a function that answers nil where LSL answered -1 or ""
                std::string wanted = typeName(mismatch->wantedType), given = typeName(mismatch->givenType);
                if (given == wanted + "?")
                    diagnostic.message = "this value can be nil ('" + given + "') where '" + wanted +
                                         "' is expected: test it first, or give a default with `or`";
            }
        }
        else if (Luau::get<Luau::CountMismatch>(error) || Luau::get<Luau::CheckedFunctionIncorrectArgs>(error))
            diagnostic.code = "W2002";
        else if (Luau::get<Luau::MissingUnionProperty>(error))
            diagnostic.code = "W2003";
        else if (Luau::get<Luau::OptionalValueAccess>(error))
            diagnostic.code = "W2004";
        else if (Luau::get<Luau::CannotCallNonFunction>(error))
        {
            diagnostic.code = "W2005";
            // vector, quaternion and uuid are a constructor and a library at once. When the arguments do
            // not fit the constructor the checker falls back on the library and says it cannot be called.
            for (Luau::AstExprCall* call : facts.globalCalls)
            {
                if (!(call->func->location.begin == error.location.begin))
                    continue;
                const char* name = call->func->as<Luau::AstExprGlobal>()->name.value;
                std::optional<Luau::Binding> binding = frontend->globals.globalScope->linearSearchForBinding(name, false);
                const Luau::IntersectionType* both = binding ? Luau::get<Luau::IntersectionType>(Luau::follow(binding->typeId)) : nullptr;
                if (!both)
                    break;
                for (Luau::TypeId part : both->parts)
                    if (Luau::get<Luau::FunctionType>(Luau::follow(part)))
                    {
                        diagnostic.code = "W2001";
                        diagnostic.message = std::string("the arguments do not fit ") + name + ", which is " + typeName(part);
                    }
                break;
            }
        }
        else if (Luau::get<Luau::MissingProperties>(error))
            diagnostic.code = "W2006";
        else if (Luau::get<Luau::UnknownRequire>(error) || Luau::get<Luau::IllegalRequire>(error))
            diagnostic.code = "W2007";
        else if (Luau::get<Luau::FunctionExitsWithoutReturning>(error))
            diagnostic.code = "W2008";
        else if (Luau::get<Luau::CannotInferBinaryOperation>(error))
            diagnostic.code = "W2009";
        else if (Luau::get<Luau::NotATable>(error) || Luau::get<Luau::CannotExtendTable>(error) || Luau::get<Luau::OnlyTablesCanHaveMethods>(error))
            diagnostic.code = "W2010";
        else if (Luau::get<Luau::FunctionDoesNotTakeSelf>(error) || Luau::get<Luau::FunctionRequiresSelf>(error))
            diagnostic.code = "W2011";
        else if (Luau::get<Luau::TypePackMismatch>(error) || Luau::get<Luau::CheckedFunctionCallError>(error) ||
                 Luau::get<Luau::TypesAreUnrelated>(error))
            diagnostic.code = "W2001";
        else if (Luau::get<Luau::DeprecatedApiUsed>(error))
            diagnostic.code = "W3022";
        else if (Luau::get<Luau::CodeTooComplex>(error) || Luau::get<Luau::UnificationTooComplex>(error) ||
                 Luau::get<Luau::NormalizationTooComplex>(error) || Luau::get<Luau::ConstraintSolvingIncompleteError>(error) ||
                 Luau::get<Luau::InternalError>(error))
            diagnostic.code = "W2099";

        if (diagnostic.message.empty())
        {
            std::string text = Luau::toString(error, Luau::TypeErrorToStringOptions{frontend->fileResolver});
            static const char truncated[] = "... *TRUNCATED*";
            for (size_t at = text.find(truncated); at != std::string::npos; at = text.find(truncated, at))
                text.replace(at, sizeof(truncated) - 1, "...");
            diagnostic.message = oneLine(text);
        }
        place(diagnostic, error.location);
        out.push_back(std::move(diagnostic));
    }

    static void place(Diagnostic& diagnostic, const Luau::Location& location)
    {
        if (const CodeInfo* info = findCode(diagnostic.code))
            diagnostic.severity = info->severity;
        diagnostic.line = location.begin.line + 1;
        diagnostic.column = location.begin.column + 1;
        diagnostic.endLine = location.end.line + 1;
        diagnostic.endColumn = location.end.column + 1;
    }

    // The bytecode of the script, or nothing when it does not compile (which is then reported).
    std::optional<std::string> compile(const std::string& source, std::vector<Diagnostic>& out) const
    {
        // The options the SLua tools compile scripts with.
        Luau::CompileOptions compileOptions;
        compileOptions.optimizationLevel = 1;
        compileOptions.debugLevel = 1;
        compileOptions.typeInfoLevel = 1;
        compileOptions.libraryMemberConstantCb = &luauSL_lookup_constant_cb;
        try
        {
            Luau::BytecodeBuilder bytecode;
            Luau::compileOrThrow(bytecode, source, compileOptions);
            return bytecode.getBytecode();
        }
        catch (const Luau::ParseErrors&)
        {
            // already reported, with every error and not only the first
        }
        catch (const Luau::CompileError& error)
        {
            Diagnostic diagnostic;
            diagnostic.code = "E1002";
            diagnostic.message = oneLine(error.what());
            place(diagnostic, error.getLocation());
            out.push_back(std::move(diagnostic));
        }
        return std::nullopt;
    }

    FileResult check(const std::string& path, const std::string& source)
    {
        FileResult result;
        result.path = path;
        std::vector<Diagnostic>& found = result.diagnostics;

        resolver.sources.clear();
        resolver.sources[path] = source;
        frontend->clear();

        Luau::CheckResult checked;
        bool analyzed = true;
        try
        {
            checked = frontend->check(path);
        }
        catch (const Luau::InternalCompilerError& error)
        {
            analyzed = false;
            Diagnostic diagnostic;
            diagnostic.code = "W2099";
            diagnostic.message = "the type checker stopped on an internal error, types are not checked: " + oneLine(error.what(), 200);
            place(diagnostic, error.location ? *error.location : Luau::Location());
            found.push_back(std::move(diagnostic));
        }

        ScriptFacts facts;
        const Luau::SourceModule* module = frontend->getSourceModule(path);
        if (module && module->root)
        {
            module->root->visit(&facts);
            facts.finish();
        }

        bool syntaxError = false;
        if (analyzed)
        {
            for (const Luau::TypeError& error : checked.errors)
            {
                if (error.moduleName != path)
                    continue; // a file this script requires: checked when it is its turn
                syntaxError = syntaxError || Luau::get<Luau::SyntaxError>(error) != nullptr;
                convert(error, facts, found);
            }
            for (const std::vector<Luau::LintWarning>* list : {&checked.lintResult.errors, &checked.lintResult.warnings})
                for (const Luau::LintWarning& warning : *list)
                {
                    Diagnostic diagnostic;
                    diagnostic.code = lintCode(int(warning.code));
                    diagnostic.message = oneLine(warning.text);
                    if (warning.code == Luau::LintWarning::Code_FunctionUnused)
                    {
                        // "Function 'touch_start' is never used": said in Second Life's terms when it is an event
                        size_t open = warning.text.find('\''), close = warning.text.find('\'', open + 1);
                        if (open != std::string::npos && close != std::string::npos && options.rules)
                            unusedEventFunction(warning.text.substr(open + 1, close - open - 1), diagnostic);
                    }
                    place(diagnostic, warning.location);
                    diagnostic.severity = Severity::Warning;
                    found.push_back(std::move(diagnostic));
                }
            for (const Luau::ModuleName& name : checked.timeoutHits)
                if (name == path)
                {
                    Diagnostic diagnostic;
                    diagnostic.code = "W2099";
                    diagnostic.message = "the type checker ran out of time on this script, types are only partly checked";
                    place(diagnostic, Luau::Location());
                    found.push_back(std::move(diagnostic));
                }
        }
        if (!syntaxError)
        {
            readBeforeAssignment(facts, found);
            if (options.rules && module)
            {
                RuleContext context;
                context.source = module;
                Luau::ModulePtr typed = analyzed ? frontend->moduleResolver.getModule(path) : nullptr;
                context.module = typed.get();
                context.llReassigned = facts.globalWrites.count("ll") != 0;
                checkRules(context, found);
            }
            std::optional<std::string> bytecode = compile(source, found);
            if (bytecode && options.rules)
                checkBytecode(*bytecode, found);
        }

        // What a rule says in Second Life's terms replaces what the checker says about the same construct.
        std::unordered_set<unsigned> eventLines, indexLines;
        for (const Diagnostic& d : found)
            if (d.code == "E1106" || d.code == "E1107")
                eventLines.insert(d.line);
            else if (d.code == "E1104")
                indexLines.insert(d.line);
        found.erase(
            std::remove_if(
                found.begin(), found.end(),
                [&](const Diagnostic& d)
                {
                    bool typeFinding = d.code.compare(0, 2, "W2") == 0;
                    if (eventLines.count(d.line) && (typeFinding || d.code == "E1102"))
                        return true;
                    if (indexLines.count(d.line) && typeFinding)
                        return true;
                    return options.disabled.count(d.code) != 0;
                }
            ),
            found.end()
        );
        std::stable_sort(
            found.begin(), found.end(),
            [](const Diagnostic& a, const Diagnostic& b)
            {
                return std::tie(a.line, a.column, a.code, a.message) < std::tie(b.line, b.column, b.code, b.message);
            }
        );
        found.erase(
            std::unique(
                found.begin(), found.end(),
                [](const Diagnostic& a, const Diagnostic& b)
                {
                    return a.line == b.line && a.column == b.column && a.code == b.code && a.message == b.message;
                }
            ),
            found.end()
        );
        for (const Diagnostic& diagnostic : found)
            (diagnostic.severity == Severity::Error ? result.errors : result.warnings)++;

        resolver.sources.clear();
        frontend->clear();
        return result;
    }
};

Engine::Engine(const Options& options)
    : impl(std::make_unique<Impl>(options))
{
}

Engine::~Engine() = default;

const std::string& Engine::startupError() const
{
    return impl->startupError;
}

FileResult Engine::check(const std::string& path, const std::string& source)
{
    return impl->check(path, source);
}

} // namespace sluaint
