#include "definitions.h"

#include "reference.h"

#include <cstdio>

extern const unsigned char sluaint_definitions[];
extern const std::size_t sluaint_definitions_size;
extern const unsigned char sluaint_definitions_newsolver[];
extern const std::size_t sluaint_definitions_newsolver_size;
extern const unsigned char sluaint_reference[];
extern const std::size_t sluaint_reference_size;

namespace sluaint
{

namespace
{

struct Loaded
{
    std::string directory;
    std::string types, typesNewSolver, reference;
};

Loaded& loaded()
{
    static Loaded instance;
    return instance;
}

bool readFile(const std::string& path, std::string& out)
{
    FILE* file = fopen(path.c_str(), "rb");
    if (!file)
        return false;
    char buffer[65536];
    size_t count;
    while ((count = fread(buffer, 1, sizeof(buffer), file)) > 0)
        out.append(buffer, count);
    bool ok = !ferror(file);
    fclose(file);
    return ok;
}

} // namespace

std::string_view definitionTypes(bool newSolver)
{
    const Loaded& files = loaded();
    if (!files.directory.empty())
        return newSolver ? files.typesNewSolver : files.types;
    return newSolver ? std::string_view(reinterpret_cast<const char*>(sluaint_definitions_newsolver), sluaint_definitions_newsolver_size)
                     : std::string_view(reinterpret_cast<const char*>(sluaint_definitions), sluaint_definitions_size);
}

std::string_view definitionReference()
{
    const Loaded& files = loaded();
    if (!files.directory.empty())
        return files.reference;
    return std::string_view(reinterpret_cast<const char*>(sluaint_reference), sluaint_reference_size);
}

const std::string& definitionsDirectory()
{
    return loaded().directory;
}

std::string definitionsCommit()
{
    if (loaded().directory.empty())
        return SLUAINT_DEFINITIONS_COMMIT;
    std::string commit = Reference::get().document.text("commit");
    return commit.empty() ? "unknown" : commit;
}

bool useDefinitionsDirectory(const std::string& directory, std::string& error)
{
    std::string base = directory;
    while (base.size() > 1 && (base.back() == '/' || base.back() == '\\'))
        base.pop_back();

    Loaded files;
    const std::pair<const char*, std::string*> wanted[] = {
        {"secondlife.d.luau", &files.types},
        {"secondlife_newsolver.d.luau", &files.typesNewSolver},
        {"slua_doc.json", &files.reference},
    };
    for (const auto& [name, target] : wanted)
    {
        if (!readFile(base + "/" + name, *target) || target->empty())
        {
            error = base + "/" + name + ": cannot be read. A definitions directory holds the files that tools/update_definitions.py --out DIR writes";
            return false;
        }
    }
    files.directory = base;
    loaded() = std::move(files);
    return true;
}

} // namespace sluaint
