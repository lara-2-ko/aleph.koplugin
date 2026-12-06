-- Aleph modification, 2026-11-25 (1.3.75): what Aleph syncs by itself, when,
-- and how often. A sync starts background copies of KOReader, which can make
-- the screen slow on a small e-reader; here each part can be switched off,
-- and the automatic ones set to the moments and the gaps the reader wants.
-- Tapping "Sync now" always does everything.
local Opt = {}

Opt.DEFAULTS = {
    on_home = true,    -- automatic sync when Home is shown
    on_close = true,   -- ... after a book is closed
    on_wifi = true,    -- ... when Wi-Fi comes on
    gap_books = 15,    -- minutes between automatic syncs of books (positions, highlights, status); 0 = never by itself
    gap_goals = 60,    -- reading goals
    gap_stats = 240,   -- reading statistics (the heaviest)
    low_battery = 20,  -- 1.3.97: no automatic sync under this battery %, unless charging (0 = always)
}
-- Choices, in minutes (0 = never by itself).
Opt.GAPS = {
    books = { 5, 15, 30, 60, 0 },
    goals = { 15, 60, 240, 1440, 0 },
    stats = { 60, 240, 720, 1440, 0 },
}
Opt.PARTS = { "books", "goals", "stats" }

local function store() return G_reader_settings end
local function read(key)
    local ok, v = pcall(function() return store():readSetting("aleph_sync_opt_" .. key) end)
    if ok and v ~= nil then return v end
    return Opt.DEFAULTS[key]
end
function Opt.on(key) return read(key) ~= false end
function Opt.gapMinutes(part)
    local g = read("gap_" .. part)
    if type(g) ~= "number" or g < 0 then return Opt.DEFAULTS["gap_" .. part] end
    return g
end
-- Whether this part is synced by itself at all.
function Opt.partOn(part) return Opt.gapMinutes(part) ~= 0 end
-- Seconds between automatic syncs of a part; nil = never by itself.
function Opt.gapSeconds(part)
    local m = Opt.gapMinutes(part)
    if m == 0 then return nil end
    return m * 60
end
function Opt.set(key, value)
    if read(key) == value then return end -- written only when changed
    store():saveSetting("aleph_sync_opt_" .. key, value)
    pcall(function() store():flush() end)
end
function Opt.toggle(key) Opt.set(key, not Opt.on(key)) end
-- 1.3.97: whether the battery allows work started by Aleph itself (a sync
-- over Wi-Fi, a background read of Calibre-Web). False under low_battery %
-- when not charging. Sync now and other taps never ask this. Unknown
-- battery (no powerd, an error) allows.
function Opt.batteryLow(capacity, charging)
    local limit = tonumber(read("low_battery")) or Opt.DEFAULTS.low_battery
    if limit <= 0 then return false end
    capacity = tonumber(capacity)
    if not capacity or charging then return false end
    return capacity < limit
end
function Opt.batteryOk()
    local cap, charging
    pcall(function()
        local Device = require("device")
        if Device:hasBattery() then
            local p = Device:getPowerDevice()
            cap = p:getCapacity()
            charging = p:isCharging() and true or false
        end
    end)
    return not Opt.batteryLow(cap, charging)
end
-- Whether an automatic sync at this moment ("home", "close", "wifi") is wanted.
function Opt.allows(moment)
    local any = false
    for _i, part in ipairs(Opt.PARTS) do if Opt.partOn(part) then any = true end end
    if not any then return false end
    if not Opt.batteryOk() then return false end
    if moment == "home" then return Opt.on("on_home") end
    if moment == "close" then return Opt.on("on_close") end
    if moment == "wifi" then return Opt.on("on_wifi") end
    return true
end

-- The Tools menu part.
function Opt.menu()
    local _ = require("aleph_gettext")
    local T = require("ffi/util").template
    local function item(key, text)
        return { text = text, keep_menu_open = true,
            checked_func = function() return Opt.on(key) end,
            callback = function() Opt.toggle(key) end }
    end
    local function gapText(m)
        if m == 0 then return _("Never by itself") end
        if m >= 1440 and m % 1440 == 0 then return m == 1440 and _("Once a day") or T(_("Every %1 days"), math.floor(m / 1440)) end
        if m >= 60 and m % 60 == 0 then return m == 60 and _("Every hour") or T(_("Every %1 hours"), math.floor(m / 60)) end
        return T(_("Every %1 minutes"), m)
    end
    local function partMenu(part, title)
        local choices = {}
        for _i, m in ipairs(Opt.GAPS[part]) do
            choices[#choices + 1] = { text = gapText(m), keep_menu_open = true, radio = true,
                checked_func = function() return Opt.gapMinutes(part) == m end,
                callback = function() Opt.set("gap_" .. part, m) end }
        end
        return { text_func = function() return title .. ": " .. gapText(Opt.gapMinutes(part)) end,
            sub_item_table = choices }
    end
    return {
        { text = _("Warning: every sync starts background copies of KOReader. On a small e-reader they can slow the screen for a few seconds. Fewer parts and longer gaps mean less lag."),
          enabled_func = function() return false end },
        { text = _("How often, for each part"), separator = true, enabled_func = function() return false end },
        partMenu("books", _("Books: position, highlights, status")),
        partMenu("goals", _("Reading goals")),
        partMenu("stats", _("Reading statistics (the heaviest)")),
        { text = _("When it may start by itself"), separator = true, enabled_func = function() return false end },
        item("on_home", _("When Home is shown")),
        item("on_close", _("After a book is closed")),
        item("on_wifi", _("When Wi-Fi comes on")),
    }
end

return Opt
