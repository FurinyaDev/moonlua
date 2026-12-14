local acc = 0
local i = 0
repeat
  i = i + 1
  local finished = (i == 5)
  acc = acc + i * i
until finished
print(i, acc)
