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
  local function encoded(compact)
    return state(compact,shift,capo,interval,display_key)
  end
  local message,reply
  local actual=music.render_prepared(layout,encoded,function(command)
    message,reply=command,request(command)
    return reply
  end)
  local count=0
  local lean=music.render_prepared(layout,encoded,function(command)
    assert(command==message)
    return reply
  end,function(first,last,chord)
    count=count+1
    local full=expected.spans[count]
    assert(first==full.beginning.units and last==full.ending.units and
      chord.canonical==full.chord.canonical,"Different Android highlight or spelling")
  end)
  assert(count==#expected.spans and lean.text==expected.text and #lean.spans==0)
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
local sent
local layout=music.prepare_chart(chart,function(command)
  sent=command:sub(2)
  return request(command)
end)
assert(sent=="🧪 A lyric in Am [C#] [C♯] [Am7b5] [FΔ7/G] 🪕\n"..
  "|C#\tFΔ7/G| (C7(b9,#11))  Am7b5\nNo trailing newline.","Repeated lines reached recognition")
assert(layout.count == 5 and #layout.occurrences == 64 and
  layout.compact_source == "C#\nC♯\nAm7b5\nFΔ7/G\n(C7(b9,#11))","Incorrect distinct source spellings")
for _,shift in ipairs({-12,-3,0,1,7,12,13}) do compare(layout,shift,0) end
compare(layout,0,0,nil,{source="D major"})
compare(layout,1,1,nil,{source="D major"})
compare(layout,2,1,{letters=1,semitones=2})
assert(calls.c == 1 and calls.j == 20,"Repeated display queried the original source again")
print(("PASS\tRepeated lines used %d of %d source bytes in one recognition request."):format(#sent,#chart))

local edited=music.prepare_chart("🪕 [".."G/B] and A\r\n"..chart)
assert(edited.count == layout.count+1 and #edited.occurrences == #layout.occurrences+1)
compare(edited,1,0)
for _,source in ipairs({"","💬 A lyric in Am with [nonsense]\r\n"}) do
  local empty=music.prepare_chart(source)
  assert(empty.count == 0 and #empty.occurrences == 0)
  local before=calls.j
  assert(compare(empty,-2,0).text == source and calls.j == before+2,"Empty vocabulary skipped checked state")
end

-- Let each checked batch cross a coroutine boundary as on Android. Line
-- endings, unmatched brackets and lyrics must retain their original context.
local lines={"\r\nA\rA lyric\r\n[G\nD] lyric\n\n"}
for i=1,300 do
  lines[#lines+1]="🪕 part "..i.." [C#] then [Am]\r\nG/B\tD\r"
end
local long=table.concat(lines).."🪕 part 1 [C#] then [Am]"
local thread=coroutine.create(function() return music.prepare_chart(long,coroutine.yield) end)
local ok,result=coroutine.resume(thread)
local batches=0
while ok and coroutine.status(thread)~="dead" do
  assert(result:sub(1,1)=="c" and #result-1<=4096,"Oversized recognition batch")
  batches=batches+1
  ok,result=coroutine.resume(thread,request(result))
end
assert(ok,result)
assert(batches>1,"Long chart was not batched")
compare(result,2,0)
local wide="A "..("a "):rep(2100).."🪕 [Em]"
local wide_layout=music.prepare_chart("G\r"..wide.."\nD",function(command)
  assert(#command<=4097 or command=="c"..wide,"A single wide line lost its context")
  return request(command)
end)
compare(wide_layout,0,0)
local calls_before=calls.c
assert(not pcall(music.prepare_chart,long,function(command)
  if calls.c>calls_before then return "0Refused the second batch" end
  return request(command)
end),"Returned a partial layout after a later recognition refusal")
assert(calls.c==calls_before+1)
print(("PASS\t%d checked recognition batches preserved the full chart and coordinates."):format(batches))

-- Each malformed batch has valid Unicode coordinates and passes the generic
-- wire decoder. A shortened, partial or multiline token must still be refused.
local two=music.prepare_chart("C G")
local function row(first,last)
  return string.format("%d\t%d\t%d\t%d\t%d\t%d\tC\tC\n",first,last,first,last,first,last)
end
local accepted,reason=pcall(music.prepare_chart,("C\rG\n"):rep(80),function(command)
  assert(command=="cC\nG")
  return "1"..row(0,3)
end)
assert(not accepted and tostring(reason):find("crosses a line",1,true),"Accepted a token over a batch separator")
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
