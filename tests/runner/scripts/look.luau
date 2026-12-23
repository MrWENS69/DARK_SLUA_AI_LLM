-- Changes what prims look like, and reads it back.
local act = {}
local RED, HALF = vector(1, 0, 0), 128 / 255

local function near(a, b)
    return math.abs(a - b) < 0.0001
end

-- the values of a list, on one line
local function show(list: { any })
    local parts = {}
    for index, value in list do
        parts[index] = if type(value) == "number" then string.format("%.4g", value) else tostring(value)
    end
    return table.concat(parts, " ")
end

local function failure(action, ...)
    local ok, message = pcall(action, ...)
    return if ok then "no error" else tostring(message)
end

function act.same_state()
    ll.SetColor(RED, 2)
    ll.SetAlpha(0.5, 2)
    print(ll.GetLinkPrimitiveParams(LINK_THIS, { PRIM_COLOR, 2 })[1], near(ll.GetLinkPrimitiveParams(LINK_THIS, { PRIM_COLOR, 2 })[2], HALF))
    ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_COLOR, 0, vector(0, 1, 0), 0.25, PRIM_GLOW, 0, 7, PRIM_FULLBRIGHT, 0, true })
    print(ll.GetColor(0), near(ll.GetAlpha(0), 64 / 255), show(ll.GetPrimitiveParams({ PRIM_GLOW, 0, PRIM_FULLBRIGHT, 0, PRIM_FULLBRIGHT, 1 })))
end
function act.all_sides()
    ll.SetColor(ZERO_VECTOR, ALL_SIDES)
    ll.SetColor(vector(1, 1, 0), 0)
    ll.SetColor(vector(1, 0, 0), 1)
    print(vector.magnitude(ll.GetColor(ALL_SIDES) - vector(2 / 6, 1 / 6, 0)) < 0.0001, #ll.GetPrimitiveParams({ PRIM_COLOR, ALL_SIDES }))
    print(ll.GetTextureScale(ALL_SIDES))
    ll.ScaleTexture(2, 3, 4)
    ll.OffsetTexture(0.5, 0.25, 4)
    ll.RotateTexture(1.5, 4)
    print(ll.GetTextureScale(4), ll.GetTextureOffset(4), ll.GetTextureRot(4), ll.GetTextureScale(3))
    print(failure(ll.GetTextureScale, ALL_SIDES))
end
function act.texture()
    ll.SetTexture("bark", 1)
    print(ll.GetTexture(1), show(ll.GetPrimitiveParams({ PRIM_TEXTURE, 1 })))
    ll.SetTexture("nowhere", 1)
    print(ll.GetTexture(1), ll.GetTexture(0) == tostring(TEXTURE_DEFAULT))
end
function act.linkset()
    ll.SetLinkColor(LINK_ALL_CHILDREN, RED, ALL_SIDES)
    ll.SetLinkAlpha(LINK_ALL_OTHERS, 0, 0)
    ll.SetLinkPrimitiveParamsFast(2, {
        PRIM_NAME, "lid", PRIM_SIZE, vector(100, 1, 0), PRIM_LINK_TARGET, 3, PRIM_TEXT, "three", RED, 1, PRIM_LINK_TARGET, LINK_SET, PRIM_DESC, "all",
    })
    print(ll.GetLinkName(1), ll.GetLinkName(2), ll.GetLinkName(3), ll.GetLinkName(4), ll.GetLinkNumberOfSides(3))
    print(#ll.GetLinkPrimitiveParams(9, { PRIM_NAME }), #ll.GetLinkPrimitiveParams(0, { PRIM_NAME }), show(ll.GetLinkPrimitiveParams(2, { PRIM_SIZE, PRIM_LINK_TARGET, 3, PRIM_TEXT, PRIM_DESC })))
end
function act.place()
    ll.SetRot(ll.Euler2Rot(vector(0, 0, PI_BY_TWO)))
    ll.SetLinkPrimitiveParamsFast(2, { PRIM_POS_LOCAL, vector(1, 0, 0) })
    local at = ll.GetLinkPrimitiveParams(2, { PRIM_POSITION, PRIM_POS_LOCAL, PRIM_ROT_LOCAL, PRIM_ROTATION })
    print(vector.magnitude(at[1] - ll.GetPos() - vector(0, 1, 0)) < 0.001, at[2], at[3] == ZERO_ROTATION, ll.AngleBetween(at[4], ll.GetRot()) < 0.001)
    print(failure(ll.SetLinkPrimitiveParamsFast, 2, { PRIM_ROTATION, ZERO_ROTATION }))
end
function act.child()
    print(ll.GetObjectName(), ll.GetKey() == ll.GetLinkKey(2), ll.GetKey() == ll.GetLinkKey(1), ll.GetLocalPos(), ll.GetPos() - ll.GetRootPosition())
    ll.SetPos(vector(0, 0, 2))
    print(ll.GetLocalPos(), ll.GetPos() - ll.GetRootPosition())
    print(show(ll.GetObjectDetails(ll.GetKey(), { OBJECT_NAME, OBJECT_LINK_NUMBER, OBJECT_PHANTOM })))
    ll.Say(5, "from the child")
end
function act.object()
    ll.SetStatus(bit32.bor(STATUS_PHANTOM, STATUS_BLOCK_GRAB), true)
    print(ll.GetStatus(STATUS_PHANTOM), ll.GetStatus(STATUS_PHYSICS), ll.GetStatus(STATUS_ROTATE_X), show(ll.GetPrimitiveParams({ PRIM_PHANTOM, PRIM_PHYSICS })))
    print(llcompat.GetStatus(STATUS_PHANTOM), show(llcompat.GetPrimitiveParams({ PRIM_PHANTOM, PRIM_PHYSICS })))
    ll.SetPrimitiveParams({ PRIM_PHYSICS, true })
    ll.SetScale(vector(9, 9, 9))
    print(ll.GetScale())
end
function act.others()
    ll.SetClickAction(CLICK_ACTION_SIT)
    ll.TargetOmega(vector(0, 0, 1), 2, 0.5)
    ll.LinkSitTarget(LINK_THIS, vector(0, 0, 1), ZERO_ROTATION)
    print(show(ll.GetPrimitiveParams({ PRIM_CLICK_ACTION, PRIM_OMEGA, PRIM_SIT_TARGET })))
    ll.SetPrimitiveParams({ PRIM_TYPE, PRIM_TYPE_SPHERE, PRIM_HOLE_DEFAULT, vector(0, 1, 0), 9, ZERO_VECTOR, vector(0, 1, 0), PRIM_MATERIAL, PRIM_MATERIAL_GLASS })
    print(#ll.GetPrimitiveParams({ PRIM_TYPE }), near(ll.GetPrimitiveParams({ PRIM_TYPE })[4], 0.95), ll.GetPrimitiveParams({ PRIM_MATERIAL })[1] == PRIM_MATERIAL_GLASS)
end
function act.setter()
    llprim.ParamSetter.new():color(1, RED, 1):fullbright(1, true):gltfBaseColor(1, "", "", "", "", RED, "", "", "", ""):apply()
    print(ll.GetColor(1), show(ll.GetPrimitiveParams({ PRIM_FULLBRIGHT, 1, PRIM_GLTF_BASE_COLOR, 1 })))
    ll.SetRenderMaterial(NULL_KEY, 1)
    print(failure(ll.GetPrimitiveParams, { PRIM_GLTF_BASE_COLOR, 1 }))
end
function act.wrong()
    for _, rules in {
        { PRIM_COLOR, RED, 1 }, { PRIM_COLOR, 0, RED }, { PRIM_GLOW, 0, 0.5, 0.5 }, { PRIM_FULLBRIGHT, ALL_SIDES, "yes" }, { PRIM_TYPE, 99 }, { PRIM_NAME, 42 },
    } :: { { any } } do
        print(failure(ll.SetPrimitiveParams, rules))
    end
    print(failure(ll.GetPrimitiveParams, { PRIM_POINT_LIGHT }))
    print(failure(ll.GetPrimitiveParams, { PRIM_COLOR }))
    print(failure(ll.GetPrimitiveParams, { PRIM_COLOR, 6 }))
    print(failure(ll.GetPrimitiveParams, { PRIM_PROJECTOR }))
    print(failure(ll.GetLinkPrimitiveParams, LINK_SET, { PRIM_NAME }))
    ll.SetColor(RED, 6) -- a face that is not there: nothing happens
end
function act.dimmed()
    ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_POINT_LIGHT, not ll.GetPrimitiveParams({ PRIM_POINT_LIGHT })[1], RED, 1, 10, 0.75 })
end

LLEvents:on("link_message", function(_, _, what)
    act[what]()
end)
