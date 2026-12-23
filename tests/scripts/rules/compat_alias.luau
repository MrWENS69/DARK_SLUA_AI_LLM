-- The quick port: `ll = llcompat` gives `ll` the indexes of LSL back, so 0 is right again.
ll = llcompat -- $[W3010]
print(ll.GetSubString("hello", 0, 2))
