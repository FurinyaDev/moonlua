local x = 10
if true then
  local x = 20
  print("inner", x)
end
print("outer", x)
