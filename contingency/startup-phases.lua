-- SPDX-License-Identifier: GPL-3.0-or-later
-- Host CPU only. Fresh Lua modules, warm filesystem, real synthetic file read.
-- Stop before *any* worker reply. A callback is not a frame or touch dispatch.
local root,path=assert(arg[1]),os.tmpname()
local load_app=assert(loadfile(root.."/contingency/app.lua"))
package.path=root.."/contingency/?.lua"
package.loaded.music=assert(loadfile(root.."/contingency/managed-music.lua"))()
local encode=load_app().encode
local function fixture(n,reader)
  local songs={}
  for i=1,n do
    songs[i]={id=tostring(i),title="Song "..i,
      source=i==1 and "Am G\r\n🧪 verse\n" or ("C\n"..("Verse "..i.."\n"):rep(160))}
  end
  return encode({size=21,speed=20,instrument="Guitar",songs=songs,setlists={},
    session={id=reader and "1" or "",screen=reader and "reading_song" or "song_library",
      scroll=reader and 46 or 0,shift=reader and 2 or 0,capo=0}})
end
local function usec(seconds) return math.floor(seconds*1000000+0.5) end
local function measure(round,name,bytes,tap)
  if bytes then
    local file=assert(io.open(path,"wb")); assert(file:write(bytes)); assert(file:close())
  end
  local view,first,pending,read_time,position,views=nil,nil,nil,nil,0,0
  local platform={
    read=function(request)
      assert(request=="library.txt" and (read_time==nil or not bytes))
      local start=os.clock()
      if not bytes then
        local missing,_,errno=io.open(path..".absent","rb")
        assert(not missing and errno==2)
        read_time=read_time or (os.clock()-start)
        return nil
      end
      local input=assert(io.open(path,"rb"))
      local raw=assert(input:read("a")); assert(input:close())
      read_time=os.clock()-start
      return raw
    end,
    write=function() error("Unexpected write during preview") end,
    stage_library=function() error("Write before validation") end,
    application_request=function() error("Unexpected synchronous check") end,
    request_async=function(command)
      assert(not pending and first)
      pending=command
      return true
    end,
    present=function(model)
      view=model; first=first or os.clock(); views=views+1
    end,
    scroll=function(value) position=value end,scroll_position=function() return position end
  }
  package.loaded.music=nil; package.loaded.work=nil; package.loaded.app=nil
  collectgarbage("collect")
  local start=os.clock()
  package.loaded.music=assert(loadfile(root.."/contingency/managed-music.lua"))()
  local app=require("app")
  local loaded=os.clock()
  local reader=app.new(platform)
  reader.event("resume","","")
  local resumed=os.clock()
  assert(views==1 and pending)
  local elapsed="-"
  if tap then
    local button=false
    for _,action in ipairs(view.actions) do if action.id==tap then button=true end end
    assert(button,"Missing early tap target")
    local began=os.clock()
    reader.event(tap,"","")
    local finished=os.clock()
    assert(views==2)
    if tap=="new" then assert(view.editable and view.body=="")
    elseif tap=="library" then assert(view.actions[1].id=="back-reader")
    else assert(view.title=="Song 1" and view.body=="Am G\r\n🧪 verse\n") end
    elapsed=usec(finished-began)
  else assert(#view.actions==0) end
  print(table.concat({round,name,bytes and #bytes or 0,usec(loaded-start),usec(read_time),
    usec(first-loaded-read_time),usec(first-start),usec(resumed-start),
    pending:sub(1,1),#pending,tap or "-",elapsed},"\t"))
end
print("round\tcase\tbytes\tmodules_us\tread_us\tnew_to_model_ex_read_us\tmodel_us\tresume_us\tqueued\trequest_bytes\tverified_input\tcallback_us")
local samples={{"missing",false,"new"},{"saved-empty",fixture(0,false)},{"list-2",fixture(2,false),"open:1"},
  {"reader-2",fixture(2,true),"library"},{"list-56",fixture(56,false),"open:1"},
  {"reader-56",fixture(56,true),"library"},{"reader-560",fixture(560,true),"library"}}
for round=1,15 do
  for i=1,#samples do measure(round,table.unpack(samples[round%2==1 and i or #samples+1-i])) end
end
assert(os.remove(path))
