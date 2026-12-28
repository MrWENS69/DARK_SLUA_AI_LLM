#include "bridge.h"

#include "harness/Harness.h"
#include "reference.h"

#include "lua.h"
#include "lualib.h"
#include "llsl.h"

#include "Luau/LSLBuiltins.h"

#include <cmath>
#include <map>
#include <set>
#include <string>
#include <utility>
#include <vector>

// The harness hands the arguments of an ll function to the override the test library gave
// the script, and its result back. Four things a script relies on are lost on the way, and
// are put back here, by a function placed in front of the one of the harness:
//
//   indexes       ll counts from 1 and refuses 0, llcompat counts from 0 as LSL does. The
//                 library always counts from 1. Which parameters are indexes is what the
//                 definitions flag ("index-semantics" in lsl-definitions); the words of the
//                 error are the ones of luaSL_checkindexlike (VM/src/llsl.cpp).
//   not found     a function that returns an index answers nil in ll and -1 in llcompat when
//                 there is none; the library answers 0.
//   booleans      in the lists that hold some (ll.GetPrimitiveParams), true and false in ll, 1 and 0
//                 in llcompat, as luaSL_pushboollike (VM/src/llsl.cpp) does for a single one.
//   dictionaries  the harness copies the list part of a table only (HarnessValue::read), so the
//                 options { method = "POST" } would arrive empty.

namespace sluaint
{

double virtualClock = 0.0;

namespace
{

using Luau::Executor::Kept::HarnessValue;

// A value copied out of the machine of a script: what HarnessValue holds, or a table with
// named fields, which may hold others.
struct Copied
{
    HarnessValue value;
    bool table = false;
    std::vector<std::pair<Copied, Copied>> fields;
};

constexpr int kDeepest = 8;

std::set<std::string> played;
std::map<int, Copied> dictionaries;

// Whether the table at idx has a key that is not a position in a list.
bool hasNamedFields(lua_State* L, int idx)
{
    int count = lua_objlen(L, idx);
    lua_pushnil(L);
    while (lua_next(L, idx))
    {
        lua_pop(L, 1);
        double position = lua_type(L, -1) == LUA_TNUMBER ? lua_tonumber(L, -1) : 0;
        if (position < 1 || position > count || position != std::floor(position))
        {
            lua_pop(L, 1);
            return true;
        }
    }
    return false;
}

void copy(lua_State* L, int idx, Copied& out, int depth)
{
    idx = lua_absindex(L, idx);
    if (!lua_istable(L, idx))
    {
        std::string error;
        if (!HarnessValue::read(L, idx, out.value, error))
            luaL_error(L, "%s", error.c_str());
        return;
    }
    if (depth >= kDeepest)
        luaL_error(L, "a table nested more than %d deep cannot be passed to an ll function", kDeepest);
    luaL_checkstack(L, 4, "nested table");
    out.table = true;
    lua_pushnil(L);
    while (lua_next(L, idx))
    {
        out.fields.emplace_back();
        copy(L, -2, out.fields.back().first, depth + 1);
        copy(L, -1, out.fields.back().second, depth + 1);
        lua_pop(L, 1);
    }
}

void push(lua_State* L, const Copied& in)
{
    if (!in.table)
    {
        in.value.push(L);
        return;
    }
    luaL_checkstack(L, 4, "nested table");
    lua_newtable(L);
    for (const auto& [key, value] : in.fields)
    {
        push(L, key);
        push(L, value);
        lua_rawset(L, -3);
    }
}

// Upvalues: whether this is llcompat, the name without its prefix, the function of the harness
int callPlayed(lua_State* L)
{
    const bool compat = lua_toboolean(L, lua_upvalueindex(1)) != 0;
    const std::string name = std::string("ll.") + lua_tostring(L, lua_upvalueindex(2));
    const Reference& reference = Reference::get();
    const int count = lua_gettop(L);

    auto positions = reference.indexArguments.find(name);
    if (positions != reference.indexArguments.end())
        for (int position : positions->second)
        {
            int argument = position + 1;
            if (argument > count || !lua_isnumber(L, argument))
                continue;
            double index = lua_tonumber(L, argument);
            if (!compat && index == 0)
                luaL_error(L, "passed 0 when a 1-based index was expected");
            if (compat && index >= 0)
            {
                lua_pushnumber(L, index + 1);
                lua_replace(L, argument);
            }
        }

    dictionaries.clear();
    for (int argument = 1; argument <= count; ++argument)
        if (lua_istable(L, argument) && hasNamedFields(L, argument))
        {
            Copied copied;
            copy(L, argument, copied, 0);
            dictionaries[argument] = std::move(copied);
            lua_newtable(L);
            lua_replace(L, argument);
        }

    lua_pushvalue(L, lua_upvalueindex(3));
    lua_insert(L, 1);
    lua_call(L, count, 1);

    if (compat && lua_istable(L, -1))
        for (int position = 1, last = lua_objlen(L, -1); position <= last; ++position)
        {
            lua_rawgeti(L, -1, position);
            if (lua_isboolean(L, -1))
            {
                lua_pushinteger(L, lua_toboolean(L, -1));
                lua_rawseti(L, -3, position);
            }
            lua_pop(L, 1);
        }

    if (reference.indexResults.count(name) && lua_isnumber(L, -1))
    {
        double index = lua_tonumber(L, -1);
        lua_pop(L, 1);
        if (compat)
            lua_pushnumber(L, index - 1);
        else if (index == 0)
            lua_pushnil(L);
        else
            lua_pushnumber(L, index);
    }
    return 1;
}

double unixTime()
{
    return std::floor(kEpoch + virtualClock);
}

// os.time() and os.date(format) read the clock of the machine: they are given the virtual one.
// Upvalue: the function of the machine
int timeOfScript(lua_State* L)
{
    if (lua_isnoneornil(L, 1))
    {
        lua_pushnumber(L, unixTime());
        return 1;
    }
    lua_pushvalue(L, lua_upvalueindex(1));
    lua_insert(L, 1);
    lua_call(L, lua_gettop(L) - 1, 1);
    return 1;
}

int dateOfScript(lua_State* L)
{
    lua_settop(L, 2);
    if (lua_isnil(L, 1))
    {
        lua_pushliteral(L, "%c");
        lua_replace(L, 1);
    }
    if (lua_isnil(L, 2))
    {
        lua_pushnumber(L, unixTime());
        lua_replace(L, 2);
    }
    lua_pushvalue(L, lua_upvalueindex(1));
    lua_insert(L, 1);
    lua_call(L, 2, 1);
    return 1;
}

void replace(lua_State* L, const char* name, lua_CFunction function)
{
    lua_rawgetfield(L, -1, name);
    lua_pushcclosure(L, function, name, 1);
    lua_rawsetfield(L, -2, name);
}

} // namespace

void resetBridge()
{
    played.clear();
    dictionaries.clear();
}

void prepareScripts(Luau::Executor::IEnvironment&, lua_State* L)
{
    lua_setrandomseed(L, kRandomSeed);

    lua_getglobal(L, "os");
    if (lua_istable(L, -1))
    {
        replace(L, "time", timeOfScript);
        replace(L, "date", dateOfScript);
    }
    lua_pop(L, 1);

    for (bool compat : {false, true})
    {
        lua_getglobal(L, compat ? "llcompat" : "ll");
        if (lua_istable(L, -1))
            for (const std::string& name : played)
            {
                lua_pushboolean(L, compat);
                lua_pushlstring(L, name.data(), name.size());
                lua_rawgetfield(L, -3, name.c_str());
                if (lua_isnil(L, -1))
                {
                    lua_pop(L, 3); // a function this table does not have
                    continue;
                }
                lua_pushcclosure(L, callPlayed, name.c_str(), 3);
                lua_rawsetfield(L, -2, name.c_str());
            }
        lua_pop(L, 1);
    }
}

int hostPlayed(lua_State* L)
{
    played.insert(luaL_checkstring(L, 1));
    return 0;
}

int hostDictionaries(lua_State* L)
{
    std::map<int, Copied> taken;
    taken.swap(dictionaries);
    lua_newtable(L);
    for (const auto& [argument, copied] : taken)
    {
        push(L, copied);
        lua_rawseti(L, -2, argument);
    }
    return 1;
}

} // namespace sluaint
