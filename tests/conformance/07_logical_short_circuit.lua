local calls = 0
local function hit(v)
  calls = calls + 1
  return v
end
print(false and hit(1))
print(nil and hit(2))
print(true or hit(3))
print(0 or hit(4))
print("" or hit(5))
print(nil or hit(42))
print("calls", calls)
