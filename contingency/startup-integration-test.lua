-- SPDX-License-Identifier: GPL-3.0-or-later
-- Real checked Idriç replies through production Lua transport/application.
-- Only storage, Views and viewport callbacks are simulated; this is not ART.
local repository=assert(arg[1],"Absolute repository path required")
local executable=assert(arg[2],"Built CheckedRequest executable required")
local request_path=assert(arg[3],"Private request file path required")
package.path=repository.."/contingency/?.lua"
package.loaded.music=assert(loadfile(repository.."/contingency/managed-music.lua"))()
local application=require("app")
local function quoted(value) return "'"..value:gsub("'","'\\''").."'" end
local calls={}
local function checked(request)
  local op=request:sub(1,1)
  calls[op]=(calls[op] or 0)+1
  if op == "j" then
    local projected=application.decode(request:sub(2))
    assert(#projected.songs == 1 and #projected.setlists == 0 and
      projected.songs[1].id == projected.session.id,"Startup transmitted unrelated songbook contents")
  end
  local output=assert(io.open(request_path,"wb"))
  assert(output:write(request)); assert(output:close())
  local process=assert(io.popen(quoted(executable).." "..quoted(request_path),"r"))
  local response=assert(process:read("*a"))
  assert(process:close(),"Checked request process failed")
  assert(response:sub(1,1) == "0" or response:sub(1,1) == "1","Malformed checked response")
  return response
end
local original="🧪 [C#]\r\nAm G\nlyric [F] and Am\n"
local normalized="🧪 [C♯]\r\nAm G\nlyric [F] and Am\n"
local raised="🧪 [D]\r\nA♯m G♯\nlyric [F♯] and Am\n"
local written="🧪 [D♯]\r\nBm A\nlyric [G] and Am\n"
local untouched="C\nA separate synthetic chart\n"
local initial=application.encode({size=20,speed=24,instrument="Guitar",
  songs={{id="1",title="Synthetic Unicode chart",source=original},
    {id="2",title="Other synthetic chart",source=untouched}},
  setlists={{name="Both",ids={"2","1","2"}}},
  session={id="1",screen="reading_song",shift=0,capo=0,scroll=37}})
local files={["library.txt"]=initial}
local model,position,presents,writes=nil,0,0,0
local platform={
  read=function(name) return files[name] end,
  write=function(name,bytes) writes=writes+1; files[name]=bytes; return true end,
  present=function(packet) presents=presents+1; model=packet end,
  scroll=function(value) position=value end,
  scroll_position=function() return position end,
  application_request=checked,
}
local function stored() return application.decode(assert(files["library.txt"])) end
local function preserved()
  local state=stored()
  assert(state.songs[1].source == original and state.songs[2].source == untouched,
    "A startup/reader action changed immutable chart bytes")
  assert(table.concat(state.setlists[1].ids,",") == "2,1,2","Reader projection changed a setlist")
end
local app=application.new(platform)
local function has(id)
  for _,button in ipairs(model.actions) do if button.id == id then return button end end
end
local function tap(id,title,body)
  assert(has(id),"Action must be reachable: "..id)
  app.event(id,title or "",body or "")
end
local function closed_reader()
  local fixed={"library","down","up","scroll","slower","faster","chord-changes","key-menu","song-menu"}
  assert(model.keep_screen_on and model.separate_panel and not model.active)
  assert(model.fixed_actions == #fixed and #model.actions == #fixed,"Unexpected reader clutter")
  for index,id in ipairs(fixed) do assert(model.actions[index].id == id,"Moved reader control: "..id) end
end
assert(model.body == normalized and #model.spans == 4 and position == 37,
  "Real checked startup changed chart text, highlighting or saved viewport")
assert(model.spans[1][1] == 4 and model.spans[1][2] == 6 and
  model.spans[2][1] == 9 and model.spans[2][2] == 11 and
  model.spans[3][1] == 12 and model.spans[3][2] == 13 and
  model.spans[4][1] == 21 and model.spans[4][2] == 22,
  "Real Unicode spans use the wrong Android UTF-16 coordinates")
assert(calls.c == 1 and calls.j == 1 and presents == 1)
app.event("resume","","")
assert(calls.v == 1 and calls.j == 1 and presents == 1 and writes == 0,
  "Real startup admission was skipped or repeated the completed screen")
app.event("resume","","")
assert(calls.v == 1 and calls.j == 1 and presents == 1,"Unchanged live resume repeated checked work")

closed_reader()
tap("song-menu")
assert(has("edit") and has("share") and has("export") and has("delete-song") and
  has("clean-up") and not has("revert-original") and not has("capo-up"))
tap("chord-changes")
assert(has("chord:Am") and not has("delete-song") and not has("written-key"))
tap("key-menu")
assert(has("written-key") and has("display-key") and not has("edit") and not has("chord:Am"))
tap("key-menu")
closed_reader()
assert(position == 37 and calls.c == 1 and calls.j == 1 and calls.v == 1 and writes == 0,
  "Panel switching changed the chart, viewport or admission")
tap("up")
assert(model.body == raised and stored().session.shift == 1,"Actual checked semitone action changed meaning")
assert(model.spans[1][1] == 4 and model.spans[1][2] == 5,"Transposed highlight retained its old width")
preserved()
tap("key-menu")
tap("capo-up")
assert(model.body == normalized and stored().session.capo == 1,"Actual capo action failed to cancel the chromatic step")
preserved()
tap("capo-down"); tap("down")
assert(model.body == normalized,"Returning to original pitch changed rendering")
tap("display-key")
assert(model.title_only and model.editable and #model.actions == 2 and has("cancel"))
tap("save","D major","")
assert(model.body == original and stored().display_key.source == "D major",
  "A display key changed unchanged original token spellings")
closed_reader()
tap("key-menu"); tap("clear-display-key")
assert(model.body == normalized,"Clearing a display preference did not restore normal rendering")
closed_reader()
tap("key-menu"); tap("written-key"); tap("save","C major","D major")
assert(model.body == written and stored().key_interval.letters == 1 and
  stored().key_interval.semitones == 2,"Declared key transition did not preserve letter and semitone meaning")
preserved()

position=61
tap("song-menu"); tap("edit")
assert(model.edit_title == "Synthetic Unicode chart" and model.body == original and not has("settings"))
tap("cancel","Discard this title","Discard this draft")
closed_reader()
tap("song-menu"); tap("delete-song")
assert(#model.actions == 2 and has("confirm-delete-song") and not has("library"))
tap("cancel-delete-song")
closed_reader()
tap("song-menu"); tap("settings")
assert(has("back-reader") and not model.keep_screen_on)
tap("back-reader")
assert(model.body == written and position == 61,"Settings lost the key or reading position")
tap("library")
assert(has("open:1").new_row and has("open:2").new_row,"Song titles must occupy separate rows")
tap("import")
assert(has("choose-file") and has("search-web") and has("fetch") and has("as-setlist"))
tap("cancel")
assert(has("new") and has("import"),"Cancelling import should return to Songs")
tap("setlists"); tap("new-setlist"); tap("cancel")
assert(has("setlist:1"),"Cancelling setlist creation should return to Setlists")
tap("setlist:1"); tap("edit-setlist"); tap("cancel")
assert(has("edit-setlist") and has("open:2"),"Cancelling setlist edit lost the current setlist")
tap("back-reader")
closed_reader()
assert(model.body == written and position == 61 and stored().session.scroll == 61,
  "Resume must retain chart, key and scroll position")
preserved()
tap("song-menu")
assert(calls.c == 1,"A pitch or key change repeated original chart recognition")
app.event("suspend","","")
local before_views,before_calls=presents,calls.j
app=application.new(platform)
closed_reader()
assert(model.body == written and position == 61 and calls.j == before_calls+1 and calls.c == 2,
  "Process recreation lost checked key settings or viewport")
app.event("resume","","")
assert(presents == before_views+1,"Restored keyed chart was presented twice")
preserved()

-- Lua can frame this library, but checked startup must reject its negative
-- capo before publishing a chart or replacing the saved bytes.
local invalid=stored()
invalid.session.capo=-1
local invalid_bytes=application.encode(invalid)
assert(checked("v"..invalid_bytes) == "0Invalid saved capo: expected a nonnegative whole number",
  "Checked decoder accepted a negative capo or refused for the wrong reason")
files["library.txt"]=invalid_bytes
local before_writes,before_presents=writes,presents
local accepted,problem=pcall(application.new,platform)
assert(not accepted and tostring(problem):find("Invalid saved capo",1,true) and
  files["library.txt"] == invalid_bytes and writes == before_writes and presents == before_presents,
  "Failed real startup admission presented a chart or changed malformed persisted state")
files["library.txt"]="corrupt"
app=application.new(platform)
app.event("resume","","")
assert(files["library.txt"] == "corrupt" and writes == before_writes,
  "Unreadable startup bytes were overwritten")
assert(not calls.b,"Production reader used the separate text rendering request")
assert(os.remove(request_path))
print("PASS\tLIVE checked startup, reader menu reachability and isolation, cancel and resume, Unicode spans, transpose/capo, display/written keys, recreation, source/setlist preservation, corrupt-state refusal")
