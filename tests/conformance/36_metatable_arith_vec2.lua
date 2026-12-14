local Vec2 = {}
Vec2.__index = Vec2

function Vec2.new(x, y)
  return setmetatable({ x = x, y = y }, Vec2)
end

function Vec2.__add(a, b)
  return Vec2.new(a.x + b.x, a.y + b.y)
end

function Vec2.__sub(a, b)
  return Vec2.new(a.x - b.x, a.y - b.y)
end

function Vec2.__mul(a, k)
  return Vec2.new(a.x * k, a.y * k)
end

function Vec2.__unm(a)
  return Vec2.new(-a.x, -a.y)
end

function Vec2.__tostring(a)
  return "(" .. tostring(a.x) .. "," .. tostring(a.y) .. ")"
end

local u = Vec2.new(3, 4)
local v = Vec2.new(1, 2)
print(u + v, u - v, u * 3, -v)
