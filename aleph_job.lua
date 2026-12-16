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
        every = 1,            -- seconds between looks (1.4.103: 1 for the first seconds, then 2.5, unless given)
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
-- 1.4.103: a job alive for over a minute is asked whether it is still
-- running (one nobody watches would otherwise count for 15 minutes and,
-- now that heavy work waits for any other job, hold it back).
local function liveCount()
    local now, n = os.time(), 0
    for pid, since in pairs(live) do
        if now - since > LIVE_STALE then live[pid] = nil
        elseif now - since > 60 and Job.finished and Job.finished(pid) then -- (removes it)
        else n = n + 1 end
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
    return liveCount() -- (1.4.103: the same count the start rules use)
end

function Job.exitNote(pid) return exits[pid] end
-- 1.4.103: the names of Aleph's background jobs alive now, for the log.
function Job.liveNames()
    local t = {}
    for pid in pairs(live) do t[#t + 1] = info[pid] and info[pid].name or tostring(pid) end
    return table.concat(t, ", ")
end

-- 1.4.89: KOReader copies running that are not Aleph's (KOReader's Cover
-- browser making covers, another plugin's work). `pids` is for tests.
function Job.otherForks(pids)
    if not pids then
        local ok, Mem = pcall(require, "aleph_mem")
        pids = ok and type(Mem) == "table" and Mem.forkPids and Mem.forkPids() or {}
    end
    local n = 0
    for _i, pid in ipairs(pids) do if not live[pid] then n = n + 1 end end
    return n
end
-- 1.4.91 (crash.log 12 Dec 14:32-15:01: Calibre-Web could not be read for
-- half an hour, "another KOReader process is running (1)"): some plugin
-- keeps a KOReader copy of its own running all the time, so counting copies
-- held Aleph's work back for good. What is waited for now is the work that
-- froze the Colorsoft: KOReader's Cover browser making covers, asked of it
-- (BookInfoManager:isExtractingInBackground). `bim` is for tests.
function Job.coverBrowserBusy(bim)
    bim = bim or package.loaded["bookinfomanager"]
    if type(bim) ~= "table" or type(bim.isExtractingInBackground) ~= "function" then return false end
    local ok, busy = pcall(bim.isExtractingInBackground, bim)
    return ok and busy == true
end

-- 1.4.89: a few quiet seconds after Home is built, when KOReader's Cover
-- browser starts making covers for the file browser under it: optional and
-- heavy work waits for them (and then for that process, Job.otherForks).
local quiet_until = 0
function Job.quietFor(seconds) quiet_until = math.max(quiet_until, os.time() + (seconds or 0)) end
function Job.quiet() return os.time() < quiet_until end
-- 1.4.104: seconds left of that quiet moment (0 when over).
function Job.quietLeft() return math.max(0, quiet_until - os.time()) end

function Job.start(fn, opts)
    local u = util()
    if not u then return nil end
    if Job.quitting then return nil, "quitting" end
    -- 1.5.8 (crash.log 14 Dec 20:16): not while KOReader re-renders the book
    -- (aleph_rerender.lua): held back, and started once it is over. The
    -- caller gets a stand-in it can watch or stop like a process.
    local okR, Rerender = pcall(require, "aleph_rerender")
    if okR and Rerender.running() then
        local name = opts and opts.name
        if not name then
            local si = debug.getinfo(2, "S")
            name = si and si.short_src and si.short_src:match("([%w_]+)%.lua$") or "?"
        end
        local token = { held = true, name = name }
        Rerender.hold(name, function()
            if token.dropped then return end
            local pid = Job.start(fn, opts)
            if pid then token.real = pid else token.dropped = true end
        end)
        return token
    end
    -- 1.4.89 (crash.log 12 Dec 13:25): never a second KOReader copy beside
    -- another one Aleph did not start, and not just after Home is built.
    if opts and (opts.optional or opts.heavy) then
        local busy = Job.coverBrowserBusy()
        if busy or Job.quiet() then
            pcall(function() require("logger").info("Aleph: background work waits:", opts.name or "?",
                busy and "- KOReader's Cover browser is making covers" or "- Home just built") end)
            return nil, opts.optional and "low memory" or "busy"
        end
    end
    if opts and opts.heavy then
        local busy, other = Job.heavyBusy()
        -- 1.4.103: nor beside any other copy of Aleph's (a sync pull, a
        -- download): the long freezes in the logs (195 s, 477 s) were two
        -- copies at once with memory nearly gone. Heavy work is tried again later.
        if not busy and liveCount() >= 1 then busy, other = true, Job.liveNames() end
        if busy then
            pcall(function() require("logger").info("Aleph: background work waits for another:", opts.name or "?", "after", other or "?") end)
            return nil, "busy"
        end
        -- (1.4.63: not with another child process alive: the collection
        -- would make it copy all of Lua's memory; aleph_mem.lua)
        local okM, Mem = pcall(require, "aleph_mem")
        local kids = okM and Mem.childCount and Mem.childCount()
        if not kids or kids == 0 then collectgarbage("collect") end
    end
    if opts and opts.optional then
        local Mem = require("aleph_mem")
        -- 1.4.93: opts.need_kb, for small work (a few covers fetched,
        -- nothing collected): a free memory floor of its own.
        local need = tonumber(opts.need_kb) or Mem.need(150 * 1024, 200 * 1024)
        -- 1.4.103: beside another copy of Aleph's only with memory to spare
        -- for both (was: up to two others, whatever the memory).
        local others = liveCount()
        if Mem.low() or Mem.low(need) or others >= 2 or (others >= 1 and Mem.low(need * 2)) then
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
    if type(pid) == "table" then
        if pid.real then return Job.finished(pid.real) end
        return pid.dropped and true or false
    end
    local u = util()
    if not u then return true end
    local ok, done = pcall(u.isSubProcessDone, pid)
    local over = not ok or done and true or false
    if over then heavy[pid] = nil; live[pid] = nil; ended(pid, "done") end
    return over
end

function Job.stop(pid)
    if type(pid) == "table" then
        pid.dropped = true
        if pid.real then Job.stop(pid.real) end
        return
    end
    local u = util()
    if pid then heavy[pid] = nil; live[pid] = nil end
    if not (u and pid) then return end
    pcall(function()
        if u.terminateSubProcess then u.terminateSubProcess(pid) end
        u.isSubProcessDone(pid, true)
    end)
    ended(pid, "stopped")
end

-- 1.4.103: a job is looked at each second for its first seconds (most end
-- there), then every Job.SLOW_EVERY s: a sync pull of minutes woke KOReader
-- 60 times a minute. A caller's own `every` is kept.
Job.FAST_FOR = 4
Job.SLOW_EVERY = 2.5
function Job.watch(pid, o)
    o = o or {}
    local UIManager = require("ui/uimanager")
    local started = os.time()
    local function every()
        if o.every then return o.every end
        return (os.time() - started < Job.FAST_FOR) and 1 or Job.SLOW_EVERY
    end
    local cancelled = false
    local poll
    local low_looks = 0
    poll = function()
        if cancelled then return end
        -- 1.5.8: a job held back (aleph_rerender.lua): its time starts when it does.
        if type(pid) == "table" and not pid.real and not pid.dropped then
            started = os.time()
            UIManager:scheduleIn(2, poll)
            return
        end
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
            if not cancelled then UIManager:scheduleIn(every(), poll) end
            return
        end
        cancelled = true
        if o.on_done then
            local ok, err = pcall(o.on_done, late, low)
            if not ok then require("aleph_try").report("background job's result", err) end
        end
    end
    UIManager:scheduleIn(every(), poll)
    return function() cancelled = true end
end

return Job
