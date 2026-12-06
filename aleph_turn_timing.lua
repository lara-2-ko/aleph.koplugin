-- Aleph modification, 2026-11-28 (1.3.98): how long a page turn takes.
--[[--
crash.log has whole-second times only, so a page turn that felt slow could not
be measured. This keeps millisecond times for the parts Aleph can see:

  * the page handler (Board:onPageUpdate: the Goodreads check), after KOReader
    has moved to the new page;
  * the paint: KOReader's own, then each of Aleph's painters (aleph_reader_paint.lua);
  * the time from the page handler to the end of the paint.

Nothing is written for a quick turn. A turn whose paint took 150 ms or more,
or whose update-to-paint took 400 ms or more, writes one line saying where the
time went; every 25 turns one line gives the average and the slowest.
The cost is a few clock reads per turn.
]]

local Timing = {}

-- 1.4.0: only with Settings > About > Troubleshooting log on.
function Timing.wanted()
    local ok, on = pcall(function() return require("aleph_debug").on() end)
    return ok and on and true or false
end

Timing.SLOW_PAINT = 150      -- ms
Timing.SLOW_TURN = 400       -- ms
Timing.SUMMARY_EVERY = 25    -- turns

-- Milliseconds, from KOReader's clock when there is one.
local time_mod
function Timing.clock()
    if time_mod == nil then
        local ok, time = pcall(require, "ui/time")
        time_mod = (ok and type(time) == "table" and time.now and time.to_ms) and time or false
    end
    if time_mod then return time_mod.to_ms(time_mod.now()) end
    return os.clock() * 1000
end

local function r(x) return math.floor(x + 0.5) end

local state
local function fresh()
    state = { start = nil, handler = nil, turns = 0, sum = 0, worst = 0, worst_note = "" }
end
fresh()

local function log(...)
    local ok, logger = pcall(require, "logger")
    if ok and logger then logger.info(...) end
end

-- The page handler starts (the page has changed) and ends.
function Timing.pageStart()
    if not Timing.wanted() then state.start = nil; return end
    state.start = Timing.clock()
end
function Timing.pageEnd()
    if state.start then state.handler = Timing.clock() - state.start end
end

-- A paint is over: base = KOReader's own paint in ms, parts = { {name, ms}, ... }.
function Timing.paintDone(base, parts)
    local total = base
    local words = { string.format("KOReader %d", r(base)) }
    for _i, p in ipairs(parts) do
        total = total + p[2]
        if p[2] >= 5 then words[#words + 1] = string.format("%s %d", p[1], r(p[2])) end
    end
    local turn = state.start and (Timing.clock() - state.start) or nil
    if not turn then return end           -- a paint with no page turn before it
    local handler = state.handler or 0
    state.start, state.handler = nil, nil
    local note = string.format("page handler %d, paint %d (%s)", r(handler), r(total), table.concat(words, ", "))
    state.turns = state.turns + 1
    state.sum = state.sum + turn
    if turn > state.worst then state.worst, state.worst_note = turn, note end
    if total >= Timing.SLOW_PAINT or turn >= Timing.SLOW_TURN then
        log(string.format("Aleph: page turn: %d ms from the page change to the end of the paint: %s", r(turn), note))
    end
    if state.turns >= Timing.SUMMARY_EVERY then
        log(string.format("Aleph: page turns: %d, on average %d ms, the slowest %d ms (%s)",
            state.turns, r(state.sum / state.turns), r(state.worst), state.worst_note))
        state.turns, state.sum, state.worst, state.worst_note = 0, 0, 0, ""
    end
end

function Timing.reset() fresh() end

return Timing
