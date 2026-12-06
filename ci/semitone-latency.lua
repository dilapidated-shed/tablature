-- Report synchronous Lua event callbacks in the installed semitone trial.
-- The acceptance driver captures a single app process, from before the first
-- tap through the twelfth return step and a final up/down pair.
local log_path = assert(arg[1], "expected the installed semitone trial log")
local samples = {up = {}, down = {}, all = {}}
local expected = {}
for _, direction in ipairs({"up", "down"}) do
    for _ = 1, 12 do expected[#expected + 1] = direction end
end
expected[#expected + 1] = "up"
expected[#expected + 1] = "down"

for line in io.lines(log_path) do
    local event = line:match("ChordReader:%s+EVENT_LATENCY event=(%S+)")
    if event == "up" or event == "down" then
        local elapsed = line:match("EVENT_LATENCY event=%S+ elapsed_ms=(%d+) success=1%s*$")
        local duration = tonumber(elapsed)
        assert(math.type(duration) == "integer", "malformed or unsuccessful " .. event .. " callback")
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
