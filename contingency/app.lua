-- SPDX-License-Identifier: GPL-3.0-or-later
-- Android presentation and transport; the candidate requires checked Idriç
-- musical operations and reader transitions. The legacy host reference remains
-- available only for retained comparison tests.
local music=require("music")
local json=require("json")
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
local function encode(state)
  local pieces={header,"P",field(tostring(state.size)),field(tostring(state.speed)),field(state.instrument)}
  pieces[#pieces+1]="A"..field(state.auto_cleanup == false and "0" or "1")
  for _, song in ipairs(state.songs) do
    pieces[#pieces+1]="S"..field(song.id)..field(song.title)..field(song.source)
  end
  for _, song in ipairs(state.songs) do
    if song.original_source ~= nil then
      pieces[#pieces+1]="O"..field(song.id)..field(song.original_source)
    end
  end
  for _, list in ipairs(state.setlists) do
    pieces[#pieces+1]="L"..field(list.name)..field(tostring(#list.ids))
    for _, id in ipairs(list.ids) do pieces[#pieces+1]=field(id) end
  end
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
  return table.concat(pieces)
end
local function decode(raw)
  assert(raw:sub(1,#header) == header,"Unrecognised library header")
  local state={songs={},setlists={},size=20,speed=24,instrument="Guitar",auto_cleanup=true}
  local position=#header+1
  local function read_field()
    local ending=assert(raw:find(":",position,true),"Missing field length")
    local count=assert(tonumber(raw:sub(position,ending-1):match("^%d+$")),"Invalid field length")
    local first=ending+1
    local after=assert(utf8.offset(raw,count+1,first),"Truncated field")
    local result=raw:sub(first,after-1)
    assert(utf8.len(result) == count,"Truncated UTF-8 field")
    position=after
    return result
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
    elseif kind == "S" then
      local id=read_field(); assert(not identifiers[id],"Duplicate song identifier")
      local song={id=id,title=read_field(),source=read_field()}
      state.songs[#state.songs+1]=song; identifiers[id]=song
    elseif kind == "O" then
      local id=read_field()
      local song=assert(identifiers[id],"Original chart refers to an unknown song")
      assert(song.original_source == nil,"Duplicate original chart")
      song.original_source=read_field()
    elseif kind == "L" then
      local list={name=read_field(),ids={}}
      local count=assert(tonumber(read_field()))
      assert(count >= 0 and math.floor(count) == count,"Invalid setlist length")
      for _=1,count do list.ids[#list.ids+1]=read_field() end
      state.setlists[#state.setlists+1]=list
    elseif kind == "R" then
      state.session={id=read_field(),screen=read_field(),shift=assert(tonumber(read_field())),
        capo=assert(tonumber(read_field())),scroll=assert(tonumber(read_field()))}
      assert(state.session.id == "" or identifiers[state.session.id],"Stored reader refers to an unknown song")
    elseif kind == "K" then
      state.key_interval={letters=assert(tonumber(read_field())),semitones=assert(tonumber(read_field()))}
    elseif kind == "T" then
      local source,destination=read_field(),read_field()
      local interval,problem=music.key_interval(source,destination)
      assert(interval,problem)
      assert(state.key_interval and state.key_interval.letters == interval.letters and
        state.key_interval.semitones == interval.semitones,"Stored keys disagree with the written interval")
      state.key_interval=interval
    elseif kind == "H" then
      local key,problem=music.parse_key(read_field())
      assert(key,problem)
      state.display_key=key
    else error("Unknown stored library record "..kind) end
  end
  assert(state.size >= 8 and state.size <= 96 and state.speed >= 0,"Invalid reader settings")
  assert(state.instrument == "Guitar" or state.instrument == "Ukulele","Invalid instrument")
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
  local trimmed=text:match("^%s*(.-)%s*$")
  if trimmed:match('^https://[^%s<>"\0]+$') then return trimmed end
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
    local content=json.decode(html_entities(encoded))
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

local function new(platform)
  music.use_idric(platform.pitch_up,platform.pitch_down,platform.accidental_symbol,platform.application_request)
  local state={songs={},setlists={},size=20,speed=24,instrument="Guitar",auto_cleanup=true}
  local raw=platform.read("library.txt")
  -- A decoded external or startup snapshot is checked once before short-circuiting.
  local raw_checked=false
  local checked_transition=nil
  local locked,notice=false,""
  if raw then
    local passed,loaded=pcall(decode,raw)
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
  local download_serial,pending_download=0,nil
  local selected_chord,variation=nil,1
  -- Reader panels are temporary. Their buttons never belong to the chart's
  -- scrolling content or to the saved reader session.
  local panel,return_mode=nil,nil
  -- Render results are owned by checked Idriç; this only caches their transport.
  local cached_chart=nil
  local presentation_ready=false
  local pending_song_delete,pending_setlist_delete=nil,nil
  local pending_setlist_delete_name=nil
  local dictionaries,custom={},{}
  local function custom_name(instrument) return instrument == "Guitar" and "custom-guitar.crd" or "custom-ukulele.crd" end
  for _,instrument in ipairs {"Guitar","Ukulele"} do
    custom[instrument]={}
    local content=platform.read(custom_name(instrument))
    if content then for _,line in ipairs(lines(content)) do
      local spelling,positions=line:match("^(.-):%s*(.-)$")
      local chord=spelling and music.parse(spelling)
      if chord then
        local frets={}
        for fret in positions:gmatch("[^%-]+") do frets[#frets+1]=tonumber(fret) or -1 end
        local key=music.print(chord)
        if #frets == (instrument == "Guitar" and 6 or 4) then
          custom[instrument][key]=custom[instrument][key] or {}
          table.insert(custom[instrument][key],frets)
        end
      end
    end end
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
  local left_handed=platform.read("laterality.txt") == "left"
  local function song_by_id(id)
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
      edit="editing_song",import="online_search",["confirm-delete-song"]="reading_song",
      ["confirm-delete-setlist"]="setlist_library"}
    state.session={id=selected,screen=screens[mode] or "song_library",shift=shift,capo=capo,scroll=scroll}
  end
  local function transition(event,first,second,third)
    assert(platform.application_request,"Checked reader transitions are unavailable")
    -- A semitone step reads only reader metadata. Reuse the song and setlist
    -- records only if their complete pre-event snapshot was already admitted.
    -- Check before capturing the live viewport, which the transition validates.
    local input=state
    if (event == "up" or event == "down") and mode == "reader" and selected_song() then
      local snapshot=encode(state)
      if snapshot == checked_transition or (raw_checked and snapshot == raw) then
        input={songs={{id=selected,title="",source=""}},setlists={},size=state.size,
          speed=state.speed,instrument=state.instrument,auto_cleanup=state.auto_cleanup,
          key_interval=state.key_interval,display_key=state.display_key}
      end
    end
    capture_session()
    input.session=state.session
    local reply=assert(platform.application_request("u"..field(encode(input))..field(event)..
      field(first or "")..field(second or "")..field(third or "")))
    assert(reply:sub(1,1) == "0" or reply:sub(1,1) == "1","Invalid checked reader reply")
    if reply:sub(1,1) == "0" then notice=reply:sub(2); return false end
    local encoded=reply:sub(2)
    local changed=decode(encoded)
    if input ~= state then
      local placeholder=changed.songs[1]
      assert(#changed.songs == 1 and #changed.setlists == 0 and placeholder.id == selected
        and placeholder.title == "" and placeholder.source == "" and placeholder.original_source == nil,
        "Checked semitone transition changed song or setlist records")
      changed.songs,changed.setlists=state.songs,state.setlists
      encoded=encode(changed)
    end
    state=changed
    checked_transition=encoded
    local session=assert(state.session,"Checked reader omitted its session")
    selected=session.id ~= "" and session.id or nil
    shift,capo,scroll=session.shift,session.capo,session.scroll
    return true
  end
  local function save()
    if locked then return false end
    capture_session()
    local encoded=encode(state)
    if raw_checked and encoded == raw then return true end
    -- A successful checked transition already validated and encoded its output.
    -- A Lua-side change to any persisted field still requires validation.
    if platform.application_request and encoded ~= checked_transition then
      local checked=assert(platform.application_request("v"..encoded))
      if checked:sub(1,1) ~= "1" then notice=checked:sub(2); return false end
      encoded=checked:sub(2)
    end
    if encoded == raw then raw_checked=true; return true end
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
    local data,problem=json.decode(assert(platform.asset(asset),"Missing original chord dictionary"))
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
    row(actions,"chord-changes","Changes ("..count..")","key-menu","Key & capo","song-menu","Song menu")
    model.fixed_actions=#actions
    model.active=panel
    model.separate_panel=true
    if panel == "chord-changes" then
      for _,spelling in ipairs(cached_chart.chords) do add(actions,"chord:"..spelling,spelling) end
      if count == 0 then model.notice=model.notice.."\nNo chords found in this chart." end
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
  local function present()
    presentation_ready=false
    local model={title="ChordReader",notice=notice,body="",size=state.size,actions={}}
    local actions=model.actions
    if locked then model.body=notice; platform.present(model); return end
    if mode == "library" or mode == "setlists" or mode == "settings" or mode == "setlist" then
      row(actions,"library","Songs","setlists","Setlists","settings","Settings")
      model.active=mode == "setlist" and "setlists" or mode
      model.fixed_actions=#actions
      if selected_song() then row(actions,"back-reader","Resume song") end
    end
    if mode == "library" then
      model.title="Songs"
      row(actions,"new","New song","import","Import / Search")
      model.fixed_actions=#actions
      model.body=#state.songs == 0 and "No songs saved. Create a song or import a plain-text chart." or ""
      for _,song in ipairs(state.songs) do row(actions,"open:"..song.id,song.title) end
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
        local body,recognised,layout
        if platform.application_request then
          capture_session()
          layout=cached_chart and cached_chart.song_source == song.source and cached_chart.layout
            or music.prepare_chart(song.source)
          -- Each distinct original spelling is transposed by the checked renderer.
          -- Reuse the source positions on subsequent taps, including capo/key changes.
          local checked=music.render_prepared(layout,function(compact_source)
            local render_song={id=song.id,title=song.title,source=compact_source}
            local render_state={songs={render_song},setlists={},size=state.size,speed=state.speed,
              instrument=state.instrument,session=state.session,key_interval=key_interval,
              display_key=state.display_key,auto_cleanup=state.auto_cleanup}
            return encode(render_state)
          end)
          body,recognised=checked.text,checked.spans
        else
          local interval=state.key_interval or music.interval(shift)
          local capo_interval=music.interval(-capo)
          body=music.render(song.source,{letters=interval.letters+capo_interval.letters,
            semitones=interval.semitones-capo})
          recognised=music.recognise(body)
        end
        local spans,chords,seen={},{},{}
        for _,located in ipairs(recognised) do
          spans[#spans+1]={located.beginning.units,located.ending.units}
          local spelling=music.print(located.chord)
          if not seen[spelling] then chords[#chords+1]=spelling; seen[spelling]=true end
        end
        cached_chart={song_id=song.id,song_source=song.source,shift=shift,capo=capo,
          interval_key=interval_key,display_key=display_key,
          body=body,spans=spans,chords=chords,layout=layout}
      end
      model.body=cached_chart.body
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
        row(actions,"search-web","Search web","fetch","Import URL","choose-file","Choose file")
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
      model.title="Settings"
      model.body=string.format("Text size: %d\nScroll speed: %d px/s\nInstrument: %s\nHand: %s\n\nOriginal ChordReader resources and GPLv3+ attribution are retained.",state.size,state.speed,state.instrument,left_handed and "left" or "right")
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
      local variants=(custom[state.instrument] or {})[selected_chord] or
        dictionary()[music.fingering_lookup_key(assert(music.parse(selected_chord)))] or {}
      if #variants > 0 then
        variation=(variation-1)%#variants+1
        local frets={table.unpack(variants[variation])}
        if left_handed then for index=1,math.floor(#frets/2) do frets[index],frets[#frets-index+1]=frets[#frets-index+1],frets[index] end end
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
  local function start_edit(target,title,body,id)
    pending_download=nil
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
  local function event(id,title,body)
    if locked then return end
    -- Native completion first reads the live editor, including keystrokes that
    -- have not produced an application event. This is transport state only.
    -- Early returns precede the resume-presentation bookkeeping so stale
    -- completions do not invalidate an already complete screen.
    if id == "download-draft" then
      if mode == "import" then draft_title=title; draft_body=body end
      return
    end
    if id == "downloaded" or id == "download_failed" then
      if not pending_download or title ~= pending_download.ticket or mode ~= "import" then return end
      local unchanged=draft_body == pending_download.body
      pending_download=nil
      if not unchanged then notice="Download finished; your edited text was kept"; present(); return end
    end
    local resume_ready=id == "resume" and presentation_ready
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
    elseif id == "library" or id == "setlists" or id == "settings" then mode=id; scrolling=false; pending_download=nil
    elseif id == "new" or id == "import" then start_edit(id == "new" and "edit" or "import")
    elseif id:sub(1,5) == "open:" then
      if platform.application_request then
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
      pending_download=nil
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
          if platform.application_request then
            changed=transition("setlist",draft_title,table.concat(ids,"\n"),
              editing_id and tostring(editing_id) or "")
          else
            local list={name=draft_title,ids=ids}
            if editing_id then state.setlists[editing_id]=list else state.setlists[#state.setlists+1]=list end
          end
          if changed and save() then mode="setlists" end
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
          custom[state.instrument]=custom[state.instrument] or {}
          custom[state.instrument][spelling]={frets}; selected_chord=spelling; variation=1
          if save_custom() then mode="diagram" else notice="Custom fingering could not be saved" end
        end
      else
        local changed=true
        if platform.application_request then changed=transition("save-chart",editing_id or "",draft_title,draft_body)
        else
          local song=editing_id and song_by_id(editing_id)
          if not song then
            local number=1; while song_by_id(tostring(number)) do number=number+1 end
            song={id=tostring(number)}; state.songs[#state.songs+1]=song
          end
          song.title=draft_title; song.source=draft_body; selected=song.id
        end
        if changed and save() then mode="reader"; scroll=0; shift=0; capo=0; state.key_interval=nil end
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
      if not platform.choose_file() then notice="The Android document picker could not be opened" end
    elseif id == "import_failed" then notice="The selected document could not be read; existing songs were retained"
    elseif id == "exported" then notice="File saved"
    elseif id == "export_failed" then notice="The selected document could not be written; the song remains saved here"
    elseif id == "search-web" then
      local terms=draft_title:gsub("^%s+",""):gsub("%s+$","")
      if terms == "" then notice="Enter search words in the title field"
      elseif platform.search_ib(terms.." chords") then
        notice="Search request sent to IB Prepaint."
      else
        notice="IB search is unavailable. Install or enable the search-capable IB Prepaint app, then tap Search web again."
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
      save()
    elseif id == "font-down" or id == "font-up" then
      local size=math.max(8,math.min(96,state.size+(id == "font-down" and -2 or 2)))
      if platform.application_request then transition("size",tostring(size)) else state.size=size end
      save()
    elseif id == "instrument" then
      local instrument=state.instrument == "Guitar" and "Ukulele" or "Guitar"
      if platform.application_request then transition("instrument",instrument) else state.instrument=instrument end
      variation=1; save()
    elseif id == "hand" then left_handed=not left_handed; platform.write("laterality.txt",left_handed and "left" or "right")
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
      local latest=platform.read("library.txt")
      if latest ~= raw then resume_ready=false end
      if latest and latest ~= raw then
        local valid,loaded=pcall(decode,latest)
        if valid then
          state.songs=loaded.songs; state.setlists=loaded.setlists
          state.size=loaded.size; state.speed=loaded.speed; state.instrument=loaded.instrument
          state.display_key=loaded.display_key
          state.auto_cleanup=loaded.auto_cleanup
          raw=latest
          raw_checked=false
          checked_transition=nil
          if selected and not selected_song() then selected=nil; mode="library"; scrolling=false end
        else locked=true; notice="Stored library changed to an unreadable format; its bytes were preserved"; present(); return end
      end
    elseif id == "suspend" then
      if scrolling then presentation_ready=false end
      scrolling=false
      if not save() then presentation_ready=false end
      return
    end
    if mode ~= "reader" then panel=nil end
    local saved=save()
    -- Initial resume still admits the restored snapshot, and failed rendering
    -- still retries. An unchanged, complete screen needs no second View tree.
    if id == "resume" and resume_ready and saved and notice == previous_notice then
      presentation_ready=true
      return
    end
    present()
  end
  local function tick(elapsed)
    if not locked and scrolling and mode == "reader" then
      local distance
      if platform.application_request then
        local reply=assert(platform.application_request("e"..field(tostring(state.speed))..
          field(tostring(elapsed))..field(tostring(remainder))))
        assert(reply:sub(1,1) == "1",reply:sub(2))
        local delta,retained=reply:sub(2):match("^(%d+)\t(%d+)$")
        distance,remainder=assert(tonumber(delta)),assert(tonumber(retained))
      else
        local total=elapsed*state.speed+remainder
        remainder=total%1000; distance=math.floor(total/1000)
      end
      scroll=viewport_position()+distance
      platform.scroll(scroll)
    end
  end
  present()
  return {event=event,tick=tick,stop=save, snapshot=function() return encode(state) end}
end
return {new=new,encode=encode,decode=decode,online_chart=online_chart}
