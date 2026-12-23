-- Keeps what it is told in the linkset data, and reads notecards both ways.
LLEvents:on("linkset_data", function(action, name, value)
    print(`data {action} {name}={value}`)
end)

LLEvents:on("listen", function(channel, name, id, message)
    if message == "sync" then
        print(`sync: {ll.GetNotecardLineSync("notes", 1) == NAK}`)
    elseif message == "zero" then
        ll.GetNotecardLine("notes", 0)
    elseif message == "last" then
        print(`last: {ll.GetNotecardLineSync("notes", -1)}`)
    elseif message == "keys" then
        print(table.concat(ll.LinksetDataListKeys(1, 0), ","))
    else
        ll.LinksetDataWrite(message, "1")
    end
end)

ll.Listen(3, "", "", "")
