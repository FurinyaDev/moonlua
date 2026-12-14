local t = { "a", "d" }
table.insert(t, 2, "b")
table.insert(t, 3, "c")
table.insert(t, "e")
print(table.concat(t, ","), #t)
local r1 = table.remove(t)
local r2 = table.remove(t, 2)
print(r1, r2, table.concat(t, ","), #t)
