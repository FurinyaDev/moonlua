local Box = {}
Box.__index = Box

function Box.new(v)
  return setmetatable({ v = v }, Box)
end

function Box.__eq(a, b) return a.v == b.v end
function Box.__lt(a, b) return a.v < b.v end
function Box.__le(a, b) return a.v <= b.v end
function Box.__concat(a, b)
  local av = type(a) == "table" and tostring(a.v) or tostring(a)
  local bv = type(b) == "table" and tostring(b.v) or tostring(b)
  return av .. ":" .. bv
end

local a = Box.new(10)
local b = Box.new(10)
local c = Box.new(20)
print(a == b, a ~= b, a == c, a < c, c > a, a <= b, c >= b)
print(a .. c, "pre" .. a)
