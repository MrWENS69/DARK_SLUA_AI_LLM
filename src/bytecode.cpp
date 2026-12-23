#include "bytecode.h"

#include "lua.h"
#include "lualib.h"

// VM internals: the function prototypes as the simulator holds them in memory
#include "lapi.h"
#include "ldebug.h"
#include "lobject.h"
#include "lstate.h"

#include <algorithm>
#include <cstdlib>

namespace sluaint
{

namespace
{

// The group size the compiler gives a function: the largest power of two such that no group of
// consecutive instructions spans more than 255 lines. Same algorithm as BytecodeBuilder::calcLinesSpan
// in secondlife/slua (Bytecode/src/BytecodeBuilder.cpp, MIT license).
int groupSize(const std::vector<int>& lines)
{
    int span = 1 << 24;
    for (size_t offset = 0; offset < lines.size(); offset += size_t(span))
    {
        size_t next = offset;
        int low = lines[offset];
        int high = lines[offset];
        for (; next < lines.size() && next < offset + size_t(span); ++next)
        {
            low = std::min(low, lines[next]);
            high = std::max(high, lines[next]);
            if (high - low > 255)
                break;
        }
        if (next < lines.size() && next - offset < size_t(span))
        {
            int reach = int(next - offset);
            int log = 0;
            while ((reach >> (log + 1)) != 0)
                ++log;
            span = 1 << log;
        }
    }
    return span;
}

int groups(size_t instructions, int span)
{
    return int((instructions - 1) / size_t(span)) + 1;
}

void visit(Proto* proto, bool main, std::vector<LineTable>& out)
{
    if (proto->lineinfo && proto->sizecode > 1)
    {
        std::vector<int> lines(size_t(proto->sizecode));
        for (int pc = 0; pc < proto->sizecode; ++pc)
            lines[size_t(pc)] = luaG_getline(proto, pc);

        // the same instructions with every jump of more than 255 lines closed up
        std::vector<int> packed(lines.size());
        packed[0] = lines[0];
        int widest = 0, from = 0, to = 0;
        for (size_t i = 1; i < lines.size(); ++i)
        {
            int step = lines[i] - lines[i - 1];
            if (std::abs(step) > 255)
            {
                if (std::abs(step) > widest)
                {
                    widest = std::abs(step);
                    from = std::min(lines[i - 1], lines[i]);
                    to = std::max(lines[i - 1], lines[i]);
                }
                step = step > 0 ? 1 : -1;
            }
            packed[i] = packed[i - 1] + step;
        }
        if (widest > 0)
        {
            LineTable table;
            if (proto->debugname)
                table.function = getstr(proto->debugname);
            table.definedAt = main ? 0 : proto->linedefined;
            table.instructions = proto->sizecode;
            table.gapFrom = from;
            table.gapTo = to;
            table.bytes = 4 * groups(lines.size(), 1 << proto->linegaplog2);
            table.bytesWithoutGap = 4 * groups(lines.size(), groupSize(packed));
            if (table.bytes > table.bytesWithoutGap)
                out.push_back(std::move(table));
        }
    }
    for (int i = 0; i < proto->sizep; ++i)
        visit(proto->p[i], false, out);
}

} // namespace

std::vector<LineTable> lineTablesWithGaps(const std::string& bytecode)
{
    std::vector<LineTable> tables;
    lua_State* L = luaL_newstate();
    if (!L)
        return tables;
    if (luau_load(L, "=script", bytecode.data(), bytecode.size(), 0) == 0)
    {
        const TValue* function = luaA_toobject(L, -1);
        if (function && ttisfunction(function) && !clvalue(function)->isC)
            visit(clvalue(function)->l.p, true, tables);
    }
    lua_close(L);
    return tables;
}

} // namespace sluaint
