#include "runner.h"

#include "bridge.h"
#include "hashes.h"
#include "modules.h"
#include "reference.h"
#include "util.h"

#include "lua.h"
#include "luacode.h"
#include "lualib.h"
#include "llsl.h"

#include "Luau/Common.h"
#include "Luau/Compiler.h"
#include "Luau/Harness.h"
#include "Luau/LSLBuiltins.h"
#include "Luau/ParseResult.h"

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <map>
#include <memory>
#include <optional>
#include <regex>

extern const unsigned char sluaint_test_library[];
extern const std::size_t sluaint_test_library_size;
extern const unsigned char sluaint_test_computed[];
extern const std::size_t sluaint_test_computed_size;
extern const unsigned char sluaint_test_world[];
extern const std::size_t sluaint_test_world_size;
extern const unsigned char sluaint_test_prims[];
extern const std::size_t sluaint_test_prims_size;

namespace sluaint
{

namespace
{

using namespace Luau::Executor;

// Where the virtual clock starts: any time but 0, at which a timer would look unset.
constexpr double kStart = 1000.0;

// The harness the log lines of the engine go to, while a test file runs.
Harness* logTarget = nullptr;

double scriptClock(lua_State*)
{
    return virtualClock;
}

// When the LLTimers of each script next need their timer event, on the virtual clock, by the
// reference of the handle of the script. LLTimers asks its host for that event; the harness
// would arm it on the real clock, so the runner takes the request instead (see runFile) and
// the library posts the event when the virtual clock gets there.
std::map<int, double> wakeTimes;

void timerRequested(lua_State* L, double interval)
{
    HarnessScript* script = HarnessScript::of(L);
    if (!script)
        return;
    if (interval > 0)
        wakeTimes[script->mHandleRef] = virtualClock + interval;
    else
        wakeTimes.erase(script->mHandleRef);
}

std::map<int, double>::iterator wakeOf(lua_State* L, int index)
{
    for (auto entry = wakeTimes.begin(); entry != wakeTimes.end(); ++entry)
    {
        lua_getref(L, entry->first);
        bool same = lua_rawequal(L, -1, index) != 0;
        lua_pop(L, 1);
        if (same)
            return entry;
    }
    return wakeTimes.end();
}

// host.wake(handle): when the LLTimers of that script next need the timer event, or nothing
int hostWake(lua_State* L)
{
    auto entry = wakeOf(L, 1);
    if (entry == wakeTimes.end())
        return 0;
    lua_pushnumber(L, entry->second);
    return 1;
}

// host.forget(handle): the script was reset or removed, or its timer event is on its way
int hostForget(lua_State* L)
{
    auto entry = wakeOf(L, 1);
    if (entry != wakeTimes.end())
        wakeTimes.erase(entry);
    return 0;
}

// The real time the test itself is given, in seconds, and when it runs out (0: no limit). The
// scripts have the scheduler of the machine to stop them; a test that loops for ever has this.
double timeLimit = 0.0;
double deadline = 0.0;

void interruptTest(lua_State* L, int gc)
{
    if (gc >= 0 || deadline <= 0 || lua_clock() < deadline)
        return;
    deadline = 0; // said once: what catches the error goes on
    lua_rawcheckstack(L, 1);
    // the function that was running when the time ran out: where the loop is
    lua_Debug where = {};
    std::string position;
    if (lua_getinfo(L, 0, "sl", &where) && where.currentline > 0)
        position = std::string(where.short_src) + ":" + std::to_string(where.currentline) + ": ";
    luaL_error(L, "%sthe test ran for more than %g seconds: a loop that never ends?", position.c_str(), timeLimit);
}

int hostLimit(lua_State* L)
{
    timeLimit = luaL_checknumber(L, 1);
    deadline = timeLimit > 0 ? lua_clock() + timeLimit : 0;
    return 0;
}

void engineLog(LogLevel level, const char* source, const char* message)
{
    if (logTarget)
        logTarget->addLog(level, source, message);
}

// The options Linden Lab's own harness compiles SLua with (CLI/src/Harness.cpp).
Luau::CompileOptions compileOptions()
{
    Luau::CompileOptions options = {};
    options.optimizationLevel = 1;
    options.debugLevel = 1;
    options.typeInfoLevel = 1;
    options.libraryMemberConstantCb = &luauSL_lookup_constant_cb;
    return options;
}

std::string directoryOf(const std::string& path)
{
    size_t slash = path.find_last_of("/\\");
    return slash == std::string::npos ? std::string(".") : path.substr(0, slash);
}

// A script named in a test is looked up next to the test file.
std::string resolve(const std::string& directory, const std::string& name)
{
    bool absolute = !name.empty() && (name[0] == '/' || name[0] == '\\' || (name.size() > 1 && name[1] == ':'));
    return absolute ? name : directory + "/" + name;
}

// Where the lines of the scripts written with their modules come from, by the name a test loads
// them by. An empty list: the script requires nothing, its lines are its own.
std::map<std::string, std::vector<Place>> assembledPlaces;

struct Assets
{
    std::string directory;
};

// Turns the name a test loads into what the harness runs: the compiled script.
bool provideAsset(void* context, const char* name, std::string& asset, std::string& error)
{
    const Assets& assets = *static_cast<const Assets*>(context);
    std::string path = resolve(assets.directory, name);
    std::optional<std::string> source = readFile(path);
    if (!source)
    {
        error = std::string(name) + ": no such script (looked for " + path + ")";
        return false;
    }
    stripByteOrderMark(*source);
    std::optional<Assembled> assembled = assemble(path, *source, error);
    if (!assembled)
        return false;
    try
    {
        asset = Luau::compileAssetOrThrow(assembled->source, 0, compileOptions());
        assembledPlaces[name] = std::move(assembled->places);
        return true;
    }
    catch (Luau::ParseErrors& errors)
    {
        const Luau::ParseError& first = errors.getErrors().front();
        error = std::string(name) + ":" + std::to_string(first.getLocation().begin.line + 1) + ": " + first.what();
    }
    catch (Luau::CompileError& failure)
    {
        error = std::string(name) + ":" + std::to_string(failure.getLocation().begin.line + 1) + ": " + failure.what();
    }
    return false;
}

// --- what the library asks the program ----------------------------------------------

int hostClock(lua_State* L)
{
    lua_pushnumber(L, virtualClock);
    return 1;
}

int hostAdvance(lua_State* L)
{
    double seconds = luaL_checknumber(L, 1);
    if (seconds > 0)
        virtualClock += seconds;
    lua_pushnumber(L, virtualClock);
    return 1;
}

// host.restart(): the clock is back where it starts, for a case that starts from nothing
int hostRestart(lua_State* L)
{
    virtualClock = kStart;
    lua_setrandomseed(L, kRandomSeed);
    return 0;
}

// host.place(name, line): the file and the line a line of an assembled script comes from, the file
// alone, "require", for one the assembly wrote, or nothing when the script requires no module
int hostPlace(lua_State* L)
{
    auto script = assembledPlaces.find(luaL_checkstring(L, 1));
    int line = int(luaL_checknumber(L, 2));
    if (script == assembledPlaces.end() || line < 1 || size_t(line) > script->second.size())
        return 0;
    const Place& place = script->second[line - 1];
    if (place.line == 0)
    {
        lua_pushliteral(L, "require");
        return 1;
    }
    lua_pushstring(L, fileName(place.file).c_str());
    lua_pushnumber(L, place.line);
    return 2;
}

// host.at(time): the clock moves to that time, never back
int hostAt(lua_State* L)
{
    double time = luaL_checknumber(L, 1);
    if (time > virtualClock)
        virtualClock = time;
    lua_pushnumber(L, virtualClock);
    return 1;
}

const char* typeName(Luau::LSLIType type)
{
    switch (type)
    {
    case Luau::LST_INTEGER:
        return "integer";
    case Luau::LST_FLOATINGPOINT:
        return "float";
    case Luau::LST_STRING:
        return "string";
    case Luau::LST_KEY:
        return "key";
    case Luau::LST_VECTOR:
        return "vector";
    case Luau::LST_QUATERNION:
        return "rotation";
    case Luau::LST_LIST:
        return "list";
    default:
        return "";
    }
}

// Every ll function of the machine: name without its prefix -> the type it returns ("" for
// none). A function that answers true or false in SLua is "boolean": the definitions say so,
// the machine only knows integers.
int hostFunctions(lua_State* L)
{
    const Reference& reference = Reference::get();
    lua_newtable(L);
    for (const auto& [name, signature] : Luau::luauSL_functions())
    {
        if (name.size() <= 2 || name.compare(0, 2, "ll") != 0)
            continue;
        std::string returns = typeName(signature.returnType);
        if (const Json* entry = reference.error.empty() ? reference.function("ll." + name.substr(2)) : nullptr)
            if (entry->text("return") == "boolean")
                returns = "boolean";
        lua_pushstring(L, returns.c_str());
        lua_setfield(L, -2, name.c_str() + 2);
    }
    return 1;
}

// What the definitions say of a function and the library needs: name without its prefix ->
// {sleep = the seconds the simulator makes the script wait, computes = true when it only
// computes a result, returns = as in hostFunctions}.
int hostDefinitions(lua_State* L)
{
    const Reference& reference = Reference::get();
    lua_newtable(L);
    if (!reference.error.empty())
        return 1;
    for (const auto& [name, entry] : reference.functions->object)
    {
        if (name.compare(0, 3, "ll.") != 0)
            continue;
        const Json* sleep = entry.get("sleep");
        lua_createtable(L, 0, 2);
        if (sleep && sleep->kind == Json::Kind::Number)
        {
            lua_pushnumber(L, sleep->number);
            lua_setfield(L, -2, "sleep");
        }
        lua_pushboolean(L, entry.flag("pure"));
        lua_setfield(L, -2, "computes");
        lua_setfield(L, -2, name.c_str() + 3);
    }
    return 1;
}

// A limit of a value: a number, or a vector.
void pushLimit(lua_State* L, const Json& limit)
{
    if (limit.kind == Json::Kind::Array && limit.array.size() == 3)
        lua_pushvector(L, float(limit.array[0].number), float(limit.array[1].number), float(limit.array[2].number));
    else
        lua_pushnumber(L, limit.number);
}

// The values that follow a flag: {name = "PRIM_COLOR", values = {{name, type, min, max, access}...},
// clearable, kinds = {[0] = the same for PRIM_TYPE_BOX...}}.
void pushRule(lua_State* L, const std::string& name, const Json& rule)
{
    lua_newtable(L);
    lua_pushstring(L, name.c_str());
    lua_setfield(L, -2, "name");
    lua_pushboolean(L, rule.flag("clearable"));
    lua_setfield(L, -2, "clearable");
    lua_newtable(L);
    if (const Json* values = rule.get("values"))
        for (size_t index = 0; index < values->array.size(); ++index)
        {
            const Json& value = values->array[index];
            lua_newtable(L);
            for (const char* field : {"name", "type", "access"})
                if (!value.text(field).empty())
                {
                    lua_pushstring(L, value.text(field).c_str());
                    lua_setfield(L, -2, field);
                }
            for (const char* field : {"min", "max"})
                if (const Json* limit = value.get(field))
                {
                    pushLimit(L, *limit);
                    lua_setfield(L, -2, field);
                }
            lua_rawseti(L, -2, int(index) + 1);
        }
    lua_setfield(L, -2, "values");
    if (const Json* kinds = rule.get("kinds"))
    {
        lua_newtable(L);
        for (const Json& kind : kinds->array)
        {
            const Json* entry = Reference::get().constants->get(kind.string);
            const Json* more = entry ? entry->get("rule") : nullptr;
            if (!more)
                continue;
            pushRule(L, kind.string, *more);
            lua_rawseti(L, -2, int(std::strtol(entry->text("value").c_str(), nullptr, 0)));
        }
        lua_setfield(L, -2, "kinds");
    }
}

// host.rules("PrimParam"): the flags a list takes, by their value.
int hostRules(lua_State* L)
{
    const std::string list = luaL_checkstring(L, 1);
    const Reference& reference = Reference::get();
    lua_newtable(L);
    if (!reference.error.empty())
        return 1;
    for (const auto& [name, entry] : reference.constants->object)
    {
        const Json* lists = entry.get("lists");
        const Json* rule = entry.get("rule");
        if (!lists || !rule)
            continue;
        for (const Json& other : lists->array)
            if (other.string == list)
            {
                pushRule(L, name, *rule);
                lua_rawseti(L, -2, int(std::strtol(entry.text("value").c_str(), nullptr, 0)));
            }
    }
    return 1;
}

// host.digest(algorithm, data) and host.digest(algorithm, data, key): raw bytes, nil for an
// algorithm that is not known
int hostDigest(lua_State* L)
{
    size_t length = 0, keyLength = 0;
    std::string algorithm = luaL_checkstring(L, 1);
    const char* data = luaL_checklstring(L, 2, &length);
    const char* key = luaL_optlstring(L, 3, nullptr, &keyLength);
    std::string message(data, length);
    std::string result = key ? keyedDigest(algorithm, std::string(key, keyLength), message) : digest(algorithm, message);
    if (result.empty())
        lua_pushnil(L);
    else
        lua_pushlstring(L, result.data(), result.size());
    return 1;
}

// host.matches(pattern, text): whether the regular expression matches somewhere in the text, for
// ll.LinksetDataFindKeys; false for a pattern that is not one.
int hostMatches(lua_State* L)
{
    size_t length = 0;
    std::string pattern = luaL_checkstring(L, 1);
    const char* text = luaL_checklstring(L, 2, &length);
    bool found = false;
    try
    {
        found = std::regex_search(std::string(text, length), std::regex(pattern));
    }
    catch (const std::regex_error&)
    {
    }
    lua_pushboolean(L, found);
    return 1;
}

// Every event: name -> whether its handler receives detected records.
int hostEvents(lua_State* L)
{
    lua_newtable(L);
    for (const std::string& name : Luau::getLSLEventNames())
    {
        if (name.empty())
            continue;
        lua_pushboolean(L, Luau::lslEventIsMulti(Luau::lslEventIndex(name.c_str())));
        lua_setfield(L, -2, name.c_str());
    }
    return 1;
}

// --- one test file -------------------------------------------------------------------

struct CaseResult
{
    std::string name;
    bool passed = false;
    std::string message; // why it failed, one line
};

struct FileResult
{
    std::string path;
    std::vector<CaseResult> cases;
    std::vector<std::string> output; // what the test printed
    std::string error;               // the file could not be run at all
};

int printLine(lua_State* L)
{
    // the test's own print: kept, in order, with the results
    std::vector<std::string>* output = static_cast<std::vector<std::string>*>(lua_touserdata(L, lua_upvalueindex(1)));
    std::string line;
    int count = lua_gettop(L);
    for (int index = 1; index <= count; ++index)
    {
        size_t length = 0;
        const char* text = luaL_tolstring(L, index, &length);
        line += (index > 1 ? "\t" : "") + std::string(text, length);
        lua_pop(L, 1);
    }
    output->push_back(line);
    return 0;
}

// Runs a chunk in its own thread of the manager VM. False with the message when it fails.
bool runChunk(lua_State* L, const std::string& source, const std::string& chunkName, bool sandboxed, std::string& error)
{
    std::string bytecode = Luau::compile(source, compileOptions());
    lua_State* thread = lua_newthread(L);
    if (sandboxed)
        luaL_sandboxthread(thread);
    // a chunk that does not compile fails to load, with the message of the compiler
    bool loaded = luau_load(thread, chunkName.c_str(), bytecode.data(), bytecode.size(), 0) == 0;
    int status = loaded ? lua_resume(thread, nullptr, 0) : LUA_ERRSYNTAX;
    bool ok = status == LUA_OK;
    if (!ok)
    {
        if (loaded && (status == LUA_YIELD || status == LUA_BREAK))
            error = "the test yielded at its top level";
        else
        {
            const char* message = lua_tostring(thread, -1);
            error = message ? message : "error object is not a string";
        }
    }
    lua_pop(L, 1); // the thread
    return ok;
}

// The results the library collected: an array of {name, passed, message}.
void readResults(lua_State* L, FileResult& result)
{
    lua_getglobal(L, "test");
    if (!lua_istable(L, -1))
    {
        lua_pop(L, 1);
        return;
    }
    lua_getfield(L, -1, "results");
    if (lua_istable(L, -1))
    {
        int count = lua_objlen(L, -1);
        for (int index = 1; index <= count; ++index)
        {
            lua_rawgeti(L, -1, index);
            CaseResult entry;
            lua_getfield(L, -1, "name");
            entry.name = lua_isstring(L, -1) ? lua_tostring(L, -1) : "";
            lua_pop(L, 1);
            lua_getfield(L, -1, "passed");
            entry.passed = lua_toboolean(L, -1) != 0;
            lua_pop(L, 1);
            lua_getfield(L, -1, "message");
            entry.message = lua_isstring(L, -1) ? oneLine(lua_tostring(L, -1)) : "";
            lua_pop(L, 1);
            result.cases.push_back(entry);
            lua_pop(L, 1);
        }
    }
    lua_pop(L, 2);
}

// One test file in a machine of its own: nothing is shared between two files.
FileResult runFile(const std::string& path, const std::string& source, const std::string& chunkName)
{
    FileResult result;
    result.path = path;
    virtualClock = kStart;
    resetBridge();
    assembledPlaces.clear();

    Assets assets{directoryOf(path)};
    HarnessOptions options;
    options.callbacks.clockProvider = scriptClock;
    options.callbacks.performanceClockProvider = scriptClock; // os.clock
    options.callbacks.populateEnvironment = prepareScripts;
    options.callbacks.interruptInstallPolicy = InterruptInstallPolicy::Resident; // no thread, no signal
    options.assetProvider = provideAsset;
    options.assetContext = &assets;

    lua_SLRuntimeState runtime; // outlives the VM below
    lua_State* L = luaL_newstate();
    luaL_openlibs(L);
    runtime.slIdentifier = LUA_SL_IDENTIFIER;
    runtime.clockProvider = scriptClock;
    lua_setthreaddata(L, &runtime);
    lua_callbacks(L)->userthread = luaSL_propagatethreaddata;
    luaopen_sl(L, true);
    luaopen_ll(L, true);
    lua_pop(L, 1);
    // what a script has, a test has too: it builds and reads the same JSON and base64
    for (lua_CFunction open : {luaopen_cjson, luaopen_llbase64})
    {
        lua_pushcfunction(L, open, nullptr);
        lua_call(L, 0, 0);
    }
    luaSL_set_constant_globals(L);
    lua_setrandomseed(L, kRandomSeed);
    deadline = 0;
    lua_callbacks(L)->interrupt = interruptTest;

    std::unique_ptr<Harness> harness;
    try
    {
        harness = std::make_unique<Harness>(L, options);
    }
    catch (std::exception& failure)
    {
        result.error = std::string("the SLua machine did not start: ") + failure.what();
        lua_close(L);
        return result;
    }
    logTarget = harness.get();
    // Every script copies this callback when it is created (Executor/src/Script.cpp): the
    // harness put its own there, which counts on the real clock.
    wakeTimes.clear();
    const_cast<HostCallbacks&>(harness->getCallbacks()).setTimerEventCb = timerRequested;
    harness->push(L);
    lua_setglobal(L, "sim");

    lua_newtable(L);
    lua_pushcfunction(L, hostClock, "clock");
    lua_setfield(L, -2, "clock");
    lua_pushcfunction(L, hostAdvance, "advance");
    lua_setfield(L, -2, "advance");
    lua_pushcfunction(L, hostPlace, "place");
    lua_setfield(L, -2, "place");
    lua_pushcfunction(L, hostRestart, "restart");
    lua_setfield(L, -2, "restart");
    lua_pushcfunction(L, hostAt, "at");
    lua_setfield(L, -2, "at");
    lua_pushcfunction(L, hostWake, "wake");
    lua_setfield(L, -2, "wake");
    lua_pushcfunction(L, hostForget, "forget");
    lua_setfield(L, -2, "forget");
    lua_pushcfunction(L, hostFunctions, "functions");
    lua_setfield(L, -2, "functions");
    lua_pushcfunction(L, hostEvents, "events");
    lua_setfield(L, -2, "events");
    lua_pushcfunction(L, hostDefinitions, "definitions");
    lua_setfield(L, -2, "definitions");
    lua_pushcfunction(L, hostRules, "rules");
    lua_setfield(L, -2, "rules");
    lua_pushcfunction(L, hostDigest, "digest");
    lua_setfield(L, -2, "digest");
    lua_pushcfunction(L, hostMatches, "matches");
    lua_setfield(L, -2, "matches");
    lua_pushcfunction(L, hostPlayed, "played");
    lua_setfield(L, -2, "played");
    lua_pushcfunction(L, hostDictionaries, "dictionaries");
    lua_setfield(L, -2, "dictionaries");
    lua_pushnumber(L, kEpoch);
    lua_setfield(L, -2, "epoch");
    lua_pushcfunction(L, hostLimit, "limit");
    lua_setfield(L, -2, "limit");
    lua_pushstring(L, path.c_str());
    lua_setfield(L, -2, "file");
    lua_setglobal(L, "host");

    lua_pushlightuserdata(L, &result.output);
    lua_pushcclosure(L, printLine, "print", 1);
    lua_setglobal(L, "print");

    // the library defines `test` while the globals can still be written, then the test runs sandboxed
    std::string error;
    bool ready = true;
    for (const std::string& part : {std::string(reinterpret_cast<const char*>(sluaint_test_computed), sluaint_test_computed_size),
             std::string(reinterpret_cast<const char*>(sluaint_test_world), sluaint_test_world_size),
             std::string(reinterpret_cast<const char*>(sluaint_test_prims), sluaint_test_prims_size),
             std::string(reinterpret_cast<const char*>(sluaint_test_library), sluaint_test_library_size)})
        ready = ready && runChunk(L, part, "=sluatest", false, error);
    if (!ready)
        result.error = "the test library failed: " + oneLine(error);
    else
    {
        luaL_sandbox(L);
        if (!runChunk(L, source, chunkName, true, error))
        {
            // an error outside any case: the file fails with it
            CaseResult failure;
            failure.name = "(the file)";
            failure.message = oneLine(error);
            readResults(L, result);
            result.cases.push_back(failure);
        }
        else
            readResults(L, result);
    }

    logTarget = nullptr;
    wakeTimes.clear();
    harness.reset(); // before the VM it lives in
    lua_close(L);
    return result;
}

void prepareMachine()
{
    static bool done = false;
    if (done)
        return;
    done = true;
    Luau::setRequiredSLuaFlags();
    luauSL_init_global_builtins(nullptr);
    logCallback() = engineLog;
}

bool endsWith(const std::string& text, const char* suffix)
{
    size_t length = strlen(suffix);
    return text.size() >= length && text.compare(text.size() - length, length, suffix) == 0;
}

std::string report(const std::vector<FileResult>& files, const RunnerOptions& options, int& failures)
{
    int cases = 0;
    failures = 0;
    std::string text;
    std::string json = "{\n  \"files\": [";
    for (size_t index = 0; index < files.size(); ++index)
    {
        const FileResult& file = files[index];
        json += std::string(index ? ",\n    " : "\n    ") + "{\"path\": " + jsonString(file.path) + ", \"tests\": [";
        if (!file.error.empty())
        {
            ++failures;
            text += file.path + ": FAILED: " + file.error + "\n";
        }
        for (size_t number = 0; number < file.cases.size(); ++number)
        {
            const CaseResult& entry = file.cases[number];
            ++cases;
            if (!entry.passed)
                ++failures;
            if (!options.quiet || !entry.passed)
                text += file.path + ": " + entry.name + (entry.passed ? ": passed" : ": FAILED: " + entry.message) + "\n";
            json += std::string(number ? ", " : "") + "{\"name\": " + jsonString(entry.name) + ", \"passed\": " +
                    (entry.passed ? "true" : "false") + ", \"message\": " + jsonString(entry.message) + "}";
        }
        if (!options.quiet)
            for (const std::string& line : file.output)
                text += "  | " + line + "\n";
        json += "], \"output\": [";
        for (size_t number = 0; number < file.output.size(); ++number)
            json += std::string(number ? ", " : "") + jsonString(file.output[number]);
        json += "], \"error\": " + jsonString(file.error) + "}";
    }
    text += std::to_string(cases) + " test(s), " + std::to_string(failures) + " failure(s)" + (failures ? " -> FAIL" : "") + "\n";
    json += std::string(files.empty() ? "" : "\n  ") + "],\n  \"total\": {\"tests\": " + std::to_string(cases) + ", \"failures\": " +
            std::to_string(failures) + "},\n  \"ok\": " + (failures ? "false" : "true") + "\n}\n";
    return options.json ? json : text;
}

} // namespace

int runTests(const std::vector<std::string>& paths, const RunnerOptions& options)
{
    std::vector<std::string> tests;
    for (const std::string& path : paths)
    {
        if (isDirectory(path))
        {
            for (const std::string& script : findScripts(path))
                if (endsWith(script, ".test.luau") || endsWith(script, ".test.lua"))
                    tests.push_back(script);
        }
        else if (isRegularFile(path))
            tests.push_back(path);
        else
        {
            fprintf(stderr, "sluaint: %s: no such file or directory\n", path.c_str());
            return 2;
        }
    }
    if (tests.empty())
    {
        fprintf(stderr, "sluaint: no test found: a test is a file named NAME.test.luau\n");
        return 2;
    }

    prepareMachine();
    std::vector<FileResult> results;
    for (const std::string& path : tests)
    {
        std::optional<std::string> source = readFile(path);
        if (!source)
        {
            fprintf(stderr, "sluaint: %s: cannot be read\n", path.c_str());
            return 2;
        }
        stripByteOrderMark(*source);
        results.push_back(runFile(path, *source, "@" + path));
    }
    int failures = 0;
    std::string text = report(results, options, failures);
    fwrite(text.data(), 1, text.size(), stdout);
    return failures ? 1 : 0;
}

int runScript(const std::string& path, const RunnerOptions& options)
{
    if (!isRegularFile(path))
    {
        fprintf(stderr, "sluaint: %s: no such file\n", path.c_str());
        return 2;
    }
    prepareMachine();
    // the script is started by a test of one line, which says what it did
    size_t slash = path.find_last_of("/\\");
    std::string name = slash == std::string::npos ? path : path.substr(slash + 1);
    std::string source = "test.smoke(" + jsonString(name) + ")\n";
    FileResult result = runFile(path, source, "=run");
    std::string failure = result.error;
    for (const CaseResult& entry : result.cases)
        if (!entry.passed && failure.empty())
            failure = entry.message;
    // the test of one line is not the user's: its position says nothing
    if (failure.compare(0, 7, "run:1: ") == 0)
        failure.erase(0, 7);
    bool failed = !failure.empty();
    std::string text;
    for (const std::string& line : result.output)
        text += line + "\n";
    if (failed)
        text += path + ": FAILED: " + failure + "\n";
    if (options.json)
    {
        std::string json = "{\"path\": " + jsonString(path) + ", \"ok\": " + (failed ? "false" : "true") + ", \"output\": [";
        for (size_t number = 0; number < result.output.size(); ++number)
            json += std::string(number ? ", " : "") + jsonString(result.output[number]);
        text = json + "], \"error\": " + jsonString(failure) + "}\n";
    }
    fwrite(text.data(), 1, text.size(), stdout);
    return failed ? 1 : 0;
}

} // namespace sluaint
