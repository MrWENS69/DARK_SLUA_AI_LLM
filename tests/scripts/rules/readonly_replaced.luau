-- The script puts a table of its own in the place of the library: it can write to that one.
local copy = {} :: any
for name, value in ll :: any do
    copy[name] = value
end
ll = copy -- $[W3010]
ll.Mine = function()
end
