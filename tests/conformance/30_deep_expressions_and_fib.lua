local function fib(n)
  if n <= 1 then return n end
  return fib(n - 1) + fib(n - 2)
end
local out = {}
for i = 0, 12 do
  table.insert(out, fib(i))
end
print(table.concat(out, ","))
