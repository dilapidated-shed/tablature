-- SPDX-License-Identifier: GPL-3.0-or-later
local peak,disk,join=assert(package.loadlib("./meter-final.so","luaopen_meter"))()
for _,n in ipairs{0,1,8191,8192,8193,16384,901920} do
  local f=assert(io.tmpfile())
  local source=("x"):rep(n)
  assert(f:write(source))
  assert(disk(f,source))
  assert(not disk(f,source.."x"))
  if n>0 then
    assert(not disk(f,source:sub(2)))
    assert(not disk(f,source:sub(2).."y"))
    assert(not disk(f,"Y"..source:sub(2)))
  end
  assert(f:close())
end
for _,n in ipairs{0,1,5,60,1150,8192,8193} do
  local parts={}
  for i=1,n do parts[i]=(i%4==1 and "" or "C♯🧪\r\n"):rep(i%6+1) end
  local value=join(parts)
  assert((n<=8192 and value==table.concat(parts)) or (n>8192 and value==nil))
end
assert(not pcall(join,{"one",{}, "three"}))
print("PASS equal, short, long, prefix, suffix, UTF-8, empty, fallback and invalid parts")
