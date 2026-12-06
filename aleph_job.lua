-- Aleph modification, 2026-11-15: background processes, started and watched
-- in one place.
--[[--
Work that would hold up the reader (reading a whole book for X-Ray, asking a
website, making covers, writing the library index) runs in another process:
KOReader's ffi/util runInSubProcess. Seven parts of Aleph each had their own
copy of starting one, looking once in a while for it to end, and stopping
one that takes too long. They share this now.

    local Job = require("aleph_job")
    if not Job.available() then ... end          -- some devices have none
    local pid = Job.start(function() ... end)    -- the work, in the other process; nil if it did not start
    local cancel = Job.watch(pid, {
        every = 1,            -- seconds between looks (1 unless given)
        timeout = 240,        -- stopped after this long, if given
        on_tick = function() end,                 -- at each look that finds it still running
        keep_free = KB,       -- stopped when the device's free memory stays below this (1.3.947)
        on_done = function(late, low) end,        -- once: late is true when it was stopped; low, for memory
    })
    Job.finished(pid)         -- whether it has ended (an error asking counts as ended)
    Job.stop(pid)             -- ends it now
    Job.exitNote(pid)         -- how it ended, once it has ("ended", "died: ...", ...), else nil

The process shares nothing with KOReader once started: it hands its result
back in a file (aleph_file.lua), read in on_done. Job.watch looks from
KOReader's own loop, so on_done runs there; cancel() stops the looking (not
the process).
]]

local Job = {}

local function util()
    local ok, u = pcall(require, "ffi/util")
    if ok and type(u) == "table" and type(u.runInSubProcess) == "function" and type(u.isSubProcessDone) == "function" then
        return u
    end
end
Job.util = util

-- Aleph modification, 2026-11-24 (1.3.49): none once KOReader quits or
-- restarts. A process started as KOReader closed (the library index, written
-- in the background since 1.1.47) left KOReader ending in a segmentation
-- fault: on a restart the Kindle's launcher saw the crash instead of the
-- restart code and KOReader did not open again (crash.log 24 Nov 15:55; every
-- "Segmentation fault" of that day came after one). Work is then done at
-- once, or waits for the next start (Aleph sync marks its books to send).
Job.quitting = false
function Job.available() return util() ~= nil and not Job.quitting end

-- opts.optional: work that can wait (the weather, Collections from Calibre,
-- Goodreads in the background): not started while memory is low
-- (aleph_mem.lua), returning nil, "low memory".
-- Aleph modification, 2026-11-23 (1.3.32): heavy work (making covers,
-- reading Calibre-Web's catalogue or Calibre's device files) one at a time.
-- Each background process is a copy of KOReader; two heavy ones together
-- pushed a Paperwhite out of memory (crash.log 23 Nov 18:15). opts.heavy: one
-- that is not started while another heavy one runs (nil, "busy": callers try
-- again later). Before a heavy one starts, Lua's garbage is collected, so the
-- copy does not carry it.
local heavy = {}                 -- pid -> { name, since }
local HEAVY_STALE = 15 * 60      -- a heavy job not heard of for this long no longer counts

function Job.heavyBusy()
    local now = os.time()
    for pid, h in pairs(heavy) do
        if now - h.since > HEAVY_STALE then heavy[pid] = nil end
    end
    local pid, h = next(heavy)
    return pid ~= nil, h and h.name
end

-- 1.3.35 (diagnostic): heavy jobs being tracked.
function Job.heavyCount()
    local n = 0
    for _pid in pairs(heavy) do n = n + 1 end
    return n
end

-- 1.3.60: every job started, so work that can wait does not start on top of
-- others. After closing a book, a cloud push and pull, Goodreads, the
-- statistics sync and the covers all started within seconds: the free memory
-- went from 400 to 76 MB and the Paperwhite stood still for a good while
-- (crash.log 24 Nov 19:51). Work that can wait (opts.optional) starts only
-- with 150 MB free (200 MB on a small device) and with fewer than two other
-- jobs running; its callers already try again later.
local live = {}                  -- pid -> since
local LIVE_STALE = 15 * 60
local function liveCount()
    local now, n = os.time(), 0
    for pid, since in pairs(live) do
        if now - since > LIVE_STALE then live[pid] = nil else n = n + 1 end
    end
    return n
end

-- 1.3.73: how a job ended. A process killed by the system (memory) and one
-- that ran and failed look the same from here: no result file. Each job
-- now writes a small marker file as its first act ("start"), and "end" when
-- its work returns or "error ..." when it raised one. When the job is over
-- the marker says which it was, and crash.log gets one line:
--   Aleph: background job over: cloud pull - ended, 6 s
--   Aleph: background job over: cloud pull - died: it started and was gone without finishing (killed?), 12 s
--   Aleph: background job over: cloud push - never started: gone before it began (killed?), 1 s
-- No marker folder (a device without one): nothing is said.
local info = {}                  -- pid -> { name, since, mark }
local exits = {}                 -- pid -> how it ended (last 20)
local exit_order = {}
local mark_serial = 0
local mark_dir_ready, mark_dir

-- 1.3.74: in the device's temporary folder (memory on a Kindle), not the
-- cache on its flash: two small writes for every job would be writes for
-- nothing that must last. Job.MARK_DIR to choose another (tests).
local function markDir()
    if mark_dir_ready ~= nil then return mark_dir end
    mark_dir_ready = false
    pcall(function()
        local lfs = require("libs/libkoreader-lfs")
        local dir = Job.MARK_DIR or ((os.getenv("TMPDIR") or "/tmp") .. "/aleph-jobs")
        if lfs.attributes(dir, "mode") ~= "directory" then
            if Job.MARK_DIR then require("util").makePath(dir) else lfs.mkdir(dir) end
        end
        if lfs.attributes(dir, "mode") ~= "directory" then return end
        -- Left over from a session that ended with jobs running.
        for f in lfs.dir(dir) do
            if f:match("%.mark$") then os.remove(dir .. "/" .. f) end
        end
        -- Writable?
        local probe = dir .. "/probe"
        local f = io.open(probe, "w")
        if not f then return end
        f:close(); os.remove(probe)
        mark_dir, mark_dir_ready = dir, true
    end)
    return mark_dir
end

local function writeMark(path, text)
    local f = io.open(path, "w")
    if f then f:write(text); f:close() end
end

local function withMark(fn, path)
    return function(...)
        writeMark(path, "start")
        local ok, err = pcall(fn, ...)
        if ok then
            writeMark(path, "end")
        else
            writeMark(path, "error " .. tostring(err):sub(1, 160):gsub("%s+", " "))
            error(err, 0)
        end
    end
end

local function ended(pid, how)
    local i = info[pid]
    info[pid] = nil
    if not i then return end
    local state
    if i.mark then
        local f = io.open(i.mark, "r")
        local text = f and f:read("*a") or nil
        if f then f:close() end
        os.remove(i.mark)
        if text == "end" then state = "ended"
        elseif text == "start" then
            state = how == "stopped" and "stopped after its time"
                or "died: it started and was gone without finishing (killed?)"
        elseif text and text:match("^error") then state = "failed: " .. text:gsub("^error ", "")
        else state = "never started: gone before it began (killed?)" end
    end
    if not state then return end
    exits[pid] = state
    exit_order[#exit_order + 1] = pid
    if #exit_order > 20 then exits[table.remove(exit_order, 1)] = nil end
    pcall(function()
        require("logger").info("Aleph: background job over:", i.name, "-", state .. ",", os.time() - i.since, "s")
    end)
end

-- 1.3.83: how many background processes are alive (for the crash.log heartbeat).
function Job.liveCount()
    local n = 0
    for _pid in pairs(live) do n = n + 1 end
    return n
end

function Job.exitNote(pid) return exits[pid] end

function Job.start(fn, opts)
    local u = util()
    if not u then return nil end
    if Job.quitting then return nil, "quitting" end
    if opts and opts.heavy then
        local busy, other = Job.heavyBusy()
        if busy then
            pcall(function() require("logger").info("Aleph: background work waits for another:", opts.name or "?", "after", other or "?") end)
            return nil, "busy"
        end
        collectgarbage("collect")
    end
    if opts and opts.optional then
        local Mem = require("aleph_mem")
        if Mem.low() or Mem.low(Mem.need(150 * 1024, 200 * 1024)) or liveCount() >= 2 then
            pcall(function() require("logger").info("Aleph: background work put off, memory low or others running:", Mem.describe(), opts.name or "", liveCount(), "running") end)
            return nil, "low memory"
        end
    end
    -- 1.3.59: opts.nogc: the process does not collect garbage. A background
    -- process is a copy of KOReader; its collector walks every object in it,
    -- and each object touched is a page copied (Lua's heap, 72 MB: each
    -- Calibre-Web download took about 85 MB from the free memory until it
    -- ended, crash.log 24 Nov 19:03). For short work that makes little
    -- garbage (a download written to a file, covers).
    if opts and opts.nogc then
        local inner = fn
        fn = function(...)
            collectgarbage("stop")
            return inner(...)
        end
    end
    -- 1.3.948: opts.deadline (seconds): the process ends itself then, even
    -- with KOReader's loop standing still (the system's alarm: Job.watch's
    -- timeout was handled 33 minutes late, crash.log 5 Dec).
    if opts and opts.deadline then
        -- 1.3.957: said once whether the system's alarm can be set (the hard
        -- time limit works) or not (only Job.watch's, on KOReader's loop).
        if Job._alarm_said == nil then
            local ok_a = pcall(function()
                local ffi = require("ffi")
                pcall(ffi.cdef, "unsigned int alarm(unsigned int seconds);")
                return ffi.C.alarm
            end)
            Job._alarm_said = ok_a
            pcall(function()
                require("logger").info("Aleph: background jobs' hard time limit:", ok_a and "active" or "NOT available on this device")
            end)
        end
        local inner, seconds = fn, math.ceil(opts.deadline)
        fn = function(...)
            local alarm
            pcall(function()
                local ffi = require("ffi")
                pcall(ffi.cdef, "unsigned int alarm(unsigned int seconds);")
                local f = ffi.C.alarm
                f(seconds)
                alarm = f
            end)
            local ok, err = pcall(inner, ...)
            if alarm then alarm(0) end
            if not ok then error(err, 0) end
        end
    end
    -- Without a name, the file that started it ("aleph_xr_ai", say).
    local name = opts and opts.name
    if not name then
        local si = debug.getinfo(2, "S")
        name = si and si.short_src and si.short_src:match("([%w_]+)%.lua$") or "?"
    end
    local mark
    local dir = markDir()
    if dir then
        mark_serial = mark_serial + 1
        mark = dir .. "/" .. os.time() .. "-" .. mark_serial .. ".mark"
        fn = withMark(fn, mark)
    end
    local ok, pid = pcall(u.runInSubProcess, fn)
    if ok and pid then
        live[pid] = os.time()
        info[pid] = { name = name, since = os.time(), mark = mark }
    elseif mark then
        os.remove(mark)
    end
    if ok and pid and opts and opts.heavy then heavy[pid] = { name = opts.name, since = os.time() } end
    -- Aleph modification, 2026-11-19 (1.2.51): each one in crash.log, with
    -- the memory left as it starts (a process of its own costs memory).
    if ok and pid then
        pcall(function()
            require("logger").info("Aleph: background job started:", name, "-", require("aleph_mem").describe(), "left")
        end)
    end
    return ok and pid or nil
end

function Job.finished(pid)
    local u = util()
    if not u then return true end
    local ok, done = pcall(u.isSubProcessDone, pid)
    local over = not ok or done and true or false
    if over then heavy[pid] = nil; live[pid] = nil; ended(pid, "done") end
    return over
end

function Job.stop(pid)
    local u = util()
    if pid then heavy[pid] = nil; live[pid] = nil end
    if not (u and pid) then return end
    pcall(function()
        if u.terminateSubProcess then u.terminateSubProcess(pid) end
        u.isSubProcessDone(pid, true)
    end)
    ended(pid, "stopped")
end

function Job.watch(pid, o)
    o = o or {}
    local UIManager = require("ui/uimanager")
    local every = o.every or 1
    local started = os.time()
    local cancelled = false
    local poll
    local low_looks = 0
    poll = function()
        if cancelled then return end
        local over = Job.finished(pid)
        local late, low = false, false
        -- 1.3.947: two looks in a row, not one passing dip.
        if not over and o.keep_free then
            local ok_m, is_low = pcall(function() return require("aleph_mem").low(o.keep_free) end)
            low_looks = (ok_m and is_low) and low_looks + 1 or 0
            low = low_looks >= 2
        end
        if not over and (low or (o.timeout and os.time() - started > o.timeout)) then
            if low then
                pcall(function() require("logger").warn("Aleph: background work stopped, memory running out:", require("aleph_mem").describe()) end)
            end
            Job.stop(pid)
            over, late = true, true
        else
            low = false
            -- ended by its own alarm before this look came
            if over and o.deadline and os.time() - started >= o.deadline then late = true end
        end
        if not over then
            if o.on_tick then pcall(o.on_tick) end
            if not cancelled then UIManager:scheduleIn(every, poll) end
            return
        end
        cancelled = true
        if o.on_done then
            local ok, err = pcall(o.on_done, late, low)
            if not ok then require("aleph_try").report("background job's result", err) end
        end
    end
    UIManager:scheduleIn(every, poll)
    return function() cancelled = true end
end

return Job
