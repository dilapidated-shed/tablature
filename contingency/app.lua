-- SPDX-License-Identifier: GPL-3.0-or-later
-- Android presentation and transport; the candidate requires checked Idriç
-- musical operations and reader transitions. The legacy host reference remains
-- available only for retained comparison tests.
local music=require("music")
local header="ChordReader/Idric/1\n"
local function field(text) return assert(utf8.len(text))..":"..text end
local function basename(name) return name:gsub("^.*[/\\:]",""):gsub("%.txt$",""):gsub("%.pl$","") end
local function lines(text)
  local result={}
  for line in (text:gsub("\r\n","\n"):gsub("\r","\n").."\n"):gmatch("(.-)\n") do
    if line ~= "" then result[#result+1]=line end
  end
  return result
end
-- Keep references to the immutable songs. Only their small field headers
-- need allocating again when a collection changes. The two outside slots
-- belong to settings and session, so a save has just one full concatenation.
local function record_parts(state,index_only)
  local pieces={""}
  for _, song in ipairs(state.songs) do
    if index_only then
      pieces[#pieces+1]="S"..field(song.id).."0:0:"
    else
      pieces[#pieces+1]="S"..field(song.id)..field(song.title)..assert(utf8.len(song.source))..":"
      pieces[#pieces+1]=song.source
    end
  end
  for _, song in ipairs(state.songs) do
    if index_only then
      if song.backup_first or rawget(song,"original_source") ~= nil then
        pieces[#pieces+1]="O"..field(song.id).."0:"
      end
    elseif song.original_source ~= nil then
      pieces[#pieces+1]="O"..field(song.id)..assert(utf8.len(song.original_source))..":"
      pieces[#pieces+1]=song.original_source
    end
  end
  for _, list in ipairs(state.setlists) do
    pieces[#pieces+1]="L"..field(list.name)..field(tostring(#list.ids))
    for _, id in ipairs(list.ids) do pieces[#pieces+1]=field(id) end
  end
  pieces[#pieces+1]=""
  return pieces
end
local function records(state) return table.concat(record_parts(state)) end
local function encode(state,block,join)
  local prefix=header.."P"..field(tostring(state.size))..field(tostring(state.speed))..
    field(state.instrument).."A"..field(state.auto_cleanup == false and "0" or "1")
  local pieces={}
  if state.session then
    local session=state.session
    pieces[#pieces+1]="R"..field(session.id or "")..field(session.screen or "song_library")..
      field(tostring(session.shift or 0))..field(tostring(session.capo or 0))..field(tostring(session.scroll or 0))
  end
  if state.key_interval then
    pieces[#pieces+1]="K"..field(tostring(state.key_interval.letters))..field(tostring(state.key_interval.semitones))
    if state.key_interval.source_key and state.key_interval.destination_key then
      pieces[#pieces+1]="T"..field(music.print_key(state.key_interval.source_key))..
        field(music.print_key(state.key_interval.destination_key))
    end
  end
  if state.display_key then
    pieces[#pieces+1]="H"..field(music.print_key(state.display_key))
  end
  local suffix=table.concat(pieces)
  if block == "" then return prefix..suffix end
  local parts=block or record_parts(state)
  parts[1],parts[#parts]=prefix,suffix
  return (join and join(parts)) or table.concat(parts)
end
-- On restore keep ranges in the immutable snapshot. A preview needs
-- the current chart while its cleanup backup can stay in the snapshot.
local function chart_ranges(raw)
  local offset=0
  local ranges={}
  -- On first navigation keep one shared record block for later
  -- session-only saves. Unopened songs still point into this block.
  function ranges.detach()
    offset=ranges.first-1
    raw=raw:sub(ranges.first,ranges.last)
    ranges.detach=nil
    return {"",raw,""}
  end
  function ranges.__index(song,key)
    if key=="source" and song.chart_first then
      song.source=raw:sub(song.chart_first-offset,song.chart_last-offset)
    elseif key=="original_source" and song.backup_first then
      song.original_source=raw:sub(song.backup_first-offset,song.backup_last-offset)
    else return nil end
    return rawget(song,key)
  end
  function ranges.__newindex(song,key,value)
    -- A read or an explicit replacement (including nil) retires just
    -- that range. A later lookup must never resurrect the old bytes.
    rawset(song,key,value)
    if key=="source" then song.chart_first,song.chart_last=nil,nil
    elseif key=="original_source" then song.backup_first,song.backup_last=nil,nil
    else return end
    if not rawget(song,"chart_first") and not rawget(song,"backup_first") then setmetatable(song,nil) end
  end
  return ranges
end
local function decode(raw,defer_keys,lazy)
  assert(raw:sub(1,#header) == header,"Unrecognised library header")
  local state={songs={},setlists={},size=20,speed=24,instrument="Guitar",auto_cleanup=true}
  local position=#header+1
  local ranges=lazy and chart_ranges(raw)
  local compact,from,canonical=lazy and {},1,true
  local function read_field(opaque,range)
    local ending=assert(raw:find(":",position,true),"Missing field length")
    local count=assert(tonumber(raw:sub(position,ending-1):match("^%d+$")),"Invalid field length")
    local first=ending+1
    local after=assert(utf8.offset(raw,count+1,first),"Truncated field")
    assert(utf8.len(raw,first,after-1) == count,"Truncated UTF-8 field")
    if compact and opaque then
      canonical=canonical and tostring(count)==raw:sub(position,ending-1)
      compact[#compact+1]=raw:sub(from,position-1)
      compact[#compact+1]="0:"
      from=after
    end
    position=after
    if range then return first,after-1 end
    return raw:sub(first,after-1)
  end
  local identifiers={}
  while position <= #raw do
    local kind=raw:sub(position,position); position=position+1
    if kind == "P" then
      state.size=assert(tonumber(read_field())); state.speed=assert(tonumber(read_field())); state.instrument=read_field()
    elseif kind == "A" then
      local enabled=read_field()
      assert(enabled == "0" or enabled == "1","Invalid automatic cleanup preference")
      state.auto_cleanup=enabled == "1"
      if ranges then ranges.first=position end
    elseif kind == "S" then
      local id=read_field(); assert(not identifiers[id],"Duplicate song identifier")
      local song={id=id,title=read_field(true)}
      if ranges then
        song.chart_first,song.chart_last=read_field(true,true)
        setmetatable(song,ranges)
      else song.source=read_field() end
      state.songs[#state.songs+1]=song; identifiers[id]=song
    elseif kind == "O" then
      local id=read_field()
      local song=assert(identifiers[id],"Original chart refers to an unknown song")
      assert(not song.backup_first and song.original_source == nil,"Duplicate original chart")
      if ranges then song.backup_first,song.backup_last=read_field(true,true)
      else song.original_source=read_field() end
    elseif kind == "L" then
      local list={name=read_field(),ids={}}
      local count=assert(tonumber(read_field()))
      assert(count >= 0 and math.floor(count) == count,"Invalid setlist length")
      for _=1,count do list.ids[#list.ids+1]=read_field() end
      state.setlists[#state.setlists+1]=list
    elseif kind == "R" then
      if ranges then ranges.last=position-2 end
      state.session={id=read_field(),screen=read_field(),shift=assert(tonumber(read_field())),
        capo=assert(tonumber(read_field())),scroll=assert(tonumber(read_field()))}
      assert(state.session.id == "" or identifiers[state.session.id],"Stored reader refers to an unknown song")
    elseif kind == "K" then
      state.key_interval={letters=assert(tonumber(read_field())),semitones=assert(tonumber(read_field()))}
    elseif kind == "T" then
      local source,destination=read_field(),read_field()
      if defer_keys then
        -- Opaque spellings until the worker checks their agreement with K.
        local interval=assert(state.key_interval,"Missing written interval")
        interval.source_key,interval.destination_key={source=source},{source=destination}
      else
        local interval,problem=music.key_interval(source,destination)
        assert(interval,problem)
        assert(state.key_interval and state.key_interval.letters == interval.letters and
          state.key_interval.semitones == interval.semitones,"Stored keys disagree with the written interval")
        state.key_interval=interval
      end
    elseif kind == "H" then
      local spelling=read_field()
      if defer_keys then state.display_key={source=spelling}
      else state.display_key=assert(music.parse_key(spelling)) end
    else error("Unknown stored library record "..kind) end
  end
  assert(state.size >= 8 and state.size <= 96 and state.speed >= 0,"Invalid reader settings")
  assert(state.instrument == "Guitar" or state.instrument == "Ukulele","Invalid instrument")
  if compact and canonical then
    compact[#compact+1]=raw:sub(from)
    return state,table.concat(compact),ranges
  end
  return state
end
local function html_entities(text)
  local named={amp="&",lt="<",gt=">",quot='"',apos="'",nbsp=" "}
  return (text:gsub("&(#?[%w]+);",function(entity)
    if named[entity] then return named[entity] end
    local scalar=entity:match("^#x(%x+)$") or entity:match("^#X(%x+)$")
    scalar=scalar and tonumber(scalar,16) or tonumber(entity:match("^#(%d+)$"))
    if scalar and scalar <= 0x10ffff and not (scalar >= 0xd800 and scalar <= 0xdfff) then return utf8.char(scalar) end
    return "&"..entity..";"
  end))
end
local function https_url(text)
  -- A draft can have a long whitespace-only section. Avoid backtracking
  -- over that section for every possible end of the trimmed substring.
  return text:match('^%s*(https://[^%s<>"\0]+)%s*$')
end
local function online_chart(raw)
  local lower=raw:lower()
  if not lower:find("<html",1,true) and not lower:find("<!doctype",1,true) and
    not lower:find("<pre[%s>]") and not lower:find("data%-content%s*=") then return raw end
  local first=lower:find("<pre[%s>]")
  local ending=first and lower:find(">",first,true)
  if ending then
    local closing=lower:find("</pre%s*>",ending+1)
    if closing then
      local chart=raw:sub(ending+1,closing-1):gsub("<[bB][rR]%s*/?%s*>","\n")
      return html_entities(chart:gsub("<[^>]+>",""))
    end
  end
  local _,opening=lower:find("data%-content%s*=%s*['\"]")
  local quote=opening and raw:sub(opening,opening)
  local closing=opening and raw:find(quote,opening+1,true)
  local encoded=closing and raw:sub(opening+1,closing-1)
  if encoded then
    local content=require("json").decode(html_entities(encoded))
    local store=type(content) == "table" and content.store
    local page=type(store) == "table" and store.page
    local data=type(page) == "table" and page.data
    local tab=type(data) == "table" and data.tab_view
    local wiki=type(tab) == "table" and tab.wiki_tab
    local source=type(wiki) == "table" and wiki.content
    if type(source) == "string" then return source:gsub("%[ch%]","["):gsub("%[/ch%]","]"):gsub("%[/?tab%]","") end
  end
  return nil,"This page has no supported preformatted chord chart; share or paste the chart text"
end

local function command(input,event,first,second,third)
  third=third or ""
  return "u"..field(encode(input))..field(event)..field(first or "")..field(second or "")..
    assert(utf8.len(third))..":"..third
end
local metadata_events={up=true,down=true,["capo-up"]=true,["capo-down"]=true,
  key=true,["display-key"]=true,["clear-display-key"]=true,speed=true,size=true,
  instrument=true,["auto-cleanup"]=true,open=true}
local function new(platform)
  music.use_idric(platform.pitch_up,platform.pitch_down,platform.accidental_symbol,platform.application_request)
  local work=platform.request_async and require("work")(platform)
  local opening
  local state={songs={},setlists={},size=20,speed=24,instrument="Guitar",auto_cleanup=true}
  local raw=platform.read("library.txt")
  -- A new installation offers editable controls immediately. A saved
  -- session exposes only preview actions until its worker checks the file.
  if not raw and platform.require_core then platform.require_core() end
  local function creating()
    return not raw and work and platform.stage_library ~= nil
  end
  local initializing=false
  -- A decoded external or startup snapshot is checked once before short-circuiting.
  local raw_checked=false
  local checked_transition=nil
  -- The managed path replaces whole collections on every content change.
  -- Only a checked, immutable pair may contribute cached record bytes.
  local admitted
  local function admit(bytes,parts)
    if platform.application_request and (not admitted or admitted.songs ~= state.songs or
        admitted.setlists ~= state.setlists) then
      local index={}
      for _,song in ipairs(state.songs) do index[song.id]=song end
      admitted={songs=state.songs,setlists=state.setlists,index=index}
    end
    if admitted and bytes then
      admitted.metadata,admitted.bytes=encode(state,""),bytes
      if parts then admitted.block=parts end
    end
  end
  local function known_records()
    return admitted and admitted.songs == state.songs and admitted.setlists == state.setlists
  end
  local function empty_first_run()
    return creating() and #state.songs == 0 and #state.setlists == 0
  end
  local function saved_records()
    if not admitted.block then
      admitted.block=admitted.ranges and admitted.ranges.detach() or record_parts(state)
      admitted.ranges=nil
    end
    return admitted.block
  end
  local function snapshot()
    if not known_records() then return encode(state) end
    local metadata=encode(state,"")
    if admitted.metadata ~= metadata then
      local bytes=encode(state,saved_records(),platform.join_parts)
      admitted.bytes=bytes == raw and raw or bytes
      admitted.metadata=metadata
    end
    return admitted.bytes
  end
  local locked,notice=false,""
  local saved_index,saved_ranges
  if raw then
    local passed,loaded,index,ranges=pcall(decode,raw,work and true,work and true)
    saved_index,saved_ranges=index,ranges
    if passed then state=loaded else locked=true; notice="Stored library could not be read. Its bytes have been preserved: "..tostring(loaded) end
  end
  local session=state.session or {}
  local selected=session.id and session.id ~= "" and session.id or nil
  local mode,current_setlist=selected and "reader" or "library",nil
  if session.screen == "preferences" then mode="settings"
  elseif session.screen == "setlist_library" then mode="setlists"
  elseif session.screen == "song_library" then mode="library" end
  local shift,capo,scrolling,scroll,remainder=session.shift or 0,session.capo or 0,false,session.scroll or 0,0
  local draft_title,draft_body,editing_id="","",nil
  local download_serial,pending_download,pending_pick=0,nil,nil
  local selection,batch
  local saving,writing
  local page,page_size=1,24
  local selected_chord,variation=nil,1
  -- Reader panels are temporary. Their buttons never belong to the chart's
  -- scrolling content or to the saved reader session.
  local panel,return_mode=nil,nil
  -- Render results are owned by checked Idriç; this only caches their transport.
  local cached_chart=nil
  local chart_revision=0
  local presentation_ready=false
  local pending_song_delete,pending_setlist_delete=nil,nil
  local pending_setlist_delete_name=nil
  local dictionaries,custom={},{}
  local function custom_name(instrument) return instrument == "Guitar" and "custom-guitar.crd" or "custom-ukulele.crd" end
  local function fingerings(instrument)
    if custom[instrument] then return custom[instrument] end
    local entries={}
    local content=platform.read(custom_name(instrument))
    if content then for _,line in ipairs(lines(content)) do
      local spelling,positions=line:match("^(.-):%s*(.-)$")
      local chord=spelling and music.parse(spelling)
      if chord then
        local frets={}
        for fret in positions:gmatch("[^%-]+") do frets[#frets+1]=tonumber(fret) or -1 end
        local key=music.print(chord)
        if #frets == (instrument == "Guitar" and 6 or 4) then
          entries[key]=entries[key] or {}
          table.insert(entries[key],frets)
        end
      end
    end end
    custom[instrument]=entries
    return entries
  end
  local function save_custom()
    local output,keys={},{}
    for key in pairs(custom[state.instrument]) do keys[#keys+1]=key end
    table.sort(keys)
    for _,key in ipairs(keys) do
      for _,frets in ipairs(custom[state.instrument][key]) do
        local values={}
        for _,fret in ipairs(frets) do values[#values+1]=fret < 0 and "x" or tostring(fret) end
        output[#output+1]=key..": "..table.concat(values,"-")
      end
    end
    return platform.write(custom_name(state.instrument),table.concat(output,"\n").."\n")
  end
  local left_handed
  local function is_left_handed()
    if left_handed == nil then left_handed=platform.read("laterality.txt") == "left" end
    return left_handed
  end
  local function song_by_id(id)
    if known_records() then return admitted.index[id] end
    for _,song in ipairs(state.songs) do if song.id == id then return song end end
  end
  local function selected_song() return song_by_id(selected) end
  local function viewport_position()
    -- Android top-edge overscroll is transient presentation state. The checked
    -- reader stores a nonnegative document position, not that edge displacement.
    return math.max(0,platform.scroll_position())
  end
  local function capture_session()
    local screens={library="song_library",reader="reading_song",diagram="reading_song",settings="preferences",
      setlists="setlist_library",setlist="setlist_library",["setlist-edit"]="setlist_library",custom="reading_song",
      edit="editing_song",import="online_search",batch="online_search",["confirm-delete-song"]="reading_song",
      ["confirm-delete-setlist"]="setlist_library"}
    state.session={id=selected,screen=screens[mode] or "song_library",shift=shift,capo=capo,scroll=scroll}
  end
  local function projection(target)
    local input={songs={},setlists={},session=state.session,size=state.size,
      speed=state.speed,instrument=state.instrument,auto_cleanup=state.auto_cleanup,
      key_interval=state.key_interval,display_key=state.display_key}
    if selected and selected_song() then input.songs[1]={id=selected,title="",source=""} end
    if target and target ~= selected and song_by_id(target) then
      input.songs[#input.songs+1]={id=target,title="",source=""}
    end
    return input
  end
  local function apply_transition(changed,encoded,parts)
    state=changed
    admit(encoded,parts)
    checked_transition=encoded
    local session=assert(state.session,"Checked reader omitted its session")
    selected=session.id ~= "" and session.id or nil
    shift,capo,scroll=session.shift,session.capo,session.scroll
    return true
  end
  local function transition(event,first,second,third,submit)
    assert(platform.application_request,"Checked reader transitions are unavailable")
    capture_session()
    local input=state
    local content,append,parts
    if known_records() and metadata_events[event] then
      input=projection(event == "open" and first)
    elseif (known_records() or empty_first_run()) and
        (event == "save-chart" or event == "clean-up" or event == "revert-original") then
      -- Use the same first vacant decimal identifier as batch import. Only
      -- an admitted, immutable collection can establish that it is unused.
      content=event == "save-chart" and first or selected
      append=content == ""
      input=projection()
      if append then
        first=require("imports").vacant_id(admitted and admitted.index or {},1)
      elseif event == "save-chart" then
        -- An explicit edit replaces title and text but cannot replace the
        -- first cleanup backup. The checked core needs only proof of existence.
        assert(song_by_id(content),"Missing song to edit")
        input=projection(content)
      else
        input.songs={}
        for _,record in ipairs(state.songs) do
          if record.id == content then input.songs[#input.songs+1]=record
          elseif record.id == selected then input.songs[#input.songs+1]={id=record.id,title="",source=""} end
        end
      end
    elseif known_records() and (event == "setlist" or event == "remove-setlist") then
      input=projection()
      for i,record in ipairs(state.songs) do input.songs[i]={id=record.id,title="",source=""} end
      input.setlists=state.setlists
    end
    local encoded,changed,updated
    local function request(body)
      local reply=assert((submit or platform.application_request)(command(input,event,first,second,body)))
      assert(reply:sub(1,1) == "0" or reply:sub(1,1) == "1","Invalid checked reader reply")
      if reply:sub(1,1) == "0" then notice=reply:sub(2); return false end
      encoded=reply:sub(2)
      local result=decode(encoded)
      assert(result.session,"Checked reader omitted its session")
      return result
    end
    local function check_chart_part(body)
      local result=request(body)
      if not result then return false end
      local id=result.session.id
      local item
      assert(#result.songs == #input.songs+(append and 1 or 0) and #result.setlists == 0)
      for i,record in ipairs(result.songs) do
        if record.id == id then item=record
        else assert(record.id == input.songs[i].id and record.title == "" and
          record.source == "" and not record.original_source) end
      end
      assert(item and ((append and not song_by_id(id)) or (content == id and song_by_id(id))))
      if event == "save-chart" then
        assert(id == first and item.title == second and (item.original_source or item.source) == body,
          "Inconsistent checked chart")
        assert(not item.original_source or (append and state.auto_cleanup),"Unexpected cleanup backup")
      end
      return result,item
    end
    if content and event == "save-chart" then
      changed,updated=require("imports").check_chart(third,append and state.auto_cleanup,check_chart_part)
    elseif content then changed,updated=check_chart_part(third)
    else changed=request(third) end
    if not changed then return false end
    if content then
      local songs={}
      for i,record in ipairs(state.songs) do songs[i]=record end
      local id=changed.session.id
      if append then
        table.insert(songs,updated)
      else
        if event == "save-chart" then
          updated.original_source=song_by_id(id).original_source
        end
        for i,record in ipairs(songs) do if record.id == id then songs[i]=updated end end
      end
      changed.songs,changed.setlists=songs,state.setlists
      parts=record_parts(changed)
      encoded=encode(changed,parts,platform.join_parts)
    elseif input ~= state and (event == "setlist" or event == "remove-setlist") then
      assert(records({songs=input.songs,setlists={}}) == records({songs=changed.songs,setlists={}}))
      changed.songs=state.songs
      encoded=encode(changed)
    elseif input ~= state then
      assert(records(changed) == records(input),"Reader transition changed projected records")
      changed.songs,changed.setlists=state.songs,state.setlists
      encoded=encode(changed,saved_records(),platform.join_parts)
    end
    if submit then return {state=changed,bytes=encoded,parts=parts} end
    return apply_transition(changed,encoded,parts)
  end
  -- On ordinary navigation the last checked session wins. Submit at most
  -- one disk operation at once, even if the user keeps tapping transpose.
  -- raw always describes the file that has actually been published.
  local navigation,allow_navigation
  local function cancel_navigation()
    if navigation then platform.finish_library(false); navigation=nil end
  end
  local storage_changed=false
  local conflict_notice="The songbook changed or could not be read. Reopen it before saving."
  local function current_file(expected)
    if expected and platform.library_matches then
      local readable,same=pcall(platform.library_matches,expected)
      storage_changed=raw ~= expected or not readable or not same
    else
      local readable,latest=pcall(platform.read,"library.txt")
      storage_changed=raw ~= expected or not readable or latest ~= expected
    end
    if storage_changed then cancel_navigation() end
    return not storage_changed
  end
  local function queue_navigation(bytes)
    if navigation then navigation.latest=bytes; return true end
    if not platform.stage_library(bytes) then return false end
    navigation={staged=bytes,latest=bytes}
    return true
  end
  local still_empty
  local function reviewing_draft()
    return mode == "edit" or mode == "import" or mode == "setlist-edit" or mode == "batch"
  end
  local function unchanged_under_editor()
    if not (work and platform.stage_library and reviewing_draft() and raw_checked and
        known_records() and not navigation and admitted.bytes == raw) then return false end
    -- The Android picker itself pauses the Activity. Preserve the last
    -- durable screen if only a transient draft has been opened. A changed
    -- position, preference, song or pending navigation still needs a flush.
    local prior=state.session
    return prior and (prior.id or "") == (selected or "") and prior.shift == shift and
      prior.capo == capo and prior.scroll == scroll and admitted.metadata == encode(state,"")
  end
  local function save()
    if locked or opening or saving or writing or initializing then return false end
    -- A lifecycle flush after a refused draft must not overwrite the file
    -- whose replacement caused the refusal.
    if storage_changed then notice=conflict_notice; return false end
    if unchanged_under_editor() then return true end
    capture_session()
    local encoded=snapshot()
    if not allow_navigation or encoded == raw then cancel_navigation() end
    if raw_checked and encoded == raw then return true end
    -- A successful checked transition already validated and encoded its output.
    -- A Lua-side change to any persisted field still requires validation.
    if platform.application_request and encoded ~= checked_transition then
      checked_transition=nil
      local compact=known_records() and encode(projection())
      local checked=assert(platform.application_request("v"..(compact or encoded)))
      if checked:sub(1,1) ~= "1" then notice=checked:sub(2); return false end
      if compact then
        if checked:sub(2) ~= compact then notice="Reader settings changed during validation"; return false end
      elseif creating() and checked:sub(2) ~= encoded then
        notice="Could not verify the first songbook. Nothing was saved."
        return false
      else
        encoded=checked:sub(2)
        if encoded == snapshot() then admit(encoded) end
      end
    end
    if encoded == raw then raw_checked=true; return true end
    if allow_navigation and raw_checked and queue_navigation(encoded) then return true end
    if creating() and not still_empty() then return false end
    if not platform.write("library.txt",encoded) then notice="Saving failed; existing data was retained"; return false end
    raw=encoded
    raw_checked=true
    return true
  end
  local function dictionary()
    if dictionaries[state.instrument] then return dictionaries[state.instrument] end
    if platform.application_request then
      local asset=state.instrument == "Guitar" and "guitar-index.tsv" or "ukulele-index.tsv"
      local data=assert(platform.asset(asset),"Missing checked dictionary index")
      local header="ChordReader/dictionary-index/1\n"
      assert(data:sub(1,#header) == header,"Invalid checked dictionary index header")
      local entries={}
      for row in data:sub(#header+1):gmatch("([^\n]+)\n") do
        local key,positions=row:match("^([^\t]+)\t(.+)$")
        assert(key,"Invalid checked dictionary row")
        local frets={}
        for position in positions:gmatch("[^,]+") do
          local fret=position == "x" and -1 or assert(tonumber(position),"Invalid indexed fret")
          assert(fret >= -1 and math.floor(fret) == fret,"Invalid indexed fret")
          frets[#frets+1]=fret
        end
        assert(#frets == (state.instrument == "Guitar" and 6 or 4),"Invalid indexed string count")
        entries[key]=entries[key] or {}; entries[key][#entries[key]+1]=frets
      end
      dictionaries[state.instrument]=entries
      return entries
    end
    local asset=state.instrument == "Guitar" and "guitar_chords.json" or "ukulele_chords.json"
    local data,problem=require("json").decode(assert(platform.asset(asset),"Missing original chord dictionary"))
    assert(data,problem)
    local entries={}
    if state.instrument == "Guitar" then
      for spelling,positions in pairs(data) do
        local chord=music.parse(spelling)
        if chord then
          local variants={}
          for _,position in ipairs(positions) do
            local frets={}
            for _,fret in ipairs(position.positions or {}) do frets[#frets+1]=tonumber(fret) or -1 end
            if #frets == 6 then variants[#variants+1]=frets end
          end
          local key=music.fingering_lookup_key(chord)
          entries[key]=entries[key] or {}
          for _,frets in ipairs(variants) do entries[key][#entries[key]+1]=frets end
        end
      end
    else
      for _,group in pairs(data.chords or {}) do
        for _,entry in ipairs(group) do
          local chord=music.parse(entry.key..entry.suffix)
          if chord then
            local variants={}
            for _,position in ipairs(entry.positions or {}) do
              local frets={}
              for _,fret in ipairs(position.frets or {}) do
                frets[#frets+1]=fret > 0 and fret+(position.baseFret or 1)-1 or fret
              end
              if #frets == 4 then variants[#variants+1]=frets end
            end
            local key=music.fingering_lookup_key(chord)
            entries[key]=entries[key] or {}
            for _,frets in ipairs(variants) do entries[key][#entries[key]+1]=frets end
          end
        end
      end
    end
    dictionaries[state.instrument]=entries
    return entries
  end
  local function add(actions,id,label,new_row)
    actions[#actions+1]={id=id,label=label,new_row=new_row}
  end
  -- Keep a short row together even if a conditional action is absent.
  local function row(actions,...)
    for index=1,select("#",...),2 do
      local id,label=select(index,...)
      add(actions,id,label,index == 1)
    end
  end
  local function reader_controls(model,song)
    local actions=model.actions
    local count=#cached_chart.chords
    row(actions,"library","Songs","down","− semitone","up","+ semitone")
    row(actions,"scroll",scrolling and "Pause" or "Auto scroll","slower","Slower","faster","Faster")
    row(actions,"chord-changes",cached_chart.pending and "Changes…" or "Changes ("..count..")",
      "key-menu","Key & capo","song-menu","Song menu")
    model.fixed_actions=#actions
    model.active=panel
    model.separate_panel=true
    if panel == "chord-changes" then
      for _,spelling in ipairs(cached_chart.chords) do add(actions,"chord:"..spelling,spelling) end
      if count == 0 and not cached_chart.pending and not cached_chart.failure then
        model.notice=model.notice.."\nNo chords found in this chart."
      end
    elseif panel == "key-menu" then
      row(actions,"capo-down","Capo −","capo-up","Capo +")
      row(actions,"written-key","Transpose by key","display-key","Prefer key spellings")
      if state.display_key then row(actions,"clear-display-key","Original spellings") end
    elseif panel == "song-menu" then
      row(actions,"edit","Edit","share","Share","export","Save file")
      if platform.application_request then
        row(actions,"clean-up","Clean up")
        if song.original_source ~= nil and song.original_source ~= song.source then
          add(actions,"revert-original","Revert original")
        end
      end
      row(actions,"setlists","Setlists","settings","Settings")
      if platform.application_request then row(actions,"delete-song","Delete song") end
    end
  end
  local function song_rows(model)
    local actions=model.actions
    local count=#state.songs
    local pages=math.max(1,math.ceil(count/page_size))
    page=math.max(1,math.min(page,pages))
    if pages > 1 then
      model.title="Songs  ·  "..page.." / "..pages
      if page > 1 then add(actions,"previous-songs","Previous",true) end
      if page < pages then add(actions,"next-songs","Next",page == 1) end
    end
    model.fixed_actions=#actions
    model.body=#state.songs == 0 and "No songs saved. Create a song or import a plain-text chart." or ""
    for index=(page-1)*page_size+1,math.min(page*page_size,count) do
      local song=state.songs[index]
      row(actions,"open:"..song.id,song.title)
    end
  end
  local function prepare_chart(song)
    -- These are the exact reader_text dependencies: selected source, chromatic
    -- shift, capo, written interval and optional display key. Size, speed,
    -- viewport and navigation do not change the checked rendered chart.
    local key_interval=state.key_interval
    local interval_key=key_interval and (field(tostring(key_interval.letters))..
      field(tostring(key_interval.semitones))..
      field(key_interval.source_key and music.print_key(key_interval.source_key) or "")..
      field(key_interval.destination_key and music.print_key(key_interval.destination_key) or "")) or ""
    local display_key=state.display_key and music.print_key(state.display_key) or ""
    -- Compare the immutable source rather than allocate a chart-sized cache key.
    if not cached_chart or cached_chart.song_id ~= song.id or
      cached_chart.song_source ~= song.source or cached_chart.shift ~= shift or
      cached_chart.capo ~= capo or cached_chart.interval_key ~= interval_key or
      cached_chart.display_key ~= display_key then
      if not opening then capture_session() end
      local same=cached_chart and cached_chart.song_source == song.source
      local chart={song_id=song.id,song_source=song.source,shift=shift,capo=capo,
        interval_key=interval_key,display_key=display_key,layout=same and cached_chart.layout}
      local render_state={setlists={},size=state.size,speed=state.speed,
        instrument=state.instrument,session=state.session,key_interval=key_interval,
        display_key=state.display_key,auto_cleanup=state.auto_cleanup}
      local function render(submit)
        local body
        local spans,chords,seen={},{},{}
        local function highlight(first,last,chord)
          spans[#spans+1]={first,last}
          local spelling=music.print(chord)
          if not seen[spelling] then chords[#chords+1]=spelling; seen[spelling]=true end
        end
        if platform.application_request then
          chart.layout=chart.layout or music.prepare_chart(song.source,submit)
          local checked=music.render_prepared(chart.layout,function(compact_source)
            render_state.songs={{id=song.id,title=song.title,source=compact_source}}
            return encode(render_state)
          end,submit,highlight)
          body=checked.text
        else
          local interval=state.key_interval or music.interval(shift)
          local capo_interval=music.interval(-capo)
          body=music.render(song.source,{letters=interval.letters+capo_interval.letters,
            semitones=interval.semitones-capo})
          for _,located in ipairs(music.recognise(body)) do
            highlight(located.beginning.units,located.ending.units,located.chord)
          end
        end
        chart.body,chart.spans,chart.chords=body,spans,chords
      end
      return chart,render
    end
  end
  local function present(previewed)
    presentation_ready=false
    if mode ~= "reader" and cached_chart and cached_chart.pending then
      work.cancel()
      cached_chart=nil
    end
    local model={title="ChordReader",notice=notice,body="",size=state.size,actions={}}
    local actions=model.actions
    if locked then model.body=notice; platform.present(model); return end
    if saving then
      model.title=saving.list and "Saving setlist" or "Saving song"
      model.body=saving.title
      row(actions,"cancel","Cancel save")
      model.fixed_actions=#actions
      platform.present(model)
      presentation_ready=true
      return
    end
    if mode == "library" or mode == "setlists" or mode == "settings" or mode == "setlist" then
      row(actions,"library","Songs","setlists","Setlists","settings","Settings")
      model.active=mode == "setlist" and "setlists" or mode
      model.fixed_actions=#actions
      if selected_song() then row(actions,"back-reader","Resume song") end
    end
    if mode == "library" then
      model.title="Songs"
      row(actions,"new","New song","import","Import / Search")
      song_rows(model)
    elseif mode == "batch" then
      if batch.busy then
        model.title="Importing files"
        model.body="Checking "..batch.progress.." of "..batch.count
        row(actions,"cancel","Cancel")
      else
        model.title="Review import"
        model.body=batch.text
        model.size=16
        if batch.count > 0 then
          row(actions,"save","Import "..batch.count,"cancel","Cancel")
        else
          model.notice="No new songs or setlists to import."
          row(actions,"cancel","Back")
        end
      end
      model.fixed_actions=#actions
    elseif mode == "reader" then
      local song=selected_song()
      if not song then mode="library"; return present() end
      model.keep_screen_on=true
      model.title=song.title
      model.notice=(notice ~= "" and notice.."\n" or "")..
        string.format("Transpose %+d   Capo %d   Speed %d px/s",shift,capo,state.speed)
      if state.key_interval and state.key_interval.source_key then
        model.notice=model.notice.."\n"..music.print_key(state.key_interval.source_key).." → "..
          music.print_key(state.key_interval.destination_key)
      end
      if state.display_key then
        model.notice=model.notice.."\nPreferred roots: "..music.print_key(state.display_key)
      end
      local chart,render=prepare_chart(song)
      if chart then
        local same=cached_chart and cached_chart.song_source == song.source
        if work then
          -- Keep the chart readable while the checked renderer runs. Rapid
          -- pitch changes supersede older renders, never the saved transitions.
          chart.pending=true
          chart.body=same and cached_chart.body or song.source
          chart.spans=same and cached_chart.spans or {}
          chart.chords={}
          if not same and previewed ~= song then chart_revision=chart_revision+1 end
          cached_chart=chart
          local starting=true
          work.start(render,function(ok)
            if cached_chart ~= chart then return end
            chart.pending=false
            if not ok then
              chart.failure=true
              chart.body,chart.spans,chart.chords=song.source,{},{}
            end
            chart_revision=chart_revision+1
            if not starting and mode == "reader" then scroll=viewport_position(); present() end
          end)
          starting=false
        else
          render()
          chart_revision=chart_revision+1
          cached_chart=chart
        end
      end
      if cached_chart.pending then model.notice=model.notice.."  ·  Updating…"
      elseif cached_chart.failure then model.notice=model.notice.."\nCould not render chords. Showing original text." end
      model.body=cached_chart.body
      model.chart_revision=chart_revision
      model.spans=cached_chart.spans
      reader_controls(model,song)
    elseif mode == "edit" or mode == "import" or mode == "setlist-edit" or mode == "custom" or mode == "written-key" or mode == "display-key" then
      model.editable=true; model.edit_title=draft_title; model.body=draft_body
      model.title=mode == "display-key" and "Preferred key spelling" or
        mode == "written-key" and "Transpose by key" or
        mode == "setlist-edit" and "Setlist: one song title per line" or
        mode == "custom" and "Custom fingering" or mode == "import" and "Import / Search" or
        editing_id and "Edit song" or "New song"
      model.title_hint=mode == "display-key" and "Key (e.g. D major)" or
        mode == "written-key" and "From (e.g. A minor)" or mode == "custom" and "Chord" or
        mode == "setlist-edit" and "Setlist name" or mode == "import" and "Song title or search words" or "Song title"
      model.body_hint=mode == "written-key" and "To (e.g. B minor)" or
        mode == "custom" and "Enter x or a fret for each string, separated by spaces" or
        mode == "setlist-edit" and "One song title per line" or
        mode == "import" and "Paste a chart or HTTPS link" or "Chart text"
      model.title_only=mode == "display-key"
      row(actions,"save","Save","cancel","Cancel")
      model.fixed_actions=#actions
      if mode == "import" then
        if model.notice == "" then model.notice="In Files, hold one chart, then tap others to select several." end
        row(actions,"choose-file","Choose files","pick-chart","Browse in IB")
        row(actions,"search-web","IB text search","fetch","Import URL")
        row(actions,"as-setlist","Import .pl setlist")
        if platform.application_request then
          add(actions,"auto-cleanup","Automatic cleanup: "..(state.auto_cleanup and "On" or "Off"))
        end
      end
    elseif mode == "setlists" then
      model.title="Setlists"
      row(actions,"new-setlist","New setlist")
      model.fixed_actions=#actions
      for index,list in ipairs(state.setlists) do row(actions,"setlist:"..index,list.name) end
      model.body=#state.setlists == 0 and "No setlists saved." or ""
    elseif mode == "setlist" then
      local list=state.setlists[current_setlist]
      if not list then mode="setlists"; return present() end
      model.title=list.name
      row(actions,"edit-setlist","Edit setlist","share-setlist","Share .pl","export-setlist","Save .pl file")
      if platform.application_request then row(actions,"delete-setlist","Delete setlist") end
      for _,id in ipairs(list.ids) do local song=song_by_id(id); if song then row(actions,"open:"..id,song.title) end end
    elseif mode == "confirm-delete-song" then
      local song=song_by_id(pending_song_delete)
      if not song then mode="library"; return present() end
      model.title="Delete song"
      model.body="Delete this song from the songbook and remove its setlist entries?\n\n"..song.title
      row(actions,"cancel-delete-song","Cancel","confirm-delete-song","Delete")
    elseif mode == "confirm-delete-setlist" then
      model.title="Delete setlist"
      model.body="Delete this setlist? Its songs will stay saved.\n\n"..assert(pending_setlist_delete_name)
      row(actions,"cancel-delete-setlist","Cancel","confirm-delete-setlist","Delete")
    elseif mode == "settings" then
      local hand=is_left_handed() and "left" or "right"
      model.title="Settings"
      model.body=string.format("Text size: %d\nScroll speed: %d px/s\nInstrument: %s\nHand: %s\n\nOriginal ChordReader resources and GPLv3+ attribution are retained.",state.size,state.speed,state.instrument,hand)
      row(actions,"font-down","Smaller text","font-up","Larger text")
      row(actions,"slower","Slower scroll","faster","Faster scroll")
      row(actions,"instrument",state.instrument,"hand",left_handed and "Left-handed" or "Right-handed")
      if platform.application_request then
        row(actions,"auto-cleanup","Automatic cleanup: "..(state.auto_cleanup and "On" or "Off"))
      end
    elseif mode == "diagram" then
      model.title=selected_chord.." — "..state.instrument
      row(actions,"back-reader","Back to song","previous-variation","Previous","next-variation","Next")
      row(actions,"instrument",state.instrument,"custom","Custom fingering")
      local variants=fingerings(state.instrument)[selected_chord] or
        dictionary()[music.fingering_lookup_key(assert(music.parse(selected_chord)))] or {}
      if #variants > 0 then
        variation=(variation-1)%#variants+1
        local frets={table.unpack(variants[variation])}
        if is_left_handed() then for index=1,math.floor(#frets/2) do frets[index],frets[#frets-index+1]=frets[#frets-index+1],frets[index] end end
        model.frets=frets; model.base_fret=99
        for _,fret in ipairs(frets) do if fret > 0 then model.base_fret=math.min(model.base_fret,fret) end end
        model.base_fret=model.base_fret == 99 and 1 or model.base_fret
        model.body=string.format("Variation %d of %d\n",variation,#variants)
      else model.body="No stored fingering for this written chord. Add a custom fingering." end
    end
    platform.present(model)
    if mode == "reader" then platform.scroll(scroll) end
    presentation_ready=true
  end
  local function cancel_save()
    if work then work.cancel() end
    if writing then platform.finish_library(false); writing=nil end
    saving=nil
  end
  local function release_draft()
    draft_title,draft_body,editing_id="","",nil
    pending_download,pending_pick,selection=nil,nil,nil
  end
  local function start_edit(target,title,body,id)
    if batch and batch.busy then cancel_save() end
    selection,batch=nil,nil
    pending_download,pending_pick=nil,nil
    if mode == "reader" or mode == "diagram" or mode == "library" or mode == "settings" or
        mode == "setlists" or mode == "setlist" then
      return_mode=mode
    end
    scrolling=false; mode=target; draft_title=title or ""; draft_body=body or ""; editing_id=id
  end
  local function start_download()
    local url=https_url(draft_body)
    if not url then notice="Enter an HTTPS chart URL in the text box"; return end
    download_serial=download_serial+1
    local ticket=tostring(download_serial)
    if platform.fetch(url,ticket) then
      pending_download={ticket=ticket,body=draft_body}
      notice="Downloading chart…"
    else notice="The chart download could not be started" end
  end
  -- A staged file is private, and only the UI thread can make it current.
  -- A cancelled, refused or stale job cannot install its candidate in memory.
  local function commit(bytes,expected,done)
    if not current_file(expected) then
      done(false,conflict_notice)
    elseif bytes == raw then done(true)
    elseif platform.stage_library(bytes) then
      writing={bytes=bytes,done=done}
    else done(false,"Saving failed. Your previous songs were kept.") end
  end
  -- An absent file has no restored state to admit. Keep New and Import
  -- usable while checking and staging the initial defaults. An intervening
  -- event owns its own session and must never inherit this write.
  still_empty=function()
    if locked then return false end
    local readable,latest=pcall(platform.read,"library.txt")
    if readable and latest == nil then return true end
    locked=true
    notice="The songbook changed or could not be read. Reopen the app. Your files were left untouched."
    present()
    return false
  end
  local function initial_save()
    capture_session()
    local bytes=encode(state)
    local function failed(problem)
      if not still_empty() then return end
      notice=problem
      -- New keystrokes may exist only in the Android editor. A failed
      -- background save of navigation must not replace those controls.
      if mode=="library" then present() end
    end
    initializing=true
    work.start(function(submit)
      return submit("v"..bytes) == "1"..bytes
    end,function(ok,accepted)
      if not ok or not accepted then
        initializing=false
        return failed("Could not check the initial songbook. Nothing was saved.")
      end
      commit(bytes,nil,function(saved,problem)
        initializing=false
        if saved then
          raw,raw_checked=bytes,true
          admit(bytes)
        else failed(problem) end
      end)
    end)
  end
  local function save_draft(kind,first,second,third)
    cancel_navigation()
    local expected=raw
    saving={list=kind == "setlist",title=draft_title}
    selection,pending_download=nil,nil
    present()
    work.start(function(submit) return transition(kind,first,second,third,submit) end,
      function(ok,result)
        if not ok or not result then
          saving=nil
          if notice == "" then notice="Could not check this file. Your draft was kept." end
          present()
          return
        end
        commit(result.bytes,expected,function(passed,reason)
          local list=saving.list
          saving=nil
          if passed then
            apply_transition(result.state,result.bytes,result.parts)
            raw,raw_checked=result.bytes,true
            mode=list and "setlists" or "reader"
            if not list and not editing_id then page=math.max(1,math.ceil(#state.songs/page_size)) end
            release_draft()
            return_mode=nil
          else notice=reason end
          present()
        end)
      end)
  end
  local function import_batch()
    if batch.busy or batch.count == 0 then return end
    if not (known_records() or empty_first_run()) or not work then
      notice="Check the saved library before importing."
      present()
      return
    end
    cancel_navigation()
    if not state.session then capture_session() end
    local review,base,expected=batch,state,raw
    review.busy,review.progress=true,1
    notice=""
    present()
    work.start(function(submit)
      return require("imports").prepare(review,base,submit,command,encode,decode,function(index)
        if index == review.count or index-review.progress >= 4 then
          review.progress=index
          if index > 1 then present() end
        end
      end)
    end,function(ok,candidate)
      if batch ~= review or mode ~= "batch" then return end
      if not ok or state ~= base then
        review.busy=false
        notice="Import check failed. No files were added."
        present()
        return
      end
      local parts=record_parts(candidate)
      local bytes=encode(candidate,parts,platform.join_parts)
      commit(bytes,expected,function(passed,reason)
        review.busy=false
        if passed then
          state,raw,raw_checked,checked_transition=candidate,bytes,true,bytes
          admit(bytes,parts)
          if #review.songs > 0 then page=1+math.floor(#base.songs/page_size) end
          mode,batch,return_mode="library",nil,nil
          release_draft()
          notice="Imported "..#review.songs.." songs and "..#review.lists.." setlists."
          if #review.skipped > 0 then notice=notice.." Skipped "..#review.skipped.."." end
        else notice=reason end
        present()
      end)
    end)
  end
  -- Read-only navigation is separate from the session being checked. No
  -- control here can edit the stored data or replace the admission worker.
  local function preview()
    local song=opening.song
    local model={title="Songs",notice="Checking songbook…",body="",size=state.size,actions={}}
    if song then
      local chart=not opening.chosen and cached_chart
      model.title=song.title
      model.keep_screen_on,model.separate_panel=true,true
      row(model.actions,"library","Songs")
      model.fixed_actions=1
      chart_revision=chart_revision+1
      model.chart_revision=chart_revision
      if chart then
        model.body,model.spans=chart.body,chart.spans
        model.notice=string.format("Transpose %+d   Capo %d   ·   Checking songbook…",shift,capo)
      else
        model.body=song.source
        model.notice=opening.switch and "Original text   ·   Opening song…" or "Original text   ·   Checking songbook…"
      end
    else
      if selected_song() then row(model.actions,"back-reader","Resume song") end
      song_rows(model)
    end
    platform.present(model)
    if song then platform.scroll(opening.position) end
  end
  -- The existing list has already passed admission. Show its exact source
  -- before sending the open transition, building the saved file or recognising
  -- chords. Only the current worker may promote the preview to a live reader.
  local function open_saved(song)
    local pending={song=song,position=0,chosen=true,switch=true}
    opening=pending
    if cached_chart and (cached_chart.song_id ~= song.id or cached_chart.pending) then
      cached_chart=nil
    end
    preview()
    work.start(function(submit)
      return transition("open",song.id,nil,nil,submit)
    end,function(ok,result)
      if opening ~= pending then return end
      opening=nil
      if not ok or not result or result.state.session.id ~= song.id then
        notice="Could not open this song. Your songs were kept."
        return present()
      end
      if not current_file(raw) then
        notice=conflict_notice
        return present()
      end
      apply_transition(result.state,result.bytes)
      mode,scrolling,scroll="reader",false,viewport_position()
      allow_navigation=true
      save()
      allow_navigation=nil
      -- A cached checked view can differ from the text in the preview.
      if cached_chart then chart_revision=chart_revision+1 end
      present(song)
    end)
  end
  local function browse(id,title,body)
    if id == "library" and opening.song then
      if not opening.chosen then opening.saved_position=viewport_position() end
      opening.song,opening.chosen=nil,nil
    elseif not opening.song and id == "next-songs" then page=page+1
    elseif not opening.song and id == "previous-songs" then page=page-1
    elseif not opening.song and id == "back-reader" and selected_song() then
      opening.song,opening.position=selected_song(),opening.saved_position
    elseif not opening.song and id:sub(1,5) == "open:" and song_by_id(id:sub(6)) then
      opening.song,opening.position,opening.chosen=song_by_id(id:sub(6)),0,true
    else
      -- Replay external deliveries in order. Never queue a hidden control
      -- (particularly Save or Delete) against a later, possibly different View.
      if id == "incoming" or id == "import-start" or id == "incoming-batch" or
        id == "download-draft" or id == "import_failed" or id == "exported" or
        id == "export_failed" or id == "chart-result" or id == "chart-failed" or
        id == "chart-cancelled" then opening[#opening+1]={id,title,body} end
      return
    end
    opening.browsed=true
    preview()
  end
  local function event(id,title,body)
    if locked then return end
    if opening and opening.switch then
      if id ~= "library" and id ~= "incoming" and id ~= "import-start" and id ~= "resume" then return end
      work.cancel()
      opening=nil
      presentation_ready=false
    end
    if opening then return browse(id,title,body) end
    if initializing then
      if id == "resume" or id == "suspend" then return end
      cancel_save()
      initializing=false
    end
    -- A share intent can arrive between onCreate and the first onResume.
    if creating() and not still_empty() then return end
    if saving then
      if id == "cancel" then cancel_save(); present(); return end
      if id == "incoming" then cancel_save() else return end
    end
    -- Native completion first reads the live editor, including keystrokes that
    -- have not produced an application event. This is transport state only.
    -- Early returns precede the resume-presentation bookkeeping so stale
    -- completions do not invalidate an already complete screen.
    if id == "download-draft" then
      if mode == "import" then draft_title=title; draft_body=body end
      return
    end
    if id == "chart-result" or id == "chart-failed" or id == "chart-cancelled" then
      local prior=pending_pick
      pending_pick=nil
      if not prior or mode ~= "import" then return end
      if draft_title ~= prior.title or draft_body ~= prior.body then
        notice="Your edits were kept. Browse again to choose a chart."
      elseif id == "chart-cancelled" then
        notice="No chart selected."
      else
        -- WebView returns JSON. Never reparse rendered text as HTML, follow
        -- a returned URL or save it before the user reviews the draft.
        local ok,result=pcall(require("json").decode,body)
        local text=ok and type(result)=="table" and result.text
        if id ~= "chart-result" or type(text) ~= "string" or
            (result.kind ~= "selection" and result.kind ~= "pre" and result.kind ~= "page") or
            not text:match("%S") or text:find("\0",1,true) or utf8.len(text)>49152 or
            text:match("^%s*[Hh][Tt][Tt][Pp][Ss]?://%S+%s*$") then
          notice="IB could not return a chart. Select the song text and try again."
        else
          draft_body=text
          notice=result.kind == "page" and "Full page text. Trim it before saving." or
            "Review the chart, then Save."
        end
      end
      present()
      return
    end
    if id == "import-start" then
      -- A recreated activity may receive the selection in the library.
      if mode == "library" or mode == "reader" then start_edit("import") end
      if mode ~= "import" then return end
      pending_download,pending_pick=nil,nil
      selection={title=draft_title,body=draft_body}
      notice="Reading "..title..(title == "1" and " file…" or " files…")
      present()
      return
    elseif id == "incoming-batch" then
      local prior=selection
      selection=nil
      if not prior or mode ~= "import" then return end
      if draft_title ~= prior.title or draft_body ~= prior.body then
        notice="Your changes were kept. Choose files again to import."
        present()
        return
      end
      if #body == 1 then
        local file=body[1]
        if file.error then id,body="import_failed",file.error
        else id,title,body="incoming",file.title,file.body end
      else
        batch=require("imports").review(body,state)
        notice=""
        mode="batch"
        present()
        return
      end
    end
    if mode == "batch" then
      if id == "save" then import_batch(); return end
      if id == "cancel" then
        if batch.busy then cancel_save() end
        mode,batch,notice="import",nil,""
        present()
        return
      end
      if batch.busy and id ~= "incoming" then return end
      if id ~= "resume" and id ~= "suspend" and id ~= "incoming" then return end
    end
    if id == "downloaded" or id == "download_failed" then
      if not pending_download or title ~= pending_download.ticket or mode ~= "import" then return end
      local unchanged=draft_body == pending_download.body
      pending_download=nil
      if not unchanged then notice="Download finished; your edited text was kept"; present(); return end
    end
    -- Android already owns the live editor. A successful handoff needs
    -- neither a rebuilt form nor a second copy of its text in new Views.
    if id == "choose-file" and mode == "import" and presentation_ready and
        not selection and raw_checked and known_records() and platform.stage_library then
      draft_title,draft_body=title,body
      if platform.choose_file() then return end
      notice="The Android document picker could not be opened"
      return present()
    end
    local resume_ready=id == "resume" and presentation_ready
    local prior_songs,prior_lists=state.songs,state.setlists
    local previous_notice=notice
    if id ~= "suspend" then presentation_ready=false end
    if id ~= "resume" and id ~= "suspend" then notice="" end
    if mode == "reader" then scroll=viewport_position() end
    if id ~= "downloaded" and id ~= "download_failed" and id ~= "incoming" and id ~= "resume" and
      id ~= "exported" and id ~= "export_failed" and id ~= "import_failed" and
      (mode == "edit" or mode == "import" or mode == "setlist-edit" or mode == "custom" or mode == "written-key" or mode == "display-key") then
      draft_title=title; draft_body=body
    end
    if mode == "reader" and (id == "chord-changes" or id == "key-menu" or id == "song-menu") then
      if panel == id then panel=nil else panel=id end
    elseif id == "next-songs" and mode == "library" then page=page+1
    elseif id == "previous-songs" and mode == "library" then page=page-1
    elseif id == "library" or id == "setlists" or id == "settings" then mode=id; scrolling=false; pending_download=nil
    elseif id == "new" or id == "import" then start_edit(id == "new" and "edit" or "import")
    elseif id:sub(1,5) == "open:" then
      if platform.application_request then
        if work and platform.stage_library and raw_checked and known_records() then
          local song=song_by_id(id:sub(6))
          if song then return open_saved(song) end
        end
        if transition("open",id:sub(6)) then mode="reader"; scrolling=false end
      else selected=id:sub(6); mode="reader"; shift=0; capo=0; scroll=0; scrolling=false; state.key_interval=nil end
    elseif id == "incoming" then
      if utf8.len(body) and not body:find("\0",1,true) then
        start_edit(title:lower():match("%.pl$") and "setlist-edit" or "import",basename(title),body)
        if mode == "import" and https_url(body) then start_download() end
      else notice="Import requires valid UTF-8 text without NUL bytes" end
    elseif id == "edit" then local song=assert(selected_song()); start_edit("edit",song.title,song.source,song.id)
    elseif (id == "clean-up" or id == "revert-original") and mode == "reader" then
      panel=nil
      local before=assert(selected_song()).source
      if transition(id) then
        scrolling=false
        if assert(selected_song()).source ~= before then
          scroll=0
          notice=id == "clean-up" and "Removed recognised ads. The original is saved." or "Original chart restored."
        else notice=id == "clean-up" and "No recognised ads found." or "The original is already shown." end
      end
    elseif id == "auto-cleanup" then
      transition("auto-cleanup",state.auto_cleanup and "0" or "1")
    elseif id == "written-key" then start_edit("written-key","","")
    elseif id == "display-key" then
      start_edit("display-key",state.display_key and music.print_key(state.display_key) or "","")
    elseif id == "clear-display-key" then
      panel=nil
      if platform.application_request then transition("clear-display-key")
      else state.display_key=nil end
    elseif id == "cancel" then
      release_draft()
      mode=return_mode or (selected and "reader" or "library")
      return_mode=nil
    elseif id == "as-setlist" then mode="setlist-edit"
    elseif id == "save" then
      if draft_title == "" then notice="Enter a title first"
      elseif mode == "import" and https_url(draft_body) then
        notice=pending_download and "The chart is still downloading" or "Choose Import URL to load the chart before saving"
      elseif mode == "display-key" then
        if transition("display-key",draft_title) then mode="reader" end
      elseif mode == "written-key" then
        if platform.application_request then
          if transition("key",draft_title,draft_body) then mode="reader" end
        else
          local interval,problem=music.key_interval(draft_title,draft_body)
          if interval then state.key_interval=interval; shift=interval.semitones; mode="reader"
          else notice=problem end
        end
      elseif mode == "setlist-edit" then
        local ids,problem={},nil
        for _,name in ipairs(lines(draft_body)) do
          local found
          for _,song in ipairs(state.songs) do if basename(song.title) == basename(name) then found=song.id; break end end
          if not found then problem="Import the missing song first: "..name; break end
          ids[#ids+1]=found
        end
        if problem then notice=problem else
          local changed=true
          if work then
            save_draft("setlist",draft_title,table.concat(ids,"\n"),editing_id and tostring(editing_id) or "")
            return
          elseif platform.application_request then
            changed=transition("setlist",draft_title,table.concat(ids,"\n"),
              editing_id and tostring(editing_id) or "")
          else
            local list={name=draft_title,ids=ids}
            if editing_id then state.setlists[editing_id]=list else state.setlists[#state.setlists+1]=list end
          end
          if changed then mode="setlists" end
        end
      elseif mode == "custom" then
        local spelling,frets=nil,{}
        if platform.application_request then
          local reply=assert(platform.application_request("g"..field(state.instrument)..field(draft_title)..field(draft_body)))
          if reply:sub(1,1) == "1" then
            local positions; spelling,positions=reply:sub(2):match("^([^\t]+)\t(.+)$")
            assert(spelling,"Invalid checked fingering reply")
            for fret in positions:gmatch("[^,]+") do frets[#frets+1]=fret == "x" and -1 or assert(tonumber(fret)) end
          else notice=reply:sub(2) end
        else
          local chord=music.parse(draft_title)
          for fret in draft_body:gmatch("%S+") do frets[#frets+1]=fret == "x" and -1 or tonumber(fret) end
          if chord and #frets == (state.instrument == "Guitar" and 6 or 4) then spelling=music.print(chord)
          else notice="Enter a valid chord and one fret or x per string" end
        end
        if spelling then
          fingerings(state.instrument)[spelling]={frets}; selected_chord=spelling; variation=1
          if save_custom() then mode="diagram" else notice="Custom fingering could not be saved" end
        end
      else
        local changed=true
        if work then save_draft("save-chart",editing_id or "",draft_title,draft_body); return
        elseif platform.application_request then changed=transition("save-chart",editing_id or "",draft_title,draft_body)
        else
          local song=editing_id and song_by_id(editing_id)
          if not song then
            local number=1; while song_by_id(tostring(number)) do number=number+1 end
            song={id=tostring(number)}; state.songs[#state.songs+1]=song
          end
          song.title=draft_title; song.source=draft_body; selected=song.id
        end
        if changed then
          mode="reader"; scroll=0; shift=0; capo=0; state.key_interval=nil
          if not editing_id then page=math.max(1,math.ceil(#state.songs/page_size)) end
        end
      end
    elseif id == "fetch" then
      start_download()
    elseif id == "downloaded" then
      local chart,problem=online_chart(body)
      if chart and utf8.len(chart) and not chart:find("\0",1,true) then draft_body=chart; if draft_title == "" then draft_title="Imported chart" end; mode="import"; notice="Review the imported text, then Save"
      elseif chart then notice="Import requires valid UTF-8 text without NUL bytes"
      else notice=problem end
    elseif id == "download_failed" then notice=body
    elseif id == "choose-file" then
      if selection then notice="Still reading the selected files…"
      elseif not platform.choose_file() then notice="The Android document picker could not be opened" end
    elseif id == "import_failed" then
      selection=nil
      notice=body ~= "" and body or "The selected document could not be read. Existing songs were retained."
    elseif id == "exported" then notice="File saved"
    elseif id == "export_failed" then notice="The selected document could not be written; the song remains saved here"
    elseif id == "pick-chart" and mode == "import" then
      local terms=draft_title:match("^%s*(.-)%s*$")
      if terms == "" then notice="Enter a song in the title field first."
      elseif selection or pending_download then notice="Wait for the current import to finish."
      elseif draft_body:match("%S") then notice="Save or clear your chart text before browsing."
      elseif not pending_pick then
        if not terms:lower():match("%f[%a]chords?%f[%A]") then terms=terms.." chords" end
        if platform.pick_chart and platform.pick_chart(terms) then
          pending_pick={title=draft_title,body=draft_body}
          notice="Open a result in IB, then tap Use chart."
        else notice="Install or enable the updated IB Prepaint app to browse." end
      end
    elseif id == "search-web" then
      local terms=draft_title:gsub("^%s+",""):gsub("%s+$","")
      if terms == "" then notice="Enter search words in the title field"
      elseif platform.search_ib(terms.." chords") then
        notice="Search request sent to IB Prepaint."
      else
        notice="IB search is unavailable. Install or enable the search-capable IB Prepaint app, then tap IB text search again."
      end
    elseif id == "up" or id == "down" or id == "capo-up" or id == "capo-down" then
      scroll=viewport_position()
      if platform.application_request then transition(id)
      elseif id == "up" then shift=shift+1; state.key_interval=nil
      elseif id == "down" then shift=shift-1; state.key_interval=nil
      elseif id == "capo-up" then capo=capo+1
      else capo=math.max(0,capo-1) end
    elseif id == "scroll" then panel=nil; scrolling=not scrolling; scroll=viewport_position()
    elseif id == "slower" or id == "faster" then
      local speed=math.max(0,state.speed+(id == "slower" and -4 or 4))
      if platform.application_request then transition("speed",tostring(speed)) else state.speed=speed end
    elseif id == "font-down" or id == "font-up" then
      local size=math.max(8,math.min(96,state.size+(id == "font-down" and -2 or 2)))
      if platform.application_request then transition("size",tostring(size)) else state.size=size end
    elseif id == "instrument" then
      local instrument=state.instrument == "Guitar" and "Ukulele" or "Guitar"
      if platform.application_request then transition("instrument",instrument) else state.instrument=instrument end
      variation=1
    elseif id == "hand" then left_handed=not is_left_handed(); platform.write("laterality.txt",left_handed and "left" or "right")
    elseif id == "delete-song" and mode == "reader" then
      pending_song_delete=assert(selected_song()).id; scrolling=false; mode="confirm-delete-song"
    elseif id == "cancel-delete-song" and mode == "confirm-delete-song" then
      pending_song_delete=nil; mode="reader"
    elseif id == "confirm-delete-song" and mode == "confirm-delete-song" then
      if transition("remove",pending_song_delete) then
        pending_song_delete=nil; scrolling=false; mode="library"; notice="Song deleted"
      end
    elseif id == "delete-setlist" and mode == "setlist" then
      pending_setlist_delete=current_setlist
      pending_setlist_delete_name=assert(state.setlists[current_setlist]).name; mode="confirm-delete-setlist"
    elseif id == "cancel-delete-setlist" and mode == "confirm-delete-setlist" then
      pending_setlist_delete=nil; pending_setlist_delete_name=nil; mode="setlist"
    elseif id == "confirm-delete-setlist" and mode == "confirm-delete-setlist" then
      if transition("remove-setlist",tostring(pending_setlist_delete)) then
        pending_setlist_delete=nil; pending_setlist_delete_name=nil
        current_setlist=nil; mode="setlists"; notice="Setlist deleted"
      end
    elseif id == "share" then local song=assert(selected_song()); platform.share(song.title..".txt",song.source)
    elseif id == "export" then
      local song=assert(selected_song())
      if not platform.export(song.title..".txt",song.source) then notice="The Android save dialog could not be opened" end
    elseif id == "new-setlist" then start_edit("setlist-edit")
    elseif id:sub(1,8) == "setlist:" then current_setlist=tonumber(id:sub(9)); mode="setlist"
    elseif id == "edit-setlist" then
      local list=state.setlists[current_setlist]; local titles={}
      for _,identifier in ipairs(list.ids) do local song=song_by_id(identifier); if song then titles[#titles+1]=song.title..".txt" end end
      start_edit("setlist-edit",list.name,table.concat(titles,"\n"),current_setlist)
    elseif id == "share-setlist" or id == "export-setlist" then
      local list=state.setlists[current_setlist]; local titles={}
      for _,identifier in ipairs(list.ids) do local song=song_by_id(identifier); if song then titles[#titles+1]=song.title..".txt" end end
      local source=table.concat(titles,"\n").."\n"
      if id == "share-setlist" then platform.share(list.name..".pl",source)
      elseif not platform.export(list.name..".pl",source) then notice="The Android save dialog could not be opened" end
    elseif id:sub(1,6) == "chord:" then selected_chord=id:sub(7); variation=1; mode="diagram"; scrolling=false
    elseif id == "previous-variation" then variation=variation-1
    elseif id == "next-variation" then variation=variation+1
    elseif id == "custom" then start_edit("custom",selected_chord,"")
    elseif id == "back-reader" then mode="reader"
    elseif id == "resume" then
      if creating() then
        presentation_ready=resume_ready
        return initial_save()
      end
      -- A changed file still goes through full decoding and admission.
      local latest=raw and platform.library_matches and platform.library_matches(raw)
        and raw or platform.read("library.txt")
      if latest ~= raw then cancel_navigation() end
      if latest ~= raw then resume_ready=false end
      if not latest and raw then
        storage_changed=true
        notice=conflict_notice
        return present()
      end
      if latest and latest ~= raw then
        if batch then
          if batch.busy then cancel_save() end
          mode,batch,notice="import",nil,"The library changed. Choose files again."
        end
        local valid,loaded=pcall(decode,latest)
        if valid then
          state.songs=loaded.songs; state.setlists=loaded.setlists
          state.size=loaded.size; state.speed=loaded.speed; state.instrument=loaded.instrument
          state.display_key=loaded.display_key
          state.auto_cleanup=loaded.auto_cleanup
          raw=latest
          storage_changed=false
          raw_checked=false
          checked_transition=nil
          admitted=nil
          if selected and not selected_song() then selected=nil; mode="library"; scrolling=false end
        else locked=true; notice="Stored library changed to an unreadable format; its bytes were preserved"; present(); return end
      end
    elseif id == "suspend" then
      if scrolling then presentation_ready=false end
      scrolling=false
      if creating() then return end
      if not save() then presentation_ready=false end
      return
    end
    if mode ~= "reader" then panel=nil end
    if mode ~= "import" then selection,pending_pick=nil,nil end
    if creating() and (id == "new" or id == "import" or id == "incoming") then
      present()
      return initial_save()
    end
    -- A review form does not change the stored songs. A later Save or
    -- lifecycle flush still captures the session, including its viewport.
    if work and platform.stage_library and raw_checked and known_records() and
        (mode == "edit" or mode == "import" or mode == "setlist-edit") and
        id ~= "auto-cleanup" and id ~= "resume" then
      return present()
    end
    -- Keep admission, content mutations and lifecycle flushes synchronous
    -- here. Explicit draft/batch saves have their own cancellable path.
    allow_navigation=work and platform.stage_library and id ~= "resume" and
      prior_songs == state.songs and prior_lists == state.setlists and known_records()
    local saved=save()
    allow_navigation=nil
    -- Initial resume still admits the restored snapshot, and failed rendering
    -- still retries. An unchanged, complete screen needs no second View tree.
    if id == "resume" and resume_ready and saved and notice == previous_notice then
      presentation_ready=true
      return
    end
    present()
  end
  -- The timer normally advances by 20 ms. At a fixed speed its checked
  -- fractional remainders repeat. Retain one speed and one tick duration.
  local steps,step_speed={},nil
  local function tick(elapsed)
    if navigation then
      local ready=platform.poll_library()
      if ready ~= nil then
        local job=navigation
        navigation=nil
        local current=job.latest == job.staged
        local committed=platform.finish_library(ready and current)
        if current and ready and committed then raw=job.staged
        elseif not current and queue_navigation(job.latest) then
          -- The newer session replaces the unpublished one.
        else
          notice="Reading position could not be saved. Your songs were kept."
          if not opening and (mode == "reader" or mode == "library") then present() end
        end
      end
    end
    if writing then
      local ready=platform.poll_library()
      if ready ~= nil then
        local current=writing
        writing=nil
        local committed=platform.finish_library(ready and (not initializing or still_empty()))
        local problem="Saving failed. Your previous songs were kept."
        if not committed and not initializing and not current_file(raw) then problem=conflict_notice end
        current.done(ready and committed,problem)
      end
    end
    if work then work.poll() end
    if not locked and elapsed > 0 and scrolling and mode == "reader" then
      local distance
      if platform.application_request then
        if step_speed ~= state.speed then steps,step_speed={},state.speed end
        local step=elapsed == 20 and steps[remainder]
        if not step then
          local reply=assert(platform.application_request("e"..field(tostring(state.speed))..
            field(tostring(elapsed))..field(tostring(remainder))))
          assert(reply:sub(1,1) == "1",reply:sub(2))
          local delta,retained=reply:sub(2):match("^(%d+)\t(%d+)$")
          step={assert(tonumber(delta)),assert(tonumber(retained))}
          if elapsed == 20 then steps[remainder]=step end
        end
        distance,remainder=step[1],step[2]
      else
        local total=elapsed*state.speed+remainder
        remainder=total%1000; distance=math.floor(total/1000)
      end
      if distance > 0 then
        scroll=viewport_position()+distance
        platform.scroll(scroll)
      end
    end
  end
  -- Use the same worker for the visible chart and for admission. A second
  -- work.start would discard the first continuation. Short libraries used
  -- to do the entire v round trip inside Android's initial onResume.
  if work and not locked and raw then
    local restored=mode == "reader" and selected_song() or nil
    opening={song=restored,position=scroll,saved_position=scroll}
    preview()
    work.start(function(submit)
      if restored then
        local chart,render=prepare_chart(restored)
        -- A bad chart reply must not prevent checking the songbook.
        -- The ordinary reader retries the render after admission in that case.
        if pcall(render,submit) then
          cached_chart=chart
          if opening.song == restored and not opening.chosen then
            opening.position=viewport_position()
            preview()
          end
        end
      end
      -- The v operation decodes and serializes the library. It never
      -- interprets titles, chart text or backups. Their framing and UTF-8
      -- have been checked against the immutable input above. Keep all
      -- relationships, settings, setlists and musical state in Idriç.
      local input={session=state.session or {id="",screen="song_library"},
        size=state.size,speed=state.speed,instrument=state.instrument,
        auto_cleanup=state.auto_cleanup,key_interval=state.key_interval,display_key=state.display_key}
      local index=encode(input,record_parts(state,true))
      assert(submit("v"..index) == "1"..index,"Stored songs could not be verified")
      -- Only reuse canonical inputs. A legacy record order, defaulted
      -- session or noncanonical length takes the ordinary encoding path.
      return state.session~=nil and index==saved_index
    end,function(ok,canonical)
      local queued=opening
      saved_index=nil
      if not ok or not current_file(raw) then
        locked=true
        opening=nil
        notice=ok and "The songbook changed or could not be read. Reopen the app. Your files were left untouched."
          or "Could not check the saved library. Your files were left untouched."
        present()
        return
      end
      admit(canonical and raw or nil)
      if canonical then admitted.ranges=saved_ranges end
      saved_ranges=nil
      raw_checked=canonical or snapshot() == raw
      opening=nil
      scroll=queued.saved_position
      if queued.chosen then
        -- Only the last selection becomes a real checked transition.
        -- A raw preview of the same song may still need its styled text.
        chart_revision=chart_revision+1
        if transition("open",queued.song.id) then mode="reader" else mode="library" end
      elseif queued.browsed then mode=queued.song and "reader" or "library" end
      local list_position=mode=="library" and not queued.song and viewport_position()
      if mode == "reader" then scroll=viewport_position() end
      if queued.browsed then
        allow_navigation=platform.stage_library
        save()
        allow_navigation=nil
      end
      present()
      if list_position and list_position > 0 then platform.scroll(list_position) end
      for _,args in ipairs(queued) do event(table.unpack(args)) end
    end)
  else present() end
  local function stop()
    if creating() then return false end
    return save()
  end
  return {event=event,tick=tick,stop=stop,snapshot=snapshot}
end
return {new=new,encode=encode,decode=decode,online_chart=online_chart}
