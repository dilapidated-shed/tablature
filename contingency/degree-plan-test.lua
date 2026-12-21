-- SPDX-License-Identifier: GPL-3.0-or-later
-- For the pinned managed emitter, check the method reached by the source
-- name rather than a generated ordinal or the size of unrelated DEX code.
local method,found,registers,branches=nil,nil,nil,0
for line in io.lines(assert(arg[1])) do
  if line:match("^method ") then method=line:match("^method (%S+)$")
  elseif line=="source: Key.degree_semitones" then
    assert(method and not found,"Ambiguous scale-degree method")
    found=method
  elseif found and method==found then
    if line:match("^registers: ") then registers=tonumber(line:match("(%d+)$")) end
    if line:match("^  if%-eq ") or line:match("^  if%-ne ") then branches=branches+1 end
  end
end
assert(found and registers and branches>0,"Check the emitter's format or inlining")
print(("Key.degree_semitones %s: %d branches, %d registers"):format(found,branches,registers))
-- Current output has 14 branches and 49 registers. Allow ordinary lowering
-- changes, while catching the original 1,751 comparisons and 3,155 registers.
assert(branches<=64 and registers<=256,"Scale-degree cases expanded again")
