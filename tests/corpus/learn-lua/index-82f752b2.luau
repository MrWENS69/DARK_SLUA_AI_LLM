local isRed: boolean = true

function LLEvents.touch_start(detected: {DetectedEvent})
    ll.Say(0, "Changing color!")

    if isRed then
        ll.SetColor(vector(0.0, 1.0, 0.0), ALL_SIDES)
    else
        ll.SetColor(vector(1.0, 0.0, 0.0), ALL_SIDES)
    end

    isRed = not isRed  -- Toggle state
end
