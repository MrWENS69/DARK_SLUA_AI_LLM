-- Top-level code runs in order: a global read above the line that assigns it is nil.
print(total) -- $[E1105]
start() -- $[E1105]

total = 0

function start()
    total += 1
    finish() -- inside a function: runs after `finish` is assigned
end

function finish()
    print(total)
end

start()

-- assigned only inside a function: the order is not known, nothing is reported
function configure()
    limit = 10
end
configure()

LLEvents:on("touch_start", function()
    print(limit)
end)
