-- SPDX-License-Identifier: GPL-3.0-or-later
-- Actual checked Idriç requests through the production Lua adapter. The host
-- platform here is a memory-backed transport, not Android/ART acceptance.
local repository=assert(arg[1],"Absolute repository path required")
local executable=assert(arg[2],"Built CheckedRequest executable required")
local request_path=assert(arg[3],"Private request file path required")
package.path=repository.."/contingency/?.lua"
package.loaded.music=assert(loadfile(repository.."/contingency/managed-music.lua"))()
local application=require("app")
local function quoted(value) return "'"..value:gsub("'","'\\''").."'" end
local calls={}
local function checked(request)
  calls[#calls+1]=request
  local output=assert(io.open(request_path,"wb")); assert(output:write(request)); assert(output:close())
  local process=assert(io.popen(quoted(executable).." "..quoted(request_path),"r"))
  local response=assert(process:read("*a"))
  assert(process:close(),"Checked request process failed")
  assert(response:sub(1,1) == "0" or response:sub(1,1) == "1","Malformed checked response")
  return response
end
local files,model,position={},nil,0
local fail_write=false
local shared_name,shared_source
local platform={
  read=function(name) return files[name] end,
  write=function(name,bytes)
    if fail_write then return false end
    files[name]=bytes; return true
  end,
  present=function(packet) model=packet end,
  scroll=function(value) position=value end,
  scroll_position=function() return position end,
  application_request=checked,
  share=function(name,source) shared_name=name; shared_source=source; return true end,
}
local function action(id)
  for _,entry in ipairs(model.actions) do if entry.id == id then return entry end end
end
local function state() return application.decode(assert(files["library.txt"])) end
local widget="   Powered By 10 Sec Imaginary headline NextStaySkip Ad\n\n"..
  " Imaginary headlineNOW \n PLAYINGAnother headlineNOW \n"..
  " PLAYING Arrow Left #1 Icon Created with Sketch. Arrow right #1 Icon Created with Sketch.\n"
local before="C♯7\r\n  A lyric about a ticket\n\n"
local after="\n[Verse]\nAm\n🧪 finish"
local original=before..widget..after
local cleaned=before..after
local app=application.new(platform)
local function tap(id)
  assert(action(id),"Missing menu action: "..id)
  app.event(id,"","")
end
app.event("incoming","Synthetic.txt",original)
assert(action("auto-cleanup").label == "Automatic cleanup: On","Fresh imports must default to automatic cleanup")
app.event("save","Synthetic",original)
assert(state().songs[1].source == cleaned,"New import did not use the checked cleaner")
assert(state().songs[1].original_source == original,"Automatic cleanup lost the original bytes")
assert(not action("revert-original"),"Revert should be tucked inside the song menu")
tap("song-menu")
assert(action("revert-original"),"A cleaned chart must expose Revert original")
assert(action("chord-changes") and not action("chord:Am"),"New songs must start with a collapsed chord list")
tap("chord-changes")
assert(action("chord:Am"),"Expanded chord list has no usable fingering action")
-- Assert that the current combined rendering path actually ran, then inspect
-- every rendering request. Checking only the retired b path would be vacuous.
local combined_requests=0
for _,request in ipairs(calls) do
  local operation=request:sub(1,1)
  if operation == "j" then combined_requests=combined_requests+1 end
  if operation == "b" or operation == "j" then
    assert(application.decode(request:sub(2)).songs[1].original_source == nil,
      "Rendering retransmitted the original backup")
  end
end
assert(combined_requests > 0,"The checked combined reader view was not exercised")
app.event("up","","")
assert(state().songs[1].source == cleaned and state().songs[1].original_source == original,
  "Transposition changed the working chart or original")
tap("song-menu")
tap("share")
assert(shared_name == "Synthetic.txt" and shared_source == cleaned,"Sharing must export the working source without transposition")
tap("clean-up")
assert(state().songs[1].original_source == original,"Repeated cleanup replaced the first original")
app.event("suspend","","")
app=application.new(platform)
assert(not model.active and not action("revert-original"),"A reader panel survived recreation")
tap("song-menu")
assert(action("revert-original"),"Revert was lost across process recreation")
assert(not action("chord:Am"),"Chord-list state must start collapsed after recreation")
tap("revert-original")
assert(state().songs[1].source == original and state().songs[1].original_source == original,
  "Revert did not restore the exact pre-cleanup chart")
tap("song-menu")
assert(action("clean-up") and not action("revert-original"),"Unchanged original still offers a misleading revert")
app.event("suspend","","")
app=application.new(platform)
assert(state().songs[1].source == original,"Restart automatically cleaned a reverted chart")
tap("song-menu")
tap("clean-up")
local edited=cleaned.."\nAn intentional personal note.\n"..widget
local edited_clean=cleaned.."\nAn intentional personal note.\n"
tap("song-menu")
tap("edit")
app.event("save","Synthetic edited",edited)
assert(state().songs[1].source == edited and state().songs[1].original_source == original,
  "An explicit edit was automatically cleaned or overwrote the stored original")
tap("song-menu")
tap("clean-up")
assert(state().songs[1].source == edited_clean and state().songs[1].original_source == original,
  "A second effective cleanup discarded the edit or replaced the first original")
tap("song-menu")
tap("revert-original")
assert(state().songs[1].source == original,"Original changed after edit, repeat cleanup and restart")
tap("song-menu")
tap("settings")
tap("auto-cleanup")
assert(state().auto_cleanup == false,"Automatic cleanup choice was not persisted")
app.event("incoming","Second.txt",original)
assert(action("auto-cleanup").label == "Automatic cleanup: Off")
app.event("save","Second",original)
assert(state().songs[2].source == original and state().songs[2].original_source == nil,
  "Disabled automatic cleanup still changed an import")
tap("song-menu")
tap("clean-up")
assert(state().songs[2].source == cleaned and state().songs[2].original_source == original,
  "Manual cleanup should work when automatic cleanup is disabled")
-- Failed persistence must retain the prior on-disk chart, then retry normally.
local durable=files["library.txt"]
tap("song-menu")
fail_write=true
tap("revert-original")
assert(files["library.txt"] == durable,"A failed write corrupted the durable library")
fail_write=false
app.event("suspend","","")
assert(state().songs[2].source == original,"Failed-write retry lost the requested restoration")
-- Older libraries have no cleanup records. Reopening them must not change
-- even chart text that the new cleaner can recognise as advertising.
local function field(value) return assert(utf8.len(value))..":"..value end
-- Compare a compact semitone transition with the full checked protocol,
-- including the entire durable library, an independently moved viewport,
-- written and display keys, repeated IDs, and cleanup backup bytes.
local fixture={size=23,speed=28,instrument="Ukulele",auto_cleanup=false,
  songs={{id="x",title="🧪 Tune",source=cleaned,original_source=original},
    {id="y",title="Archive",source=after:rep(100)}},
  setlists={{name="Show",ids={"y","x","y"}}},
  session={id="x",screen="reading_song",shift=2,capo=1,scroll=9},
  key_interval={letters=1,semitones=2,source_key={source="C major"},destination_key={source="D major"}},
  display_key={source="D major"}}
local seeded=application.encode(fixture)
local function compare_step(direction,compact,retry)
  local before_bytes=files["library.txt"]
  local before=state()
  before.session.scroll=position
  local full="u"..field(application.encode(before))..field(direction).."0:0:0:"
  local reference=checked(full)
  assert(reference:sub(1,1) == "1","Full checked semitone was refused")
  calls={}
  fail_write=retry
  app.event(direction,"","")
  local transitions=0
  for _,request in ipairs(calls) do
    if request:sub(1,1) == "u" then
      transitions=transitions+1
      if compact then
        assert(#request < 256 and not request:find("Archive",1,true) and not request:find("🧪 Tune",1,true),
          "Admitted semitone sent song payloads through the managed transition")
        print(("CHECK\t%s checked transition: %d bytes, full library %d bytes"):format(direction,#request,#full))
      else assert(request == full,"Unverified semitone omitted unadmitted records") end
    end
  end
  assert(transitions == 1,"Expected exactly one checked semitone transition")
  if retry then
    assert(files["library.txt"] == before_bytes,"Failed semitone write replaced durable bytes")
    fail_write=false
    app.event("suspend","","")
  end
  assert(files["library.txt"] == reference:sub(2),"Saved semitone differs from the full checked transition")
end
files={["library.txt"]=seeded}
app=application.new(platform)
position=42; compare_step("up",false,false)
files={["library.txt"]=seeded}
app=application.new(platform)
app.event("resume","","")
position=73; compare_step("up",true,true)
position=88; compare_step("down",true,false)
local legacy="ChordReader/Idric/1\nP2:202:246:GuitarS1:16:Legacy"..field(original)..
  "R1:112:reading_song1:01:01:0"
assert(checked("v"..legacy):sub(1,1) == "1","Checked reader refused an older library")
assert(application.decode(legacy).auto_cleanup == true,"Older library lost the default-on import preference")
files={ ["library.txt"]=legacy }; position=0
app=application.new(platform)
app.event("suspend","","")
assert(state().songs[1].source == original and state().songs[1].original_source == nil,
  "Opening an older library silently cleaned its saved chart")
local invalid=application.encode({size=20,speed=24,instrument="Guitar",songs={},setlists={}}).."O1:13:raw"
assert(checked("v"..invalid):sub(1,1) == "0","Orphaned original chart was accepted")
assert(not pcall(application.decode,invalid),"Lua transport accepted an orphaned original chart")
-- Optional private corpus: catalog.tsv columns original_path and cleaned_path
-- resolve beneath its supplied root. Song bytes never enter committed fixtures.
-- Import the whole collection into one library, including equal-titled variants.
if arg[4] then
  local corpus_root=assert(arg[5],"Private corpus root required with its catalog")
  local function read(path)
    local handle=assert(io.open(path,"rb")); local text=assert(handle:read("*a")); assert(handle:close()); return text
  end
  local entries=assert(io.open(arg[4],"rb"))
  local columns={}
  local ordinal=0
  for name in assert(entries:read("*l")):gmatch("[^\t]+") do ordinal=ordinal+1; columns[name]=ordinal end
  assert(columns.original_path and columns.cleaned_path and columns.chart_id and
    columns.artist and columns.title,"Invalid private corpus catalog")
  local charts,seen_ids,seen_keys={},{},{}
  local function verify_collection()
    local saved=state()
    assert(#saved.songs == #charts,"Private corpus import merged or lost an arrangement")
    for index,chart in ipairs(charts) do
      local song=saved.songs[index]
      assert(song.id == chart.id and song.title == chart.title,"Private corpus identity changed")
      assert(song.source == (chart.restored and chart.source or chart.expected),
        "Private corpus working chart differed from its reviewed bytes")
      assert(song.original_source == (chart.source ~= chart.expected and chart.source or nil),
        "Private corpus recovery snapshot differed from its original")
    end
  end
  files={}; calls={}; position=0
  app=application.new(platform)
  for line in entries:lines() do
    local values={}
    for value in (line.."\t"):gmatch("(.-)\t") do values[#values+1]=value end
    local source=read(corpus_root.."/"..assert(values[columns.original_path]))
    local expected=read(corpus_root.."/"..assert(values[columns.cleaned_path]))
    local key=assert(values[columns.chart_id])
    assert(not seen_keys[key],"Duplicate private corpus chart identifier")
    seen_keys[key]=true
    local title=assert(values[columns.artist]).." - "..assert(values[columns.title])
    app.event("incoming",title..".txt",source)
    app.event("save",title,source)
    local saved=state()
    assert(#saved.songs == #charts+1,"Private corpus import replaced an existing arrangement")
    local song=saved.songs[#saved.songs]
    assert(song.id and not seen_ids[song.id],"Private corpus arrangement identifier was reused")
    seen_ids[song.id]=true
    charts[#charts+1]={id=song.id,title=title,source=source,expected=expected,restored=false}
    verify_collection()
  end
  assert(entries:close())
  assert(#charts > 0,"The private corpus had no cases")
  app.event("suspend","","")
  app=application.new(platform)
  verify_collection()
  for _,chart in ipairs(charts) do
    app.event("open:"..chart.id,"","")
    if chart.source ~= chart.expected then tap("song-menu"); tap("revert-original") end
    chart.restored=true
    verify_collection()
  end
  app.event("suspend","","")
  app=application.new(platform)
  verify_collection()
  print("PASS\tLIVE checked private corpus\t"..#charts..
    " accumulated imports with stable IDs, cleanup, restore and reload")
end
assert(os.remove(request_path))
print("PASS\tLIVE checked core with Lua transport: default-on import, exact original, restart, edit, cleanup/revert, sharing, preference, write retry, legacy decode, collapsed chords and combined reader view")
