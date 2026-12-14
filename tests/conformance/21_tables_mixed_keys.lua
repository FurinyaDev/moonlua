local t = { "first", a = 1, ["b-c"] = 2, [10] = "ten", [true] = "yes" }
print(t[1], t.a, t["b-c"], t[10], t[true], #t)
