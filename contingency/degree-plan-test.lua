-- SPDX-License-Identifier: GPL-3.0-or-later
-- For the pinned managed emitter, check the method reached by the source
-- name rather than a generated ordinal or the size of unrelated DEX code.
local method,found,registers,branches=nil,nil,nil,0
local field_loop
local group_loop,group_lines=nil,0
for line in io.lines(assert(arg[1])) do
  if line:match("^method ") then method=line:match("^method (%S+)$")
  elseif line=="source: checked managed recursive group Music.normalise_groups" then
    assert(method and not group_loop and method:match("^__idricTailGroup_"),"Missing grouping tail loop")
    group_loop=method
  elseif group_loop and method==group_loop then
    group_lines=group_lines+1
    assert(not line:find("->__idricApply",1,true),"Grouping loop does generic closure dispatch")
  elseif line=="source: checked managed recursive group Reader.split_field_chars" then
    assert(method and not field_loop,"Ambiguous field loop")
    assert(method:match("^__idricTailGroup_"),"Field split retained a continuation per scalar")
    field_loop=method
  elseif field_loop and method==field_loop then
    assert(not line:find("->__idricApply",1,true),"Field loop does generic closure dispatch")
  elseif line=="source: Key.degree_semitones" then
    assert(method and not found,"Ambiguous scale-degree method")
    found=method
  elseif found and method==found then
    if line:match("^registers: ") then registers=tonumber(line:match("(%d+)$")) end
    if line:match("^  if%-eq ") or line:match("^  if%-ne ") then branches=branches+1 end
  end
end
-- The previous expansion had over 30,000 plan lines. The loop has ~400.
assert(group_loop and group_lines>0 and group_lines<2000,"Grouping parser expanded again")
print("Music.normalise_groups tail loop: "..group_lines.." plan lines")
assert(field_loop,"Missing managed field loop")
print("Reader.split_field_chars uses a tail loop: "..field_loop)
assert(found and registers and branches>0,"Check the emitter's format or inlining")
print(("Key.degree_semitones %s: %d branches, %d registers"):format(found,branches,registers))
-- Current output has 14 branches and 49 registers. Allow ordinary lowering
-- changes, while catching the original 1,751 comparisons and 3,155 registers.
assert(branches<=64 and registers<=256,"Scale-degree cases expanded again")
