local function compose(f, g)
  return function(x) return f(g(x)) end
end
local double = function(x) return x * 2 end
local inc = function(x) return x + 1 end
local h = compose(double, inc)
print(h(10), compose(inc, double)(10))
