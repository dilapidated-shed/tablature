-- SPDX-License-Identifier: GPL-3.0-or-later
-- Control the worker and filesystem independently. Replies are transport
-- fixtures. opening-test.lua sends the same request to the actual core.
local root=assert(arg[1])
package.path=root.."/contingency/?.lua"
package.loaded.music=assert(loadfile(root.."/contingency/managed-music.lua"))()
local app=require("app")
local function launch(before_resume)
  local s={sync=0,views=0,writes=0}
  local platform={
    require_core=function()
      assert(s.views==0 and not s.loaded)
      s.loaded=true
    end,
    read=function(name)
      assert(name=="library.txt" and not s.unreadable)
      return s.file
    end,
    write=function(name,bytes)
      assert(name=="library.txt")
      s.file=bytes; s.writes=s.writes+1; return true
    end,
    present=function(model) s.model=model; s.views=s.views+1 end,
    application_request=function(command)
      assert(command:sub(1,1)=="v")
      s.sync=s.sync+1
      return s.reply or "1"..command:sub(2)
    end,
    request_async=function(command)
      assert(not s.pending and s.views>=1 and command:sub(1,1)=="v")
      s.pending=command:sub(2)
      return true
    end,
    poll_request=function()
      local bytes=assert(s.pending); s.pending=nil
      return s.reply or "1"..bytes
    end,
    stage_library=function(bytes)
      assert(not s.stage and not s.file)
      if s.reject_stage then return false end
      s.stage=bytes; return true
    end,
    poll_library=function() assert(s.stage); return not s.fail end,
    finish_library=function(commit)
      assert(s.stage)
      if commit then
        assert(not s.file and not s.fail)
        s.file=s.stage; s.writes=s.writes+1
      end
      s.stage=nil
      return commit
    end,
  }
  s.reader=app.new(platform)
  assert(s.loaded,"Editable first run must have its checked core")
  if before_resume then return s end
  s.reader.event("resume","","")
  assert(s.pending and s.sync==0 and s.writes==0 and s.views==1,
    "First resume must show controls without blocking on validation or storage")
  assert(s.model.actions[4].id=="new" and s.model.actions[5].id=="import")
  return s
end
local s=launch()
local expected=s.pending
assert(app.decode(expected).session.screen=="song_library")
s.reader.event("suspend","",""); s.reader.event("resume","","")
s.reader.tick(20)
assert(s.stage==expected and s.file==nil and not s.pending)
s.reader.tick(20)
s.reader.event("resume","","")
assert(s.file==expected and s.writes==1 and s.sync==0 and s.views==1)
for _,phase in ipairs({"checking","staging"}) do
  for _,event in ipairs({"new","import","incoming"}) do
    s=launch()
    if phase=="staging" then s.reader.tick(20) end
    s.reader.event(event,"Early.txt","Am G")
    assert(s.model.editable and not s.stage)
    if event=="incoming" then assert(s.model.body=="Am G") end
    assert(s.sync==0 and s.writes==0)
    for i=1,3 do s.reader.tick(20) end
    assert(not s.stage and s.file~=expected and s.writes==1 and s.sync==0)
    assert(app.decode(s.file).session.screen==(event=="new" and "editing_song" or "online_search"))
  end
  for _,fault in ipairs({"changed","unreadable"}) do
    s=launch()
    if phase=="staging" then s.reader.tick(20) end
    s.file="Other library"
    s.unreadable=fault=="unreadable"
    s.reader.tick(20); s.reader.stop()
    assert(s.file=="Other library" and s.writes==0 and not s.stage and #s.model.actions==0)
  end
  s=launch()
  if phase=="staging" then s.reader.tick(20) end
  s.reader.stop()
  assert(not s.file and s.writes==0 and s.sync==0)
end
for _,reply in ipairs({"0Refusal","1Different defaults","broken"}) do
  s=launch(); s.reply=reply; s.reader.tick(20)
  assert(not s.stage and s.writes==0 and s.model.notice:find("Could not check",1,true))
  s.reader.event("suspend","",""); s.reader.stop()
  assert(not s.file and s.writes==0 and s.sync==0)
end
for _,fault in ipairs({"reject_stage","fail"}) do
  s=launch(); s[fault]=true; s.reader.tick(20); s.reader.tick(20)
  assert(not s.stage and s.writes==0 and not s.file)
  s[fault]=false
  s.reader.event("resume","",""); s.reader.tick(20); s.reader.tick(20)
  assert(s.writes==1 and s.file==expected and s.sync==0)
end
-- Android dispatches a cold share before the first resume.
s=launch(true)
s.reader.event("incoming","Early.txt","Am G"); s.reader.event("resume","","")
assert(s.model.editable and s.model.body=="Am G" and s.pending and s.sync==0)
s.reader.tick(20); s.reader.tick(20)
assert(s.writes==1 and app.decode(s.file).session.screen=="online_search")
for _,fault in ipairs({"refusal","disk"}) do
  s=launch(true)
  s.reader.event("incoming","Early.txt","Am G")
  local editor=s.model
  if fault=="refusal" then s.reply="0Refused" else s.fail=true end
  s.reader.tick(20); s.reader.tick(20)
  assert(s.model==editor and s.writes==0 and not s.file,"Background failure replaced live editor")
end
for _,phase in ipairs({"cold-share","retry"}) do
  s=launch(phase=="cold-share")
  if phase=="retry" then s.reject_stage=true; s.reader.tick(20) end
  s.file="Other library"
  s.reader.stop()
  s.reader.event("incoming","Early.txt","Am G"); s.reader.tick(20)
  assert(s.file=="Other library" and s.writes==0 and s.sync==0 and #s.model.actions==0)
end
print("PASS\tFirst-run transport: checked defaults, one staged write, stale or cancelled work, early editing, errors and retry")
