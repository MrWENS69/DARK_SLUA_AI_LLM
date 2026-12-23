// sluaint --test and --run: scripts run in the SLua virtual machine, driven by test scripts.
//
// The machine is Linden Lab's own: the executor and the harness of secondlife/slua, with their
// memory limit, their scheduler, LLEvents and LLTimers. What a simulator supplies around it, the
// ll functions and the passing of time, is played by a library written in Luau (runner/sluatest.luau)
// that the test scripts drive. Time is virtual: a test that waits a minute takes no minute.
#pragma once

#include <string>
#include <vector>

namespace sluaint
{

struct RunnerOptions
{
    bool json = false;
    bool quiet = false; // only the summary line
};

// Runs the test files (PATH.test.luau; a directory is scanned for them). Returns the exit status:
// 0 every test passed, 1 at least one failed, 2 nothing could be run.
int runTests(const std::vector<std::string>& paths, const RunnerOptions& options);

// Starts one script with every ll function simulated and says what it did. Returns 0, 1 when the
// script failed, 2 when it could not be run.
int runScript(const std::string& path, const RunnerOptions& options);

} // namespace sluaint
