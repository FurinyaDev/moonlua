local ok1 = pcall(function() return 10 + 20 end)
local ok2 = pcall(function() error("fail!") end)
local ok3 = pcall(function() return 1 // 0 end)
print(ok1, ok2, ok3)
