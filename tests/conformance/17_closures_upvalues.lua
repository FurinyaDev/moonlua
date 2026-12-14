local function make_acc(init)
  local v = init
  return function(d)
    v = v + d
    return v
  end
end
local a = make_acc(10)
local b = make_acc(100)
print(a(1), a(4), b(2), a(5))
