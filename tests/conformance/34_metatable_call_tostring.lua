local Adder = setmetatable({ base = 100 }, {
  __call = function(self, a, b)
    return self.base + a + b
  end,
  __tostring = function(self)
    return "Adder(" .. tostring(self.base) .. ")"
  end
})
print(Adder(5, 7))
print(Adder)
print(tostring(Adder))
