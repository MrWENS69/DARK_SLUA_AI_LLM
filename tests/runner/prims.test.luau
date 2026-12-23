-- What prims look like and where they are (runner/prims.luau).

local RED = vector(1, 0, 0)
local HALF = 128 / 255 -- 0.5 on 8 bits

local function ask(what, options)
    local script = test.load("scripts/look.luau", options)
    script:post("link_message", 0, 0, what, "")
    return script.printed, script
end

test.case("one state, whichever function writes or reads it", function()
    test.equal(ask("same_state"), { "<1, 0, 0>\ttrue", "<0, 1, 0>\ttrue\t1 true false" })
    local faces = test.prim().faces
    test.equal({ faces[0].color, faces[0].glow, faces[0].fullbright }, { vector(0, 1, 0), 1, true })
    test.equal({ faces[2].color, faces[2].alpha }, { RED, HALF }, "a color, an alpha and a glow are kept on 8 bits")
    test.equal(faces[5].color, vector(1, 1, 1), "nobody touched this one")
end)

test.case("ALL_SIDES: the mean of a color, one value for the rest when the faces agree", function()
    test.equal(ask("all_sides"), {
        "true\t12", "<1, 1, 0>", "<2, 3, 0>\t<0.5, 0.25, 0>\t1.5\t<1, 1, 0>",
        "ll.GetTextureScale: the faces do not all have the same repeats, and what ALL_SIDES gives then is not documented: ask for one face",
    })
end)

test.case("a texture is an item of the inventory or a key", function()
    test.item("bark", INVENTORY_TEXTURE)
    local printed, script = ask("texture")
    test.equal(printed, { "bark\tbark <1, 1, 0> <0, 0, 0> 0", "bark\ttrue" })
    test.equal(script:chat()[1].text, 'there is no texture "nowhere" in the inventory')
end)

test.case("each prim of a linkset has its own look", function()
    local object = test.object({ name = "Box", prims = 3 })
    test.equal(ask("linkset", { object = object }), { `Box\tlid\tObject\t{NULL_KEY}\t6`, "0\t0\t<64, 1, 0.01> three <1, 0, 0> 1 all" })
    test.equal(test.prim(2, object).faces[3].color, RED)
    test.equal(test.prim(1, object).faces[3].color, vector(1, 1, 1))
    test.equal({ test.prim(3, object).faces[0].alpha, test.prim(3, object).faces[1].alpha }, { 0, 1 })
    test.equal({ object.desc, test.prim(3, object).desc }, { "all", "all" }, "LINK_SET is the root and every child")
end)

test.case("a child prim is placed and turned from the root", function()
    local object = test.object({ prims = 2 })
    test.equal(ask("place", { object = object }), {
        "true\t<1, 0, 0>\ttrue\ttrue",
        "ll.SetLinkPrimitiveParamsFast: PRIM_ROTATION does not turn a child prim as asked in-world: write PRIM_ROT_LOCAL, relative to the root",
    })
    local lid = test.prim(2, object)
    lid.name, lid.pos = "lid", vector(0, 0, 1)
    object.rot = ZERO_ROTATION
    local printed, script = ask("child", { object = object, link = 2 })
    test.equal(printed, { "lid\ttrue\tfalse\t<0, 0, 1>\t<0, 0, 1>", "<0, 0, 2>\t<0, 0, 2>", "lid 2 false" })
    script:expect_said("from the child")
    test.equal(lid.pos, vector(0, 0, 2))
    test.equal(object.pos, vector(128, 128, 25), "the root did not move")
end)

test.case("phantom, physics and the other statuses belong to the whole object", function()
    test.equal(ask("object"), { "true\tfalse\ttrue\ttrue false", "1\t1 0", "<0.5, 0.5, 0.5>" }, "a physical prim keeps its size")
    test.equal({ test.object().phantom, test.object().physics }, { true, true })
end)

test.case("click action, spin, sit target, shape and material", function()
    test.equal(ask("others"), { `{CLICK_ACTION_SIT} <0, 0, 1> 2 0.5 true <0, 0, 1> <0, 0, 0, 1>`, "6\ttrue\ttrue" })
end)

test.case("llprim.ParamSetter writes the same state", function()
    test.equal(ask("setter"), {
        "<1, 0, 0>\ttrue     <1, 0, 0>    ",
        "ll.GetPrimitiveParams: nobody can say what PRIM_GLTF_BASE_COLOR is for the prim before something sets it. "
            .. "A test does so with test.prim(1):set({ PRIM_GLTF_BASE_COLOR, 1, ... })",
    }, "a new material clears what was changed on the one before")
end)

test.case("a list that is not right fails with the number of the rule", function()
    test.equal(ask("wrong"), {
        "ll.SetPrimitiveParams: rule 1, PRIM_COLOR, wants a number for face, not <1, 0, 0>",
        "ll.SetPrimitiveParams: rule 1, PRIM_COLOR, lacks its alpha, a number",
        "ll.SetPrimitiveParams: rule 2 starts with 0.5, which is not a PRIM_ parameter",
        'll.SetPrimitiveParams: rule 1, PRIM_FULLBRIGHT, wants true or false for enabled, not "yes"',
        "ll.SetPrimitiveParams: rule 1, PRIM_TYPE, does not know the kind 99",
        "ll.SetPrimitiveParams: rule 1, PRIM_NAME, wants a string for value, not 42",
        "ll.GetPrimitiveParams: nobody can say what PRIM_POINT_LIGHT is for the prim before something sets it. "
            .. "A test does so with test.prim(1):set({ PRIM_POINT_LIGHT, ... })",
        "ll.GetPrimitiveParams: parameter 1, PRIM_COLOR, lacks its face",
        "ll.GetPrimitiveParams: there is no face 6; the prim has 6, counted from 0",
        `ll.GetPrimitiveParams: parameter 1 is {PRIM_PROJECTOR}, which is not a PRIM_ parameter that can be read`,
        "ll.GetLinkPrimitiveParams: what it gives for several prims at once is not documented: ask for one link",
    })
end)

test.case("a prim that is not there is an error, not a new one", function()
    test.fails(function() test.prim(2) end, "there is no prim 2: the object has 1")
    test.object().prims = 2
    test.equal(test.prim(2).name, "Object")
end)

test.case("a test gives a prim its look, and reads it", function()
    test.prim():set({ PRIM_POINT_LIGHT, true, vector(1, 1, 1), 1, 10, 0.75 })
    ask("dimmed")
    test.equal(test.prim():get({ PRIM_POINT_LIGHT }), { false, RED, 1, 10, 0.75 })
    test.object().sides = 8
    test.prim():set({ PRIM_GLOW, 7, 0 })
    test.equal(#test.prim():get({ PRIM_GLOW, ALL_SIDES }), 8)
    test.fails(function() test.prim():set({ PRIM_TEXTURE, 0, "nowhere", vector(1, 1, 0), ZERO_VECTOR, 0 }) end, 'there is no texture "nowhere" in the inventory')
    test.fails(function() test.prim():get({ PRIM_SLICE }) end, "nobody can say what PRIM_SLICE is")
end)
