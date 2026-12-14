local oob = string.byte("ABC", 9)
print(string.byte("ABC"), string.byte("ABC", 2), string.byte("ABC", -1), oob)
print(string.char(77, 111, 111, 110))
print(string.char() == "")
