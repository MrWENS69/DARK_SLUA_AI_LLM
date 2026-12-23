#include "examples.h"

extern const unsigned char sluaint_examples[];
extern const std::size_t sluaint_examples_size;
extern const unsigned char sluaint_notes[];
extern const std::size_t sluaint_notes_size;

namespace sluaint
{

const Examples& Examples::get()
{
    static const Examples instance = []
    {
        Examples loaded;
        std::string error;
        if (!parseJson(std::string_view(reinterpret_cast<const char*>(sluaint_examples), sluaint_examples_size), loaded.examples, error))
            loaded.error = "the embedded examples are not valid JSON: " + error;
        else if (!parseJson(std::string_view(reinterpret_cast<const char*>(sluaint_notes), sluaint_notes_size), loaded.notes, error))
            loaded.error = "the embedded notes are not valid JSON: " + error;
        return loaded;
    }();
    return instance;
}

const Json* Examples::examplesOf(const std::string& name) const
{
    const Json* all = examples.get("examples");
    const Json* found = all ? all->get(name) : nullptr;
    return found && found->isArray() && !found->array.empty() ? found : nullptr;
}

const Json* Examples::sourceOf(const std::string& source) const
{
    const Json* all = examples.get("sources");
    return all ? all->get(source) : nullptr;
}

const Json* Examples::notesOf(const std::string& page) const
{
    const Json* all = notes.get("notes");
    const Json* found = all ? all->get(page) : nullptr;
    const Json* sections = found ? found->get("sections") : nullptr;
    return sections && sections->isArray() && !sections->array.empty() ? found : nullptr;
}

} // namespace sluaint
