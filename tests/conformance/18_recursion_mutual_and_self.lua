local function fact(n)
  if n <= 1 then return 1 end
  return n * fact(n - 1)
end
local is_even, is_odd
is_even = function(n)
  if n == 0 then return true end
  return is_odd(n - 1)
end
is_odd = function(n)
  if n == 0 then return false end
  return is_even(n - 1)
end
print(fact(6), is_even(8), is_odd(8), is_odd(7))
