local nums = { 5, 1, 9, 3, 7, 2 }
table.sort(nums, function(a, b) return a > b end)
print(table.concat(nums, ","))

local recs = {
  { name = "b", score = 20 },
  { name = "a", score = 50 },
  { name = "c", score = 10 },
}
table.sort(recs, function(x, y) return x.score < y.score end)
local names = {}
for i = 1, #recs do
  table.insert(names, recs[i].name)
end
print(table.concat(names, ","))
