-- ✗ Empty table defaults to object
lljson.encode({})  -- '{}' (might expect '[]')

-- ✓ Be explicit for arrays
lljson.encode(lljson.empty_array)  -- '[]'
