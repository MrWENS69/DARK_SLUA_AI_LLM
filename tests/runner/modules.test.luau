-- Scripts split in several files: what a require does is what the editor extension of Linden Lab
-- writes into the script before upload.

test.case("modules are shared, have globals of their own, and hear events", function()
    local script = test.load("scripts/modules/main.luau")
    test.equal(script.printed, { "count\t2\tone module:\ttrue\ttools", "globals\tnil\tnil" })
    script:changed(CHANGED_INVENTORY)
    test.equal(script.printed[3], "a module hears\t1")
end)

test.case("an error names the module and its line", function()
    local script = test.load("scripts/modules/main.luau"):expect_fault()
    script:touch()
    test.ok(string.find(script.fault.text, "user.luau:6: attempt to index nil with 'field'", 1, true), script.fault.text)
    test.ok(string.find(script.fault.text, "main.luau:14", 1, true), script.fault.text)
end)

test.case("an error while a module loads names the module, not the lines written around it", function()
    test.fails(function() test.load("scripts/modules/fails_at_start.luau") end, "fails_at_start.luau failed: require: fails.luau:2: no settings")
end)

test.case("a require that cannot be followed is said, with its line", function()
    local function refused(path, text)
        test.fails(function() test.load("scripts/modules/" .. path) end, text)
    end
    refused("missing.luau", 'missing.luau:1: require("nowhere"): no such file next to ')
    refused("no_alias.luau", 'no_alias.luau:1: require("@none/x"): no .luaurc defines the alias @none')
    refused("circle_a.luau", 'circle_b.luau:1: require("circle_a") goes round in a circle')
    refused("uses_broken.luau", "lib/broken.luau:2: ")
end)

test.case("five levels of modules, not six", function()
    test.equal(test.load("scripts/modules/deep/five.luau").printed, { "true" })
    test.fails(function() test.load("scripts/modules/deep/six.luau") end, "is more than 5 levels deep")
end)
