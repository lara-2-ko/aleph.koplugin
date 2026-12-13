-- Aleph modification, 2026-12-05 (1.3.951). See NOTICE.
--[[--
When Aleph last synced, what is still waiting, and what went wrong: for the
Sync status widget, and for a page to look at when something does not arrive
on the other e-reader (Tools > Aleph sync > Sync status).

    local Status = require("aleph_sync_status")
    Status.record("books", true, note)   -- books | send | stats | goals
    Status.summary()                     -- { on, at, ok, waiting }
    Status.show()
]]

local _ = require("aleph_gettext")
local T = require("ffi/util").template

local KEY = "aleph_sync_log"
local Status = {}

function Status.log()
    local v = G_reader_settings:readSetting(KEY)
    return type(v) == "table" and v or {}
end

function Status.record(kind, ok, note)
    local log = {}
    for k, v in pairs(Status.log()) do log[k] = v end
    log[kind] = { at = os.time(), ok = ok and true or false, note = note ~= nil and tostring(note):sub(1, 200) or nil }
    -- When it last worked is kept through a failure.
    local before = Status.log()[kind]
    log[kind].ok_at = ok and log[kind].at or (before and before.ok_at) or nil
    G_reader_settings:saveSetting(KEY, log)
end

-- "14:32" today, "Yesterday 14:32", else "12 Nov 14:32".
function Status.when(at, now)
    if not at then return _("Never") end
    now = now or os.time()
    local clock = os.date("%H:%M", at)
    local day = os.date("%Y%m%d", at)
    if day == os.date("%Y%m%d", now) then return T(_("Today %1"), clock) end
    local t = os.date("*t", now)
    if day == os.date("%Y%m%d", os.time{ year = t.year, month = t.month, day = t.day - 1, hour = 12 }) then
        return T(_("Yesterday %1"), clock)
    end
    return require("aleph_dates").dayMonth(at) .. " " .. clock
end

-- The books whose state has not reached Dropbox yet.
function Status.waiting()
    local out = {}
    pcall(function()
        for path in pairs(require("aleph_cloud_state").readSetting("aleph_cloud_dirty") or {}) do out[#out + 1] = path end
    end)
    table.sort(out)
    return out
end

local function enabled()
    local ok, on = pcall(function() return require("aleph_cloud_sync").enabled() end)
    return ok and on and true or false
end

-- The newest of a full sync and a book sent by itself.
function Status.summary()
    -- 1.4.6: while BookOrbit sync is on, the widget is about BookOrbit: when
    -- it last synced and whether that worked.
    local BoPrefs = require("aleph_bo_prefs")
    local bo = BoPrefs.raw()
    if BoPrefs.syncOn(bo) then
        local ok_rec, err_rec = bo.last_sync, bo.last_error
        local last = ok_rec
        if err_rec and (not ok_rec or (err_rec.at or 0) >= (ok_rec.at or 0)) then last = err_rec end
        return { on = true, at = last and last.at, ok = last == nil or last == ok_rec, waiting = 0, bookorbit = true }
    end
    local log = Status.log()
    local last = log.books
    if log.send and (not last or log.send.at > last.at) then last = log.send end
    return { on = enabled(), at = last and last.at, ok = last == nil or last.ok, waiting = #Status.waiting() }
end

local function line(label, rec, now)
    if not rec then return label .. ": " .. _("not since this was added") end
    local s = label .. ": " .. Status.when(rec.at, now)
    if rec.ok then
        s = s .. " · " .. _("worked")
    else
        s = s .. " · " .. _("did not finish")
        if rec.note then s = s .. " (" .. rec.note .. ")" end
        if rec.ok_at then s = s .. "\n    " .. T(_("Last time it worked: %1"), Status.when(rec.ok_at, now)) end
    end
    return s
end

-- The page's text.
function Status.report(now)
    now = now or os.time()
    local out = {}
    local function add(s) out[#out + 1] = s end
    local on = enabled()
    local folder
    pcall(function() folder = require("aleph_cloud_sync").describe() end)
    add(_("Aleph sync") .. ": " .. (on and _("on") or _("off")))
    if folder then add(_("Sync folder: ") .. folder) end
    local online = false
    pcall(function() online = require("ui/network/manager"):isConnected() and true or false end)
    add(_("Wi-Fi") .. ": " .. (online and _("connected") or _("not connected")))
    add("")
    local log = Status.log()
    add(line(_("Full sync"), log.books, now))
    add(line(_("Sending books"), log.send, now))
    add(line(_("Reading statistics"), log.stats, now))
    add(line(_("Reading goals"), log.goals, now))
    add("")
    local waiting = Status.waiting()
    add(T(_("Books waiting to be sent: %1"), #waiting))
    for i = 1, math.min(10, #waiting) do add("    " .. (waiting[i]:match("([^/]+)$") or waiting[i])) end
    if #waiting > 10 then add("    …") end
    pcall(function()
        local pending, failed = require("aleph_gr").counts()
        add("")
        add(T(_("Goodreads: %1 waiting, %2 failed"), pending, failed))
    end)
    return table.concat(out, "\n")
end

function Status.show()
    require("ui/uimanager"):show(require("ui/widget/textviewer"):new{ title = _("Sync status"), text = Status.report() })
end

return Status
