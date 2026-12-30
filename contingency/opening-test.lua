-- SPDX-License-Identifier: GPL-3.0-or-later
-- Run the real checked reader. Storage, worker delivery and Views are held
-- under test control so that input can be interleaved with each result.
local repository,executable,path=assert(arg[1]),assert(arg[2]),assert(arg[3])
package.path=repository.."/contingency/?.lua"
package.loaded.music=assert(loadfile(repository.."/contingency/managed-music.lua"))()
local app=require("app")
local function quote(value) return "'"..value:gsub("'","'\\''").."'" end
local function checked(command)
  local output=assert(io.open(path,"wb"))
  assert(output:write(command)); assert(output:close())
  local process=assert(io.popen(quote(executable).." "..quote(path),"r"))
  local result=assert(process:read("*a")); assert(process:close())
  return result
end
local source="Am G\r\n🧪 verse\n"
local shifted="Bm A\r\n🧪 verse\n"
local function fixture(count,screen)
  local songs={{id="1",title="First",source=source,original_source="Original\r\n"}}
  for i=2,count do
    songs[i]={id=tostring(i),title="Song "..i,source="C\n"..("Verse "..i.."\n"):rep(160)}
  end
  return app.encode({size=21,speed=20,instrument="Guitar",songs=songs,
    setlists={{name="Live",ids={"2","1","2"}}},
    session={id="1",screen=screen or "reading_song",scroll=46,shift=2,capo=0},
    key_interval={letters=1,semitones=2,source_key={source="C major"},destination_key={source="D major"}}})
end
local function start(bytes,compare)
  local s={file=bytes,reads={},writes=0,views=0,position=0,requests={},sync={}}
  local platform={
    require_core=function() assert(not bytes,"Saved preview demanded an eager core load") end,
    read=function(name)
      s.reads[name]=(s.reads[name] or 0)+1
      if name=="library.txt" then assert(not s.unreadable); return s.file end
      if name=="custom-guitar.crd" then return "Bm: x-2-4-4-3-2\nAm: x-0-2-2-1-0\n" end
    end,
    write=function(name,data)
      assert(name=="library.txt")
      s.writes=s.writes+1; s.file=data; return true
    end,
    present=function(model) s.model=model; s.views=s.views+1 end,
    scroll=function(value) s.position=value end,
    scroll_position=function() return s.position end,
    application_request=function(command)
      s.sync[#s.sync+1]=command:sub(1,1)
      return checked(command)
    end,
    request_async=function(command)
      assert(not s.pending and s.model,"No preview, or overlapping work")
      s.pending=command; s.requests[#s.requests+1]=command
      return true
    end,
    poll_request=function()
      if s.hold then return nil end
      local command=assert(s.pending); s.pending=nil
      if s.reject==command:sub(1,1) then s.reject=nil; return "0Fixture refusal" end
      if s.wrong_index and command:sub(1,1)=="v" then return "1"..command:sub(2).."!" end
      return checked(command)
    end,
  }
  if compare then
    platform.library_matches=function(expected)
      s.comparisons=(s.comparisons or 0)+1
      assert(not s.unreadable)
      return expected==s.file
    end
  end
  if not bytes then
    platform.stage_library=function(data)
      assert(not s.staged and not s.file)
      s.staged=data
      return true
    end
    platform.poll_library=function() return true end
    platform.finish_library=function(publish)
      local data=assert(s.staged); s.staged=nil
      return publish and platform.write("library.txt",data)
    end
  end
  s.reader=app.new(platform)
  function s:has(id)
    for _,item in ipairs(self.model.actions) do if item.id==id then return true end end
    return false
  end
  function s:tap(id)
    assert(self:has(id),"Missing "..id.." on "..self.model.title)
    self.reader.event(id,"","")
  end
  function s:step(code)
    assert(self.pending and self.pending:sub(1,1)==code,"Expected worker "..code)
    self.reader.tick(0)
  end
  function s:drain()
    for _=1,20 do if not self.pending then return end; self.reader.tick(20) end
    error("Startup work did not finish")
  end
  s.reader.event("resume","","")
  return s
end
local fresh=start(nil)
assert(fresh:has("import") and fresh:has("new") and not fresh.file and #fresh.sync==0)
local expected=assert(fresh.pending):sub(2)
fresh:step("v")
assert(fresh.staged==expected and not fresh.file and fresh.views==1)
fresh.reader.tick(20)
assert(fresh.writes==1 and fresh.file==expected and #fresh.sync==0)
local empty=start(fresh.file)
assert(not empty:has("import") and #empty.sync==0 and empty.views==1)
empty:step("v")
assert(empty:has("import") and empty.writes==0 and empty.file==expected and #empty.requests==1)
print("PASS\tFirst install stages checked defaults once. Saved empty library reopens with one check and no write.")
for _,action in ipairs({"new","import","incoming"}) do
  local early=start(nil)
  early.reader.event(action,"Shared.txt","Am G")
  assert(early.model.editable and #early.sync==0 and early.writes==0)
  early:step("v") -- drain the abandoned default check
  assert(not early.staged and not early.file)
  early:step("v")
  assert(early.staged and not early.file)
  early.reader.tick(20)
  assert(early.writes==1 and #early.sync==0 and early.model.editable)
  local reopened=app.decode(early.file)
  assert(#reopened.songs==0 and reopened.session.screen==(action=="new" and "editing_song" or "online_search"))
end
print("PASS\tFirst New, Import or incoming chart supersedes defaults without synchronous validation or a premature song save.")
local small,large=fixture(2),fixture(56)
assert(#small<32768 and #large>65536)
for _,bytes in ipairs({small,large}) do
  local s=start(bytes)
  assert(s.views==1 and s:has("library") and not s:has("up") and s.model.body==source and
    s.model.notice:find("Original text",1,true) and s.position==46 and s.model.keep_screen_on)
  s.hold=true
  for _=1,10 do s.reader.tick(20) end
  s.reader.event("suspend","",""); s.reader.stop(); s.reader.event("resume","","")
  assert(#s.sync==0 and s.writes==0 and s.views==1 and not s.reads["custom-guitar.crd"] and
    not s.reads["laterality.txt"] and not package.loaded.json)
  s.hold=false
  s.position=83
  s:step("c"); s:step("j")
  assert(s.pending:sub(1,1)=="v" and s.views==2 and s.position==83 and s.model.body==shifted and
    #s.model.spans==2 and not s:has("up"),"Chart waited for the whole songbook")
  local revision=s.model.chart_revision
  s.position=91
  s:drain()
  assert(s.views==3 and s.model.chart_revision==revision and s.model.body==shifted and
    s:has("up") and s.position==91 and s.writes==0 and #s.sync==0 and s.file==bytes)
  local checks=#s.requests-2
  local index=app.decode(bytes,true)
  for _,song in ipairs(index.songs) do
    song.title,song.source="",""
    if song.original_source then song.original_source="" end
  end
  assert(checks==1 and s.requests[3]=="v"..app.encode(index),"Wrong saved index")
  assert(s.reader.snapshot()==bytes and checked("v"..bytes)=="1"..bytes,
    "Projected and full validation must agree")
  print(("PASS\t%d bytes, %d background validation requests, chart ready before validation, no synchronous requests or writes"):format(#bytes,checks))
  if bytes==small then
    s:tap("chord-changes"); s:tap("chord:Bm")
    assert(s.model.frets[2]==2 and s.reads["custom-guitar.crd"]==1 and not s.reads["custom-ukulele.crd"])
  end
end
local s=start(large)
s:tap("library"); s:tap("next-songs"); s:tap("next-songs"); s:tap("open:56")
assert(s.model.title=="Song 56" and s.model.body:find("Verse 56",1,true))
s.position=73
s:step("c"); s:step("j")
assert(s.model.title=="Song 56" and s.position==73 and s.file==large and s.writes==0)
s:drain()
assert(s.model.title=="Song 56" and s.position==73 and s:has("up"))
local changed=app.decode(s.file)
assert(changed.session.id=="56" and changed.session.scroll==73 and changed.session.shift==0 and
  changed.songs[1].source==source and changed.songs[1].original_source=="Original\r\n" and
  table.concat(changed.setlists[1].ids,",")=="2,1,2")
local list=fixture(2,"song_library")
-- Inactive text is still framed and validated. Make the corrupt byte
-- occur in a field omitted from the managed request.
for _,bad in ipairs({
  (list:gsub("Verse 2","Verse \255",1)),
  (list:gsub("Original","Origina\255",1)),
  (list:gsub("Song 2","Song \255",1)),
  (list:gsub("O1:1","O1:9",1)),
  (list:gsub("O1:1","O1:10:O1:1",1)),
  (list:gsub("S1:2","S1:1",1)),
  (list:gsub("S1:2","S99999:2",1)),
}) do
  assert(bad~=list)
  local invalid=start(bad)
  invalid.reader.stop()
  assert(not invalid.pending and invalid.writes==0 and #invalid.model.actions==0 and invalid.file==bad)
end
-- Canonicalization of legacy frame lengths must never be hidden by
-- reusing the bytes of the projected index.
local legacy=(list:gsub("6:Song 2","06:Song 2",1))
assert(legacy~=list)
local existing=start(legacy)
existing:drain()
assert(existing.reader.snapshot()==list and existing.file==legacy and existing.writes==0)
-- The open that changes the session can detach the record block. Open
-- a different, previously unmaterialised song and check both its ranges.
local blocks=app.decode(list,true)
blocks.songs[2].source="🪕\r\nAm G\n"
blocks.songs[2].original_source="🪕\r\nOld\n"
blocks.songs[3]={id="3",title="Empty",source="",original_source=""}
local packed=app.encode(blocks)
local retained=start(packed,true)
retained:drain()
assert(retained.reads["library.txt"]==1 and retained.comparisons==1 and retained.writes==0)
retained:tap("settings"); retained:tap("library")
retained:tap("open:2"); retained:drain()
assert(retained.model.body==blocks.songs[2].source)
retained:tap("library"); retained:tap("open:3"); retained:drain()
assert(retained.model.body=="")
local recovered=app.decode(retained.file,true)
for i,song in ipairs(blocks.songs) do
  assert(recovered.songs[i].source==song.source and
    recovered.songs[i].original_source==song.original_source)
end
for _,fault in ipairs({"changed","read error","changed reply"}) do
  local stale=start(packed,true)
  if fault=="changed" then stale.file=packed:gsub("Old","NEW")
  elseif fault=="read error" then stale.unreadable=true
  else stale.wrong_index=true end
  stale:drain()
  stale.reader.stop()
  assert(stale.writes==0 and #stale.model.actions==0,"Admitted "..fault)
end
print("PASS\tUTF-8, malformed records, long and empty ranges, changed file and modified index reply")
s=start(list)
s.position=37
s:drain()
assert(s.position==37 and s:has("import") and s.writes==0,"Song list jumped at handoff")
s=start(small)
s.position=63
s:tap("library")
s:step("c"); s:step("j")
assert(s:has("back-reader") and not s:has("up"),"Old chart stole the song list")
s:tap("back-reader"); s:drain()
assert(s.position==63 and s.model.body==shifted and s:has("up"))
s=start(list)
assert(s:has("open:1") and not s:has("import"))
s.reader.event("save","Unexpected","Unexpected")
s.reader.event("import-start","1","")
s.reader.event("download-draft","","")
s.reader.event("incoming-batch","",{{title="Share.txt",body=source}})
s:drain()
-- Incoming opens the review form. Only its navigation state may be saved.
local reviewed=app.decode(list)
reviewed.session.screen="online_search"
assert(s.model.edit_title=="Share" and s.model.body==source and s.writes==1 and
  s.file==app.encode(reviewed),"The queued picker changed more than the screen")
for _,fault in ipairs({"reject","changed","missing","unreadable"}) do
  s=start(list)
  s:tap("open:1")
  if fault=="reject" then s.reject="v"
  elseif fault=="changed" then s.file=small
  elseif fault=="missing" then s.file=nil
  else s.unreadable=true end
  local before=s.file
  s:drain(); s.reader.stop()
  assert(s.model.notice:find("untouched",1,true) and s.writes==0 and s.file==before and
    #s.model.actions==0,"Unsafe handoff on "..fault)
end
s=start(small)
s.reject="j"
s:drain()
assert(s.model.body==shifted and s:has("up") and s.writes==0,"Render retry failed")
local invalid=small:gsub("D major","F major")
s=start(invalid); s:drain(); s.reader.stop()
assert(s.file==invalid and s.writes==0 and #s.model.actions==0,"Admitted inconsistent keys")
assert(os.remove(path))
print("PASS\tRead-only paging, early song change, queued share, refused/changed/missing library, retry, checked keys and lazy fingerings")
