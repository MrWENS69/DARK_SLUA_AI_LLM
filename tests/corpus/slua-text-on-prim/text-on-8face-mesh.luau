--[[
  text-on-8-face-mesh.luau

  Copyright & Licensing
  LiamHoffen hereby releases his contributions to this code under the MIT license (SLua language conversion).
  Original LSL documentation available at https://wiki.secondlife.com/wiki/XyzzyText

  v1.0 - 2025-11-18 -  SLua language conversion of XyzzyText - 16 Character Mesh Plane created by LiamHoffen
]]

local CONSTANTS = {
    --[[ Constants commented out were in the original LSL, but not supported in this SLua version ]]
    DISPLAY_STRING      = { val = 204000, use = "Set the text for display on one of the lines" },
    -- DISPLAY_EXTENDED    = 204001, 
    -- REMAP_INDICES       = 204002, 
    -- RESET_INDICES       = 204003, 
    -- SET_FADE_OPTIONS    = 204004, 
    -- SET_FONT_TEXTURE    = 204005, 
    SET_LINE_COLOR      = { val = 204006, use = "Set color for a single line" },
    SET_COLOR           = { val = 204007, use = "Set a single color for all lines at one time" },
    RESCAN_LINKSET      = { val = 204008, use = "Find new linked prim ordering for all lines" },

    --internal API
    -- REGISTER_SLAVE      = 205000,
    -- SLAVE_RECOGNIZED    = 205001,
    -- SLAVE_DISPLAY       = 205003,
    -- SLAVE_DISPLAY_EXTENDED = 205004,
    -- SLAVE_RESET         = 205005,

    LINKSET_RESET_DONE = { val = 206000, use = "This response is transmitted after completion of RESCAN_LINKSET" },
}
table.freeze(CONSTANTS)

local CharManip = {
    -- All displayable characters.  Default to ASCII order. 
    txCharOrdering,

    -- This is an extended character escape sequence.
    ESCAPE_SEQUENCE = "\\e",
 
    -- This is used to get an index for the extended character.
    EXTENDED_INDEX  = "123456789abcdef",
 
    -- This is a list of textures for all 2-character combinations. 
    CHARACTER_GRID  = {
        "00e9f9f7-0669-181c-c192-7f8e67678c8d", 
        "347a5cb6-0031-7ec0-2fcf-f298eebf3c0e", 
        "4e7e689e-37f1-9eca-8596-a958bbd23963", 
        "19ea9c21-67ba-8f6f-99db-573b1b877eb1", 
        "dde7b412-cda1-652f-6fc2-73f4641f96e1", 
        "af6fa3bb-3a6c-9c4f-4bf5-d1c126c830da", 
        "a201d3a2-364b-43b6-8686-5881c0f82a94", 
        "b674dec8-fead-99e5-c28d-2db8e4c51540", 
        "366e05f3-be6b-e5cf-c33b-731dff649caa", 
        "75c4925c-0427-dc0c-c71c-e28674ff4d27", 
        "dcbe166b-6a97-efb2-fc8e-e5bc6a8b1be6", 
        "0dca2feb-fc66-a762-db85-89026a4ecd68", 
        "a0fca76f-503a-946b-9336-0a918e886f7a", 
        "67fb375d-89a1-5a4f-8c7a-0cd1c066ffc4", 
        "300470b2-da34-5470-074c-1b8464ca050c", 
        "d1f8e91c-ce2b-d85e-2120-930d3b630946", 
        "2a190e44-7b29-dadb-0bff-c31adaf5a170", 
        "75d55e71-f6f8-9835-e746-a45f189f30a1", 
        "300fac33-2b30-3da3-26bc-e2d70428ec19", 
        "0747c776-011a-53ce-13ee-8b5bb9e87c1e", 
        "85a855c3-a94f-01ca-33e0-7dde92e727e2", 
        "cbc1dab2-2d61-2986-1949-7a5235c954e1", 
        "f7aef047-f266-9596-16df-641010edd8e1", 
        "4c34ebf7-e5e1-2e1a-579f-e224d9d5e71b", 
        "4a69e98c-26a5-ad05-e92e-b5b906ad9ef9", 
        "462a9226-2a97-91ac-2d89-57ab33334b78", 
        "20b24b3a-8c57-82ee-c6ed-555003f5dbcd", 
        "9b481daa-9ea8-a9fa-1ee4-ab9a0d38e217", 
        "c231dbdc-c842-15b0-7aa6-6da14745cfdc", 
        "c97e3cbb-c9a3-45df-a0ae-955c1f4bf9cf", 
        "f1e7d030-ff80-a242-cb69-f6951d4eae3b", 
        "ed32d6c4-d733-c0f1-f242-6df1d222220d", 
        "88f96a30-dccf-9b20-31ef-da0dfeb23c72", 
        "252f2595-58b8-4bcc-6515-fa274d0cfb65", 
        "f2838c4f-de80-cced-dff8-195dfdf36b2c", 
        "cc2594fe-add2-a3df-cdb3-a61711badf53", 
        "e0ce2972-da00-955c-129e-3289b3676776", 
        "3e0d336d-321f-ddfa-5c1b-e26131766f6a", 
        "d43b1dc4-6b51-76a7-8b90-38865b82bf06", 
        "06d16cbb-1868-fd1d-5c93-eae42164a37d", 
        "dd5d98cf-273e-3fd0-f030-48be58ee3a0b", 
        "0e47c89e-de4a-6233-a2da-cb852aad1b00", 
        "fb9c4a55-0e13-495b-25c4-f0b459dc06de", 
        "e3ce8def-312c-735b-0e48-018b6799c883", 
        "2f713216-4e71-d123-03ed-9c8554710c6b", 
        "4a417d8a-1f4f-404b-9783-6672f8527911", 
        "ca5e21ec-5b20-5909-4c31-3f90d7316b33", 
        "06a4fcc3-e1c4-296d-8817-01f88fbd7367", 
        "130ac084-6f3c-95de-b5b6-d25c80703474", 
        "59d540a0-ae9d-3606-5ae0-4f2842b64cfa", 
        "8612ae9a-f53c-5bf4-2899-8174d7abc4fd", 
        "12467401-e979-2c49-34e0-6ac761542797", 
        "d53c3eaa-0404-3860-0675-3e375596c3e3", 
        "9f5b26bd-81d3-b25e-62fe-5b671d1e3e79", 
        "f57f0b64-a050-d617-ee00-c8e9e3adc9cb", 
        "beff166a-f5f3-f05e-e020-98f2b00e27ed", 
        "02278a65-94ba-6d5e-0d2b-93f2e4f4bf70", 
        "a707197d-449e-5b58-846c-0c850c61f9d6", 
        "021d4b1a-9503-a44f-ee2b-976eb5d80e68", 
        "0ae2ffae-7265-524d-cb76-c2b691992706",
        "f6e41cf2-1104-bd0b-0190-dffad1bac813", 
        "2b4bb15e-956d-56ae-69f5-d26a20de0ce7", 
        "f816da2c-51f1-612a-2029-a542db7db882", 
        "345fea05-c7be-465c-409f-9dcb3bd2aa07", 
        "b3017e02-c063-5185-acd5-1ef5f9d79b89", 
        "4dcff365-1971-3c2b-d73c-77e1dc54242a",
    },
} 

table.freeze(CharManip.CHARACTER_GRID)

function CharManip.ResetCharIndex()
    CharManip.txCharOrdering  = " !\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`"
    -- \" <-- Fixes LSL syntax highlighting bug. 
    CharManip.txCharOrdering ..= "abcdefghijklmnopqrstuvwxyz{|}~"
    CharManip.txCharOrdering ..= "\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n"
end

function CharManip.FindCharIndex(chars, charNum)
    -- Find the idx of a character, offset to get 0 based indexing for the math below
    return CharManip.txCharOrdering:find(chars:sub(charNum, charNum), 1, true) - 1
end

function CharManip.GetGridPos(char2seq)
    local index1, index2 = CharManip.FindCharIndex(char2seq, 1), CharManip.FindCharIndex(char2seq, 2)
    return if index1 >= index2 then { index2 * 2, index1 } else {index1 * 2 + 1, index2 }
end

function CharManip.GetGridTexture(gridPos)
    -- Calculate the texture in the grid to use. 
    
    local GridCol = gridPos[1] // 20
    local GridRow = gridPos[2] // 10

    local txIdx = (GridRow * (GridRow + 1) / 2 + GridCol) + 1
    
    -- Lookup the texture. 
    return if CharManip.CHARACTER_GRID[txIdx] then CharManip.CHARACTER_GRID[txIdx] else TEXTURE_BLANK
end

function CharManip.GetGridOffset(gridPos)
    -- Zoom in on the texture showing our character pair. 
    local col = math.round(gridPos[1]) % 20
    local row = math.round(gridPos[2]) % 10

    --Return the offset in the texture. 
    return vector(-0.45 + 0.05 * col, 0.45 - 0.1 * row, 0.0)
end

local CommandProcessing = {
    textPrimLines    -- defined lines of xyzzytext prims
}

function CommandProcessing.ShowChars(link, gridPosTbl)
    -- Set the primitive textures directly. 
    local scaleVector = vector(0.1, 0.1, 0.0)

    local commands = {}
    local tbl
    for idx, gp in ipairs(gridPosTbl) do
        tbl = { PRIM_TEXTURE, idx - 1, CharManip.GetGridTexture(gp), scaleVector, CharManip.GetGridOffset(gp), 0.0 }
        table.move(tbl, 1, #tbl, #commands + 1, commands)
    end
    ll.SetLinkPrimitiveParamsFast(link, commands)
end
 
function CommandProcessing.RenderString(link, str)
    local letterGroups = {}
    for i = 1, 16, 2 do
        table.insert(letterGroups, CharManip.GetGridPos(str:sub(i, i + 1)))
    end
    CommandProcessing.ShowChars(link, letterGroups)
end
 
function CommandProcessing.PassToRender(message, primLine)
    -- primLines are 0-based, account for that here with + 1 on indices for SLua
    
    -- message len needs to match allowed space for the primLine, suffixing with spaces
    local maxLen = #CommandProcessing.textPrimLines[primLine + 1] * 16
    if #message < maxLen then
        message ..= string.rep(" ", maxLen - #message)
    elseif #message > maxLen then
        message = message:sub(1, maxLen)
    end

    for primLineChunk = 1, #CommandProcessing.textPrimLines[primLine + 1] do
        local thisChunk = message:sub((primLineChunk - 1) * 16 + 1, primLineChunk * 16)
        CommandProcessing.RenderString(CommandProcessing.textPrimLines[primLine + 1][primLineChunk], thisChunk)
    end
end
 
function CommandProcessing.change_color(color)
    for i1, v1 in CommandProcessing.textPrimLines do
        for i2, v2 in v1 do
            ll.SetLinkPrimitiveParamsFast( v2, { PRIM_COLOR, ALL_SIDES, color, 1.0 })
        end
    end
end
 
function CommandProcessing.change_line_color(primLine, color)
    -- get the primLine offset and length

    if CommandProcessing.textPrimLines[primLine + 1] then
        for i, v in CommandProcessing.textPrimLines[primLine + 1] do
            ll.SetLinkPrimitiveParamsFast(v, { PRIM_COLOR, ALL_SIDES, color, 1.0 })
        end
    end
end
 
function CommandProcessing.getValidPrimCount()
    --ignores avatars.
    local numPrims = ll.GetNumberOfPrims()
    while ll.GetAgentSize(ll.GetLinkKey(numPrims)) ~= ZERO_VECTOR do
        numPrims -= 1
    end
    return numPrims
end
 
function CommandProcessing.init(resetSender)
    CommandProcessing.textPrimLines = {}
    
    for i = 1, CommandProcessing.getValidPrimCount() do
        local nameParts = string.split(ll.GetLinkName(i), "-")
        if #nameParts == 3 and nameParts[1] == "xyzzytext" then
            if CommandProcessing.textPrimLines[nameParts[2] + 1] == nil then
                CommandProcessing.textPrimLines[tonumber(nameParts[2]) + 1] = {}
            end
            CommandProcessing.textPrimLines[tonumber(nameParts[2]) + 1][tonumber(nameParts[3]) + 1] = i
        end
    end
    if resetSender then
        ll.MessageLinked(resetSender, CONSTANTS.LINKSET_RESET_DONE.val, "", NULL_KEY)
    end
end

function LLEvents.on_rez(num)
    ll.ResetScript()
end

function LLEvents.link_message(sender, num, msg, id) 
    if id == tostring(NULL_KEY) then
        id="0"
    end
    if num == CONSTANTS.DISPLAY_STRING.val then
        CommandProcessing.PassToRender(msg, tonumber(id))
    elseif num == CONSTANTS.RESCAN_LINKSET.val then
        CommandProcessing.init(sender)
    elseif num == CONSTANTS.SET_COLOR.val then
        CommandProcessing.change_color(tovector(msg))
    elseif num == CONSTANTS.SET_LINE_COLOR.val then
        CommandProcessing.change_line_color(tonumber(id), tovector(msg))
    end
end

-- Initialize the character index. 
CharManip.ResetCharIndex()
CommandProcessing.init()

print(lljson.encode(CONSTANTS))
