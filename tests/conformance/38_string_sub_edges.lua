local s = "abcdef"
print(string.sub(s, 2, 4))
print(string.sub(s, 3))
print(string.sub(s, -3))
print(string.sub(s, -4, -2))
print(string.sub(s, 0, 2))
print(string.sub(s, 5, 2) == "")
print(string.sub(s, 1, 99))
