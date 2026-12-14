local box = setmetatable({ 1, 2 }, {
  __len = function(self) return 42 end,
  __metatable = "locked"
})
print(#box, rawlen(box))
print(getmetatable(box))
local ok = pcall(function() setmetatable(box, {}) end)
print(ok)
