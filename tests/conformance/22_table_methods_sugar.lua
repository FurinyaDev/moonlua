local Counter = {}
function Counter.new(start)
  local obj = { val = start }
  function obj:add(n)
    self.val = self.val + n
    return self.val
  end
  return obj
end
local c = Counter.new(5)
print(c:add(3), c:add(7), c.val)
