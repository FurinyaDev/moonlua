local t = { 10, 20, 30, 40 }
print(#t, t[1], t[4], t[5])
t[5] = 50
print(#t)
t[5] = nil
print(#t)
