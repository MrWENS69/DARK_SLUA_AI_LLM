-- The ll functions that only compute a result, for `sluaint --test`.
--
-- The SLua machine implements part of them itself (ll.GetSubString, ll.List2String, ll.Sin...);
-- the others are left to the simulator, so they are computed here. Every index counts from 1 and
-- a result that is an index is 0 when nothing is found: src/bridge.cpp turns that into what ll
-- and llcompat each give a script. Positions in a string count characters, not bytes.

local computed = {}

local F32 = 4294967296

-- --- ranges and characters ------------------------------------------------------------

-- The positions an inclusive range covers, as the LSL list and string functions read it:
-- negative positions count from the end, and a start after the end takes both sides around
-- the middle.
local function range(length, first, last)
    if first < 0 then
        first += length + 1
    end
    if last < 0 then
        last += length + 1
    end
    local positions = {}
    if first <= last then
        for index = math.max(first, 1), math.min(last, length) do
            table.insert(positions, index)
        end
    else
        for index = 1, math.min(last, length) do
            table.insert(positions, index)
        end
        for index = math.max(first, 1), length do
            table.insert(positions, index)
        end
    end
    return positions
end

local function characters(text)
    local out = {}
    if utf8.len(text) == nil then
        for index = 1, #text do
            out[index] = string.sub(text, index, index)
        end
        return out
    end
    for _, code in utf8.codes(text) do
        table.insert(out, utf8.char(code))
    end
    return out
end

-- Text that comes out of bytes: no NUL, and what is no UTF-8 is replaced, as a string of the
-- simulator cannot hold it.
local function readable(bytes)
    bytes = string.gsub(bytes, "%z", "")
    local out = {}
    local from = 1
    while from <= #bytes do
        local good, bad = utf8.len(bytes, from)
        if good then
            table.insert(out, string.sub(bytes, from))
            break
        end
        table.insert(out, string.sub(bytes, from, bad - 1))
        table.insert(out, "\u{FFFD}")
        from = bad + 1
    end
    return table.concat(out)
end

-- --- strings --------------------------------------------------------------------------

function computed.DeleteSubString(text, first, last)
    local list = characters(text)
    for _, index in range(#list, first, last) do
        list[index] = ""
    end
    return table.concat(list)
end

function computed.InsertString(text, position, added)
    local list = characters(text)
    position = math.clamp(position, 1, #list + 1)
    return table.concat(list, "", 1, position - 1) .. added .. table.concat(list, "", position)
end

function computed.SubStringIndex(text, pattern)
    local byte = string.find(text, pattern, 1, true)
    if byte == nil then
        return 0
    end
    return (utf8.len(string.sub(text, 1, byte - 1)) or byte - 1) + 1
end

function computed.StringTrim(text, sides)
    if bit32.btest(sides, STRING_TRIM_HEAD) then
        text = string.gsub(text, "^[ \t\n\r]+", "")
    end
    if bit32.btest(sides, STRING_TRIM_TAIL) then
        text = string.gsub(text, "[ \t\n\r]+$", "")
    end
    return text
end

function computed.ReplaceSubString(text, pattern, replacement, count)
    if pattern == "" then
        return text
    end
    local out = {}
    if count < 0 then
        -- from the end: the matches are looked for from the right
        local last = #text
        while count < 0 do
            local found
            for from = last - #pattern + 1, 1, -1 do
                if string.sub(text, from, from + #pattern - 1) == pattern then
                    found = from
                    break
                end
            end
            if not found then
                break
            end
            table.insert(out, 1, string.sub(text, found + #pattern, last))
            table.insert(out, 1, replacement)
            last = found - 1
            count += 1
        end
        table.insert(out, 1, string.sub(text, 1, last))
        return table.concat(out)
    end
    local from, left = 1, if count == 0 then math.huge else count
    while left > 0 do
        local first, last = string.find(text, pattern, from, true)
        if not first then
            break
        end
        table.insert(out, string.sub(text, from, first - 1))
        table.insert(out, replacement)
        from = last + 1
        left -= 1
    end
    table.insert(out, string.sub(text, from))
    return table.concat(out)
end

function computed.Char(code)
    if code <= 0 or code > 0x10FFFF or (code >= 0xD800 and code <= 0xDFFF) then
        return ""
    end
    return utf8.char(code)
end

function computed.Ord(text, index)
    local list = characters(text)
    if index < 0 then
        index += #list + 1
    end
    local character = list[index]
    return if character == nil then 0 elseif utf8.len(character) then utf8.codepoint(character) else string.byte(character)
end

local function signed(value)
    value %= F32
    return if value >= F32 / 2 then value - F32 else value
end

function computed.Hash(text)
    local hash = 0
    for _, character in characters(text) do
        hash = (hash * 65599 + (if utf8.len(character) then utf8.codepoint(character) else string.byte(character))) % F32
    end
    return signed(hash)
end

function computed.EscapeURL(text)
    return (string.gsub(text, "[^a-zA-Z0-9]", function(byte)
        return string.format("%%%02X", string.byte(byte))
    end))
end

function computed.UnescapeURL(text)
    return readable((string.gsub(text, "%%(%x%x)", function(digits)
        return string.char(tonumber(digits, 16))
    end)))
end

-- --- base64 and hashes ------------------------------------------------------------------

-- The bytes a base64 text stands for, its missing padding forgiven; nil when it is no base64.
local function bytesOf(text)
    text = string.gsub(text, "=+$", "")
    if string.find(text, "[^A-Za-z0-9+/]") or #text % 4 == 1 then
        return nil
    end
    return llbase64.decode(text .. string.rep("=", -#text % 4))
end

function computed.StringToBase64(text)
    return llbase64.encode(text)
end

function computed.Base64ToString(text)
    local bytes = bytesOf(text)
    return if bytes then readable(bytes) else ""
end

function computed.IntegerToBase64(number)
    return llbase64.encode(string.pack(">I4", number % F32))
end

function computed.Base64ToInteger(text)
    local bytes = bytesOf(text)
    if not bytes then
        return 0
    end
    return (string.unpack(">i4", string.sub(bytes .. "\0\0\0\0", 1, 4)))
end

function computed.XorBase64(text, mask)
    local bytes, key = bytesOf(text), bytesOf(mask)
    if not bytes or not key then
        return ""
    elseif key == "" then
        return text
    end
    local out = {}
    for index = 1, #bytes do
        out[index] = string.char(bit32.bxor(string.byte(bytes, index), string.byte(key, (index - 1) % #key + 1)))
    end
    return llbase64.encode(table.concat(out))
end

local function hexadecimal(bytes)
    return (string.gsub(bytes, ".", function(byte)
        return string.format("%02x", string.byte(byte))
    end))
end

function computed.MD5String(text, nonce)
    return hexadecimal(host.digest("md5", `{text}:{string.format("%d", nonce)}`))
end

function computed.SHA1String(text)
    return hexadecimal(host.digest("sha1", text))
end

function computed.SHA256String(text)
    return hexadecimal(host.digest("sha256", text))
end

function computed.ComputeHash(text, algorithm)
    algorithm = string.lower(algorithm)
    if algorithm == "md5_sha1" then
        return hexadecimal(host.digest("md5", text) .. host.digest("sha1", text))
    end
    local bytes = host.digest(algorithm, text)
    if not bytes then
        error(`ll.ComputeHash: the test library does not compute {algorithm}: give the answer with test.stub`, 0)
    end
    return hexadecimal(bytes)
end

function computed.HMAC(key, text, algorithm)
    local bytes = host.digest(string.lower(algorithm), text, key)
    if not bytes then
        error(`ll.HMAC: the test library does not compute {algorithm}: give the answer with test.stub`, 0)
    end
    return llbase64.encode(bytes)
end

-- --- lists --------------------------------------------------------------------------------

local function equal(a, b)
    return typeof(a) == typeof(b) and a == b
end

local function matches(list, wanted, from)
    if from + #wanted - 1 > #list then
        return false
    end
    for index, item in wanted do
        if not equal(list[from + index - 1], item) then
            return false
        end
    end
    return true
end

function computed.ListFindList(list, wanted)
    return computed.ListFindListNext(list, wanted, 1)
end

-- The instance counts from 1, and from the last one when it is negative.
function computed.ListFindListNext(list, wanted, instance)
    if #wanted == 0 then
        return 1
    end
    local found = {}
    for from = 1, #list do
        if matches(list, wanted, from) then
            table.insert(found, from)
        end
    end
    return found[if instance < 0 then #found + 1 + instance else instance] or 0
end

function computed.ListFindStrided(list, wanted, first, last, stride)
    stride = math.max(stride, 1)
    local positions = range(#list, first, last)
    for _, from in positions do
        if (from - positions[1]) % stride == 0 and matches(list, wanted, from) then
            return from
        end
    end
    return 0
end

-- The list cut into blocks, or nil when its length is no multiple of the stride.
local function blocks(list, stride)
    stride = math.max(stride, 1)
    if #list % stride ~= 0 then
        return nil
    end
    local out = {}
    for from = 1, #list, stride do
        table.insert(out, table.move(list, from, from + stride - 1, 1, {}))
    end
    return out
end

local function joined(pieces)
    local out = {}
    for _, piece in pieces do
        table.move(piece, 1, #piece, #out + 1, out)
    end
    return out
end

-- What a list is sorted by: numbers, then texts, then vectors and rotations by their length.
local function rank(value)
    local kind = typeof(value)
    if kind == "number" or kind == "boolean" then
        return 0, tonumber(value) or (if value then 1 else 0), ""
    elseif kind == "string" or kind == "uuid" then
        return 1, 0, tostring(value)
    elseif kind == "vector" then
        return 2, vector.magnitude(value), ""
    end
    return 2, math.sqrt(value.x * value.x + value.y * value.y + value.z * value.z), ""
end

local function sorted(list, stride, position, ascending)
    local pieces = blocks(list, stride)
    if not pieces then
        return list
    end
    local order = {}
    for index, piece in pieces do
        local kind, number, text = rank(piece[position])
        order[index] = { piece = piece, index = index, kind = kind, number = number, text = text }
    end
    table.sort(order, function(a, b)
        for _, field in { "kind", "number", "text" } do
            if a[field] ~= b[field] then
                return (a[field] < b[field]) == ascending
            end
        end
        return a.index < b.index
    end)
    for index, entry in order do
        pieces[index] = entry.piece
    end
    return joined(pieces)
end

local function truth(value)
    return value == true or (type(value) == "number" and value ~= 0)
end

function computed.ListSort(list, stride, ascending)
    return sorted(list, stride, 1, truth(ascending))
end

function computed.ListSortStrided(list, stride, position, ascending)
    stride = math.max(stride, 1)
    if position < 0 then
        position += stride + 1
    end
    if position < 1 or position > stride then
        return list
    end
    return sorted(list, stride, position, truth(ascending))
end

function computed.ListRandomize(list, stride)
    local pieces = blocks(list, stride)
    if not pieces then
        return list
    end
    for index = #pieces, 2, -1 do
        local other = math.random(1, index)
        pieces[index], pieces[other] = pieces[other], pieces[index]
    end
    return joined(pieces)
end

function computed.List2ListSlice(list, first, last, stride, position)
    stride = math.max(stride, 1)
    if position < 0 then
        position += stride + 1
    end
    local out = {}
    for _, index in range(#list, first, last) do
        if (index - 1) % stride == position - 1 then
            table.insert(out, list[index])
        end
    end
    return out
end

function computed.List2ListStrided(list, first, last, stride)
    return computed.List2ListSlice(list, first, last, stride, 1)
end

function computed.ListStatistics(operation, list)
    local numbers = {}
    for _, value in list do
        if type(value) == "number" then
            table.insert(numbers, value)
        end
    end
    local count = #numbers
    if count == 0 then
        return 0
    end
    table.sort(numbers)
    local sum, squares, logarithms = 0, 0, 0
    for _, value in numbers do
        sum += value
        squares += value * value
        logarithms += if value > 0 then math.log(value) else -math.huge
    end
    local mean = sum / count
    if operation == LIST_STAT_RANGE then
        return numbers[count] - numbers[1]
    elseif operation == LIST_STAT_MIN then
        return numbers[1]
    elseif operation == LIST_STAT_MAX then
        return numbers[count]
    elseif operation == LIST_STAT_MEAN then
        return mean
    elseif operation == LIST_STAT_MEDIAN then
        return if count % 2 == 1 then numbers[(count + 1) / 2] else (numbers[count / 2] + numbers[count / 2 + 1]) / 2
    elseif operation == LIST_STAT_STD_DEV then
        local spread = 0
        for _, value in numbers do
            spread += (value - mean) ^ 2
        end
        return if count < 2 then 0 else math.sqrt(spread / (count - 1))
    elseif operation == LIST_STAT_SUM then
        return sum
    elseif operation == LIST_STAT_SUM_SQUARES then
        return squares
    elseif operation == LIST_STAT_NUM_COUNT then
        return count
    elseif operation == LIST_STAT_GEOMETRIC_MEAN then
        return math.exp(logarithms / count)
    end
    return 0
end

function computed.List2CSV(list)
    return ll.DumpList2String(list, ", ")
end

function computed.CSV2List(text)
    local out, from, depth = {}, 1, 0
    for index = 1, #text + 1 do
        local character = string.sub(text, index, index)
        if character == "<" then
            depth += 1
        elseif character == ">" and depth > 0 then
            depth -= 1
        elseif character == "" or (character == "," and depth == 0) then
            table.insert(out, (string.gsub(string.sub(text, from, index - 1), "^ ", "")))
            from = index + 1
        end
    end
    return out
end

local function split(text, separators, spacers, keepEmpty)
    local out, from, index = {}, 1, 1
    local function add(piece)
        if keepEmpty or piece ~= "" then
            table.insert(out, piece)
        end
    end
    local function at(marks)
        for position = 1, math.min(#marks, 8) do -- eight of each at most
            local mark = tostring(marks[position])
            if mark ~= "" and string.sub(text, index, index + #mark - 1) == mark then
                return mark
            end
        end
        return nil
    end
    while index <= #text do
        local separator = at(separators)
        local mark = separator or at(spacers)
        if mark then
            add(string.sub(text, from, index - 1))
            if not separator then
                add(mark)
            end
            index += #mark
            from = index
        else
            index += 1
        end
    end
    add(string.sub(text, from))
    return out
end

function computed.ParseString2List(text, separators, spacers)
    return split(text, separators, spacers, false)
end

function computed.ParseStringKeepNulls(text, separators, spacers)
    return split(text, separators, spacers, true)
end

-- --- numbers, vectors, rotations --------------------------------------------------------------

function computed.Round(value)
    return if value ~= value or math.abs(value) == math.huge then -2147483648 else math.floor(value + 0.5)
end

function computed.ModPow(base, exponent, modulus)
    base, exponent, modulus = base % F32, exponent % F32, modulus % F32
    if modulus == 0 then
        return 0
    end
    -- a product of two 32-bit numbers does not fit a double: one of them is taken in halves
    local function times(a, b)
        return ((a * (b // 65536) % modulus) * 65536 + a * (b % 65536)) % modulus
    end
    local result = 1 % modulus
    base %= modulus
    while exponent > 0 do
        if exponent % 2 == 1 then
            result = times(result, base)
        end
        base = times(base, base)
        exponent //= 2
    end
    return signed(result)
end

function computed.Frand(magnitude)
    return math.random() * magnitude
end

function computed.VecMag(value)
    return vector.magnitude(value)
end

function computed.VecDist(a, b)
    return vector.magnitude(a - b)
end

function computed.VecNorm(value)
    return if vector.magnitude(value) == 0 then value else vector.normalize(value)
end

function computed.Rot2Fwd(rotation)
    return vector(1, 0, 0) * rotation
end

function computed.Rot2Left(rotation)
    return vector(0, 1, 0) * rotation
end

function computed.Rot2Up(rotation)
    return vector(0, 0, 1) * rotation
end

local function channels(color, convert)
    return vector(convert(color.x), convert(color.y), convert(color.z))
end

function computed.sRGB2Linear(color)
    return channels(color, function(value)
        return if value <= 0.04045 then value / 12.92 else ((value + 0.055) / 1.055) ^ 2.4
    end)
end

function computed.Linear2sRGB(color)
    return channels(color, function(value)
        return if value <= 0.0031308 then value * 12.92 else 1.055 * value ^ (1 / 2.4) - 0.055
    end)
end

-- --- JSON ------------------------------------------------------------------------------------
--
-- The nodes keep the order of the text: { kind = JSON_OBJECT, names = {...}, values = {...} },
-- { kind = JSON_ARRAY, values = {...} }, { kind = JSON_STRING, text = }, { kind = JSON_NUMBER,
-- text = }, or the kind alone for true, false and null.

local ESCAPES = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

local function parse(text)
    local at = 1
    local value

    local function bad()
        error("json", 0)
    end
    local function blank()
        at = string.find(text, "[^ \t\r\n]", at) or #text + 1
    end
    local function literal()
        at += 1
        local out = {}
        while true do
            local stop = string.find(text, '["\\%c]', at) or bad()
            table.insert(out, string.sub(text, at, stop - 1))
            local character = string.sub(text, stop, stop)
            if character == '"' then
                at = stop + 1
                return table.concat(out)
            elseif character ~= "\\" then
                bad()
            end
            local escape = string.sub(text, stop + 1, stop + 1)
            if escape == "u" then
                local code = tonumber(string.match(text, "^%x%x%x%x", stop + 2) or bad(), 16)
                at = stop + 6
                if code >= 0xD800 and code <= 0xDBFF then
                    local low = string.match(text, "^\\u([dD][c-fC-F]%x%x)", at)
                    if low then
                        code = 0x10000 + (code - 0xD800) * 1024 + (tonumber(low, 16) - 0xDC00)
                        at += 6
                    end
                end
                table.insert(out, if code >= 0xD800 and code <= 0xDFFF then "\u{FFFD}" else utf8.char(code))
            else
                table.insert(out, ESCAPES[escape] or bad())
                at = stop + 2
            end
        end
    end
    local function number()
        local digits = string.match(text, "^-?%d+", at) or bad()
        if string.find(digits, "^-?0%d") then
            bad()
        end
        at += #digits
        local rest = string.match(text, "^%.%d+", at) or ""
        at += #rest
        local exponent = string.match(text, "^[eE][+-]?%d+", at) or ""
        at += #exponent
        return { kind = JSON_NUMBER, text = digits .. rest .. exponent }
    end
    -- the members of an object or of an array, up to `close`
    local function members(close, read)
        at += 1
        blank()
        if string.sub(text, at, at) == close then
            at += 1
            return
        end
        while true do
            read()
            blank()
            local character = string.sub(text, at, at)
            at += 1
            if character == close then
                return
            elseif character ~= "," then
                bad()
            end
        end
    end
    function value()
        blank()
        local character = string.sub(text, at, at)
        if character == "{" then
            local node = { kind = JSON_OBJECT, names = {}, values = {} }
            members("}", function()
                blank()
                if string.sub(text, at, at) ~= '"' then
                    bad()
                end
                local name = literal()
                blank()
                if string.sub(text, at, at) ~= ":" then
                    bad()
                end
                at += 1
                local position = table.find(node.names, name) or #node.names + 1
                node.names[position], node.values[position] = name, value()
            end)
            return node
        elseif character == "[" then
            local node = { kind = JSON_ARRAY, values = {} }
            members("]", function()
                table.insert(node.values, value())
            end)
            return node
        elseif character == '"' then
            return { kind = JSON_STRING, text = literal() }
        end
        for word, kind in { ["true"] = JSON_TRUE, ["false"] = JSON_FALSE, null = JSON_NULL } do
            if string.sub(text, at, at + #word - 1) == word then
                at += #word
                return { kind = kind }
            end
        end
        return number()
    end

    local ok, node = pcall(function()
        local node = value()
        blank()
        return if at <= #text then nil else node
    end)
    if not ok and node ~= "json" then
        error(node, 0)
    end
    return if ok then node else nil
end

local WORDS = { [JSON_TRUE] = "true", [JSON_FALSE] = "false", [JSON_NULL] = "null" }

local function quoted(text)
    return '"' .. string.gsub(text, '[%c"\\]', function(character)
        for letter, plain in ESCAPES do
            if plain == character and letter ~= "/" then
                return "\\" .. letter
            end
        end
        return if character == "\127" then character else string.format("\\u%04x", string.byte(character))
    end) .. '"'
end

-- A number as the simulator writes it: whole as it is, otherwise with six decimals.
local function decimal(text)
    return if string.find(text, "^-?%d+$") then text else string.format("%.6f", tonumber(text))
end

local function write(node)
    if node.kind == JSON_STRING then
        return quoted(node.text)
    elseif node.kind == JSON_NUMBER then
        return if node.typed then node.text else decimal(node.text)
    elseif node.kind == JSON_ARRAY or node.kind == JSON_OBJECT then
        local out = {}
        for index, value in node.values do
            out[index] = (if node.names then quoted(node.names[index]) .. ":" else "") .. write(value)
        end
        local inside = table.concat(out, ",")
        return if node.names then "{" .. inside .. "}" else "[" .. inside .. "]"
    end
    return WORDS[node.kind]
end

-- What a script reads of a node: a text, an object and an array as their JSON.
local function read(node)
    if node.kind == JSON_STRING then
        return node.text
    elseif node.kind == JSON_NUMBER then
        local text = decimal(node.text)
        return if string.find(text, ".", 1, true) then (string.gsub(string.gsub(text, "0+$", ""), "%.$", "")) else text
    elseif node.values then
        return write(node)
    end
    return node.kind
end

-- A value of a script as a node. typed: a text that reads as a number is one, and is written as
-- it was typed (ll.JsonSetValue). words: the texts true, false and null are the JSON values
-- (ll.List2Json).
local function nodeOf(value, typed, words)
    if type(value) == "number" then
        return { kind = JSON_NUMBER, text = if value == math.floor(value) then string.format("%d", value) else string.format("%.6f", value) }
    elseif type(value) == "boolean" then
        return { kind = if value then JSON_TRUE else JSON_FALSE }
    elseif type(value) ~= "string" then
        return { kind = JSON_STRING, text = ll.DumpList2String({ value }, "") }
    elseif WORDS[value] then
        return { kind = value }
    end
    if words then
        for kind, word in WORDS do
            if word == value then
                return { kind = kind }
            end
        end
    end
    local trimmed = string.match(value, "^%s*(.-)%s*$")
    if typed and string.find(trimmed, "^-?%d") then
        local node = parse(trimmed)
        if node and node.kind == JSON_NUMBER then
            node.typed = true
            return node
        end
    end
    if string.find(trimmed, "^[{[]") then
        local node = parse(trimmed)
        if node then
            return node
        end
    end
    return { kind = JSON_STRING, text = value }
end

-- The node a path of names and of positions leads to. The positions count from 0, in ll too:
-- the definitions say so of the four Json functions.
local function follow(text, path)
    local node = parse(text)
    for _, step in path do
        if not node then
            break
        elseif node.kind == JSON_OBJECT and type(step) ~= "number" then
            node = node.values[table.find(node.names, tostring(step)) or 0]
        elseif node.kind == JSON_ARRAY and type(step) == "number" then
            node = node.values[step + 1]
        else
            node = nil
        end
    end
    return node
end

function computed.JsonGetValue(text, path)
    local node = follow(text, path)
    return if node then read(node) else JSON_INVALID
end

function computed.JsonValueType(text, path)
    local node = follow(text, path)
    return if node then node.kind else JSON_INVALID
end

function computed.JsonSetValue(text, path, value)
    local root = parse(text)
    if #path == 0 or (not root and string.find(text, "%S")) then
        return JSON_INVALID
    end
    local new = if value == JSON_DELETE then nil else nodeOf(value, true, false)
    local valid = true

    local function set(node, depth)
        local step, last = path[depth], depth == #path
        if type(step) == "number" then
            if not node or node.kind ~= JSON_ARRAY then
                node = { kind = JSON_ARRAY, values = {} }
            end
            local position = if step == JSON_APPEND then #node.values + 1 else step + 1
            if position < 1 or position > #node.values + 1 then
                valid = false
            elseif not last then
                node.values[position] = set(node.values[position], depth + 1)
            elseif new then
                node.values[position] = new
            elseif node.values[position] then
                table.remove(node.values, position)
            end
            return node
        end
        if not node or node.kind ~= JSON_OBJECT then
            node = { kind = JSON_OBJECT, names = {}, values = {} }
        end
        local name = tostring(step)
        local position = table.find(node.names, name) or #node.names + 1
        if last and not new then
            if node.names[position] then
                table.remove(node.names, position)
                table.remove(node.values, position)
            end
            return node
        end
        node.values[position] = if last then new else set(node.values[position], depth + 1)
        node.names[position] = name
        return node
    end
    root = set(root, 1)
    return if valid then write(root) else JSON_INVALID
end

function computed.List2Json(kind, list)
    local node = { kind = kind, values = {} }
    if kind == JSON_ARRAY then
        for index, value in list do
            node.values[index] = nodeOf(value, false, true)
        end
        return write(node)
    elseif kind ~= JSON_OBJECT or #list % 2 ~= 0 then
        return JSON_INVALID
    end
    node.names = {}
    for index = 1, #list, 2 do
        local name = ll.DumpList2String({ list[index] }, "")
        local position = table.find(node.names, name) or #node.names + 1
        node.names[position], node.values[position] = name, nodeOf(list[index + 1], false, true)
    end
    return write(node)
end

function computed.Json2List(text)
    local root = parse(text)
    if not root then
        return if string.find(text, "%S") then { text } else {}
    elseif not root.values then
        return { read(root) }
    end
    local out = {}
    for index, value in root.values do
        if root.names then
            table.insert(out, root.names[index])
        end
        table.insert(out, read(value))
    end
    return out
end

host.computed = computed
