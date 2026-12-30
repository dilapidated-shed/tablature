-- SPDX-License-Identifier: GPL-3.0-or-later
-- Host transport/lifecycle controls. Replies below are fictional, not ART or
-- musical-semantic acceptance and not measurements of Android visible frames.
local repository=assert(arg[1],"Absolute repository path required")
package.path=repository.."/contingency/?.lua"
local music=assert(loadfile(repository.."/contingency/managed-music.lua"))()
local function field(text) return assert(utf8.len(text))..":"..text end
local body="😀 C♯m\nAm"
local rows="2\t5\t5\t10\t3\t6\tC♯m\tC#m\n6\t8\t11\t13\t7\t9\tAm\tAm\n"
local reply="1"..field(body)..rows
local requests={}
music.use_idric(nil,nil,nil,function(command) requests[#requests+1]=command; return reply end)
local view=music.reader_view("encoded fixture")
assert(requests[1] == "jencoded fixture" and #requests == 1,"View transport split the checked request")
assert(view.text == body and #view.spans == 2,"Framed Unicode chart changed")
assert(view.spans[1].original == "C♯m" and view.spans[1].beginning.scalar == 2 and
  view.spans[1].beginning.byte == 5 and view.spans[1].beginning.units == 3 and
  view.spans[1].ending.units == 6,"Unicode coordinate systems were conflated")
assert(view.spans[2].original == "Am" and view.spans[2].ending.units == 9,
  "Later span coordinates changed")

local malformed={
  {"status","2"..field(body)..rows},
  {"checked refusal","0Fictional checked refusal"},
  {"missing length","1chart"},
  {"nonnumeric length","1x:"..body},
  {"negative length","1-1:"..body},
  {"truncated body","18:😀"},
  {"invalid body UTF-8","11:"..string.char(255)},
  {"truncated span","1"..field(body)..rows:sub(1,-2)},
  {"trailing span bytes","1"..field(body)..rows.."trailing"},
  {"empty span row","1"..field(body)..rows.."\n"},
  {"extra span column","1"..field(body)..rows:gsub("C#m\n","C#m\textra\n")},
  {"overlapping spans","1"..field(body)..rows..rows},
  {"wrong UTF-8 offset","1"..field(body)..rows:gsub("2\t5\t5\t10","2\t5\t4\t10",1)},
  {"wrong UTF-16 offset","1"..field(body)..rows:gsub("3\t6\tC♯m","2\t5\tC♯m",1)},
  {"past-end scalar","1"..field(body).."6\t9\t11\t13\t7\t9\tAm\tAm\n"},
  {"empty span","1"..field(body).."2\t2\t5\t5\t3\t3\tC♯m\tC#m\n"},
  {"invalid chord UTF-8","1"..field(body)..rows:gsub("C#m",string.char(255),1)},
}
for _,case in ipairs(malformed) do
  reply=case[2]
  assert(not pcall(music.reader_view,"encoded fixture"),"Accepted malformed view: "..case[1])
end
reply=nil
assert(not pcall(music.reader_view,"encoded fixture"),"Accepted missing checked view")
reply="10:"
local empty=music.reader_view("encoded fixture")
assert(empty.text == "" and #empty.spans == 0,"Empty chart framing was refused")
reply="1"..rows
local legacy=music.recognise(body)
assert(legacy[1].original == view.spans[1].original and
  legacy[2].ending.units == view.spans[2].ending.units,"Retained recognition transport changed")

package.loaded.music=music
local application=require("app")
do
  -- The O record is a cleanup backup. A preview needs only the S record.
  local old=("🪕 old\r\n"):rep(4096)
  local stored="ChordReader/Idric/1\nP2:202:246:GuitarA1:1S1:15:First6:[Am]\r\n"..
    "S1:25:Empty0:S1:35:Plain0:O1:1"..field(old).."O1:20:R1:112:reading_song1:01:01:0"
  local library,_,ranges=application.decode(stored,true,true)
  local song,empty,plain=table.unpack(library.songs)
  assert(song.source=="[Am]\r\n" and not rawget(song,"original_source"),"Preview copied the backup")
  assert(empty.original_source=="" and not rawget(empty,"source"),"Reading a backup copied the chart")
  assert(plain.original_source==nil and not rawget(plain,"source"))
  ranges.detach() -- navigation changes the origin of every remaining range
  assert(song.original_source==old and empty.source=="" and plain.source=="")
  assert(application.encode(library)==stored,"Detaching changed saved chart or backup bytes")

  library=application.decode(stored,true,true)
  song=library.songs[1]
  song.source="Edited"
  local edited=application.decode(application.encode(library),true)
  assert(edited.songs[1].source=="Edited" and edited.songs[1].original_source==old)
  for _,replacement in ipairs({"Replacement",false}) do
    library=application.decode(stored,true,true)
    song=library.songs[1]
    assert(song.source=="[Am]\r\n")
    song.original_source=replacement or nil
    local saved=application.decode(application.encode(library),true)
    assert(saved.songs[1].original_source==(replacement or nil),"Stale backup survived an edit")
  end
  print("PASS\tLazy chart and backup reads, offset changes, empty records and edits")
end
local function scenario(stored)
  local files={["library.txt"]=stored}
  local calls={c=0,j=0,v=0,write=0,present=0}
  local state={position=0,reject_validation=false,reject_present=false}
  local platform={
    read=function(name) return files[name] end,
    write=function(name,text) calls.write=calls.write+1; files[name]=text; return true end,
    scroll=function(position) state.position=position end,
    scroll_position=function() return state.position end,
    present=function(model)
      calls.present=calls.present+1
      assert(not state.reject_present,"Fictional platform presentation refusal")
      state.model=model
    end,
    application_request=function(command)
      local op=command:sub(1,1)
      assert(calls[op],"Unexpected startup managed request: "..op)
      calls[op]=calls[op]+1
      if op == "v" then
        if state.reject_validation then return "0Fictional validation refusal" end
        return "1"..command:sub(2)
      end
      if op == "c" then return "10\t2\t0\t2\t0\t2\tAm\tAm\n" end
      local decoded=application.decode(command:sub(2))
      local text=assert(decoded.songs[1]).source
      return "1"..field(text).."0\t2\t0\t2\t0\t2\tAm\tAm\n"
    end,
  }
  return application.new(platform),files,calls,state
end
local fixture=application.encode({size=20,speed=24,instrument="Guitar",
  songs={{id="1",title="Fictional chart",source="Am\nSaved chart\n"}},setlists={},
  session={id="1",screen="reading_song",shift=0,capo=0,scroll=27}})
local app,files,calls,state=scenario(fixture)
assert(state.model.keep_screen_on,"A stationary chart must keep the screen on")
assert(calls.j == 1 and calls.present == 1 and state.position == 27,"Startup lost the saved viewport")
app.event("resume","","")
assert(calls.v == 1 and calls.present == 1 and calls.write == 0,
  "Initial resume skipped admission or repeated presentation")
app.event("suspend","","")
app.event("resume","","")
assert(calls.v == 1 and calls.present == 1 and calls.j == 1,"Idle suspend/resume repeated startup work")
state.position=53
app.event("suspend","","")
app.event("resume","","")
assert(calls.v == 2 and calls.write == 1 and calls.present == 1 and
  application.decode(files["library.txt"]).session.scroll == 53,"Warm resume lost manual scrolling")
app.event("scroll","","")
assert(state.model.keep_screen_on,"Auto-scroll must keep the screen on")
local before=calls.present
app.event("suspend","","")
app.event("resume","","")
assert(calls.present == before+1 and calls.j == 1,"Resume retained the paused autoscroll label")
local autoscroll
for _,action in ipairs(state.model.actions) do if action.id == "scroll" then autoscroll=action.label end end
assert(autoscroll == "Auto scroll","Paused reader still displays the Pause action")
assert(state.model.keep_screen_on,"A paused chart must keep the screen on")

state.reject_present=true
assert(not pcall(app.event,"scroll","",""),"Ignored platform presentation refusal")
state.reject_present=false
before=calls.present
app.event("resume","","")
assert(calls.present == before+1 and calls.j == 1,"Failed View construction was not retried from the complete cache")
local changed=application.decode(files["library.txt"])
changed.size=24; changed.songs[1].source="Am\nChanged elsewhere\n"
files["library.txt"]=application.encode(changed)
before=calls.present
app.event("resume","","")
assert(calls.present == before+1 and calls.j == 2 and state.model.size == 24 and
  state.model.body:find("Changed elsewhere",1,true),"External resume reused a stale screen")

app,files,calls,state=scenario(fixture)
state.reject_validation=true
app.event("resume","","")
assert(calls.present == 2 and calls.v == 1 and calls.write == 0 and
  files["library.txt"] == fixture and state.model.notice:find("refusal",1,true),
  "Startup admission refusal was hidden or replaced stored bytes")
state.reject_validation=false
app.event("resume","","")
assert(calls.v == 2 and calls.write == 0,"Startup validation refusal suppressed its retry")

app,files,calls,state=scenario(nil)
assert(not state.model.keep_screen_on,"The library must allow the screen to time out")
app.event("resume","","")
assert(calls.j == 0 and calls.v == 1 and calls.write == 1 and calls.present == 1,
  "Empty-library startup rendered a chart or lost its initial save")
app,files,calls,state=scenario("corrupt")
app.event("resume","","")
assert(calls.j == 0 and calls.v == 0 and calls.write == 0 and files["library.txt"] == "corrupt",
  "Unreadable startup state was rendered or overwritten")
print("PASS\tMOCK startup transport: Unicode framing; 18 malformed/missing replies; initial and warm resume; viewport; pause label; presentation retry; external reload; validation refusal; empty/corrupt libraries")
