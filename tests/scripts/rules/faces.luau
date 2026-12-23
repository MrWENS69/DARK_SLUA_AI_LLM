-- W4009: the faces of a prim count from 0, in SLua too.
local RED = vector(1, 0, 0)

for face = 1, ll.GetNumberOfSides() do -- $[W4009]
    ll.SetColor(RED, face)
end
for face = 0, ll.GetLinkNumberOfSides(2) do -- $[W4009]
    ll.SetLinkPrimitiveParamsFast(2, { PRIM_COLOR, face, RED, 1 })
end
local sides = ll.GetNumberOfSides()
for face = 1, sides - 1 do -- $[W4009]
    print(ll.GetTexture(face))
end

-- right
for face = 0, sides - 1 do
    ll.SetAlpha(1, face)
end
for number = 1, sides do
    ll.SetAlpha(1, number - 1)
end
for count = 1, sides do
    print(count)
end
for face = 1, 3 do -- some faces, chosen
    ll.SetAlpha(1, face)
end
for face = 0, sides - 1, 2 do
    ll.SetAlpha(1, face)
end
