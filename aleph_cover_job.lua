-- Aleph modification, 2026-11-14: covers made in a background process.
--[[--
Making a book's cover means opening the book, which takes from a fraction of
a second to a few seconds. Done in KOReader's own process, the screen did not
answer for that long, once per book, the first time a library was shown.

Here a few books at a time are handed to a background process (the way
KOReader's own Cover browser makes its covers): it opens each book, writes
the thumbnail to the cache and ends. KOReader's process only looks, a few
times a second, at which thumbnails have arrived.

    CoverJob.supported()            whether background processes can be used
    CoverJob.start(items, listen)   items: { { book = entry, path = book file,
                                    target = thumbnail file, th = height,
                                    visible = on screen now }, ... }
    CoverJob.busy()                 a batch is being made
    CoverJob.listen(fn)             fn("progress" or "done", items) from now on

A book whose thumbnail arrives gets book.cover_path; one whose thumbnail is
not there when the process ends gets book.cover_checked (no cover, not
asked again this session). A process that takes too long (a damaged book)
is stopped. The job belongs to no screen: it carries on when Home closes,
and the Home opened next hears of it.

Where background processes cannot be used at all, start() returns false,
"unsupported" and the caller makes the covers itself, slowly. Aleph
modification, 2026-11-18: when one could not be started this time (memory
short as KOReader starts, say), it returns false, "failed" and the caller
tries again later: before, background processes were then given up on for
the whole run and every cover was made in KOReader's own process, the
screen waiting for each. Both are written to crash.log.
]]

local Job = {}

-- 1.3.38: once a second (was 0.3): covers still arrive as they are made,
-- with a third of the wake-ups.
local POLL = 1
-- How long a batch may take: this, plus this for each book in it.
local BASE_WAIT, WAIT_EACH = 20, 15

local current, listener, stop_watching
local disabled = false

-- Starting and watching the process: aleph_job.lua.
local Jobs = require("aleph_job")

function Job.supported()
    return not disabled and Jobs.available()
end

function Job.busy() return current ~= nil end

function Job.listen(fn) listener = fn end
-- Stops telling fn (a screen that closes), unless another took its place.
function Job.unlisten(fn)
    if listener == fn then listener = nil end
end

local function tell(event, items)
    if listener then
        local ok, err = pcall(listener, event, items)
        if not ok then require("aleph_try").report("aleph_cover_job.lua listener", err) end
    end
end

local function exists(path)
    return require("libs/libkoreader-lfs").attributes(path, "mode") == "file"
end

-- Thumbnails that arrived since the last look. True when there were any.
local function collect(items)
    local news = false
    for _i, it in ipairs(items) do
        if not it.done and exists(it.target) then
            it.done = true
            it.book.cover_path = it.target
            news = true
        end
    end
    return news
end

-- At each look while the covers are being made: those that arrived.
local function looked()
    local job = current
    if job and collect(job.items) then tell("progress", job.items) end
end

-- The process has ended (or was stopped for taking too long, and collected
-- so no dead process is left behind).
-- 1.4.38 (GitHub issue 17: rows of neighbouring books with only a title):
-- one book that stops the process (it crashes on it, or takes too long)
-- left every book of its batch without a cover, and the same batch came
-- round again at the next start. Now the books of a batch that got neither
-- a cover nor a "no cover" mark are made again one at a time
-- (book.cover_alone; it.retry tells the screen to queue them again). A book
-- that fails alone gets a look on its "no cover" mark (Local.NONE_TRIES,
-- a day apart) and waits.
local function ended(late, low)
    local job = current
    if not job then return end
    collect(job.items)
    current = nil
    -- 1.4.90: books the process left for later (another KOReader process
    -- running, memory short) are queued again, with no "no cover" mark.
    local skipped = 0
    for _i, it in ipairs(job.items) do
        if not it.done and exists(it.target .. ".skip") then
            os.remove(it.target .. ".skip")
            it.skipped, it.retry = true, true
            it.book.cover_checked = nil
            skipped = skipped + 1
        end
    end
    if skipped > 0 then
        pcall(function() require("logger").info("Aleph: covers: " .. skipped .. " left for later (another KOReader process running, memory short)") end)
    end
    local undone = {}
    for _i, it in ipairs(job.items) do
        if not it.done and not it.skipped and not exists(it.target .. ".none") then undone[#undone + 1] = it end
    end
    if #undone > 0 then
        pcall(function()
            local names = {}
            for _i, it in ipairs(undone) do names[#names + 1] = tostring(it.path) end
            require("logger").warn("Aleph: covers: the process ended without " .. #undone .. " of " .. #job.items .. " cover(s)"
                .. (late and " (took too long)" or low and " (memory short)" or "") .. ":", table.concat(names, "; "))
        end)
    end
    for _i, it in ipairs(job.items) do
        if not it.done and not it.skipped then
            local again = #job.items > 1 and not exists(it.target .. ".none") and not low
            if again then
                it.book.cover_alone, it.retry = true, true
            else
                it.book.cover_checked = true
                if #job.items == 1 and not exists(it.target .. ".none") and not low then
                    pcall(function()
                        local Local = require("aleph_local")
                        Local.markNoCover(it.target)
                        require("logger").warn("Aleph: covers: this book stopped the covers process; looked at again in a day:", tostring(it.path))
                    end)
                end
            end
        end
    end
    tell("done", job.items)
end

function Job.start(items, listen)
    if current or not items or #items == 0 then return false, "busy" end
    if not Job.supported() then return false, "unsupported" end
    -- Aleph modification, 2026-11-19 (1.2.51): making covers opens each book
    -- in another process, which can take 100 MB or more; below 80 MB left
    -- the books wait (tried again in half a minute) rather than push the
    -- device out of memory.
    local Mem = require("aleph_mem")
    -- 1.3.32: 120 MB on a small device (a Paperwhite).
    -- 1.3.81: 140 / 190 MB: a covers process holds 90 MB or more, and it started at
    -- 139 MB left (crash.log 25 Nov 13:33) and left 25-45 MB, with 12 s book loads.
    local ok_low, low = pcall(Mem.low, Mem.need and Mem.need(140 * 1024, 190 * 1024) or 140 * 1024)
    if ok_low and low then
        pcall(function() require("logger").info("Aleph: covers wait, memory low:", Mem.describe()) end)
        return false, "low memory"
    end
    local Local = require("aleph_local")
    local work = {}
    for i, it in ipairs(items) do work[i] = { path = it.path, target = it.target, th = it.th } end
    local pid, why = Jobs.start(function()
        -- 1.4.89: stopped between books when another KOReader copy is running
        -- and memory is getting short (the rest are tried later).
        -- 1.4.90: each book left so is marked
        -- skipped (<target>.skip), so the end below queues it again instead
        -- of taking it for a book that stopped the process.
        local Mem2 = require("aleph_mem")
        local stop = false
        for _i, w in ipairs(work) do
            if not stop and Mem2.siblingForks and Mem2.siblingForks() > 0 and Mem2.low(Mem2.need(140 * 1024, 190 * 1024)) then stop = true end
            if stop then
                local f = io.open(w.target .. ".skip", "w")
                if f then f:write("1"); f:close() end
            else
                pcall(Local.extractCover, w.path, w.target, w.th)
            end
        end
    end, { name = "covers (" .. #work .. ")", heavy = true })
    -- Another heavy job (Calibre-Web's catalogue) is running: wait for it.
    if not pid and why == "busy" then return false, "failed" end
    if not pid then
        pcall(function() require("logger").warn("Aleph: covers: the background process could not start; trying again later. Memory:",
            require("aleph_mem").describe()) end)
        return false, "failed"
    end
    current = { pid = pid, items = items, started = os.time(), wait = BASE_WAIT + WAIT_EACH * #items }
    if listen then listener = listen end
    stop_watching = Jobs.watch(pid, { every = POLL, timeout = current.wait, on_tick = looked, on_done = ended })
    return true
end

-- 1.4.104 (crash.log 13 Dec 15:56: Discover's covers waited up to a
-- minute): seconds before a batch that could not start is tried again.
-- Put off only because Home was just built, it goes right after that quiet
-- moment (a few seconds), not half a minute later, when another swipe had
-- often started a new one; anything else (memory short, other work) still
-- waits half a minute.
function Job.retryIn()
    local left = Jobs.quiet() and Jobs.quietLeft and Jobs.quietLeft() or 0
    if left > 0 then return left + 1 end
    return 30
end

-- For tests.
function Job._reset()
    if stop_watching then stop_watching() end
    current, listener, stop_watching, disabled = nil, nil, nil, false
end

return Job
