function LLEvents.touch_start(detected)
    ll.Say(0, `Touched by {detected[1]:getName()}`)
end

function LLEvents.listen(channel, name, id, message)
    ll.Say(0, `{name} said: {message}`)
end
