local Animal = {}
Animal.__index = Animal

function Animal.new(name, sound)
  return setmetatable({ name = name, sound = sound }, Animal)
end

function Animal:speak()
  return self.name .. ":" .. self.sound
end

local Dog = setmetatable({}, { __index = Animal })
Dog.__index = Dog

function Dog.new(name)
  return setmetatable({ name = name, sound = "woof" }, Dog)
end

local d = Dog.new("Rex")
print(d:speak())

local dynamic = setmetatable({ a = 10 }, {
  __index = function(t, k)
    return "missing_" .. tostring(k)
  end
})
print(dynamic.a, dynamic.b)
