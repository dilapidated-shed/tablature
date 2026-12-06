-- Transport adapter only. Music, chart and key decisions execute checked Idriç.
local music={}
local request
local function field(text) return assert(utf8.len(text))..":"..text end
local function call(command)
  local response=assert(request(command),"Checked Idriç application call failed")
  local status=response:sub(1,1)
  assert(status == "0" or status == "1","Invalid checked application reply")
  if status == "0" then return nil,response:sub(2) end
  return response:sub(2)
end
function music.use_idric(up,down,symbol,application_request)
  assert(type(application_request) == "function","Checked managed application export is required")
  request=application_request
end
function music.parse(source)
  local canonical,problem=call("p"..source)
  if not canonical then return nil,problem end
  return {source=source,canonical=canonical}
end
function music.print(chord) return chord.canonical end
function music.fingering_lookup_key(chord) return assert(call("f"..chord.source)) end
function music.interval(semitones)
  return {letters=assert(tonumber(assert(call("i"..tostring(semitones))))),semitones=semitones}
end
function music.render(source,interval)
  return assert(call("r"..field(tostring(interval.letters))..field(tostring(interval.semitones))..field(source)))
end
local function chart_spans(source,rows)
  local scalar_count=assert(utf8.len(source),"Invalid checked chart UTF-8")
  local found={}
  local byte,scalar,units=1,0,0
  local function boundary(wanted_scalar,wanted_byte,wanted_units)
    assert(wanted_scalar and wanted_byte and wanted_units and
      wanted_scalar >= scalar and wanted_scalar <= scalar_count and
      wanted_byte <= #source,"Invalid checked chart span bounds")
    -- Visit each displayed scalar at most once, even with many chord spans.
    while scalar < wanted_scalar do
      local character=utf8.codepoint(source,byte)
      byte=assert(utf8.offset(source,2,byte))
      scalar=scalar+1; units=units+(character > 0xffff and 2 or 1)
    end
    assert(byte-1 == wanted_byte and units == wanted_units,
      "Inconsistent checked chart span coordinates")
  end
  local position=1
  while position <= #rows do
    local newline=assert(rows:find("\n",position,true),"Truncated checked chart span reply")
    local row=rows:sub(position,newline-1)
    local first,last,byte_first,byte_last,unit_first,unit_last,canonical,fingering=
      row:match("^(%d+)\t(%d+)\t(%d+)\t(%d+)\t(%d+)\t(%d+)\t([^\t\r%z]+)\t([^\t\r%z]+)$")
    assert(first,"Invalid checked chart span reply")
    assert(utf8.len(canonical) and utf8.len(fingering),"Invalid checked chord UTF-8")
    local beginning={scalar=tonumber(first),byte=tonumber(byte_first),units=tonumber(unit_first)}
    local ending={scalar=tonumber(last),byte=tonumber(byte_last),units=tonumber(unit_last)}
    assert(ending.scalar > beginning.scalar,"Empty checked chart span")
    boundary(beginning.scalar,beginning.byte,beginning.units)
    boundary(ending.scalar,ending.byte,ending.units)
    local original=source:sub(beginning.byte+1,ending.byte)
    found[#found+1]={beginning=beginning,ending=ending,original=original,
      chord={source=original,canonical=canonical,fingering=fingering}}
    position=newline+1
  end
  return found
end
function music.recognise(source)
  return chart_spans(source,assert(call("c"..source)))
end
function music.reader_view(encoded)
  local payload=assert(call("j"..encoded))
  local colon=assert(payload:find(":",1,true),"Missing checked chart length")
  local count_text=assert(payload:sub(1,colon-1):match("^%d+$"),"Invalid checked chart length")
  local count=tonumber(count_text)
  assert(count and count >= 0 and count <= #payload,"Invalid checked chart length")
  local after=assert(utf8.offset(payload,count+1,colon+1),"Truncated checked chart text")
  local text=payload:sub(colon+1,after-1)
  assert(utf8.len(text) == count,"Invalid checked chart text")
  -- Finish framing and coordinate validation before publishing any cache entry.
  return {text=text,spans=chart_spans(text,payload:sub(after))}
end
function music.parse_key(source)
  local canonical,problem=call("n"..source)
  if not canonical then return nil,problem end
  return {source=canonical}
end
function music.print_key(key) return key.source end
function music.key_interval(source,destination)
  local result,problem=call("k"..field(source)..field(destination))
  if not result then return nil,problem end
  local letters,semitones,from,to=result:match("^(%-?%d+)\t(%-?%d+)\t([^\t]+)\t([^\t]+)$")
  assert(letters,"Invalid checked key interval reply")
  return {letters=tonumber(letters),semitones=tonumber(semitones),
    source_key={source=from},destination_key={source=to}}
end
return music
