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
-- Exercise actual checked commands on a simulated asynchronous transport.
local previous={size=20,speed=24,instrument="Guitar",auto_cleanup=true,
  songs={{id="2",title="One",source="C\nExisting\n"},{id="3",title="Preserved",source="Am\n",original_source="Am\r\n"}},
  setlists={{name="First",ids={"2","2","3"}}},session={id="2",screen="song_library",shift=1,capo=2,scroll=75}}
local file=application.encode(previous)
local model,position,pending,failed,refuse,writes=nil,0,nil,false,false,0
local staged
local platform={
  join_parts=select(3,assert(package.loadlib("./meter-final.so","luaopen_meter"))()),
  library_matches=function(expected) return expected==file end,
  read=function(name) if name=="library.txt" then return file end end,
  write=function(name,data)
    assert(name=="library.txt")
    if failed then return false end
    writes=writes+1; file=data; return true
  end,
  present=function(view) model=view end,
  choose_file=function() return true end,
  stage_library=function(bytes)
    assert(not staged,"A second save started while the first was pending")
    staged=bytes
    return true
  end,
  poll_library=function() assert(staged); return not failed end,
  finish_library=function(commit)
    local bytes=assert(staged)
    staged=nil
    if not commit or failed then return false end
    file=bytes; writes=writes+1
    return true
  end,
  application_request=checked,
  request_async=function(request)
    assert(not pending,"Overlapping checked worker requests")
    pending=request; return true
  end,
  poll_request=function()
    local command=assert(pending)
    pending=nil
    if refuse then return "0Simulated refusal" end
    return checked(command)
  end,
  scroll_position=function() return position end,
  scroll=function(value) position=value end
}
local app=application.new(platform)
local function has(id)
  for _,a in ipairs(model.actions) do if a.id==id then return a end end
end
local function tap(id,title,body)
  assert(has(id),"Missing control "..id.." on "..model.title.." "..model.notice)
  app.event(id,title or "",body or "")
end
local function drain()
  for _=1,20 do if not pending and not staged then return end; app.tick(0) end
  error("Worker did not drain")
end
local function pick(files,title,body)
  tap("choose-file",title,body)
  app.event("import-start",tostring(#files),"")
  app.event("download-draft",title or "",body or "")
  app.event("incoming-batch","",files)
end
app.event("resume","","")
assert(pending and has("open:2") and not has("import") and writes==0)
drain()
tap("import")
drain()
local initial=file
local widget="   Powered By 10 Sec Imaginary headline NextStaySkip Ad\n\n"..
  " Imaginary headlineNOW \n PLAYINGAnother headlineNOW \n"..
  " PLAYING Arrow Left #1 Icon Created with Sketch. Arrow right #1 Icon Created with Sketch.\n"
local original="Am G\r\n"..widget.."🧪 done\n"
local files={{title="First.pl",body="Two.txt\nOne.txt\r\nTwo.txt\n"},
  {title="One.txt",body="F\r\nAnother song\r\n"},{title="Two.txt",body=original},
  {title="Lost.pl",body="Missing.txt\n"},{title="bad.pdf",body="X\0Y"},
  {title="broken.txt",error="File could not be read"},{title="empty.txt",body=""},
  {title="Two.txt",body=original},{title="link.txt",body="https://example.invalid/link"},
  {title="binary",body="\255\0\128"}}
pick(files,"Manual","My text")
assert(model.title=="Review import" and has("save").label=="Import 3")
assert(model.body:find("Missing song Missing",1,true) and model.body:find("Skipped (7)",1,true))
assert(file==initial,"Review wrote partial songs")
tap("cancel")
assert(model.editable and model.edit_title=="Manual" and model.body=="My text")
pick(files)
tap("save")
assert(pending and not has("save") and file==initial)
tap("cancel"); drain()
assert(file==initial and model.editable,"A late reply committed a cancelled batch")
pick(files); refuse=true; tap("save"); drain()
assert(file==initial and model.title=="Review import" and model.notice:find("failed"))
refuse=false; failed=true; tap("save"); drain()
assert(file==initial and has("save") and model.notice:find("Saving failed"))
failed=false
local before=writes
tap("save"); drain()
assert(writes==before+1 and has("import"),"Expected exactly one durable batch write")
local result=application.decode(file)
assert(#result.songs==4 and #result.setlists==2)
assert(result.songs[1].source==previous.songs[1].source and result.songs[2].original_source=="Am\r\n")
assert(result.songs[3].id=="1" and result.songs[3].title=="One (2)")
assert(result.songs[4].id=="4" and result.songs[4].source=="Am G\r\n🧪 done\n" and
  result.songs[4].original_source==original,"Cleanup backup lost")
assert(result.setlists[2].name=="First (2)" and table.concat(result.setlists[2].ids,",")=="4,1,4")
assert(result.session.id=="2" and result.session.shift==1 and result.session.capo==2 and result.session.scroll==75)
assert(checked("v"..file)=="1"..file,"Full checked decoder rejected saved batch")
app=application.new(platform); app.event("resume","","")
drain()
tap("import")
pick({{title="Two.txt",body=original},{title="One.txt",body=previous.songs[1].source}})
assert(not has("save") and model.body:find("Skipped (2)",1,true))
tap("cancel")
pick({{title="Solo.txt",body="G\nNew draft"}})
assert(model.edit_title=="Solo" and model.body=="G\nNew draft")
tap("choose-file","Draft","Text")
app.event("import-start","2","")
app.event("download-draft","Edited","Still here")
app.event("incoming-batch","",files)
assert(model.edit_title=="Edited" and model.body=="Still here")
pick({{title="error",error="File could not be read"}})
assert(model.notice:find("could not be read",1,true))
tap("cancel")
drain()
calls={}
tap("open:4")
assert(model.body==result.songs[4].source and has("library") and not has("up") and
  #calls==0 and not staged and pending:sub(1,1)=="u","Song preview waited for checking or disk")
local preview_revision=model.chart_revision
app.tick(0)
assert(model.chart_revision==preview_revision and has("up"),"Rebuilt unchanged raw chart on handoff")
assert(pending and pending:sub(1,1)=="c")
app.tick(0)
assert(pending and pending:sub(1,1)=="j")
tap("up"); tap("up"); tap("down"); tap("key-menu")
local opening=model.chart_revision
drain()
assert(model.chart_revision>opening and model.body=="A♯m G♯\r\n🧪 done\n" and #model.spans==2,
  "Stale transposition reply, incorrect markup or incorrect chart")
local finished=model.chart_revision
tap("capo-up")
assert(model.chart_revision==finished and pending)
tap("library")
drain()
assert(has("open:4"),"Delayed chart stole the library")
tap("open:4"); drain()
finished=model.chart_revision
position=62
local prior_session=file
local prior_count=writes
tap("song-menu"); tap("key-menu"); tap("faster"); tap("scroll")
assert(not pending and model.chart_revision==finished and position==62)
assert(staged and file==prior_session,"Menu and speed changes waited for disk")
drain()
assert(writes==prior_count+1,"Published a superseded session")
local actual=application.decode(file)
assert(actual.session.scroll==62 and actual.speed==28)
calls={}
for _=1,100 do app.tick(20) end
assert(position==118 and #calls==25,"Repeated 20 ms checks or changed motion")
app.tick(250)
assert(position==125 and #calls==26,"Missed-frame distance was not checked")
tap("slower")
for _=1,50 do app.tick(20) end
assert(position==149,"Speed change reused old increments")
tap("scroll")
for _=1,25 do app.tick(20) end
assert(position==149,"Paused reader moved")
tap("song-menu"); tap("edit")
assert(model.edit_title=="Two")
local saved=file
local edited="C\r\n🧪 edited\n"
tap("save","Two edited",edited)
assert(model.title=="Saving song" and pending and not staged and file==saved)
app.tick(0)
assert(staged and file==saved and not pending)
tap("cancel")
assert(model.editable and model.body==edited and file==saved and not staged)
failed=true
tap("save","Two edited",edited)
drain()
assert(model.edit_title=="Two edited" and model.body==edited and model.notice:find("Saving failed") and file==saved)
failed=false
local prior_writes=writes
tap("save","Two edited",edited); drain()
assert(has("song-menu") and writes==prior_writes+1)
local stored=application.decode(file)
assert(stored.songs[4].title=="Two edited" and stored.songs[4].source==edited and
  stored.songs[4].original_source==original and #stored.songs==4)
tap("library"); tap("import"); pick({{title="Solo.txt",body="G\nAnother chart\n"}})
prior_writes=writes
tap("save",model.edit_title,model.body)
tap("cancel"); drain()
assert(model.editable and writes==prior_writes)
tap("save",model.edit_title,model.body)
drain()
assert(writes==prior_writes+1 and application.decode(file).songs[5].title=="Solo")
tap("song-menu"); tap("setlists"); tap("new-setlist")
tap("save","Played","Solo\nTwo edited\nSolo"); drain()
assert(has("new-setlist") and table.concat(application.decode(file).setlists[3].ids,",")=="5,4,5")
local many={}
for i=1,256 do many[i]={title="Chart "..i..".txt",body="C\n"..i} end
local full=require("imports").review(many,actual)
assert(full.count==256)
local collision=require("imports").review({{title="A.txt",body="C"},{title="A.txt",body="D"},
  {title="Test.pl",body="A.txt"}},actual)
assert(#collision.songs==2 and #collision.lists==0 and collision.text:find("Ambiguous song",1,true))
local large={size=20,speed=24,instrument="Guitar",songs={},setlists=previous.setlists,
  session=previous.session}
for i=1,56 do large.songs[i]={id=tostring(i),title="Title "..i,source=("C   G\nVerse "..i.."\n"):rep(80)} end
large.songs[10].original_source=original
local restored=application.encode(large)
file=restored
before=writes
app=application.new(platform)
app.event("resume","","")
app.event("suspend","","")
app.stop()
assert(file==restored and pending and has("open:1") and has("next-songs") and
  not has("import") and model.notice:find("Checking songbook",1,true) and writes==before)
drain()
assert(file==restored and writes==before and #model.actions<=32)
tap("next-songs"); tap("next-songs")
assert(has("open:56") and not has("open:1") and not has("next-songs"))
tap("previous-songs")
assert(has("open:25"))
calls={}
tap("open:25")
assert(file==restored and not staged and #calls==0 and model.body==large.songs[25].source)
app.tick(0)
assert(file==restored and staged and has("faster"),"Opening a song waited for disk")
tap("faster"); tap("key-menu"); tap("capo-up")
tap("library"); drain()
for _,request in ipairs(calls) do
  if request:sub(1,1)=="v" or request:sub(1,1)=="u" then
    assert(#request<180 and not request:find("Verse",1,true),"Unrelated records reached a simple tap")
  end
end
assert(application.decode(file).songs[10].original_source==original)
-- A second choice must supersede an in-flight open without publishing the
-- first session, or painting the first chart over the second.
local saved_list=file
tap("open:26")
tap("library")
tap("open:27")
assert(model.title=="Title 27" and model.body==large.songs[27].source)
app.tick(0)
assert(pending:sub(1,1)=="u" and file==saved_list and not staged)
position=33
drain()
assert(model.title=="Title 27" and application.decode(file).session.id=="27" and position==33)
tap("library"); drain()
saved_list=file
refuse=true
tap("open:28"); drain()
assert(has("new") and file==saved_list and model.notice:find("Could not open",1,true))
refuse=false
calls={}
tap("new")
assert(model.editable and #calls==0 and not pending and not staged)
tap("cancel"); drain()
tap("import")
assert(model.editable and #calls==0 and not pending and not staged and file==saved_list)
app.event("suspend","Unfinished","Do not save this draft")
app.event("resume","","")
assert(#calls==0 and not staged and file==saved_list and model.editable,
  "Opening the Android picker flushed an unchanged library")

-- An ad starts just before the 8 KiB boundary. Its last line must reach
-- the same checked request, even when the original uses CRLF and emoji.
local prefix=("G\r\n"):rep(2728)
local tail=("🪕 some lyrics [C#]\r\n"):rep(850)
local long=prefix..widget..tail
pick({{title="Long.txt",body=long}})
local function save_long()
  tap("save",model.edit_title,model.body)
  -- Leave room for the 64 protected lines after a possible header.
  assert(#pending<10240 and not pending:find("Title 1",1,true) and pending:find(widget,1,true),
    "Expected a bounded complete cleanup window, got "..#pending.." bytes")
  app.tick(0)
  assert(pending and not staged and file==saved_list)
end
save_long()
tap("cancel"); drain()
assert(model.body==long and model.editable and file==saved_list)
save_long()
refuse=true; drain(); refuse=false
assert(model.body==long and model.editable and file==saved_list)
save_long(); drain()
local appended=application.decode(file)
assert(#appended.songs==57 and appended.songs[57].id=="57")
assert(appended.songs[57].source==prefix..tail and appended.songs[57].original_source==long)
assert(checked("v"..file)=="1"..file,"Full checker refused the assembled file")
tap("song-menu"); tap("edit")
local replacement=("𐐀ñG\r\n"):rep(2300)..widget
tap("save","Edited",replacement)
assert(#pending<8500 and not pending:find("some lyrics",1,true),"Edit transmitted old chart or backup")
drain()
local edited_song=application.decode(file).songs[57]
assert(edited_song.source==replacement and edited_song.original_source==long)
tap("library"); drain()
calls={}
app=application.new(platform); drain()
for _,request in ipairs(calls) do
  assert(request:sub(1,1)=="v" and #request<17000,"Unbounded restore of a saved chart or original")
end
assert(has("new") and application.decode(file).songs[57].original_source==long)
print("PASS\tImmediate selection, rapid switches, refusal, draft cancellation and exact split chart/backup recovery")

-- A hole in decimal IDs must be filled without treating '05' as '5'.
local sparse=application.decode(saved_list)
sparse.songs[5].id="05"
file=application.encode(sparse)
app=application.new(platform); drain()
tap("new"); tap("save","Vacancy","C\n")
assert(#pending<180,"Unrelated identifiers reached a one-song save")
drain()
local added=application.decode(file)
assert(added.songs[5].id=="05" and added.songs[57].id=="5" and added.session.id=="5")
tap("library"); drain()
tap("import")
pick({{title="More.txt",body=long},{title="Play.pl",body="More.txt\nTitle 2.txt\nMore.txt"}})
calls={}
tap("save"); drain()
local imported=application.decode(file)
assert(imported.songs[58].source==prefix..tail and imported.songs[58].original_source==long)
assert(imported.songs[58].id=="57" and table.concat(imported.setlists[2].ids,",")=="57,2,57")
for _,request in ipairs(calls) do
  assert(not request:find("Title 15",1,true) and #request<10240,"Batch sent unrelated songs or unsplit text")
end
assert(checked("v"..file)=="1"..file)
print("PASS\tVacant decimal IDs, projected batch, existing references, repeated entries and long import")
-- Simulate another writer changing storage while a checked reply is in flight.
-- Lifecycle flushes must respect the refusal even with an editor still open.
for _,action in ipairs({"open:2","new"}) do
  file=application.encode(previous)
  app=application.new(platform); drain()
  tap(action)
  if action=="new" then tap("save","Draft","G\r\n") end
  assert(pending:sub(1,1)=="u")
  file=saved_list
  drain()
  assert(model.notice:find("songbook changed",1,true) and not staged)
  if action=="new" then assert(model.editable and model.body=="G\r\n") end
  app.event("suspend",model.edit_title or "",model.body)
  app.stop()
  assert(file==saved_list and not staged,"Lifecycle flush overwrote a conflicting songbook")
end
-- A cold share can reach Save before the initial defaults are published.
file=nil
app=application.new(platform)
app.event("incoming","Early.txt",long)
tap("save","Early",long)
app.tick(0)
assert(pending:sub(1,1)=="u" and #pending<10240 and not file and not staged)
drain()
assert(application.decode(file).songs[1].original_source==long)
print("PASS\tStorage conflicts survive suspend/stop, and early imports use bounded requests")
local durable=file
refuse=true
app=application.new(platform)
app.event("resume","","")
drain()
app.stop()
assert(file==durable and model.notice:find("untouched",1,true),"Failed admission wrote over the library")
assert(os.remove(request_path))
print("PASS\tchecked batch, collisions, .pl order, duplicates, cleanup, stale/cancelled replies, write rollback, recreation and rapid async reader actions")
