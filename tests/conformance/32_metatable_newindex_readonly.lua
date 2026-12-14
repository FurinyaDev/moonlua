local function readonly(t)
  return setmetatable({}, {
    __index = t,
    __newindex = function()
      error("read-only table")
    end
  })
end

local cfg = readonly({ host = "localhost", port = 8080 })
print(cfg.host, cfg.port)
local ok = pcall(function() cfg.port = 9090 end)
print(ok, cfg.port)

local backing = {}
local proxy = setmetatable({}, { __newindex = backing, __index = backing })
proxy.x = 42
print(backing.x, proxy.x)
