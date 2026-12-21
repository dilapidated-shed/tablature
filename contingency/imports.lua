-- SPDX-License-Identifier: GPL-3.0-or-later
-- Batch review never mutates the live library. Each accepted chart goes
-- through the same checked import as a single song, including cleanup.
local imports={}
local function basename(name)
  return (name:gsub("^.*[/\\:]",""):gsub("%.[Tt][Xx][Tt]$",""):gsub("%.[Pp][Ll]$",""))
end
local function unique(names,name)
  local candidate,n=name,2
  while names[candidate] do candidate=name.." ("..n..")"; n=n+1 end
  names[candidate]=true
  return candidate
end
local function add_name(index,key,id)
  if index[key] == nil then index[key]=id
  elseif index[key] ~= id then index[key]=false end
end
local function invalid(item)
  if item.error then return item.error end
  if not item.body or not utf8.len(item.body) or item.body:find("[%z\1-\8\11\14-\31]") then return "Not UTF-8 text" end
  if not item.body:find("%S") then return "Empty file" end
  if item.body:match("^%s*https://%S+%s*$") then return "Import this link separately" end
  if not item.title or not utf8.len(item.title) or item.title:find("%c") or
      not basename(item.title):find("%S") then return "Invalid filename" end
end

function imports.review(files,state)
  local result={songs={},lists={},skipped={},count=0}
  local used,titles,existing,by_name,chosen,lists={},{},{},{},{},{}
  for _,song in ipairs(state.songs) do
    used[song.id]=true
    titles[song.title]=true
    existing[song.title]=existing[song.title] or {}
    existing[song.title][song.source]=song.id
    if song.original_source then existing[song.title][song.original_source]=song.id end
    add_name(by_name,basename(song.title),song.id)
  end
  for _,list in ipairs(state.setlists) do lists[list.name]=true end
  local function skip(item,why)
    local name=item.title and utf8.len(item.title) and item.title:gsub("%c"," ") or "File"
    table.insert(result.skipped,name.." — "..why)
  end
  local later,next_id={},1
  for _,file in ipairs(files) do
    local reason=invalid(file)
    if reason then skip(file,reason)
    elseif file.title:lower():match("%.pl$") then later[#later+1]=file
    else
      local name=basename(file.title)
      local matches=existing[name] or {}
      local id=matches[file.body]
      if id then skip(file,"Already included")
      else
        while used[tostring(next_id)] do next_id=next_id+1 end
        id=tostring(next_id)
        used[id]=true
        matches[file.body]=id
        existing[name]=matches
        table.insert(result.songs,{id=id,title=unique(titles,name),source=file.body})
      end
      add_name(chosen,name,id)
    end
  end
  -- Resolve .pl files after all charts, even when the provider lists them first.
  -- Never silently pick one of two charts with the same original filename.
  for _,file in ipairs(later) do
    local ids,problem={}
    for line in file.body:gmatch("[^\r\n]+") do
      local name=basename(line)
      local id=chosen[name]
      if id == nil then id=by_name[name] end
      if not id then problem=(id == false and "Ambiguous song " or "Missing song ")..name; break end
      ids[#ids+1]=id
    end
    if problem then skip(file,problem)
    else table.insert(result.lists,{name=unique(lists,basename(file.title)),ids=ids}) end
  end
  result.count=#result.songs+#result.lists
  local lines={}
  if #result.songs > 0 then
    table.insert(lines,"Songs ("..#result.songs..")")
    for _,item in ipairs(result.songs) do table.insert(lines,item.title) end
  end
  if #result.lists > 0 then
    table.insert(lines,"Setlists ("..#result.lists..")")
    for _,item in ipairs(result.lists) do table.insert(lines,item.name) end
  end
  if #result.skipped > 0 then
    table.insert(lines,"Skipped ("..#result.skipped..")")
    for _,line in ipairs(result.skipped) do table.insert(lines,line) end
  end
  result.text=table.concat(lines,"\n")
  return result
end

local function checked(submit,request,decode)
  local reply=assert(submit(request))
  if reply:sub(1,1) ~= "1" then error(reply:sub(2),0) end
  return decode(reply:sub(2))
end

function imports.prepare(batch,base,submit,command,encode,decode,progress)
  local function empty()
    return {songs={},setlists={},size=base.size,speed=base.speed,instrument=base.instrument,
      auto_cleanup=base.auto_cleanup,session={id="",screen="song_library"}}
  end
  local candidate=empty()
  candidate.key_interval,candidate.display_key=base.key_interval,base.display_key
  candidate.session={id=base.session.id,screen="song_library",shift=base.session.shift,
    capo=base.session.capo,scroll=base.session.scroll}
  for _,song in ipairs(base.songs) do table.insert(candidate.songs,song) end
  for _,list in ipairs(base.setlists) do table.insert(candidate.setlists,list) end
  for i,song in ipairs(batch.songs) do
    progress(i)
    local changed=checked(submit,command(empty(),"save-chart",song.id,song.title,song.source),decode)
    local item=changed.songs[1]
    assert(#changed.songs == 1 and item.id == song.id and item.title == song.title and
      (item.original_source or item.source) == song.source,"Inconsistent checked song")
    table.insert(candidate.songs,item)
  end
  for i,list in ipairs(batch.lists) do
    progress(i+#batch.songs)
    local input,seen=empty(),{}
    for _,id in ipairs(list.ids) do
      if not seen[id] then
        table.insert(input.songs,{id=id,title="",source=""})
        seen[id]=true
      end
    end
    local changed=checked(submit,command(input,"setlist",list.name,table.concat(list.ids,"\n")),decode)
    local item=changed.setlists[1]
    assert(#changed.setlists == 1 and item.name == list.name and #item.ids == #list.ids)
    for index,id in ipairs(list.ids) do assert(item.ids[index] == id,"Changed setlist order") end
    table.insert(candidate.setlists,item)
  end
  -- Validate IDs, ordering, associations, settings and session together. The
  -- existing immutable text was admitted before the picker opened. New text
  -- and exact originals above already passed through checked save-chart.
  local structure=empty()
  structure.session,structure.setlists=candidate.session,candidate.setlists
  structure.key_interval,structure.display_key=candidate.key_interval,candidate.display_key
  for i,item in ipairs(candidate.songs) do
    structure.songs[i]={id=item.id,title=item.title,source="",original_source=item.original_source and ""}
  end
  local expected=encode(structure)
  assert(submit("v"..expected) == "1"..expected,"Import validation failed")
  return candidate
end
return imports
