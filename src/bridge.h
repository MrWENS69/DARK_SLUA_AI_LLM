// What passes between a script under test and the library that answers its ll functions: see
// bridge.cpp.
#pragma once

struct lua_State;

namespace Luau
{
namespace Executor
{
class IEnvironment;
}
} // namespace Luau

namespace sluaint
{

// What the scripts and the tests read as time, in seconds. It only moves when a test says so.
extern double virtualClock;

// ll.GetUnixTime, os.time and os.date when the virtual clock is at 0.
constexpr double kEpoch = 1700000000.0;

// The random numbers of a test file are the same at every run.
constexpr unsigned long long kRandomSeed = 42;

// Forgets the functions the library of the previous test file plays.
void resetBridge();

// Prepares the environment the scripts run in: a callback of the harness, called when it has
// put its own functions there.
void prepareScripts(Luau::Executor::IEnvironment& environment, lua_State* L);

// host.played(name): the library answers ll.<name>.
int hostPlayed(lua_State* L);

// host.dictionaries(): the tables with named fields of the call being answered, by position.
int hostDictionaries(lua_State* L);

} // namespace sluaint
