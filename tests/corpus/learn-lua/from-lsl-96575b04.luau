(math.modf(tonumber("-4.4") or 0)) -- extra parentheses sometimes necessary
tonumber("25.5") or 0
tostring(99.9)
tovector("<10, 20, 30>") or ZERO_VECTOR
toquaternion("<0, 0, 0, 1>") or ZERO_ROTATION
uuid("700843d3-0d15-c427-81ab-e9c8a0dcdb1e") or NULL_KEY
{"hello"}  -- table, not list
