-- SPDX-License-Identifier: GPL-3.0-or-later
-- Invoke once per revision with ROOT CHECKED_REQUEST LABEL ROUNDS SONGS
-- IMPORT_BYTES [REPLAY_DIRECTORY]. Replay records the first synthetic
-- restore and open, including the exact output of the checked host.
-- The host runs checked Idriç. Polling, the picker, persistence and Views are
-- simulated. No Android memory, first-frame or wall-clock inference is valid.
local root,executable,label=assert(arg[1]),assert(arg[2]),assert(arg[3])
package.path=root.."/contingency/?.lua"
local peak,disk,join=assert(package.loadlib("./meter-final.so","luaopen_meter"))()
local file_size=tonumber(arg[6])
local request_path=os.tmpname()
local function quote(path) return "'"..path:gsub("'","'\\''").."'" end
local command=quote(executable).." "..quote(request_path)
local function put(file,bytes)
  assert(file:write(bytes))
  assert(file:seek("set",0))
  return file
end
local function heap() return math.floor(collectgarbage("count")*1024+0.5) end
local function source(i)
  if i<0 then return ("C G Am F\n"):rep(file_size//9)..(" "):rep(file_size%9) end
  local lines={}
  for verse=1,40 do
    lines[verse]="C G Am F\r\nStudy "..i.." 🎵 [G] café "..verse..".\r\n"
  end
  return table.concat(lines)
end
-- Construct canonical files outside the codec under test. Both variants
-- must produce these same bytes, including original backups and reordered IDs.
local function field(text) return utf8.len(text)..":"..text end
local function expected(count,added)
  local parts={"ChordReader/Idric/1\nP2:202:246:GuitarA1:1"}
  for i=1,count+added do
    local title=i<=count and "Study "..i or "Extra "..(i-count)
    parts[#parts+1]="S"..field(tostring(i))..field(title)..field(source(i==count+2 and -1 or i))
  end
  for i=29,count,29 do
    parts[#parts+1]="O"..field(tostring(i))..field("Original "..i.."\r\n")
  end
  if count>1 then parts[#parts+1]="L4:Show1:31:21:11:2" end
  if added==4 then
    local id=field(tostring(count+3))
    parts[#parts+1]="L6:Encore1:3"..id.."1:1"..id
  end
  local id=added>0 and tostring(count+2) or ""
  parts[#parts+1]="R"..field(id)..field(added==2 and "reading_song" or "song_library").."1:01:01:0"
  return table.concat(parts)
end
local function trial(count,round)
  local source=function(i) return source(i==count+2 and -1 or i) end
  for _,name in ipairs({"app","work","imports","music","json"}) do package.loaded[name]=nil end
  package.loaded.music=assert(loadfile(root.."/contingency/managed-music.lua"))()
  local app=require("app")
  local file=put(assert(io.tmpfile()),expected(count,0))
  local bytes=assert(file:seek("end"))
  local reader,model,pending,staged,stats
  local function record(suffix,text)
    if arg[7] and round==1 and (stats.action=="restore" or stats.action=="open") then
      local name=("%s/%s-%03d.%s"):format(arg[7],stats.action,stats.requests,suffix)
      local handle=assert(io.open(name,"wb"))
      assert(handle:write(text)); assert(handle:close())
    end
  end
  local position=0
  local function sample()
    stats.high=math.max(stats.high,heap())
  end
  -- Do not keep a Lua copy of the disk, worker queue or staged data. Sample
  -- with normal GC during the action, then collect at each idle boundary.
  local function send(request)
    assert(not pending)
    sample()
    local op=request:sub(1,1)
    stats[op]=(stats[op] or 0)+#request
    stats.requests=stats.requests+1
    local began=os.clock()
    assert(put(assert(io.open(request_path,"w+b")),request):close())
    record("in",request)
    stats.excluded=stats.excluded+os.clock()-began
    pending=true
    return true
  end
  local function receive()
    assert(pending)
    pending=false
    local began=os.clock()
    local process=assert(io.popen(command,"r"))
    local response=assert(process:read("a"))
    assert(process:close())
    record("out",response)
    stats.excluded=stats.excluded+os.clock()-began
    assert(response:sub(1,1)=="1","Refused synthetic checked request")
    sample()
    return response
  end
  local platform={
    join_parts=join,
    read=function(name)
      assert(name=="library.txt")
      local began=os.clock()
      assert(file:seek("set",0))
      local text=disk(file); stats.full=stats.full+#text
      sample()
      return text
    end,
    library_matches=function(expected)
      stats.compare=stats.compare+#expected
      return disk(file,expected)
    end,
    write=function() error("Unexpected synchronous disk write") end,
    stage_library=function(data)
      assert(not staged)
      stats.staged=stats.staged+#data
      sample()
      local began=os.clock()
      staged=put(assert(io.tmpfile()),data)
      stats.excluded=stats.excluded+os.clock()-began
      return true
    end,
    poll_library=function() return true end,
    finish_library=function(commit)
      if commit then assert(file:close()); file=staged else assert(staged:close()) end
      staged=nil
      return commit
    end,
    application_request=function(request)
      stats.sync=stats.sync+1
      send(request)
      return receive()
    end,
    request_async=send,poll_request=receive,
    choose_file=function() return true end,
    scroll=function(value) position=value end,
    scroll_position=function() return position end,
    present=function(view)
      if not stats.first then
        stats.first=math.floor((os.clock()-stats.start-stats.excluded)*1e6+0.5)
        stats.before_view=stats.sync
        if stats.action=="open" then
          assert(view.title=="Study 1" and view.body==source(1),"Wrong initial chart")
        end
      end
      stats.views=stats.views+1; model=view
      sample()
    end,
  }
  local function measure(action,run)
    stats={views=0,full=0,compare=0,action=action,requests=0,sync=0,staged=0,excluded=0}
    collectgarbage("collect")
    local before=heap()
    stats.high=before
    peak(); stats.start=os.clock()
    run()
    sample()
    for _=1,256 do
      if not pending and not staged then break end
      reader.tick(20)
      sample()
    end
    assert(not pending and not staged  ,"Incomplete "..action)
    local cpu=math.floor((os.clock()-stats.start-stats.excluded)*1e6+0.5)
    local maximum=peak()
    collectgarbage("collect")
    local after=heap()
    print(table.concat({label,round,count,bytes,action,before,after,stats.high,stats.high-before,
      stats.first or -1,stats.before_view or -1,stats.sync,stats.requests,stats.u or 0,stats.c or 0,
      stats.j or 0,stats.v or 0,stats.staged,file_size,maximum-before,cpu,stats.full,stats.compare,stats.views},"\t"))
  end
  local function tap(id,title,body)
    for _,item in ipairs(model.actions) do
      if item.id==id then reader.event(id,title or "",body or ""); return end
    end
    error("Missing "..id.." on "..model.title)
  end
  local function pick(files)
    tap("choose-file")
    reader.event("import-start",tostring(#files),"")
    reader.event("download-draft","","")
    reader.event("incoming-batch","",files)
  end
  local function chart(index)
    assert(model.body==source(index) and #model.spans==200,"Chart or chord count changed")
  end
  local function durable(added)
    assert(file:seek("set",0))
    assert(file:read("a")==expected(count,added),"Saved songbook differs")
  end
  measure("restore",function() reader=app.new(platform); reader.event("resume","","") end)
  durable(0)
  measure("open",function() tap("open:1") end)
  chart(1)
  if arg[7] then assert(file:close()); return end
  measure("songs",function() tap("library") end)
  measure("new",function() tap("new") end)
  assert(model.editable and model.body=="")
  measure("save-new",function() tap("save","Extra 1",source(count+1)) end)
  chart(count+1)
  measure("back",function() tap("library") end)
  measure("import",function() tap("import") end)
  assert(model.editable and model.body=="")
  measure("choose",function() tap("choose-file") end)
  measure("pause",function() reader.event("suspend","","") end)
  measure("selected",function() reader.event("import-start","1","") end)
  measure("resume",function() reader.event("resume","","") end)
  measure("text",function()
    reader.event("download-draft","","")
    reader.event("incoming-batch","",{{title="Extra 2.txt",body=source(count+2)}})
  end)
  assert(model.editable and model.edit_title=="Extra 2" and model.body==source(count+2))
  measure("save-one",function() tap("save",model.edit_title,model.body) end)
  assert(model.body==source(count+2) and #model.spans==4*(file_size//9))
  durable(2)
  measure("songs-again",function() tap("library") end)
  measure("reopen",function() tap("open:"..(count+2)) end)
  assert(model.body==source(count+2) and #model.spans==4*(file_size//9))
  durable(2)
  assert(file:close())
end
print("variant\tround\tsongs\tinitial_bytes\taction\tlua_before_B\tlua_after_B\tlua_sample_high_B\tlua_sample_rise_B\tfirst_model_parent_cpu_us_excluding_transport\tsync_before_model\tsync_total\trequests\tu_bytes\tc_bytes\tj_bytes\tv_bytes\tstaged_bytes\tfile_B\tpeak_rise_B\tparent_cpu_us\tfull_read_B\tcompared_B\tviews")
for round=1,tonumber(arg[4] or "1") do
  for _,count in ipairs(arg[5] and {assert(tonumber(arg[5]))} or {56,560}) do trial(count,round) end
end
assert(os.remove(request_path))
