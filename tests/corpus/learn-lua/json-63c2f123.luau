function encodeUser(user, include_email)
    local data = {
        id = user.id,
        name = user.name
    }

    if include_email then
        data.email = user.email
    end
    -- If include_email is false, email field is simply omitted

    return lljson.encode(data)
end
