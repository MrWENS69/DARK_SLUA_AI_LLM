LLTimers:every(1.0, function()
    ll.Say(0, "Starting")
    coroutine.yield()  -- Yields to simulator, resumes on next frame
    ll.Say(0, "Continued on next frame")
end)
