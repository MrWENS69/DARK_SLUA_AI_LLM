// sluaint: a linter for Second Life SLua scripts.
#include "definitions.h"
#include "doc.h"
#include "engine.h"
#include "reference.h"
#include "report.h"
#include "runner.h"
#include "util.h"

#include <cstdio>
#include <cstring>
#include <optional>
#include <string>
#include <vector>

#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
#endif

using namespace sluaint;

static const char kUsage[] =
    "sluaint [options] PATH...     check SLua scripts: files, directories (scanned for\n"
    "                              *.luau, *.slua and *.lua), or - for standard input\n"
    "sluaint --doc NAME...         the reference of functions, events, constants and types,\n"
    "                              offline: an exact name (ll.Say, llSay, listen, PUBLIC_CHANNEL,\n"
    "                              HttpRequestParams) or a prefix (ll.GetSub, PRIM_, lljson.)\n"
    "sluaint --test PATH...        run test files (NAME.test.luau) against scripts, in Linden Lab's\n"
    "                              SLua virtual machine, the ll functions simulated, time virtual\n"
    "sluaint --run SCRIPT          start one script that way and say what it did\n"
    "\n"
    "  --strict              warnings fail too\n"
    "  --json                JSON on standard output instead of text (reports, --doc, --codes)\n"
    "  -q, --quiet           only the summary line\n"
    "  --mode=MODE           type checking of a script that has no --!strict, --!nonstrict or\n"
    "                        --!nocheck comment: nonstrict (default), strict or nocheck\n"
    "  --solver=NAME         Luau type solver: old (default, as in the official editor tooling) or new\n"
    "  --no-lint             skip the Luau lints (codes W30xx)\n"
    "  --no-rules            skip the Second Life specific checks (codes W40xx, E1104, E1106 to E1108)\n"
    "  --disable=CODE,...    never report these codes\n"
    "  --stdin-name=NAME     the name shown for the script read from - (default: stdin.luau)\n"
    "  --definitions=DIR     check against the definitions of DIR instead of the built-in ones:\n"
    "                        the files that tools/update_definitions.py --out DIR writes\n"
    "  -A, --assert          check the $[CODE] markers written in the scripts' comments (tests)\n"
    "  --examples            with --doc: real uses of the name, taken from published scripts\n"
    "  --notes               with --doc: the caveats and notes of Linden Lab's reference page\n"
    "  --codes               list every diagnostic code (with --json: as data)\n"
    "  -V, --version         version, with the pinned sources (--version alone: the number)\n"
    "  -h, --help            this text\n"
    "\n"
    "Output: one line per finding, `path:line:col: error|warning: [CODE] message`, then a summary.\n"
    "An error means the script cannot work as written; a warning that it very likely does not\n"
    "do what was meant.\n"
    "\n"
    "Exit status: 0 clean, 1 at least one error (or warning with --strict), 2 the check could\n"
    "not be done (unknown option, path not found, no script found). With --doc: 0 every name\n"
    "found, 1 at least one name matched nothing. With --test: 0 every test passed, 1 at least one\n"
    "failed.\n";

static void say(const std::string& text)
{
    fwrite(text.data(), 1, text.size(), stdout);
}

static int usageError(const std::string& message)
{
    fprintf(stderr, "sluaint: %s\nTry 'sluaint --help'.\n", message.c_str());
    return 2;
}

static std::vector<std::string> splitCodes(const std::string& list)
{
    std::vector<std::string> codes;
    size_t start = 0;
    while (start <= list.size())
    {
        size_t comma = list.find(',', start);
        if (comma == std::string::npos)
            comma = list.size();
        if (comma > start)
            codes.push_back(list.substr(start, comma - start));
        start = comma + 1;
    }
    return codes;
}

int main(int argc, char** argv)
{
#ifdef _WIN32
    // the same bytes on every platform: reports are compared in tests and read by programs
    _setmode(_fileno(stdout), _O_BINARY);
    _setmode(_fileno(stdin), _O_BINARY);
#endif

    Options options;
    bool strict = false, json = false, quiet = false, assertMarkers = false, listCodes = false;
    std::string stdinName = "stdin.luau";
    std::vector<std::string> paths;
    std::vector<std::string> docNames;
    bool onlyPaths = false, doc = false, showLongVersion = false, docExamples = false, docNotes = false;
    bool runTestFiles = false, runOneScript = false;
    std::string definitions;

    for (int i = 1; i < argc; ++i)
    {
        std::string arg = argv[i];
        if (onlyPaths || arg == "-" || arg.empty() || arg[0] != '-')
        {
            (doc ? docNames : paths).push_back(arg);
            continue;
        }
        if (arg == "--")
            onlyPaths = true;
        else if (arg == "-h" || arg == "--help")
        {
            say(kUsage);
            return 0;
        }
        else if (arg == "--version")
        {
            say(std::string(versionString()) + "\n");
            return 0;
        }
        else if (arg == "-V")
            showLongVersion = true; // after the options: it names the definitions in use
        else if (arg == "--strict")
            strict = true;
        else if (arg == "--json")
            json = true;
        else if (arg == "-q" || arg == "--quiet")
            quiet = true;
        else if (arg == "-A" || arg == "--assert")
            assertMarkers = true;
        else if (arg == "--codes")
            listCodes = true;
        else if (arg == "--doc")
            doc = true; // every name after it is looked up
        else if (arg == "--test")
            runTestFiles = true;
        else if (arg == "--run")
            runOneScript = true;
        else if (arg == "--examples")
            docExamples = true;
        else if (arg == "--notes")
            docNotes = true;
        else if (arg == "--no-lint")
            options.lint = false;
        else if (arg == "--no-rules")
            options.rules = false;
        else if (arg == "--mode=nonstrict")
            options.mode = TypeMode::Nonstrict;
        else if (arg == "--mode=strict")
            options.mode = TypeMode::Strict;
        else if (arg == "--mode=nocheck")
            options.mode = TypeMode::NoCheck;
        else if (arg == "--solver=old")
            options.newSolver = false;
        else if (arg == "--solver=new")
            options.newSolver = true;
        else if (arg.compare(0, 10, "--disable=") == 0)
        {
            for (const std::string& code : splitCodes(arg.substr(10)))
            {
                if (!findCode(code))
                    return usageError("unknown diagnostic code '" + code + "' (see sluaint --codes)");
                options.disabled.insert(code);
            }
        }
        else if (arg.compare(0, 13, "--stdin-name=") == 0 && arg.size() > 13)
            stdinName = arg.substr(13);
        else if (arg.compare(0, 14, "--definitions=") == 0 && arg.size() > 14)
            definitions = arg.substr(14);
        else
            return usageError("unknown option '" + arg + "'");
    }

    if (!definitions.empty())
    {
        // before anything reads the definitions: they are parsed once, on first use
        std::string error;
        if (!useDefinitionsDirectory(definitions, error))
            return usageError(error);
        if (!Reference::get().error.empty())
            return usageError(definitionsDirectory() + ": " + Reference::get().error);
    }
    if (showLongVersion)
    {
        say(longVersion());
        return 0;
    }
    if (listCodes)
    {
        say(codesReport(json));
        return 0;
    }
    if (doc)
    {
        if (!paths.empty())
            return usageError("--doc takes names only, after it: check scripts in another run");
        if (docNames.empty())
            return usageError("--doc needs a name: sluaint --doc ll.Say");
        DocOptions docOptions;
        docOptions.json = json;
        docOptions.examples = docExamples;
        docOptions.notes = docNotes;
        return showDoc(docNames, docOptions);
    }
    if (docExamples || docNotes)
        return usageError("--examples and --notes go with --doc: sluaint --doc ll.HTTPRequest --examples");
    if (runTestFiles || runOneScript)
    {
        RunnerOptions runnerOptions;
        runnerOptions.json = json;
        runnerOptions.quiet = quiet;
        if (runTestFiles && runOneScript)
            return usageError("--test runs test files, --run starts one script: not both");
        if (paths.empty())
            return usageError(runTestFiles ? "--test needs test files or a directory: sluaint --test tests/" : "--run needs a script: sluaint --run script.luau");
        if (runOneScript && paths.size() != 1)
            return usageError("--run starts one script");
        return runTestFiles ? runTests(paths, runnerOptions) : runScript(paths[0], runnerOptions);
    }
    if (paths.empty())
        return usageError("give SLua scripts or directories to check, or --doc NAME");

    Run run;
    run.strict = strict;

    // the scripts to check, in the order given; a directory expands to the scripts under it
    struct Input
    {
        std::string path;
        bool isStdin;
    };
    std::vector<Input> inputs;
    for (const std::string& path : paths)
    {
        if (path == "-")
            inputs.push_back({stdinName, true});
        else if (isDirectory(path))
        {
            for (const std::string& script : findScripts(path))
                inputs.push_back({script, false});
        }
        else if (isRegularFile(path))
            inputs.push_back({path, false});
        else
            run.failures.push_back({path, "no such file or directory"});
    }
    if (inputs.empty())
    {
        for (const Failure& failure : run.failures)
            fprintf(stderr, "sluaint: %s: %s\n", failure.path.c_str(), failure.error.c_str());
        fprintf(stderr, "sluaint: no SLua script found (*.luau, *.slua, *.lua)\n");
        return 2;
    }

    Engine engine(options);
    if (!engine.startupError().empty())
    {
        fprintf(stderr, "sluaint: %s\n", engine.startupError().c_str());
        return 2;
    }

    bool markersFailed = false;
    std::string markerReport;
    for (const Input& input : inputs)
    {
        std::optional<std::string> source = input.isStdin ? std::optional<std::string>(readAll(stdin)) : readFile(input.path);
        if (!source)
        {
            run.failures.push_back({input.path, "cannot be read"});
            continue;
        }
        stripByteOrderMark(*source); // the mark of an editor, not a character of the script
        FileResult result = engine.check(input.path, *source);
        if (assertMarkers)
        {
            std::vector<std::string> problems = checkMarkers(result, *source);
            for (const std::string& problem : problems)
                markerReport += problem + "\n";
            markerReport += input.path + (problems.empty() ? ": passed\n" : ": FAILED\n");
            markersFailed = markersFailed || !problems.empty();
        }
        run.files.push_back(std::move(result));
    }

    if (assertMarkers)
    {
        say(markerReport);
        for (const Failure& failure : run.failures)
            say(failure.path + ": error: " + failure.error + "\n");
        if (!run.failures.empty())
            return 2;
        return markersFailed ? 1 : 0;
    }

    say(json ? jsonReport(run, options) : textReport(run, quiet));
    if (!run.failures.empty())
        return 2;
    return run.failed() ? 1 : 0;
}
