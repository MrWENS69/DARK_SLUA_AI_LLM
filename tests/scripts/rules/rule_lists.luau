-- W4008: the lists of flags and values, read with Linden Lab's definitions.
local RED = vector(1, 0, 0)

-- a value is missing
ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_COLOR, ALL_SIDES, RED }) -- $[W4008]
ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_GLOW, ALL_SIDES, PRIM_FULLBRIGHT, ALL_SIDES, true }) -- $[W4008]
ll.SetLinkPrimitiveParamsFast(LINK_THIS, {
    PRIM_SIZE, vector(1, 1, 1),
    PRIM_NAME, -- the list ends after it $[W4008]
})
ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_TYPE, PRIM_TYPE_SPHERE, PRIM_HOLE_DEFAULT }) -- $[W4008]
ll.ParticleSystem({ PSYS_PART_START_COLOR, PSYS_PART_END_COLOR, RED }) -- $[W4008]

-- a value of another type
ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_COLOR, RED, 1 }) -- $[W4008]
ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_TEXTURE, 0, TEXTURE_BLANK, 1, 1, 0 }) -- $[W4008]
ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_ROT_LOCAL, RED }) -- $[W4008]
ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_FULLBRIGHT, ALL_SIDES, "yes" }) -- $[W4008]
ll.SetCameraParams({ CAMERA_ACTIVE, true, CAMERA_FOCUS, 3 }) -- $[W4008]

ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_COLOR, ALL_SIDES, 1, RED }) -- $[W4008]

-- a value too many, a flag of another function
ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_SIZE, RED, RED, PRIM_NAME, "a" }) -- $[W4008]
ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_NAME, "a", OBJECT_DESC, "b" }) -- $[W4008]
print(ll.GetObjectDetails(ll.GetOwner(), { OBJECT_NAME, PRIM_DESC })) -- $[W4008]

-- what is read: a face or a link is given, the other values are not
print(ll.GetLinkPrimitiveParams(LINK_THIS, { PRIM_COLOR })) -- $[W4008]
print(ll.GetLinkPrimitiveParams(LINK_THIS, { PRIM_COLOR, PRIM_SIZE })) -- $[W4008]

-- right, or not known from here: nothing to say
local face, texture, rest = 2, "bark", { PRIM_NAME }
local function values(): (vector, number)
    return RED, 1
end
local changing = RED
changing = 3 :: any
ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_COLOR, changing, RED, 1 })
local function pass(...: any)
    ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_COLOR, face, ... })
end
pass(RED, 1)
ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_COLOR, face, values() })
ll.SetLinkPrimitiveParamsFast(LINK_THIS, rest)
ll.SetLinkPrimitiveParamsFast(LINK_THIS, {
    PRIM_COLOR, face, RED, 1,
    PRIM_TEXTURE, ALL_SIDES, texture, vector(1, 1, 0), ZERO_VECTOR, 0,
    PRIM_TEXTURE, 1, TEXTURE_BLANK, vector(1, 1, 0), ZERO_VECTOR, PI,
    PRIM_LINK_TARGET, 2, PRIM_TEXT, "", RED, 1.0,
    PRIM_TYPE, PRIM_TYPE_BOX, PRIM_HOLE_DEFAULT, vector(0, 1, 0), 0, ZERO_VECTOR, vector(1, 1, 0), ZERO_VECTOR,
    PRIM_PHANTOM, 1, PRIM_FULLBRIGHT, 0, 0, PRIM_NAME, 42,
    PRIM_GLTF_BASE_COLOR, ALL_SIDES, "", "", "", "", RED, "", "", "", "",
    PRIM_ROT_LOCAL, ZERO_ROTATION, PRIM_OMEGA, RED, 1, 1,
    PRIM_RENDER_MATERIAL, 0, ll.GetInventoryKey("steel"),
})
print(ll.GetLinkPrimitiveParams(1, { PRIM_COLOR, 0, PRIM_LINK_TARGET, 2, PRIM_NAME, PRIM_TEXTURE, face, PRIM_POSITION, PRIM_TYPE }))
print(ll.GetObjectDetails(ll.GetOwner(), { OBJECT_NAME, OBJECT_POS, OBJECT_UNKNOWN_DETAIL }))
ll.HTTPRequest("https://example.com", { HTTP_METHOD, "GET", HTTP_CUSTOM_HEADER, "a", "b", "c", "d" }, "")
ll.HTTPRequest("https://example.com", { method = "GET" }, "")
ll.SetPayPrice(PAY_HIDE, { 10, 20, 50, PAY_HIDE })
ll.ParcelMediaCommandList({ PARCEL_MEDIA_COMMAND_URL, "https://example.com", PARCEL_MEDIA_COMMAND_PLAY })
ll.ParticleSystem({})
ll.ParticleSystem({
    PSYS_PART_FLAGS, bit32.bor(PSYS_PART_INTERP_COLOR_MASK, PSYS_PART_EMISSIVE_MASK),
    PSYS_SRC_TARGET_KEY, ll.GetOwner(), PSYS_SRC_TEXTURE, "", PSYS_SRC_PATTERN, PSYS_SRC_PATTERN_DROP,
})

function LLEvents.http_response() end
