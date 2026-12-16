--[[
Aleph modification, 2026-12-14 (1.5.8): KOReader re-renders the book in the
background after a style or font change (ReaderRolling's rendering_state,
1 to 5, with a process of its own that copies KOReader), and ends by
reloading the book. crash.log 14 Dec 20:16: Aleph's X-Ray job started beside
that process (106 MB left), the book reloaded with 72 MB left and the Kindle
stood still for two minutes.

While it goes on (and until the reloaded book is ready):
- background work (aleph_job) is held back and started when it is over;
- Aleph's panels answer taps with "Wait a moment: the book is still
  updating" (Back and Close still work); what reads the book is not queued,
  since the book is reopened at the end and the old one is gone;
- no memory tidy (a full collection beside the re-render process).
Each hold and each run is a crash.log line.
]]

local Rerender = {}

Rerender.POLL = 2            -- seconds between looks while something waits
Rerender.RELOAD_WAIT = 120   -- longest wait for the reloaded book
Rerender.AFTER = 5           -- quiet seconds once the book is back
Rerender.RELOADING = 4       -- ReaderRolling.RENDERING_STATE.RELOADING_DOCUMENT (5: DO_RELOAD)

local reloading_until = 0
local held = {}
local polling = false

local function log(a, b, c)
    pcall(function() require("logger").info(a, b, c) end)
end

local function readerUI()
    local R = package.loaded["apps/reader/readerui"]
    return R and R.instance or nil
end

-- KOReader's rendering state of the open book: nil when fully rendered.
function Rerender.state()
    local ui = readerUI()
    local r = ui and ui.rolling
    local st = r and r.rendering_state
    return type(st) == "number" and st or nil
end

function Rerender.running()
    local st = Rerender.state()
    if st then
        -- The book reloads next: the wait goes on until it is ready again.
        if st >= Rerender.RELOADING then
            reloading_until = math.max(reloading_until, os.time() + Rerender.RELOAD_WAIT)
        end
        return true
    end
    return os.time() < reloading_until
end

-- The book is open again (Board:onReaderReady): a reload is over.
function Rerender.readerReady()
    if reloading_until > 0 and Rerender.state() == nil then
        reloading_until = 0
        pcall(function() require("aleph_job").quietFor(Rerender.AFTER) end)
    end
end

local function release()
    local list = held
    held = {}
    for _i, h in ipairs(list) do
        log("Aleph: the book is updated, starting what was held back:", h.name)
        local ok, err = pcall(h.fn)
        if not ok then log("Aleph: held-back work failed:", h.name, tostring(err)) end
    end
end

local function tick()
    if Rerender.running() then
        pcall(function() require("ui/uimanager"):scheduleIn(Rerender.POLL, tick) end)
        return
    end
    -- (after the reload, the quiet moment Home and the book ask for)
    local okJ, left = pcall(function() return require("aleph_job").quietLeft() end)
    if okJ and type(left) == "number" and left > 0 then
        pcall(function() require("ui/uimanager"):scheduleIn(left + 1, tick) end)
        return
    end
    polling = false
    release()
end

-- fn runs once the re-render (and the reload after it) is over.
function Rerender.hold(name, fn)
    held[#held + 1] = { name = name or "?", fn = fn }
    log("Aleph: held back while the book updates:", name or "?")
    if not polling then
        polling = true
        local ok = pcall(function() require("ui/uimanager"):scheduleIn(Rerender.POLL, tick) end)
        if not ok then polling = false end
    end
end

function Rerender.heldCount() return #held end

-- For a tap: true (and the toast, and a crash.log line) when it must wait.
function Rerender.block(what)
    if not Rerender.running() then return false end
    log("Aleph: tap ignored while the book updates:", what or "?")
    pcall(function()
        local _ = require("aleph_gettext")
        require("aleph_toast").show(_("Wait a moment: the book is still updating"), { icon = "hourglass" })
    end)
    return true
end

function Rerender._reset() reloading_until, held, polling = 0, {}, false end -- (tests)

return Rerender
