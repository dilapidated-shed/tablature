-- SPDX-License-Identifier: GPL-3.0-or-later
-- Batch review never mutates the live library. Each accepted chart goes
-- through the same checked import as a single song, including cleanup.
local imports={}
function imports.vacant_id(used,candidate)
  while used[tostring(candidate)] do candidate=candidate+1 end
  return tostring(candidate),candidate+1
end

-- Never cut a UTF-8 character. For a new chart, Cleanup.widget_header
-- requires "Powered By" and widget_body can inspect the next 64 LF lines.
-- Keep that entire interval in one request, even when it exceeds the target.
-- The checked core alone decides what to keep and whether a backup is needed.
function imports.fragments(source,target,cleanup)
  local at=1
  local marker=cleanup and source:find("Powered By",1,true)
  return function()
    if at>#source then return end
    local first=at
    if marker then
      local protected=0
      repeat
        local last=source:find("\n",at,true) or #source
        if marker and marker<=last then
          protected=64
          marker=source:find("Powered By",last+1,true)
        else
          protected=protected-1
        end
        at=last+1
      until at>#source or (at-first>=target and protected<=0)
    elseif at+target<=#source then
      at=assert(utf8.offset(source,0,at+target))
    else at=#source+1 end
    return source:sub(first,at-1),first
  end
end

-- Each request starts from the same immutable input. An unchanged chart
-- reuses the draft. Never commit a partially checked song.
function imports.check_chart(source,cleanup,check_part)
  if #source<=8192 then return check_part(source) end
  local changed,item,kept
  for part,first in imports.fragments(source,8192,cleanup) do
    changed,item=check_part(part)
    if not changed then return end
    assert((item.original_source or item.source)==part,"Inconsistent checked chart fragment")
    if item.original_source then
      assert(cleanup,"An edit changed the original chart")
      if not kept then kept={source:sub(1,first-1)} end
    end
    if kept then kept[#kept+1]=item.source end
  end
  item.source=kept and table.concat(kept) or source
  item.original_source=kept and source or nil
  return changed,item
end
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
  -- Only titles in this selection need an exact-body duplicate index.
  -- Hashing every saved chart here used to read the entire songbook.
  for _,item in ipairs(files) do
    if item.title and not item.error then existing[basename(item.title)]={} end
  end
  for _,song in ipairs(state.songs) do
    used[song.id]=true
    titles[song.title]=true
    local matches=existing[song.title]
    if matches then
      matches[song.source]=song.id
      if song.original_source then matches[song.original_source]=song.id end
    end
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
        id,next_id=imports.vacant_id(used,next_id)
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
  -- The existing collection was checked before review. It stays immutable.
  -- Include every new song and every existing ID used by this import in the
  -- joint check, without asking the core to parse every old title again.
  local index,include={},{}
  for _,song in ipairs(base.songs) do
    index[song.id]=song
    table.insert(candidate.songs,song)
  end
  if candidate.session.id and candidate.session.id ~= "" then
    assert(index[candidate.session.id],"Unknown selected song")
    include[candidate.session.id]=true
  end
  for _,list in ipairs(base.setlists) do table.insert(candidate.setlists,list) end
  for i,song in ipairs(batch.songs) do
    assert(not index[song.id],"Import would replace a saved song")
    progress(i)
    local _,item=imports.check_chart(song.source,base.auto_cleanup,function(part)
      local changed=checked(submit,command(empty(),"save-chart",song.id,song.title,part),decode)
      local record=changed.songs[1]
      assert(#changed.songs == 1 and record.id == song.id and record.title == song.title and
        (record.original_source or record.source) == part,"Inconsistent checked song")
      return changed,record
    end)
    index[item.id],include[item.id]=item,true
    table.insert(candidate.songs,item)
  end
  for i,list in ipairs(batch.lists) do
    progress(i+#batch.songs)
    local input,seen=empty(),{}
    for _,id in ipairs(list.ids) do
      assert(index[id],"Unknown song in setlist")
      include[id]=true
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
  local structure=empty()
  structure.session=candidate.session
  for i=1,#batch.lists do structure.setlists[i]=candidate.setlists[#base.setlists+i] end
  structure.key_interval,structure.display_key=candidate.key_interval,candidate.display_key
  for _,item in ipairs(candidate.songs) do
    if include[item.id] then
      table.insert(structure.songs,{id=item.id,title=item.title,source="",original_source=item.original_source and ""})
    end
  end
  local expected=encode(structure)
  assert(submit("v"..expected) == "1"..expected,"Import validation failed")
  return candidate
end
return imports
