-- Report synchronous Lua event callbacks in the installed semitone trial.
-- The acceptance driver captures a single app process, from before the first
-- tap through the twelfth return step and a final up/down pair.
local log_path = assert(arg[1], "expected the installed semitone trial log")

-- dispatch_event appends the Lua heap count. Older recordings end at
-- success. Match each complete format so conflicting status fields fail.
local function callback(line)
    local event, fields = line:match("ChordReader:%s+EVENT_LATENCY event=(%S+)(.*)$")
    if event ~= "up" and event ~= "down" then return end
    local elapsed = fields:match("^ elapsed_ms=(%d+) success=1 lua_kib=%d+%s*$")
                 or fields:match("^ elapsed_ms=(%d+) success=1%s*$")
    local duration = tonumber(elapsed)
    assert(math.type(duration) == "integer", "malformed or unsuccessful " .. event .. " callback")
    return event, duration
end

if log_path == "--self-test" then
    local prefix = "I ChordReader: EVENT_LATENCY event="
    local event, duration = callback(prefix .. "up elapsed_ms=6 success=1 lua_kib=233")
    assert(event == "up" and duration == 6)
    event, duration = callback(prefix .. "down elapsed_ms=0 success=1")
    assert(event == "down" and duration == 0)
    for _, fields in ipairs({"success=0", "success=0 lua_kib=233", "success=10",
            "success=1 lua_kib=", "success=1 lua_kib=2 success=0", "success=1 extra"}) do
        assert(not pcall(callback, prefix .. "up elapsed_ms=6 " .. fields))
    end
    assert(not pcall(callback, prefix .. "down elapsed_ms=-1 success=1 lua_kib=0"))
    print("PASS\tSemitone timings accept both callback formats and reject failed or malformed samples")
    return
end

local samples = {up = {}, down = {}, all = {}}
local expected = {}
for _, direction in ipairs({"up", "down"}) do
    for _ = 1, 12 do expected[#expected + 1] = direction end
end
expected[#expected + 1] = "up"
expected[#expected + 1] = "down"

for line in io.lines(log_path) do
    local event, duration = callback(line)
    if event then
        local index = #samples.all + 1
        assert(event == expected[index], "unexpected " .. event .. " callback at step " .. index)
        samples[event][#samples[event] + 1] = duration
        samples.all[index] = duration
    end
end
assert(#samples.all == #expected,
    ("expected %d callbacks, observed %d"):format(#expected, #samples.all))

print("event\tcount\tp50_ms\tp95_ms\tmax_ms")
for _, event in ipairs({"up", "down", "all"}) do
    local values = samples[event]
    table.sort(values)
    local count = #values
    -- Nearest-rank quantiles. p95 equals the maximum for each 13-tap direction.
    print(table.concat({event, count, values[math.ceil(0.50 * count)],
        values[math.ceil(0.95 * count)], values[count]}, "\t"))
end
