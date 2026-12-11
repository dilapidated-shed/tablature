-- SPDX-License-Identifier: GPL-3.0-or-later
-- Compare compact checked renders to full-chart replies from the same Idriç core.
local root,executable,request_path=assert(arg[1]),assert(arg[2]),assert(arg[3])
package.path=root.."/contingency/?.lua"
local music=assert(loadfile(root.."/contingency/managed-music.lua"))()
package.loaded.music=music
local app=require("app")
local function quote(path) return "'"..path:gsub("'","'\\''").."'" end
local calls={}
local function request(command)
  local code=command:sub(1,1)
  calls[code]=(calls[code] or 0)+1
  local file=assert(io.open(request_path,"wb")); assert(file:write(command)); assert(file:close())
  local proc=assert(io.popen(quote(executable).." "..quote(request_path),"r"))
  local result=assert(proc:read("*a")); assert(proc:close())
  return result
end
music.use_idric(nil,nil,nil,request)

local function state(source,shift,capo,interval,display_key)
  return app.encode({songs={{id="s",title="Trial",source=source}},setlists={},
    size=20,speed=24,instrument="Guitar",
    session={id="s",screen="reading_song",shift=shift,capo=capo,scroll=0},
    key_interval=interval,display_key=display_key})
end
local function compare(layout,shift,capo,interval,display_key)
  local expected=music.reader_view(state(layout.source,shift,capo,interval,display_key))
  local actual=music.render_prepared(layout,function(compact)
    return state(compact,shift,capo,interval,display_key)
  end)
  assert(actual.text == expected.text and #actual.spans == #expected.spans,"Different chart or span count")
  for i,span in ipairs(expected.spans) do
    local got=actual.spans[i]
    assert(got.original == span.original and got.chord.source == span.chord.source and
      got.chord.canonical == span.chord.canonical and got.chord.fingering == span.chord.fingering,
      "Different displayed spelling, chord meaning or fingering")
    for _,boundary in ipairs({"beginning","ending"}) do
      for _,unit in ipairs({"scalar","byte","units"}) do
        assert(got[boundary][unit] == span[boundary][unit],"Different "..boundary.." "..unit.." offset")
      end
    end
  end
  return actual
end
local chart=("🧪 A lyric in Am [C#] [C♯] [Am7b5] [FΔ7/G] 🪕\r\n"..
  "|C#\tFΔ7/G| (C7(b9,#11))  Am7b5\n"):rep(8).."No trailing newline."
local layout=music.prepare_chart(chart)
assert(layout.count == 5 and #layout.occurrences == 64 and
  layout.compact_source == "C#\nC♯\nAm7b5\nFΔ7/G\n(C7(b9,#11))","Incorrect distinct source spellings")
for _,shift in ipairs({-12,-3,0,1,7,12,13}) do compare(layout,shift,0) end
compare(layout,0,0,nil,{source="D major"})
compare(layout,1,1,nil,{source="D major"})
compare(layout,2,1,{letters=1,semitones=2})
assert(calls.c == 1 and calls.j == 20,"Repeated display queried the original source again")

local edited=music.prepare_chart("🪕 [".."G/B] and A\r\n"..chart)
assert(edited.count == layout.count+1 and #edited.occurrences == #layout.occurrences+1)
compare(edited,1,0)
for _,source in ipairs({"","💬 A lyric in Am with [nonsense]\r\n"}) do
  local empty=music.prepare_chart(source)
  assert(empty.count == 0 and #empty.occurrences == 0)
  local before=calls.j
  assert(compare(empty,-2,0).text == source and calls.j == before+2,"Empty vocabulary skipped checked state")
end

-- Each malformed batch has valid Unicode coordinates and passes the generic
-- wire decoder. A shortened, partial or multiline token must still be refused.
local two=music.prepare_chart("C G")
local function row(first,last)
  return string.format("%d\t%d\t%d\t%d\t%d\t%d\tC\tC\n",first,last,first,last,first,last)
end
local function refuse(body,rows,reason)
  music.use_idric(nil,nil,nil,function() return "1"..#body..":"..body..rows end)
  local ok,err=pcall(music.render_prepared,two,function() return "" end)
  assert(not ok and tostring(err):find(reason,1,true),"Accepted malformed batch or refused for wrong reason")
end
refuse("C",row(0,1),"Wrong checked chord batch size")
refuse("C \nG",row(0,1)..row(3,4),"Incomplete checked chord batch")
refuse("C\n\nG",row(0,2)..row(3,4),"Checked replacement chord crosses a line")
music.use_idric(nil,nil,nil,request)
compare(two,1,0)
assert(os.remove(request_path))
print("PASS\tPrepared chart: real Idriç whole-chart equivalence for Unicode coordinates, aliases, original source edits, key/capo/octaves and empty charts; three malformed-batch controls.")
