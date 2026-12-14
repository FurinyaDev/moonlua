local t = setmetatable({ 10, 20 }, {
  __index = function() return 999 end,
  __newindex = function() error("blocked") end,
})
print(t.missing, rawget(t, "missing"))
rawset(t, "ok", 77)
print(t.ok, rawget(t, "ok"), rawlen(t), rawlen("hello"))
print(rawequal(1, 1.0), rawequal(t, t), rawequal(t, {}))
