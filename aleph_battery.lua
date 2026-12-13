-- Aleph modification, 2026-12-07 (1.4.15): the Battery widget's log and
-- numbers. After mdgalati's battery log and widget (GitHub issue 14,
-- "Battery widget (battery left, and what drains it)", shared to use freely
-- under Aleph's licence), built into Aleph instead of a user patch.
--[[--
KOReader cannot say which part of the device uses power, so Aleph compares
how fast the battery drops in different states. While the Battery widget is
on Home (and only then), one line is added to settings/aleph_battery_log.txt
every 5 minutes while awake, and when the device sleeps, wakes, starts or
stops charging, or Wi-Fi connects or disconnects:

  time, percent, awake|sleep, charging, light %, light on, wifi, bluetooth, reading[, game]

(the same columns as mdgalati's log). KOReader itself cannot say whether
Bluetooth is on; on a Kobo with kobo.koplugin (ogkevin), Aleph asks that plugin,
as mdgalati's helper did (1.4.17); on a Kindle with the HID Passthrough plugin
(1.4.52), whether its Bluetooth daemon runs; otherwise Bluetooth counts as off. Each line describes the state from then on, so the drop until the next
line is put down to it. Lines older than 30 days are dropped once per start.
The game is the one on screen, among the games shown on the Games widget
(aleph_games.lua).

If mdgalati's own patch (patches/2-battery-log.lua, module battery_log) is
installed, Aleph writes nothing and reads that log instead.

  Battery.active()        whether the widget is on Home
  Battery.start()         starts the 5-minute samples when active (idempotent)
  Battery.event(name)     "sleep", "wake", or nil (a state change)
  Battery.stats()         the numbers (cached until the next line)
  Battery.headline(st), Battery.left(st)    the widget's lines
  Battery.open()          the details page

1.4.51: other plugins can add a column of their own (an idea of mdgalati's):

  local ok, Battery = pcall(require, "aleph_battery")
  if ok then
      Battery.addColumn("mode", "My plugin's mode", function() return current_mode end)
      -- and, when that value changes, a line a second later:
      Battery.changed()
  end

The function returns a short value (letters, digits, _ and -; up to 24) or
nil for none; it is asked at every line. A value goes at the end of the line
as ",id=value" (after the game, written as "-" when there is none), so
readers of the old columns are not disturbed. The details page shows, for
each value, how fast the battery drops while it is on (awake, last 7 days)
and what it used since the last charge.
]]

local _ = require("aleph_gettext")
local try = require("aleph_try").call

local Battery = {}

Battery.EVERY = 5 * 60
Battery.KEEP_DAYS = 30
Battery.AWAKE_GAP = 20 * 60 -- an awake gap longer than this: KOReader was closed
Battery.FILE = "aleph_battery_log.txt"

local state = { running = false, asleep = false, cache = nil, last_game = false, trimmed = false }
Battery._state = state

local function now() return Battery.clock and Battery.clock() or os.time() end

-- mdgalati's patch, when installed: its log is used, Aleph writes nothing.
local function patch()
    local m = package.loaded["battery_log"]
    return type(m) == "table" and type(m.sample) == "function" and m or nil
end

function Battery.path()
    if Battery.LOG then return Battery.LOG end
    local dir = require("datastorage"):getSettingsDir()
    if patch() then return dir .. "/battery_log.txt" end
    return dir .. "/" .. Battery.FILE
end

local function powerd()
    local pd
    try(function() pd = require("device"):getPowerDevice() end)
    return pd
end

function Battery.percent()
    local p
    try(function() p = powerd():getCapacity() end)
    return tonumber(p) or 0
end

function Battery.charging()
    local c
    try(function() c = powerd():isCharging() end)
    return c and true or false
end

-- Whether the Battery widget is on any of Home's pages.
function Battery.active()
    if Battery.force_active ~= nil then return Battery.force_active end
    local on = false
    try(function()
        on = require("aleph_board_store").hasType(G_reader_settings:readSetting("aleph") or {}, "battery")
    end)
    return on
end

-- ------------------------------------------------------------------ games
-- The game on screen: a window whose code comes from one of the games shown
-- on the Games widget.
local game_of_class = setmetatable({}, { __mode = "k" })
local METHODS = { "init", "paintTo", "onTap", "onClose", "onCloseWidget", "onGesture" }

local function gameDirs()
    local dirs = {}
    try(function()
        local Games = require("aleph_games")
        for _i, p in ipairs(Games.plugins()) do
            if Games.isShown(p) and type(p.path) == "string" then
                local dir = p.path:match("([^/]+%.koplugin)/?$")
                if dir then dirs[dir] = p.label end
            end
        end
    end)
    return dirs
end

local function gameOf(w, dirs)
    if type(w) ~= "table" then return nil end
    local cls = getmetatable(w) or w
    local known = game_of_class[cls]
    if known ~= nil then return known or nil end
    local found = false
    for _i, m in ipairs(METHODS) do
        local f = w[m]
        if type(f) == "function" then
            local src = debug.getinfo(f, "S").source or ""
            for dir, label in pairs(dirs) do
                if src:find(dir, 1, true) then found = label; break end
            end
        end
        if found then break end
    end
    game_of_class[cls] = found
    return found or nil
end

function Battery.currentGame()
    local game
    try(function()
        local dirs = gameDirs()
        if next(dirs) == nil then return end
        local stack = require("ui/uimanager")._window_stack or {}
        for i = #stack, 1, -1 do
            game = gameOf(stack[i].widget, dirs)
            if game then return end
        end
    end)
    return game
end

-- ------------------------------------------------------------------ the log
local function wifiOn()
    local on
    try(function() on = require("ui/network/manager"):isWifiOn() end)
    return on and true or false
end

-- 1.4.17: Bluetooth on, from kobo.koplugin when it is installed (its
-- status bar asks the same at every redraw); off otherwise.
-- 1.4.52: on a Kindle, from the HID Passthrough plugin ("BT Manager - HID
-- Passthrough", hidpassthrough.koplugin): Bluetooth counts as on while its
-- kindle-hid-passthrough daemon runs (getState() == "on"). getState asks the
-- daemon's own server on 127.0.0.1 and may wait up to 2 s, so it is asked
-- once a line, and not again for 30 minutes after an answer that was slow or
-- failed.
local hid_quiet_until = 0
Battery.HID_QUIET = 30 * 60
local function plugin(name)
    local p
    try(function()
        local ui = require("aleph_games").ui()
        p = ui and ui[name]
        if not p then
            local PluginLoader = require("pluginloader")
            p = PluginLoader.getPluginInstance and PluginLoader:getPluginInstance(name)
        end
    end)
    return p
end
function Battery.bluetoothOn()
    local on = false
    local kobo = plugin("kobo_plugin")
    local bt = kobo and kobo.kobo_bluetooth
    if bt and bt.isBluetoothEnabled then
        try(function() on = bt:isBluetoothEnabled() and true or false end)
        return on
    end
    local hid = plugin("hidpassthrough")
    if hid and type(hid.getState) == "function" and now() >= hid_quiet_until then
        local t0 = os.time()
        local ok, state = pcall(hid.getState, hid)
        if not ok or os.time() - t0 >= 2 then hid_quiet_until = now() + Battery.HID_QUIET end
        on = ok and state == "on" or false
    end
    return on
end
Battery._resetHid = function() hid_quiet_until = 0 end -- (for tests)

local function reading()
    local r
    try(function() r = package.loaded["apps/reader/readerui"] and require("apps/reader/readerui").instance ~= nil end)
    return r and true or false
end

-- The game's name in the log: letters only (it is a column of its own).
local function gameColumn(game)
    if not game then return "" end
    local g = tostring(game):gsub("[^%a]", "")
    return g ~= "" and ("," .. g) or ""
end

-- 1.4.51: the columns other plugins add ({ id, label, fn }, in order).
Battery.columns = {}
local function cleanId(id) return (tostring(id or ""):gsub("[^%w_]", "")):sub(1, 16) end
local function cleanValue(v)
    if v == nil or v == false then return nil end
    v = (tostring(v):gsub("[^%w_%-]", "")):sub(1, 24)
    return v ~= "" and v or nil
end
function Battery.addColumn(id, label, fn)
    id = cleanId(id)
    if id == "" or type(fn) ~= "function" then return false end
    local col = { id = id, label = type(label) == "string" and label ~= "" and label or id, fn = fn }
    for i, c in ipairs(Battery.columns) do
        if c.id == id then Battery.columns[i] = col; return true end
    end
    Battery.columns[#Battery.columns + 1] = col
    return true
end
function Battery.removeColumn(id)
    id = cleanId(id)
    for i, c in ipairs(Battery.columns) do
        if c.id == id then table.remove(Battery.columns, i); return true end
    end
    return false
end
-- ",id=value" for each column that has a value now.
function Battery.extraColumns()
    local parts = {}
    for _i, c in ipairs(Battery.columns) do
        local ok, v = pcall(c.fn)
        v = ok and cleanValue(v) or nil
        if v then parts[#parts + 1] = "," .. c.id .. "=" .. v end
    end
    return table.concat(parts)
end

function Battery.line(o)
    local game = gameColumn(o.game)
    local extra = o.extra or ""
    if extra ~= "" and game == "" then game = ",-" end
    return string.format("%d,%d,%s,%d,%d,%d,%d,%d,%d%s%s\n", o.t, o.p, o.sleep and "sleep" or "awake",
        o.charging and 1 or 0, o.light or 0, o.light_on and 1 or 0, o.wifi and 1 or 0, o.bt and 1 or 0, o.reading and 1 or 0,
        game, extra)
end

function Battery.sample(kind)
    state.cache = nil
    if patch() then return end -- mdgalati's patch keeps its own log
    local pd = powerd()
    local light, light_on = 0, false
    try(function() light = tonumber(pd:frontlightIntensity()) or 0 end)
    try(function() light_on = pd:isFrontlightOn() and true or false end)
    local game = (not state.asleep) and Battery.currentGame() or nil
    state.last_game = game or false
    local line = Battery.line{ t = now(), p = Battery.percent(), sleep = kind == "sleep" or (kind == nil and state.asleep),
        charging = Battery.charging(), light = light, light_on = light_on, wifi = wifiOn(), bt = Battery.bluetoothOn(),
        reading = reading(), game = game, extra = Battery.extraColumns() }
    local f = io.open(Battery.path(), "a")
    if f then f:write(line); f:close() end
    state.cache = nil
end

function Battery.trim()
    local path = Battery.path()
    local f = io.open(path, "r")
    if not f then return end
    local cutoff = now() - Battery.KEEP_DAYS * 86400
    local keep, dropped = {}, 0
    for line in f:lines() do
        local t = tonumber(line:match("^(%d+),"))
        if t and t >= cutoff then keep[#keep + 1] = line else dropped = dropped + 1 end
    end
    f:close()
    if dropped > 0 then
        f = io.open(path, "w")
        if f then f:write(table.concat(keep, "\n"), #keep > 0 and "\n" or ""); f:close() end
    end
end

local function tick()
    if not Battery.active() then
        state.running = false
        return
    end
    if not state.asleep then try(Battery.sample) end
    require("ui/uimanager"):scheduleIn(Battery.EVERY, tick)
end

-- 1.4.49 (mdgalati's patch did this; checked 8 Dec): a line when a game
-- opens or closes, a second later, so its time is counted from then and not
-- from the next 5-minute line. UIManager's show and close are wrapped once,
-- passing everything on unchanged; nothing is done unless the log is running.
local function gameCheck()
    if not state.running or state.asleep then return end
    if (Battery.currentGame() or false) ~= state.last_game then try(Battery.sample) end
end
Battery._gameCheck = gameCheck
-- 1.4.51: a plugin's column changed: a line a second later.
local function columnSample()
    if state.running and not state.asleep then try(Battery.sample) end
end
function Battery.changed()
    if not state.running or state.asleep then return false end
    pcall(function()
        local UIManager = require("ui/uimanager")
        UIManager:unschedule(columnSample)
        UIManager:scheduleIn(1, columnSample)
    end)
    return true
end
local hooked = false
function Battery.hookGames()
    if hooked then return end
    hooked = true
    local UIManager = require("ui/uimanager")
    for _i, fn in ipairs({ "show", "close" }) do
        local orig = UIManager[fn]
        if type(orig) == "function" then
            UIManager[fn] = function(self, ...)
                local r1, r2, r3 = orig(self, ...)
                if state.running and not state.asleep then
                    pcall(function()
                        UIManager:unschedule(gameCheck)
                        UIManager:scheduleIn(1, gameCheck)
                    end)
                end
                return r1, r2, r3
            end
        end
    end
end

function Battery.start()
    if state.running or patch() or not Battery.active() then return false end
    local has = true
    try(function() has = require("device"):hasBattery() end)
    if not has then return false end
    state.running = true
    try(Battery.hookGames)
    if not state.trimmed then
        state.trimmed = true
        try(Battery.trim)
    end
    try(Battery.sample, "awake")
    require("ui/uimanager"):scheduleIn(Battery.EVERY, tick)
    return true
end

-- From Aleph's own event handlers (main.lua): "sleep", "wake", or nil for
-- charging and Wi-Fi changes.
function Battery.event(kind)
    if kind == "sleep" then state.asleep = true elseif kind == "wake" then state.asleep = false end
    if not state.running then
        if kind == "wake" then Battery.start() end
        return
    end
    try(Battery.sample, kind)
    -- 1.4.100: the 5-minute tick took no sample while asleep but still ran
    -- every 5 minutes: it stops at sleep and starts again on waking (the
    -- sleep and wake lines above keep the time asleep counted).
    if kind == "sleep" or kind == "wake" then
        try(function()
            local UIManager = require("ui/uimanager")
            UIManager:unschedule(tick)
            if kind == "wake" then UIManager:scheduleIn(Battery.EVERY, tick) end
        end)
    end
end

-- ------------------------------------------------------------- the numbers
function Battery.readLog()
    local rows = {}
    local f = io.open(Battery.path(), "r")
    if not f then return rows end
    for line in f:lines() do
        local t, p, st, ch, li, lo, wi, bt, rd = line:match("^(%d+),(%d+),(%a+),(%d),(%d+),(%d),(%d),(%d),(%d)")
        if t then
            local game = line:match("^%d+,%d+,%a+,%d,%d+,%d,%d,%d,%d,(%a+)")
            -- 1.4.51: other plugins' columns (",id=value").
            local extra
            for k, v in line:gmatch(",([%w_]+)=([%w_%-]+)") do
                extra = extra or {}
                extra[k] = v
            end
            rows[#rows + 1] = { t = tonumber(t), p = tonumber(p), sleep = st == "sleep", charging = ch == "1",
                light = lo == "1" and tonumber(li) or 0, wifi = wi == "1", bt = bt == "1", reading = rd == "1", game = game, extra = extra }
        end
    end
    f:close()
    return rows
end

-- Intervals with the drop in them: { s = seconds, d = percent, row = state }.
local function intervals(rows, since)
    local out = {}
    for i = 1, #rows - 1 do
        local a, b = rows[i], rows[i + 1]
        local s = b.t - a.t
        if a.t >= (since or 0) and s > 0 and not a.charging and not b.charging and b.p <= a.p
                and (a.sleep or s <= Battery.AWAKE_GAP) then
            out[#out + 1] = { s = s, d = a.p - b.p, row = a }
        end
    end
    return out
end

local function rate(list, pick)
    local s, d = 0, 0
    for _i, iv in ipairs(list) do
        if pick(iv.row) then s = s + iv.s; d = d + iv.d end
    end
    return s > 0 and d / (s / 3600) or nil, s / 3600, d
end

local function lastCharge(rows)
    for i = #rows, 1, -1 do
        if rows[i].charging then return rows[i + 1] and rows[i + 1].t or rows[i].t end
    end
    return rows[1] and rows[1].t or now()
end

function Battery.stats()
    if state.cache then return state.cache end
    local rows = Battery.readLog()
    local week = intervals(rows, now() - 7 * 86400)
    local st = { percent = Battery.percent(), charging = Battery.charging(), samples = #rows }
    st.sleep_rate, st.sleep_h = rate(week, function(r) return r.sleep end)
    st.reading_rate, st.reading_h = rate(week, function(r) return not r.sleep and r.reading and not r.game end)
    st.home_rate, st.home_h = rate(week, function(r) return not r.sleep and not r.reading and not r.game end)
    st.game_rate, st.game_h = rate(week, function(r) return not r.sleep and r.game ~= nil end)
    st.games = {}
    local seen = {}
    for _i, iv in ipairs(week) do
        local g = not iv.row.sleep and iv.row.game
        if g and not seen[g] then
            seen[g] = true
            local r, h = rate(week, function(r) return not r.sleep and r.game == g end)
            st.games[#st.games + 1] = { label = g, rate = r, hours = h }
        end
    end
    table.sort(st.games, function(a, b) return (a.hours or 0) > (b.hours or 0) end)
    -- Extra %/h with a thing on, against off (awake only); half an hour of each.
    local drains = {}
    -- 1.4.53: and, for those without half an hour each way yet, the hours so
    -- far (st.pending), so the details page shows them filling up.
    local pending = {}
    local function compare(key, on)
        local r_on, h_on = rate(week, function(r) return not r.sleep and on(r) end)
        local r_off, h_off = rate(week, function(r) return not r.sleep and not on(r) end)
        if r_on and r_off and h_on >= 0.5 and h_off >= 0.5 then
            drains[#drains + 1] = { key = key, extra = r_on - r_off, on = r_on, off = r_off, hours = h_on }
        else
            pending[#pending + 1] = { key = key, h_on = h_on or 0, h_off = h_off or 0 }
        end
    end
    compare("wifi", function(r) return r.wifi end)
    compare("bt", function(r) return r.bt end)
    compare("light", function(r) return r.light > 0 end)
    compare("bright", function(r) return r.light > 50 end)
    table.sort(drains, function(a, b) return a.extra > b.extra end)
    st.drains = drains
    st.pending = pending
    -- Since the last charge: where the percent went.
    local since = lastCharge(rows)
    -- 1.4.49: also how long each took (used_h, hours) and each game's share
    -- (used_games, as mdgalati's patch had).
    local used = { sleep = 0, reading = 0, home = 0, games = 0 }
    local used_h = { sleep = 0, reading = 0, home = 0, games = 0 }
    local used_games, games_h = {}, {}
    for _i, iv in ipairs(intervals(rows, since)) do
        local g = not iv.row.sleep and iv.row.game
        if g then
            used.games = used.games + iv.d
            used_h.games = used_h.games + iv.s / 3600
            used_games[g] = (used_games[g] or 0) + iv.d
            games_h[g] = (games_h[g] or 0) + iv.s / 3600
        else
            local k = iv.row.sleep and "sleep" or iv.row.reading and "reading" or "home"
            used[k] = used[k] + iv.d
            used_h[k] = used_h[k] + iv.s / 3600
        end
    end
    st.since, st.used, st.used_h, st.used_games, st.used_games_h = since, used, used_h, used_games, games_h
    -- 1.4.51: for each plugin column, each value's pace (awake, last 7 days)
    -- and what it used since the last charge.
    st.columns = {}
    local since_list = intervals(rows, since)
    for _i, c in ipairs(Battery.columns) do
        local values, order = {}, {}
        local function slot(v)
            if not values[v] then values[v] = { value = v, used = 0, used_h = 0 }; order[#order + 1] = v end
            return values[v]
        end
        for _j, iv in ipairs(week) do
            local v = not iv.row.sleep and iv.row.extra and iv.row.extra[c.id]
            if v then slot(v) end
        end
        for _j, iv in ipairs(since_list) do
            local v = not iv.row.sleep and iv.row.extra and iv.row.extra[c.id]
            if v then
                local e = slot(v)
                e.used, e.used_h = e.used + iv.d, e.used_h + iv.s / 3600
            end
        end
        local list = {}
        for _j, v in ipairs(order) do
            local e = values[v]
            e.rate, e.hours = rate(week, function(r) return not r.sleep and r.extra ~= nil and r.extra[c.id] == v end)
            list[#list + 1] = e
        end
        table.sort(list, function(a, b) return (a.hours or 0) > (b.hours or 0) end)
        if #list > 0 then st.columns[#st.columns + 1] = { id = c.id, label = c.label, values = list } end
    end
    -- Time left at the last week's pace (awake and asleep together).
    local s, d = 0, 0
    for _i, iv in ipairs(week) do s = s + iv.s; d = d + iv.d end
    st.days_left = (d >= 3 and s > 0 and not st.charging) and st.percent / (d / (s / 86400)) or nil
    st.reading_h_left = (st.reading_rate and st.reading_rate > 0 and not st.charging) and st.percent / st.reading_rate or nil
    state.cache = st
    return st
end

-- ---------------------------------------------------------------- the words
local function T(s, ...) return require("ffi/util").template(s, ...) end
local function n1(x) return string.format("%.1f", x) end

function Battery.drainLabel(key)
    if key == "wifi" then return _("Wi-Fi") end
    if key == "bt" then return _("Bluetooth") end
    if key == "light" then return _("Front light") end
    return _("Light above 50%")
end

-- "about 3 days", "about 9 hours", or nil.
function Battery.fmtLeft(days)
    if not days then return nil end
    if days >= 2 then
        local n = math.floor(days + 0.5)
        return T(_.ngettext("about 1 day", "about %1 days", n), n)
    end
    local n = math.max(1, math.floor(days * 24 + 0.5))
    return T(_.ngettext("about 1 hour", "about %1 hours", n), n)
end

-- The line under the percent: charging, the time left, or still learning.
function Battery.left(st)
    if st.charging then return _("Charging") end
    local left = Battery.fmtLeft(st.days_left)
    if left then return T(_("%1 left"), left) end
    return _("Learning your usage…")
end

-- The one-line answer: the biggest drain, or the pace while reading.
function Battery.headline(st)
    local top = st.drains and st.drains[1]
    if top and top.extra >= 0.5 then return T(_("%1: +%2%/h"), Battery.drainLabel(top.key), n1(top.extra)) end
    if st.reading_rate then return T(_("Reading: %1%/h"), n1(st.reading_rate)) end
    return nil
end

function Battery.sig()
    local st = Battery.stats()
    return table.concat({ st.percent, tostring(st.charging), tostring(Battery.headline(st)), Battery.left(st) }, ":")
end

-- --------------------------------------------------------- the details page
-- The sections: { title, rows = { { label, value, sub } } }.
function Battery.sections(st)
    st = st or Battery.stats()
    local out = {}
    local now_rows = { { label = _("Battery"), value = st.percent .. "%" .. (st.charging and (" · " .. _("Charging")) or "") } }
    local left = Battery.fmtLeft(st.days_left)
    now_rows[#now_rows + 1] = { label = _("At this week's pace"), value = left or _("not enough data yet") }
    if st.reading_h_left then
        now_rows[#now_rows + 1] = { label = _("Reading only"), value = Battery.fmtLeft(st.reading_h_left / 24) }
    end
    out[#out + 1] = { title = _("Now"), rows = now_rows }
    local u = st.used
    local total = u.sleep + u.reading + u.home + u.games
    local used_rows = {}
    if total == 0 then
        used_rows[1] = { label = _("Nothing used yet"), value = "" }
    else
        -- (1.4.49: and the time it took, and each game)
        local uh = st.used_h or {}
        local function hrs(h) return T(_("%1 h"), n1(h or 0)) end
        local function part(n, label, h, data)
            if n > 0 then used_rows[#used_rows + 1] = { label = label, value = n .. "%", share = n / total, sub = h and hrs(h) or nil, data = data } end
        end
        part(u.reading, _("Reading"), uh.reading)
        part(u.home, _("Home and menus"), uh.home)
        part(u.games, _("Games"), uh.games)
        local names = {}
        for g in pairs(st.used_games or {}) do names[#names + 1] = g end
        table.sort(names, function(a, b) return (st.used_games[a] or 0) > (st.used_games[b] or 0) end)
        for _i, g in ipairs(names) do part(st.used_games[g], "   " .. g, (st.used_games_h or {})[g], true) end
        part(u.sleep, _("Asleep"), uh.sleep)
    end
    local since = require("aleph_dates")
    out[#out + 1] = { title = T(_("Since the last charge (%1)"), since.dayMonth(st.since) .. " " .. os.date("%H:%M", st.since)), rows = used_rows }
    local function pace(r, per_day)
        if not r then return _("not enough data yet") end
        if per_day then return T(_("%1% a day"), n1(r * 24)) end
        return T(_("%1% an hour"), n1(r))
    end
    local function hours(h) return T(_("%1 h"), n1(h or 0)) end
    local pace_rows = {
        { label = _("Reading"), value = pace(st.reading_rate), sub = hours(st.reading_h) },
        { label = _("Home and menus"), value = pace(st.home_rate), sub = hours(st.home_h) },
    }
    if (st.game_h or 0) > 0 then
        pace_rows[#pace_rows + 1] = { label = _("Games"), value = pace(st.game_h >= 0.5 and st.game_rate or nil), sub = hours(st.game_h) }
        for _i, g in ipairs(st.games) do
            pace_rows[#pace_rows + 1] = { label = "   " .. g.label, value = pace((g.hours or 0) >= 0.5 and g.rate or nil), sub = hours(g.hours), data = true }
        end
    end
    pace_rows[#pace_rows + 1] = { label = _("Asleep"), value = pace(st.sleep_rate, true), sub = hours(st.sleep_h) }
    out[#out + 1] = { title = _("How fast it drops (last 7 days)"), rows = pace_rows }
    local extra_rows = {}
    for _i, dr in ipairs(st.drains) do
        extra_rows[#extra_rows + 1] = { label = Battery.drainLabel(dr.key), value = T(_("%1%/h"), (dr.extra >= 0 and "+" or "") .. n1(dr.extra)),
            sub = T(_("%1 on, %2 off"), n1(dr.on), n1(dr.off)) }
    end
    -- 1.4.53: those still filling up: the hours so far with it on and off
    -- (half an hour each way is needed). The "light above 50%" comparison
    -- only shows once it has its numbers.
    for _i, pe in ipairs(st.pending or {}) do
        if pe.key ~= "bright" then
            extra_rows[#extra_rows + 1] = { label = Battery.drainLabel(pe.key), value = _("not enough data yet"),
                sub = T(_("%1 on, %2 off"), T(_("%1 h"), n1(pe.h_on)), T(_("%1 h"), n1(pe.h_off))) }
        end
    end
    if #extra_rows == 0 then
        extra_rows[1] = { label = _("Not enough data yet"), sub = _("It needs half an hour with and without each.") }
    end
    out[#out + 1] = { title = _("What costs extra (awake, on against off)"), rows = extra_rows }
    -- 1.4.51: a section for each plugin column: each value's pace (awake,
    -- last 7 days) and its hours.
    for _i, c in ipairs(st.columns or {}) do
        local rows = {}
        for _j, e in ipairs(c.values) do
            rows[#rows + 1] = { label = e.value, value = pace((e.hours or 0) >= 0.5 and e.rate or nil), sub = hours(e.hours), data = true }
        end
        out[#out + 1] = { title = c.label, rows = rows, data = true }
    end
    return out
end

function Battery.note(st)
    return T(_("KOReader cannot tell what uses power, so these compare how fast the battery drops with each thing on or off. The percent moves in whole steps, so a few days of use make them reliable. %1 lines in the log."), st.samples)
end

function Battery.open()
    if state.running then try(Battery.sample) end
    require("aleph_battery_page").open()
end

return Battery
