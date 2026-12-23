-- The prims of an object for `sluaint --test`: where each one is, what it looks like, and the ll
-- functions that write and read it, the lists of PRIM_* parameters included. Every function works
-- on the same state, so what ll.SetColor wrote is what ll.GetLinkPrimitiveParams reads.
--
-- What follows a PRIM_* flag, and the limits a value is clamped to, come from Linden Lab's
-- definitions (host.rules). What the simulator does with it comes from the notes of Linden Lab's
-- reference pages (examples/slua_notes.json). What a new prim looks like comes from the sources
-- of the viewer: LLTextureEntry::init (llprimitive/lltextureentry.cpp) for a face, LL_PCODE_CUBE
-- in newview/lltoolplacer.cpp for the shape. A parameter nobody can know fails with its name when
-- it is read, until a script or the test sets it.
--
-- The root prim is the table of the object itself; a child prim has its own, in object.children,
-- where pos and rot are relative to the root.

local host = host
local world = host.world
local functions = world.functions

local WRITTEN = host.rules("PrimParam") -- flag -> { name, values = { { name, type, min, max, access } }, clearable, kinds }
local READ = host.rules("PrimParamGet")

local SIDES = 6 -- a box
local KEY = "^" .. table.concat({ string.rep("%x", 8), string.rep("%x", 4), string.rep("%x", 4), string.rep("%x", 4), string.rep("%x", 12) }, "%-") .. "$"

local same, clip, truth = world.same, world.clip, world.truth

-- the parameters that are fields of a prim, of a face or of the whole object
local PRIM_FIELDS = {
    [PRIM_NAME] = { "name" },
    [PRIM_DESC] = { "desc" },
    [PRIM_SIZE] = { "scale" },
    [PRIM_TEXT] = { "text", "text_color", "text_alpha" },
    [PRIM_CLICK_ACTION] = { "click_action" },
    [PRIM_MATERIAL] = { "material" },
}
local FACE_FIELDS = {
    [PRIM_COLOR] = { "color", "alpha" },
    [PRIM_TEXTURE] = { "texture", "repeats", "offsets", "rotation" },
    [PRIM_FULLBRIGHT] = { "fullbright" },
    [PRIM_GLOW] = { "glow" },
    [PRIM_BUMP_SHINY] = { "shiny", "bump" },
    [PRIM_TEXGEN] = { "texgen" },
}
-- "PRIM_PHANTOM, PRIM_PHYSICS, and PRIM_TEMP_ON_REZ apply to the entire object"
local OBJECT_FIELDS = {
    [PRIM_PHYSICS] = "physics",
    [PRIM_PHANTOM] = "phantom",
    [PRIM_TEMP_ON_REZ] = "temporary",
}
-- "This function will clear most PRIM_GLTF_* properties on the face"
local UNDER_MATERIAL = { PRIM_GLTF_NORMAL, PRIM_GLTF_EMISSIVE, PRIM_GLTF_METALLIC_ROUGHNESS, PRIM_GLTF_BASE_COLOR }

-- --- the state ----------------------------------------------------------------------------------

local Prim = {}
Prim.__index = Prim

local function face()
    return {
        color = vector(1, 1, 1), alpha = 1, glow = 0, fullbright = false, shiny = PRIM_SHINY_NONE, bump = PRIM_BUMP_NONE,
        texture = TEXTURE_DEFAULT, repeats = vector(1, 1, 0), offsets = ZERO_VECTOR, rotation = 0, texgen = PRIM_TEXGEN_DEFAULT,
        params = {}, -- the other parameters of a face: flag -> values
    }
end

-- Gives a prim the look it lacks. A test may have changed the number of its faces.
local function complete(prim)
    if prim.faces == nil then
        prim.faces = {}
        prim.sides = prim.sides or SIDES
        prim.text_color, prim.text_alpha = prim.text_color or vector(1, 1, 1), prim.text_alpha or 1
        prim.click_action = prim.click_action or CLICK_ACTION_NONE
        prim.material = prim.material or PRIM_MATERIAL_WOOD
        prim.params = { -- the other parameters of a prim: flag -> values
            [PRIM_TYPE] = { PRIM_TYPE_BOX, PRIM_HOLE_DEFAULT, vector(0, 1, 0), 0, ZERO_VECTOR, vector(1, 1, 0), ZERO_VECTOR },
        }
        setmetatable(prim, Prim)
    end
    for number = 0, prim.sides - 1 do
        prim.faces[number] = prim.faces[number] or face()
    end
    return prim
end

-- The prim of an object with that link number: 1 is the root, and so is 0.
function world.prim(object, link)
    if link <= 1 then
        return complete(object)
    end
    object.children = object.children or {}
    local prim = object.children[link]
    if not prim then
        prim = {
            key = world.key(), name = "Object", desc = "", pos = ZERO_VECTOR, rot = ZERO_ROTATION, scale = vector(0.5, 0.5, 0.5), text = "",
            link = link, root = object,
        }
        object.children[link] = prim
        object.prims = math.max(object.prims, link)
    end
    return complete(prim)
end

local function rootOf(prim)
    return prim.root or prim
end

local function primOf(script)
    return world.prim(script.object, script.link)
end
world.primOf = primOf

-- Where a prim is in the region, and how it is turned.
local function place(prim)
    local root = prim.root
    if not root then
        return prim.pos, prim.rot
    end
    return root.pos + prim.pos * root.rot, prim.rot * root.rot
end
world.place = place

-- The object and the prim with that key.
function world.primWithKey(key)
    for _, object in world.objects do
        if same(object.key, key) then
            return object, world.prim(object, 1)
        end
        for _, prim in object.children or {} do
            if same(prim.key, key) then
                return object, prim
            end
        end
    end
    return nil, nil
end

-- The prims a link number or a LINK_* flag stands for: none when there is no such link, and none
-- for 0 in an object of several prims.
local function targets(object, own, link)
    local count = world.prims(object)
    if object.grows and link > count then -- `sluaint --run` knows nothing of the object
        object.prims, count = link, link
    end
    local first, last, except = link, link, nil
    if link == LINK_THIS then
        first, last = own, own
    elseif link == LINK_SET then
        first, last = 1, count -- the root first, then each child
    elseif link == LINK_ALL_CHILDREN then
        first, last = 2, count
    elseif link == LINK_ALL_OTHERS then
        first, last, except = 1, count, own
    elseif link == 0 and count == 1 then
        first, last = 1, 1
    elseif link < 1 or link > count then
        return {}
    end
    local out = {}
    for number = first, last do
        if number ~= except then
            table.insert(out, world.prim(object, number))
        end
    end
    return out
end

local function linked(script, link)
    return targets(script.object, script.link, link)
end

-- --- values ----------------------------------------------------------------------------------------

-- "Alpha is stored in a single 8-bit byte", and so are the colors and the glow
-- (LLPrimitive::packTEField in the viewer): 0.5 comes back as 128/255.
local function byte(value)
    return math.floor(math.clamp(value, 0, 1) * 255 + 0.5) / 255
end

local function bytes(color)
    return vector(byte(color.x), byte(color.y), byte(color.z))
end

local ROUNDED = { color = bytes, alpha = byte, glow = byte }

local KINDS = {
    integer = { number = "a number", boolean = "" },
    float = { number = "a number" },
    boolean = { boolean = "true or false", number = "" },
    string = { string = "a string" },
    vector = { vector = "a vector" },
    rotation = { quaternion = "a quaternion" },
    asset = { string = "the name or the key of an item", uuid = "" },
    key = { uuid = "a key", string = "" },
}

local function wanted(kind)
    for _, words in KINDS[kind] or {} do
        if words ~= "" then
            return words
        end
    end
    return kind
end

-- "The sim clamps attributes before storing them"
local function clamp(value, limits)
    if limits.min == nil then
        return value
    elseif type(value) == "vector" then
        return vector(math.clamp(value.x, limits.min.x, limits.max.x), math.clamp(value.y, limits.min.y, limits.max.y), math.clamp(value.z, limits.min.z, limits.max.z))
    end
    return math.clamp(value, limits.min, limits.max)
end

local function stored(value, limits)
    if limits.type == "boolean" then
        return truth(value)
    elseif limits.type == "integer" and type(value) == "boolean" then
        return if value then 1 else 0
    end
    return clamp(value, limits)
end

-- Takes the values that follow a flag out of a list, from index on. Returns them as they are
-- stored, and the index of what comes next.
local function take(where, list, index, rule)
    local out = {}
    for position, limits in rule.values do
        local value = list[index + position - 1]
        if value == nil then
            error(`{where} lacks its {limits.name}, {wanted(limits.type)}`, 0)
        end
        local kinds = KINDS[limits.type]
        if rule.clearable and value == "" then
            out[position] = "" -- clears what the script had set
        elseif kinds and kinds[typeof(value)] == nil then
            error(`{where} wants {wanted(limits.type)} for {limits.name}, not {world.describe(value)}`, 0)
        else
            out[position] = stored(value, limits)
        end
    end
    return out, index + #rule.values
end

-- --- writing -------------------------------------------------------------------------------------------

-- The texture as it is kept: the name of an item of the inventory, or a key. Nil when it is neither.
local function texture(script, object, value)
    local item = object.inventory[tostring(value)]
    if item and item.type == INVENTORY_TEXTURE or string.match(tostring(value), KEY) then
        return tostring(value)
    end
    local problem = `there is no texture {world.describe(tostring(value))} in the inventory`
    if not script then
        error(problem, 0) -- the test itself
    end
    world.complain(script, problem)
    return nil
end

-- "the inventory name if it is a texture in the prim's inventory, otherwise the key"
local function textureName(object, value)
    for name, item in object.inventory do
        if item.type == INVENTORY_TEXTURE and same(item.key, value) then
            return name
        end
    end
    return tostring(value)
end

local function setFace(prim, number, change)
    if number == ALL_SIDES then
        for index = 0, prim.sides - 1 do
            change(prim.faces[index])
        end
    elseif prim.faces[number] and number < prim.sides then
        change(prim.faces[number]) -- a face that is not there is left alone
    end
end

local function setPhysics(object, on)
    if object.attached == 0 then -- "Setting STATUS_PHYSICS fails silently in attached objects"
        object.physics = on
    end
end

-- Writes one parameter of one prim, with the values take() gave.
local function write(script, prim, flag, rule, values)
    local object = rootOf(prim)
    if FACE_FIELDS[flag] then
        if flag == PRIM_TEXTURE then
            values = table.clone(values)
            values[2] = texture(script, object, values[2])
        end
        setFace(prim, values[1], function(target)
            for position, field in FACE_FIELDS[flag] do
                local value = values[position + 1]
                if value ~= nil then
                    target[field] = if ROUNDED[field] then ROUNDED[field](value) else value
                end
            end
        end)
    elseif rule.values[1].name == "face" then
        setFace(prim, values[1], function(target)
            if flag == PRIM_RENDER_MATERIAL then
                for _, under in UNDER_MATERIAL do
                    target.params[under] = nil
                end
            end
            target.params[flag] = table.move(values, 2, #values, 1, {})
        end)
    elseif flag == PRIM_NAME then
        prim.name = clip(values[1], 63)
    elseif flag == PRIM_DESC then
        prim.desc = clip(values[1], 127)
    elseif flag == PRIM_SIZE then
        if not object.physics then -- "fails silently on physical prims/links"
            prim.scale = values[1]
        end
    elseif flag == PRIM_TEXT then
        prim.text, prim.text_color, prim.text_alpha = clip(values[1], 254), values[2], values[3]
    elseif PRIM_FIELDS[flag] then
        for position, field in PRIM_FIELDS[flag] do
            prim[field] = values[position]
        end
    elseif flag == PRIM_PHYSICS then
        setPhysics(object, values[1])
    elseif OBJECT_FIELDS[flag] then
        object[OBJECT_FIELDS[flag]] = values[1]
    elseif flag == PRIM_POSITION or flag == PRIM_POS_LOCAL then
        prim.pos = values[1] -- of the root in the region, of a child from the root
    elseif flag == PRIM_ROT_LOCAL or (flag == PRIM_ROTATION and not prim.root) then
        prim.rot = values[1]
    elseif flag == PRIM_ROTATION then
        error("PRIM_ROTATION does not turn a child prim as asked in-world: write PRIM_ROT_LOCAL, relative to the root", 0)
    else
        prim.params[flag] = values
    end
end

-- Applies a list of rules to prims. `where` starts the messages: the machine puts the name of an ll
-- function before its errors by itself. `script` is who is told about a missing texture.
local function apply(where, script, object, own, prims, rules)
    local index, count = 1, 0
    while index <= #rules do
        count += 1
        local flag = rules[index]
        local rule = if type(flag) == "number" then WRITTEN[flag] else nil
        if not rule then
            error(`{where}rule {count} starts with {world.describe(flag)}, which is not a PRIM_ parameter`, 0)
        end
        local at = `{where}rule {count}, {rule.name},`
        local values
        values, index = take(at, rules, index + 1, rule)
        if rule.kinds then
            local kind = rule.kinds[values[1]]
            if not kind then
                error(`{at} does not know the kind {world.describe(values[1])}`, 0)
            end
            local more
            more, index = take(`{where}rule {count}, {kind.name},`, rules, index, kind)
            table.move(more, 1, #more, 2, values)
        end
        if flag == PRIM_LINK_TARGET then
            prims = targets(object, own, values[1])
        else
            for _, prim in prims do
                write(script, prim, flag, rule, values)
            end
        end
    end
end

-- --- reading ---------------------------------------------------------------------------------------------

-- Hands each face a number stands for to a function.
local function eachFace(where, prim, number, action)
    if number == ALL_SIDES then
        for index = 0, prim.sides - 1 do
            action(prim.faces[index], index)
        end
    elseif number >= 0 and number < prim.sides and prim.faces[number] then
        action(prim.faces[number], number)
    else
        error(`{where}there is no face {number}; the prim has {prim.sides}, counted from 0`, 0)
    end
end

local function unknown(where, prim, name, number)
    local of = if prim.root then `prim {prim.link}` else "the prim"
    local values = if number then `{name}, {number}, ...` else `{name}, ...`
    error(`{where}nobody can say what {name} is for {of} before something sets it. A test does so with test.prim({prim.link or 1}):set(\{ {values} \})`, 0)
end

local function readFace(where, prim, flag, name, number, out)
    eachFace(where, prim, number, function(source, index)
        if FACE_FIELDS[flag] then
            for _, field in FACE_FIELDS[flag] do
                table.insert(out, if field == "texture" then textureName(rootOf(prim), source.texture) else source[field])
            end
            return
        end
        for _, value in source.params[flag] or unknown(where, prim, name, index) do
            table.insert(out, value)
        end
    end)
end

local function read(where, prim, flag, name, out)
    local object = rootOf(prim)
    local pos, rot = place(prim)
    if PRIM_FIELDS[flag] then
        for _, field in PRIM_FIELDS[flag] do
            table.insert(out, prim[field])
        end
    elseif OBJECT_FIELDS[flag] then
        table.insert(out, object[OBJECT_FIELDS[flag]] == true)
    elseif flag == PRIM_POSITION then
        table.insert(out, pos)
    elseif flag == PRIM_POS_LOCAL then
        table.insert(out, prim.pos)
    elseif flag == PRIM_ROTATION then
        table.insert(out, rot)
    elseif flag == PRIM_ROT_LOCAL then
        table.insert(out, prim.rot)
    else
        for _, value in prim.params[flag] or unknown(where, prim, name) do
            table.insert(out, value)
        end
    end
end

-- What a list of flags gives for prims, one after the other.
local function collect(where, object, own, prims, wantedFlags)
    local out, index, count = {}, 1, 0
    while index <= #wantedFlags do
        count += 1
        local flag = wantedFlags[index]
        local rule = if flag == PRIM_LINK_TARGET then WRITTEN[flag] elseif type(flag) == "number" then READ[flag] else nil
        if not rule then
            error(`{where}parameter {count} is {world.describe(flag)}, which is not a PRIM_ parameter that can be read`, 0)
        end
        index += 1
        local argument = nil
        if rule.values[1].access == "arg" then -- a face, or a link
            argument = wantedFlags[index]
            index += 1
            if type(argument) ~= "number" then
                error(`{where}parameter {count}, {rule.name}, lacks its {if flag == PRIM_LINK_TARGET then "link" else rule.values[1].name}`, 0)
            end
        end
        if flag == PRIM_LINK_TARGET then
            prims = targets(object, own, argument)
        else
            for _, prim in prims do
                if argument then
                    readFace(where, prim, flag, rule.name, argument, out)
                else
                    read(where, prim, flag, rule.name, out)
                end
            end
        end
    end
    return out
end

-- One field of the faces a number stands for, for the functions that answer a single value.
local function faceValue(where, prim, number, field, mean)
    local values = {}
    eachFace(where, prim, number, function(source)
        table.insert(values, source[field])
    end)
    if mean then
        local sum = values[1]
        for index = 2, #values do
            sum += values[index]
        end
        return if #values == 1 then sum else sum / #values
    end
    for _, value in values do
        if not same(value, values[1]) then
            error(`{where}the faces do not all have the same {field}, and what ALL_SIDES gives then is not documented: ask for one face`, 0)
        end
    end
    return values[1]
end

-- --- for a test ------------------------------------------------------------------------------------

-- Writes parameters as ll.SetLinkPrimitiveParamsFast does: test.prim(2):set({ PRIM_GLOW, 0, 0.5 }).
function Prim:set(rules)
    apply("prim:set: ", nil, rootOf(self), self.link or 1, { self }, rules)
    return self
end

-- Reads parameters as ll.GetLinkPrimitiveParams does: test.prim(2):get({ PRIM_GLOW, 0 }).
function Prim:get(params)
    return collect("prim:get: ", rootOf(self), self.link or 1, { self }, params)
end

world.Prim = Prim

-- --- the functions --------------------------------------------------------------------------------------

local function of(field)
    return function(script)
        return primOf(script)[field]
    end
end

-- A function that writes one parameter, as the list would: `build` gives the flag and its values.
local function writes(name, build)
    functions[name] = function(script, ...)
        apply("", script, script.object, script.link, { primOf(script) }, build(...))
    end
end

local function writesLink(name, build)
    functions[name] = function(script, link, ...)
        apply("", script, script.object, script.link, linked(script, link), build(...))
    end
end

for _, name in { "SetLinkPrimitiveParams", "SetLinkPrimitiveParamsFast" } do
    writesLink(name, function(rules) return rules end)
end
writes("SetPrimitiveParams", function(rules) return rules end)

function functions.GetLinkPrimitiveParams(script, link, params)
    if link < 0 and link ~= LINK_THIS then
        error("what it gives for several prims at once is not documented: ask for one link", 0)
    end
    return collect("", script.object, script.link, linked(script, link), params)
end

function functions.GetPrimitiveParams(script, params)
    return collect("", script.object, script.link, { primOf(script) }, params)
end

-- One field of a face, the others left as they are.
local function writesFace(name, field, value)
    local function change(script, prims, ...)
        local new, number = value(script, ...)
        if new ~= nil then
            for _, prim in prims do
                setFace(prim, number, function(target)
                    target[field] = if ROUNDED[field] then ROUNDED[field](new) else new
                end)
            end
        end
    end
    functions[`Set{name}`] = function(script, ...) change(script, { primOf(script) }, ...) end
    functions[`SetLink{name}`] = function(script, link, ...) change(script, linked(script, link), ...) end
end

writesFace("Color", "color", function(_, color, number) return color, number end)
writesFace("Alpha", "alpha", function(_, alpha, number) return alpha, number end)
writesFace("Texture", "texture", function(script, name, number) return texture(script, script.object, name), number end)

function functions.ScaleTexture(script, u, v, number)
    setFace(primOf(script), number, function(target) target.repeats = vector(u, v, 0) end)
end
function functions.OffsetTexture(script, u, v, number)
    setFace(primOf(script), number, function(target) target.offsets = vector(u, v, 0) end)
end
function functions.RotateTexture(script, angle, number)
    setFace(primOf(script), number, function(target) target.rotation = angle end)
end

-- "When face is ALL_SIDES, the returned color is the average of each channel across all faces"
function functions.GetColor(script, number) return faceValue("", primOf(script), number, "color", true) end
function functions.GetAlpha(script, number) return faceValue("", primOf(script), number, "alpha", true) end
function functions.GetTexture(script, number)
    return textureName(script.object, faceValue("", primOf(script), number, "texture"))
end
function functions.GetTextureScale(script, number) return faceValue("", primOf(script), number, "repeats") end
function functions.GetTextureOffset(script, number) return faceValue("", primOf(script), number, "offsets") end
function functions.GetTextureRot(script, number) return faceValue("", primOf(script), number, "rotation") end

writes("SetRenderMaterial", function(material, number) return { PRIM_RENDER_MATERIAL, number, material } end)
writesLink("SetLinkRenderMaterial", function(material, number) return { PRIM_RENDER_MATERIAL, number, material } end)
writes("SetText", function(text, color, alpha) return { PRIM_TEXT, text, color, alpha } end)
writes("SetClickAction", function(action) return { PRIM_CLICK_ACTION, action } end)
writes("SetScale", function(size) return { PRIM_SIZE, size } end)
writes("SetObjectName", function(name) return { PRIM_NAME, name } end)
writes("SetObjectDesc", function(desc) return { PRIM_DESC, desc } end)
writes("TargetOmega", function(axis, rate, gain) return { PRIM_OMEGA, axis, rate, gain } end)

-- "Clears the sit target if offset is ZERO_VECTOR"
local function sitTarget(offset, rot)
    return { PRIM_SIT_TARGET, offset ~= ZERO_VECTOR, offset, rot }
end
writes("SitTarget", sitTarget)
writesLink("LinkSitTarget", sitTarget)

-- where a prim is: a child moves and turns from the root
writes("SetPos", function(pos) return { PRIM_POSITION, pos } end)
writes("SetRot", function(rot) return { PRIM_ROT_LOCAL, rot } end)
writes("SetLocalRot", function(rot) return { PRIM_ROT_LOCAL, rot } end)
function functions.SetRegionPos(script, pos)
    script.object.pos = pos -- "Tries to move the entire object"
    return true
end
function functions.GetPos(script) return (place(primOf(script))) end
function functions.GetRot(script) return (select(2, place(primOf(script)))) end
functions.GetLocalPos = of("pos")
functions.GetLocalRot = of("rot")
function functions.GetRootPosition(script) return script.object.pos end
function functions.GetRootRotation(script) return script.object.rot end

functions.GetKey = of("key")
functions.GetObjectName = of("name")
functions.GetObjectDesc = of("desc")
functions.GetScale = of("scale")
functions.GetNumberOfSides = of("sides")

local function linkValue(name, field, none)
    functions[name] = function(script, link)
        local prim = linked(script, link)[1]
        return if prim then prim[field] else none
    end
end
linkValue("GetLinkNumberOfSides", "sides", 0)
linkValue("GetLinkName", "name", NULL_KEY) -- "If link is out of bounds, NULL_KEY is returned"
linkValue("GetLinkKey", "key", NULL_KEY)

-- "Status is an object attribute; all prims in an object share the same status." The defaults are
-- the ones the definitions give in the text of each flag.
local STATUS = {
    [STATUS_PHYSICS] = "physics", [STATUS_PHANTOM] = "phantom", [STATUS_ROTATE_X] = "rotate_x", [STATUS_ROTATE_Y] = "rotate_y",
    [STATUS_ROTATE_Z] = "rotate_z", [STATUS_BLOCK_GRAB] = "block_grab", [STATUS_BLOCK_GRAB_OBJECT] = "block_grab_object",
    [STATUS_SANDBOX] = "sandbox", [STATUS_DIE_AT_EDGE] = "die_at_edge", [STATUS_DIE_AT_NO_ENTRY] = "die_at_no_entry",
    [STATUS_RETURN_AT_EDGE] = "return_at_edge", [STATUS_DIE_ON_NO_REZZER] = "die_on_no_rezzer",
}
local ON = { rotate_x = true, rotate_y = true, rotate_z = true, die_at_edge = true }

function functions.SetStatus(script, mask, on)
    for flag, field in STATUS do
        if bit32.btest(mask, flag) then
            if field == "physics" then
                setPhysics(script.object, truth(on))
            else
                script.object[field] = truth(on)
            end
        end
    end
end

function functions.GetStatus(script, flag)
    local field = STATUS[flag]
    if not field then
        return false
    end
    local value = script.object[field]
    return if value == nil then ON[field] == true else value
end
