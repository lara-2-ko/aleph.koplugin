-- Aleph modification, 2026-11-18: how much memory the device has left.
--[[--
A Kindle running KOReader with many plugins can come down to 20 MB or so,
and then everything slows to a crawl (a screen drawn in a minute). Starting
a background process (aleph_job.lua) costs most then, so Aleph's optional
background work (the weather, Collections from Calibre, Goodreads in the
background) waits while memory is low and tries again later; and how much
there is goes into crash.log each time Home is built, to tell what happened.

    Mem.availableKB()   MemAvailable from /proc/meminfo (MemFree + Cached
                        on old kernels), or nil where there is none
    Mem.low()           true below Mem.LOW_KB (50 MB)

Aleph modification, 2026-11-18 (1.2.34): a memory diary in crash.log, to
tell what uses the memory up when the device freezes or KOReader is killed.

    Mem.report(where)   one line: the memory the device has left, what
                        KOReader's process holds (VmRSS) and what of that
                        is Lua's (collectgarbage), each with the change
                        since the last line
    Mem.watch()         a line every 10 minutes while a book is open
    Mem.unwatch()       stops it (the book closed)
    Mem.pauseWatch()    / Mem.resumeWatch(): not while the device sleeps (1.4.100)

Lines are written when a book opens and closes, every 10 minutes while
reading, as the device goes to sleep and wakes up, and when the file
browser is ready. Below 50 MB left the line is a warning.
]]

local Mem = {}

Mem.LOW_KB = 50 * 1024

function Mem.parse(text)
    if type(text) ~= "string" then return nil end
    local avail = tonumber(text:match("MemAvailable:%s*(%d+)"))
    if avail then return avail end
    local free = tonumber(text:match("MemFree:%s*(%d+)"))
    local cached = tonumber(text:match("\nCached:%s*(%d+)")) or 0
    local buffers = tonumber(text:match("Buffers:%s*(%d+)")) or 0
    return free and (free + cached + buffers) or nil
end

function Mem.availableKB()
    local f = io.open("/proc/meminfo", "r")
    if not f then return nil end
    local text = f:read(4096)
    f:close()
    return Mem.parse(text)
end

-- Aleph modification, 2026-11-23 (1.3.32): the device's whole memory
-- (MemTotal), and whether it is a small one (a Kindle Paperwhite has 512 MB;
-- a Colorsoft twice that). Small devices wait for more free memory before
-- heavy work: crash.log 23 Nov, a Paperwhite killed at 147 MB free while
-- Calibre-Web's catalogue was read and covers were made.
local total_kb
function Mem.totalKB()
    if total_kb then return total_kb end
    local f = io.open("/proc/meminfo", "r")
    if not f then return nil end
    local text = f:read(4096)
    f:close()
    total_kb = tonumber(type(text) == "string" and text:match("MemTotal:%s*(%d+)") or nil)
    return total_kb
end
Mem.SMALL_KB = 700 * 1024
function Mem.small()
    local t = Mem.totalKB()
    return t ~= nil and t < Mem.SMALL_KB
end
-- `normal` on most devices, `small` (larger) on a small one; both in KB.
function Mem.need(normal, small)
    return Mem.small() and small or normal
end

function Mem.low(limit_kb)
    local kb = Mem.availableKB()
    return kb ~= nil and kb < (limit_kb or Mem.LOW_KB)
end

-- "212 MB" for crash.log.
function Mem.describe()
    local kb = Mem.availableKB()
    return kb and string.format("%d MB", math.floor(kb / 1024 + 0.5)) or "unknown"
end

-- What KOReader's own process holds, in KB (VmRSS in /proc/self/status).
function Mem.processKB()
    local f = io.open("/proc/self/status", "r")
    if not f then return nil end
    local text = f:read("*a")
    f:close()
    return tonumber(type(text) == "string" and text:match("VmRSS:%s*(%d+)") or nil)
end

local last                    -- { avail, rss, lua, time } of the last line

local function mb(kb) return kb and math.floor(kb / 1024 + 0.5) or nil end

local function change(now, before)
    if not (now and before) then return "" end
    local d = mb(now - before)
    if d == 0 then return "" end
    return string.format(" (%s%d)", d > 0 and "+" or "", d)
end

-- The line for crash.log (without "Aleph: "); `where` says what happened.
function Mem.line(where, avail, rss, lua, prev, now)
    local parts = {}
    parts[#parts + 1] = avail and string.format("device has %d MB left%s", mb(avail), change(avail, prev and prev.avail)) or "device: unknown"
    if rss then parts[#parts + 1] = string.format("KOReader uses %d MB%s", mb(rss), change(rss, prev and prev.rss)) end
    if lua then parts[#parts + 1] = string.format("of which Lua %d MB%s", mb(lua), change(lua, prev and prev.lua)) end
    local text = "memory " .. tostring(where) .. ": " .. table.concat(parts, ", ")
    if prev and prev.time and now then
        text = text .. string.format(" — changes since %s", os.date("%H:%M", prev.time))
    end
    return text
end

function Mem.report(where)
    local avail, rss, lua = Mem.availableKB(), Mem.processKB(), collectgarbage("count")
    local now = os.time()
    local text = Mem.line(where, avail, rss, lua, last, now)
    last = { avail = avail, rss = rss, lua = lua, time = now }
    pcall(function()
        local logger = require("logger")
        if avail and avail < Mem.LOW_KB then logger.warn("Aleph: " .. text) else logger.info("Aleph: " .. text) end
    end)
    return text
end

-- Aleph modification, 2026-11-19 (1.2.51): below this, a Home page that has
-- just been built gives back what Lua no longer uses. A crash.log had the
-- device at 38 MB left two Home pages after it started, and frozen for three
-- minutes at the next tap.
Mem.RELIEVE_KB = 120 * 1024
-- 1.3.32: on a small device from 200 MB left, and on any device once Lua holds
-- this much (crash.log 23 Nov: Lua grew from 56 to 128 MB over a few Home
-- rebuilds, half of it garbage, before the Paperwhite ran out).
Mem.RELIEVE_SMALL_KB = 200 * 1024
Mem.LUA_RELIEVE_KB = 90 * 1024

-- The short form for a line: "device has 63 MB left, KOReader uses 300 MB,
-- of which Lua 90 MB".
function Mem.summary()
    local avail, rss, lua = Mem.availableKB(), Mem.processKB(), collectgarbage("count")
    return (Mem.line("now", avail, rss, lua):gsub("^memory now: ", ""))
end

-- When memory is low: a full garbage collection (blitbuffers of widgets no
-- longer shown are freed only then), and Aleph's cover cache down to what is
-- on screen. Returns the KB gained, or nil when memory was not low.
-- 1.3.949: with opts.collect_later (the caller also asks for Mem.afterBuild),
-- Lua holding much is not a reason by itself: only the device being low is. A
-- Home build waited 1-2 s on this with 250 MB left.
function Mem.relieve(where, opts)
    local before = Mem.availableKB()
    if not before then return nil end
    local lua_before = collectgarbage("count")
    local lua_big = lua_before > Mem.LUA_RELIEVE_KB and not (opts and opts.collect_later)
    if before >= Mem.need(Mem.RELIEVE_KB, Mem.RELIEVE_SMALL_KB) and not lua_big then return nil end
    pcall(function() require("aleph_board_ui").trimCoverCache(24, 6 * 1024 * 1024) end)
    -- 1.3.97: and Calibre-Web's catalogue, on any device, if it has not been used for a minute.
    pcall(function() require("aleph_cweb_library").releaseIfLow() end)
    collectgarbage("collect")
    collectgarbage("collect")
    local after = Mem.availableKB() or before
    pcall(function()
        -- 1.3.72: and what Lua held before and after, to tell garbage from what is kept.
        require("logger").info(string.format("Aleph: memory low %s: %d MB left, %d MB after freeing what was no longer used (Lua %d -> %d MB)",
            tostring(where), mb(before), mb(after), mb(lua_before), mb(collectgarbage("count"))))
    end)
    return after - before
end

-- Aleph modification, 2026-11-26 (1.3.97, diagnostic): KOReader's size jumped
-- from 87 to 207 MB around the first statistics sync after a start and from 88
-- to 252 MB at the Home build after the startup scan, with Lua's heap nearly
-- flat (so native memory: covers, archives, databases). Mem.mark(name) takes
-- the size when a step starts; Mem.markEnd(name) writes one line when the
-- step took KOReader's size up (or down) by Mem.MARK_MB or more, so the next
-- crash.log names the step. A step that changes nothing writes nothing.
Mem.MARK_MB = 15
local marks = {}
function Mem.mark(name)
    marks[name] = { rss = Mem.processKB(), lua = collectgarbage("count"), t = os.time() }
end
function Mem.markEnd(name)
    local m = marks[name]
    marks[name] = nil
    if not (m and m.rss) then return nil end
    local rss, lua = Mem.processKB(), collectgarbage("count")
    if not rss or math.abs(rss - m.rss) < Mem.MARK_MB * 1024 then return nil end
    local text = string.format("memory step %s: KOReader %d -> %d MB (%+d), Lua %d -> %d MB, %d s",
        tostring(name), mb(m.rss), mb(rss), mb(rss - m.rss), mb(m.lua), mb(lua), os.time() - m.t)
    pcall(function() require("logger").info("Aleph: " .. text) end)
    return text
end

-- 1.3.97: after a Home page is built, Lua's garbage is collected once a
-- little later (not at once: the page is being painted), whatever the memory
-- left. Builds that follow one another within the wait share one collection.
-- 1.4.63: not while a background process runs. Each one is a copy of
-- KOReader that shares its memory until one of the two writes to it; a full
-- collection writes to the whole of Lua's memory, so with a copy alive it
-- costs that memory again. Paperwhite, 8 Dec 21:55: a book closed, Home built
-- with Lua at 144 MB, Aleph's cloud pull and KOReader's own cover reading
-- (CoverBrowser) started, then this collection: the free memory fell to
-- 126 MB, the e-reader stood still for three minutes and the pull was killed.
-- Now it waits (every AFTER_BUILD_RETRY s) until no child process of KOReader
-- runs, Aleph's or another plugin's, and gives up after AFTER_BUILD_LIMIT s
-- (Lua then collects bit by bit, as always).
Mem.AFTER_BUILD_WAIT = 2
Mem.AFTER_BUILD_RETRY = 3
Mem.AFTER_BUILD_LIMIT = 120

-- KOReader's own child processes still running (not finished ones), from
-- /proc; nil when it cannot tell.
-- 1.4.89 (crash.log 12 Dec 13:25, Colorsoft: Aleph's cloud pull and
-- KOReader's Cover browser extraction ran at once from 181 MB, the device
-- froze for 195 s until the system killed the pull): the KOReader copies
-- (forks: processes with KOReader's own program name) that are children of
-- `parent` (default: this process), as a list of pids. A shell or a helper
-- another plugin keeps running is not counted. `proc` is for tests.
function Mem.forkPids(parent, proc)
    proc = proc or "/proc"
    local ok, list = pcall(function()
        local function stat(pid)
            local f = io.open(proc .. "/" .. pid .. "/stat")
            if not f then return nil end
            local line = f:read("*l") or ""
            f:close()
            local comm, state, ppid = line:match("^%d+ %((.*)%) (%S) (%d+)")
            return comm, state, tonumber(ppid)
        end
        if not parent then
            local f = io.open(proc .. "/self/stat")
            local me = f and f:read("*l"); if f then f:close() end
            parent = me and tonumber(me:match("^(%d+)"))
        end
        if not parent then return nil end
        local pcomm = stat(parent)
        local out = {}
        for name in require("libs/libkoreader-lfs").dir(proc) do
            if name:match("^%d+$") and tonumber(name) ~= parent then
                local comm, state, ppid = stat(name)
                if ppid == parent and comm == pcomm and state ~= "Z" and state ~= "X" then out[#out + 1] = tonumber(name) end
            end
        end
        return out
    end)
    return ok and list or nil
end
-- In a background process: the other KOReader copies started by the same
-- KOReader (its siblings), counted at most every 2 s. 1.4.91: only those
-- started at most SIBLING_BEFORE_TICKS (5 s) before this one, or after it:
-- a copy some plugin keeps running all the time (crash.log 12 Dec 14:32)
-- is not new work competing for memory. `proc` is for tests.
Mem.SIBLING_BEFORE_TICKS = 500
-- A /proc/<pid>/stat line: pid, comm, state, ppid, starttime (field 22).
function Mem.statFields(line)
    local pid, comm, rest = tostring(line or ""):match("^(%d+) %((.*)%) (.*)$")
    if not pid then return nil end
    local f = {}
    for x in rest:gmatch("%S+") do f[#f + 1] = x end
    return tonumber(pid), comm, f[1], tonumber(f[2]), tonumber(f[20])
end
local sib_at, sib_n = 0, 0
function Mem.siblingForks(proc)
    local now = os.time()
    if now - sib_at < 2 then return sib_n end
    sib_at = now
    proc = proc or "/proc"
    local ok, n = pcall(function()
        local f = io.open(proc .. "/self/stat")
        local line = f and f:read("*l"); if f then f:close() end
        if not line then return 0 end
        local me, _comm, _state, ppid, mystart = Mem.statFields(line)
        if not (me and ppid) then return 0 end
        local pids = Mem.forkPids(ppid, proc) or {}
        local c = 0
        for _i, pid in ipairs(pids) do
            if pid ~= me then
                local g = io.open(proc .. "/" .. pid .. "/stat")
                local l2 = g and g:read("*l"); if g then g:close() end
                local _p, _c, _s, _pp, start = Mem.statFields(l2)
                if not (mystart and start) or start >= mystart - Mem.SIBLING_BEFORE_TICKS then c = c + 1 end
            end
        end
        return c
    end)
    sib_n = ok and n or 0
    return sib_n
end

function Mem.childCount()
    local ok, n = pcall(function()
        local f = io.open("/proc/self/stat")
        if not f then return nil end
        local me = f:read("*l"); f:close()
        local mypid = me and tonumber(me:match("^(%d+)"))
        if not mypid then return nil end
        local lfs = require("libs/libkoreader-lfs")
        local count = 0
        for name in lfs.dir("/proc") do
            if name:match("^%d+$") and tonumber(name) ~= mypid then
                local sf = io.open("/proc/" .. name .. "/stat")
                if sf then
                    local line = sf:read("*l") or ""
                    sf:close()
                    -- pid (comm) state ppid ...: comm can hold spaces and parentheses
                    local state, ppid = line:match("%) (%S) (%d+)")
                    if tonumber(ppid) == mypid and state ~= "Z" and state ~= "X" then count = count + 1 end
                end
            end
        end
        return count
    end)
    if ok then return n end
    return nil
end

local function busyWithChildren()
    local n = Mem.childCount()
    if n == nil then
        local okJ, Job = pcall(require, "aleph_job")
        n = okJ and Job.liveCount and Job.liveCount() or 0
    end
    return n > 0, n
end

local build_gc
function Mem.afterBuild()
    local ok, UIManager = pcall(require, "ui/uimanager")
    if not ok then return false end
    if build_gc then UIManager:unschedule(build_gc) end
    local waited = 0
    build_gc = function()
        local busy, n = busyWithChildren()
        if busy then
            if waited < Mem.AFTER_BUILD_LIMIT then
                if waited == 0 then
                    pcall(function() require("logger").info("Aleph: memory after Home build: waits for", n, "background process(es)") end)
                end
                waited = waited + Mem.AFTER_BUILD_RETRY
                UIManager:scheduleIn(Mem.AFTER_BUILD_RETRY, build_gc)
                return
            end
            build_gc = nil
            pcall(function() require("logger").info("Aleph: memory after Home build: not collected, background processes still running") end)
            return
        end
        build_gc = nil
        local lua0 = collectgarbage("count")
        collectgarbage("collect")
        local after, lua1 = Mem.availableKB(), collectgarbage("count")
        if lua0 - lua1 >= 20 * 1024 then
            pcall(function()
                require("logger").info(string.format("Aleph: memory after Home build: Lua %d -> %d MB, device has %s MB left",
                    mb(lua0), mb(lua1), after and mb(after) or "?"))
            end)
        end
    end
    UIManager:scheduleIn(Mem.AFTER_BUILD_WAIT, build_gc)
    return true
end

-- Aleph modification, 2026-11-23 (1.3.35, diagnostic): one line on what
-- KOReader and Aleph hold, for the memory KOReader kept after many
-- Calibre-Web downloads (crash.log 23 Nov: 184 -> 267 MB, not given back).
-- KOReader's memory and Lua's before a full collection, then after it; what
-- Aleph keeps (covers, Calibre-Web's catalogue, built library, descriptions,
-- book pages still held, heavy background jobs tracked).
function Mem.diagnose(where)
    local rss0, lua0 = Mem.processKB(), collectgarbage("count")
    collectgarbage("collect")
    collectgarbage("collect")
    local rss1, lua1, avail = Mem.processKB(), collectgarbage("count"), Mem.availableKB()
    local parts = {}
    local function add(s) parts[#parts + 1] = s end
    add(string.format("device has %s MB left", avail and mb(avail) or "?"))
    add(string.format("KOReader %s -> %s MB", rss0 and mb(rss0) or "?", rss1 and mb(rss1) or "?"))
    add(string.format("Lua %d -> %d MB", mb(lua0), mb(lua1)))
    pcall(function()
        local n, bytes = require("aleph_board_ui").coverStats()
        add(string.format("covers kept %d (%d MB)", n, mb(bytes / 1024)))
    end)
    pcall(function()
        local s = require("aleph_cweb_library").memStats()
        add(string.format("Calibre-Web catalogue %d books, library %s, descriptions %d", s.books, s.built and "built" or "not built", s.descs))
    end)
    pcall(function() add("book pages held " .. require("aleph_panel").liveCount()) end)
    pcall(function() add("heavy jobs " .. require("aleph_job").heavyCount()) end)
    local text = "memory " .. tostring(where) .. ": " .. table.concat(parts, ", ")
    pcall(function() require("logger").info("Aleph: " .. text) end)
    return text
end

-- 1.4.73: Lua's memory tidied before it is copied. The user's Colorsoft
-- (crash.log 9 Dec 15:52): Lua had grown from 107 to 174 MB of garbage in
-- 40 minutes of reading; on closing the book, with 157 MB left on the device,
-- three background processes started from that heap (Aleph's cloud push and
-- pull, KOReader's cover browser); each one a copy of it, the device ran out
-- of memory and stood still for 37 seconds (no line in crash.log, taps
-- answered after). A full collection when Lua holds more than `above_mb` and
-- no background process is running (one running would have to copy all of
-- it). Returns the MB freed, or nil when not done.
Mem.TIDY_READING_MB = 100    -- while reading, every Mem.EVERY seconds
Mem.TIDY_FORK_MB = 90        -- before any background process starts
function Mem.tidy(where, above_mb)
    local lua0 = collectgarbage("count")
    if lua0 < (above_mb or 0) * 1024 then return nil end
    local busy = busyWithChildren()
    if busy then return nil end
    -- 1.5.8: nor while KOReader re-renders the book (aleph_rerender.lua).
    local okR, held = pcall(function() return require("aleph_rerender").running() end)
    if okR and held then
        pcall(function() require("logger").info("Aleph: memory tidy put off while the book updates:", where) end)
        return nil
    end
    collectgarbage("collect")
    local lua1 = collectgarbage("count")
    local freed = math.floor((lua0 - lua1) / 1024 + 0.5)
    if freed >= 10 then
        pcall(function()
            require("logger").info(string.format("Aleph: memory tidied %s: Lua %d -> %d MB", tostring(where), mb(lua0), mb(lua1)))
        end)
    end
    return freed
end

-- Every background process KOReader starts (Aleph's, the cover browser's,
-- other plugins') goes through ffi/util's runInSubProcess: Lua is tidied
-- first when it is big. Installed once.
local guarded
function Mem.guardForks()
    if guarded then return true end
    local ok, u = pcall(require, "ffi/util")
    if not ok or type(u) ~= "table" or type(u.runInSubProcess) ~= "function" then return false end
    local orig = u.runInSubProcess
    u.runInSubProcess = function(...)
        pcall(Mem.tidy, "before a background process", Mem.TIDY_FORK_MB)
        return orig(...)
    end
    guarded = orig
    return true
end
function Mem._unguardForks()
    if not guarded then return end
    require("ffi/util").runInSubProcess = guarded
    guarded = nil
end

Mem.EVERY = 600               -- seconds between two lines while reading

local tick
function Mem.watch()
    local UIManager = require("ui/uimanager")
    if tick then UIManager:unschedule(tick) end
    tick = function()
        pcall(Mem.tidy, "while reading", Mem.TIDY_READING_MB)
        Mem.report("while reading")
        UIManager:scheduleIn(Mem.EVERY, tick)
    end
    UIManager:scheduleIn(Mem.EVERY, tick)
end

function Mem.unwatch()
    if not tick then return end
    require("ui/uimanager"):unschedule(tick)
    tick = nil
end

-- 1.4.100: the 10-minute tidy (a full collection) and its line are not run
-- while the device sleeps: paused at sleep, started again (a full interval
-- later) on waking, only if a book was being watched.
function Mem.pauseWatch()
    if not tick then return false end
    require("ui/uimanager"):unschedule(tick)
    return true
end
function Mem.resumeWatch()
    if not tick then return false end
    local UIManager = require("ui/uimanager")
    UIManager:unschedule(tick)
    UIManager:scheduleIn(Mem.EVERY, tick)
    return true
end

return Mem
