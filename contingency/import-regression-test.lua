-- SPDX-License-Identifier: GPL-3.0-or-later
-- Import transport tests. ART and Android Views are explicitly simulated;
-- this suite does not qualify music semantics, live websites or Android JNI.
local repository=assert(arg[1],"Absolute repository path required")
package.path=repository.."/contingency/?.lua"
package.loaded.music=assert(loadfile(repository.."/contingency/managed-music.lua"))()
local application=require("app")
local plain="  C♯\tG/B\r\nA lyric with no chord symbols.\r\n\n"
assert(application.online_chart(plain) == plain,"Plain source bytes changed")
assert(application.online_chart("<PRE class='chart'>C&amp;G<br />one<BR>two\r\n</PRE>") ==
  "C&G\none\ntwo\r\n","HTML fragment or line breaks were lost")
assert(application.online_chart('<html><prelude>wrong</prelude><pre>A&lt;B</pre></html>') ==
  "A<B","Preformatted tag boundary or escaped text was lost")
assert(application.online_chart([[<div DATA-CONTENT = '{"store":{"page":{"data":{"tab_view":{"wiki_tab":{"content":"[tab][ch]Am[/ch] a line[/tab]"}}}}}}'></div>]]) ==
  "[Am] a line","Single-quoted chart payload was not extracted")
assert(not application.online_chart([[<div data-content='{"store":true}'></div>]]),
  "Malformed chart object was accepted")
assert(not application.online_chart("<html><p>No supported chart here</p></html>"))

local files,model,requests={},nil,{}
local platform={
  read=function(name) return files[name] end,
  write=function(name,bytes) files[name]=bytes; return true end,
  present=function(packet) model=packet end,
  scroll=function() end,scroll_position=function() return 0 end,
  application_request=function(request)
    assert(request:sub(1,1) == "v","This import-draft test must not simulate music or save transitions")
    return "1"..request:sub(2)
  end,
  fetch=function(url,ticket) requests[#requests+1]={url=url,ticket=ticket}; return true end,
  pitch_up=function() error("Not reached") end,
  pitch_down=function() error("Not reached") end,
  accidental_symbol=function() error("Not reached") end,
}
local app=application.new(platform)
app.event("incoming","Original.txt",plain)
assert(model.edit_title == "Original" and model.body == plain and #requests == 0)
app.event("incoming","A shared page","  https://example.invalid/chart?q=a&b=%23  \n")
local first=requests[#requests]
assert(#requests == 1 and first.url == "https://example.invalid/chart?q=a&b=%23" and first.ticket ~= "")
app.event("save",model.edit_title,model.body)
assert(#application.decode(app.snapshot()).songs == 0 and model.notice:find("still downloading",1,true),
  "A bare shared URL was saved as a song")
app.event("download-draft","My edited title","My unfinished lyric edit")
app.event("downloaded",first.ticket,"<pre>C\nOld network response</pre>")
assert(model.edit_title == "My edited title" and model.body == "My unfinished lyric edit" and
  model.notice:find("edited text was kept",1,true),"A late response overwrote live unsaved edits")

local url="https://example.invalid/chart"
app.event("incoming","Earlier",url)
local earlier=requests[#requests]
app.event("incoming","Later",url)
local later=requests[#requests]
assert(earlier.ticket ~= later.ticket,"Repeated same-URL downloads reused a ticket")
app.event("download-draft","Later title edited while fetching",url)
app.event("downloaded",earlier.ticket,"<pre>Wrong stale response</pre>")
assert(model.body == url,"Earlier same-URL response displaced the active draft")
app.event("downloaded",later.ticket,"<pre>Am<br />New response &amp; original text</pre>")
assert(model.edit_title == "Later title edited while fetching" and
  model.body == "Am\nNew response & original text","Current response or edited title was lost")

app.event("incoming","Cancelled",url)
local cancelled=requests[#requests]
app.event("cancel",model.edit_title,model.body)
local previous=model
app.event("downloaded",cancelled.ticket,"<pre>Cancelled response</pre>")
assert(model == previous and not model.editable,"Cancelled download reopened the importer")
app.event("import","","")
app.event("fetch","Manual URL","\n "..url.."\t")
local manual=requests[#requests]
assert(manual.url == url,"Manual URL whitespace was not trimmed")
app.event("download_failed",manual.ticket,"No response from the server")
assert(model.notice == "No response from the server" and model.body == "\n "..url.."\t")
app.event("save",model.edit_title,model.body)
assert(model.notice:find("Choose Import URL",1,true) and #application.decode(app.snapshot()).songs == 0)
local before=#requests
local lyric="Visit https://example.invalid/chart\nC  G\nA line after a URL\n"
app.event("incoming","Not a link",lyric)
assert(model.body == lyric and #requests == before,"A URL within source text triggered a download")
local intact=app.snapshot()
app.event("incoming","Invalid.txt","C\0broken")
assert(app.snapshot() == intact and model.notice:find("UTF-8",1,true))

local searches={}
platform.pick_chart=function(query) searches[#searches+1]=query; return true end
local title="Björk & C♯"
app.event("import","","")
app.event("pick-chart","   ","")
app.event("pick-chart",title,"Existing chart")
assert(#searches==0 and model.body=="Existing chart")
app.event("pick-chart",title,"")
assert(searches[1]==title.." chords")
app.event("suspend",title,"")
app.event("download-draft",title,"")
local prior=app.snapshot()
app.event("chart-result","",[[{"kind":"pre","text":"   C♯\tG/B\nOne & two \ud83c\udfb5\n"}]])
app.event("resume","","")
assert(model.edit_title==title and model.body=="   C♯\tG/B\nOne & two 🎵\n" and app.snapshot()==prior)
app.event("pick-chart",title.." chords","")
assert(searches[2]==title.." chords")
app.event("chart-cancelled","","")
assert(model.edit_title==title.." chords" and model.body=="")
app.event("pick-chart",title,"")
app.event("download-draft",title,"Live edit")
app.event("chart-result","",[[{"kind":"page","text":"Stale page"}]])
assert(model.body=="Live edit")
for _,source in ipairs({"null","[]","broken",[[{"kind":"pre","text":"\ud800"}]],
    [[{"kind":"pre","text":"\u0000"}]],[[{"kind":"html","text":"No"}]],
    [[{"kind":"page","text":"https://example.invalid/song"}]],
    '{"kind":"selection","text":"'..string.rep("x",49153)..'"}'}) do
  app.event("pick-chart",title,"")
  app.event("chart-result","",source)
  assert(model.body=="" and model.notice:find("could not return",1,true))
end
for _,kind in ipairs({"selection","page"}) do
  app.event("pick-chart",title,"")
  app.event("chart-result","",'{"kind":"'..kind..'","text":"  G   C\\nOne & two"}')
  assert(model.body=="  G   C\nOne & two" and app.snapshot()==prior)
end
app.event("pick-chart",title,"")
app.event("cancel",title,"")
app.event("chart-result","",[[{"kind":"pre","text":"Late chart"}]])
assert(not model.editable and #requests==before)
print("PASS\tIB chart handoff, exact Unicode draft, review, stale and malformed returns")

-- Optional private acceptance inputs never become public repository fixtures.
local supplied=0
for index=2,#arg do
  local file=assert(io.open(arg[index],"rb"))
  local source=file:read("a"); file:close()
  app.event("incoming","Private input.txt",source)
  assert(model.body == source,"Incoming document changed private source bytes")
  supplied=supplied+1
end
print("PASS\timport extraction, shared URL review, draft preservation, cancellation and stale-response controls")
print("private_input_drafts\t"..supplied)
