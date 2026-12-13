-- Aleph modification, 2026-11-24 (1.3.57): the reading goals follow Aleph sync.
--[[--
The goals (Settings > Profile: the annual reading goal; Settings > Home >
Goals widget: the daily, weekly and monthly goals) were each e-reader's own:
24 books a year on the Paperwhite, 50 on the Colorsoft, so "Books finished
this year" and the goal rings never agreed.

With Aleph sync on, the four goals are kept in ONE small file in the same
Dropbox folder as the books' files:

    <folder chosen>/Aleph/profile-goals.json
        { "v": 1, "goals": { "year_goal": { "v": 50, "ts": 1795500000 }, ... } }

Each goal carries the time it was last changed. When the two e-readers differ
the newest change wins, goal by goal (a goal changed on one e-reader and
another changed on the other both stay). A goal never set on an e-reader is
taken from the file. The first time, an e-reader that has never changed a
goal here takes the file's values; the first e-reader to sync makes the file
from its own.

Runs after Sync (aleph_cloud_sync.lua, syncAll) and a few seconds after a goal
is changed, in a background process (aleph_job.lua), never on KOReader's own
loop. The file is replaced only over the revision that was read (a goal
changed on both at once is settled at the next sync).

    Goals.isGoal(key)                 whether a setting is one of the goals
    Goals.noteChange(settings, key)   stamps a goal changed here (the browser calls it)
    Goals.changedSoon()               sends soon (about 20 s; once Wi-Fi is on)
    Goals.run(opts)                   one look: opts.silent, opts.on_done(); true when it started
    Goals.merge(local, local_ts, remote, now)   the rules above (tests)
]]

local try = require("aleph_try").call
local File = require("aleph_file")
local Job = require("aleph_job")
local logger = require("logger")

local Goals = {}

Goals.KEYS = { "year_goal", "day_goal", "week_goal", "month_goal", "pages_goal" }
Goals.LIMITS = { year_goal = { 1, 100000 }, day_goal = { 0, 1440 }, week_goal = { 0, 7 }, month_goal = { 0, 100 }, pages_goal = { 0, 5000 } }
Goals.FILE = "profile-goals.json"
Goals.TIMEOUT = 60
Goals.DELAY = 20

local running = false
local again = false
local scheduled

function Goals.isGoal(key) return Goals.LIMITS[key] ~= nil end

-- A goal changed on this e-reader: when.
function Goals.noteChange(settings, key)
    if type(settings) ~= "table" or not Goals.isGoal(key) then return end
    if type(settings.goal_ts) ~= "table" then settings.goal_ts = {} end
    settings.goal_ts[key] = os.time()
end

local function clean(key, v)
    v = tonumber(v)
    local lim = Goals.LIMITS[key]
    if not lim or not v or v ~= v or v == math.huge or v == -math.huge then return nil end
    return math.max(lim[1], math.min(lim[2], math.floor(v)))
end

-- The rules. loc: key -> number (the goals set here); lts: key -> when changed
-- here; remote: the file's table, or nil when there is no file yet.
-- Returns merged (what the file should hold, goals this version knows and any
-- other the file had), apply (key -> {v, ts} to take here), stamp (key -> ts:
-- goals set here never stamped), upload (the file should be written).
function Goals.merge(loc, lts, remote, now)
    now = now or os.time()
    loc = type(loc) == "table" and loc or {}
    lts = type(lts) == "table" and lts or {}
    local rgoals = type(remote) == "table" and type(remote.goals) == "table" and remote.goals or {}
    local merged, apply, stamp, upload = {}, {}, {}, false
    for k, e in pairs(rgoals) do
        if type(k) == "string" and type(e) == "table" then merged[k] = { v = e.v, ts = e.ts } end
    end
    for _i, key in ipairs(Goals.KEYS) do
        local l = clean(key, loc[key])
        local re = type(rgoals[key]) == "table" and rgoals[key] or nil
        local rv = re and clean(key, re.v)
        local rt = re and tonumber(re.ts)
        -- 1.3.962: a time more than a day ahead of this clock (a device with the
        -- wrong date) counts as now, so it cannot beat every later edit.
        local clamped = false
        if rt and rt > now + 86400 then rt, clamped = now, true end
        if re and (rv == nil or rt == nil) then re = nil end
        -- 1.3.969/970: the same for the time kept HERE (set while this clock was
        -- wrong). Both times are made right first; then the winner is chosen
        -- ONCE, and what is sent, what is taken and the stamp to put right all
        -- come from that choice (a correction beside a different winner sent one
        -- goal and took another: 1.3.969).
        local held = tonumber(lts[key])
        local corrected = false
        if l ~= nil and held and held > now + 86400 then held, corrected = now, true end
        local winner -- "local", "remote" or nil
        if re then
            if l == nil then
                winner = "remote"
                apply[key] = { v = rv, ts = rt }
            else
                -- A goal set here and never stamped: older than anything in
                -- the file (the file's value is taken), unless there is none.
                local lt = held or 0
                if rt > lt then
                    winner = "remote"
                    if l ~= rv or lt ~= rt then apply[key] = { v = rv, ts = rt } end
                elseif lt > rt then
                    winner = "local"
                else
                    winner = "remote" -- same time: the file's, so both end alike
                    if l ~= rv then apply[key] = { v = rv, ts = rt } end
                end
            end
            if winner == "remote" then
                merged[key] = { v = rv, ts = rt }
                -- ... and the file is corrected when its time was wrong.
                if clamped then upload = true end
                -- a wrong time kept here is put right even when the file's goal wins
                if corrected then stamp[key] = held end
            else
                merged[key] = { v = l, ts = held }
                upload = true
                if corrected then stamp[key] = held end
            end
        elseif l ~= nil then
            local lt = held
            if not lt then lt = now; stamp[key] = lt
            elseif corrected then stamp[key] = lt end
            merged[key] = { v = l, ts = lt }
            upload = true
        end
    end
    return merged, apply, stamp, upload
end

local function settingsTable()
    local stored = G_reader_settings:readSetting("aleph")
    if type(stored) ~= "table" then
        stored = {}
        G_reader_settings:saveSetting("aleph", stored)
    end
    return stored
end

local function online()
    local ok, v = pcall(function() return require("ui/network/manager"):isConnected() end)
    return ok and v and true or false
end

-- One look at Dropbox: the file read, the goals settled, what is newer here
-- written back. Returns true when the background process started.
function Goals.run(opts)
    opts = opts or {}
    local Cloud = require("aleph_cloud_sync")
    if running then again = true; return false end
    if not Cloud.enabled() or not Job.available() then return false end
    local server = Cloud.server()
    if not server then return false end
    local settings = settingsTable()
    local loc, lts = {}, {}
    for _i, key in ipairs(Goals.KEYS) do
        local v = clean(key, settings[key])
        if v ~= nil then loc[key] = v end
        local t = type(settings.goal_ts) == "table" and tonumber(settings.goal_ts[key]) or nil
        if t then lts[key] = t end
    end
    local A = Cloud.access
    local dir = A.dir("goals")
    local result = dir .. "/result-" .. os.time() .. ".lua"
    local work = dir .. "/" .. Goals.FILE
    os.remove(result); os.remove(work)
    local kept = A.kept(server)
    running = true
    local pid = Job.start(function()
        local out = { ok = false }
        local ok, err = pcall(function()
            -- 1.4.84: Aleph's WebDAV client for a WebDAV server.
            local api = A.api and A.api(server) or require("aleph_dropbox")
            local JSON = require("json")
            local folder = A.base(server) .. "/" .. A.folder
            local remote_path = folder .. "/" .. Goals.FILE
            local token = kept
            local function newToken()
                local t, life = A.tokenFor(api, server)
                if not t then out.error = "no token: " .. tostring(life); return nil end
                out.token, out.token_life = t, life
                return t
            end
            if not token then token = newToken() end
            if not token then return end
            -- 1.4.87: the goals file is read up to 1 MB.
            local GOALS_MAX = 1024 * 1024
            local code, text, rev = api.downloadFile(remote_path, token, work, GOALS_MAX)
            if code == 401 and kept and token == kept then
                token = newToken()
                if not token then return end
                code, text, rev = api.downloadFile(remote_path, token, work, GOALS_MAX)
            end
            local remote
            if code == 200 then
                local f = io.open(work, "rb")
                local body = f and f:read("*a")
                if f then f:close() end
                local okj, v = pcall(JSON.decode, body or "")
                if okj and type(v) == "table" then remote = v end
                if not remote then out.error = "the goals file could not be read"; return end
            elseif not api.isNotFound(code, text) then
                out.error = "download: " .. tostring(code) .. " " .. tostring(text)
                return
            end
            local merged, apply, stamp, upload = Goals.merge(loc, lts, remote, os.time())
            out.apply, out.stamp, out.had_file = apply, stamp, remote ~= nil
            if upload then
                local body = JSON.encode({ v = 1, device = Cloud.deviceId(), goals = merged })
                local fw = io.open(work, "wb")
                if not fw then out.error = "cannot write the goals file"; return end
                fw:write(body); fw:close()
                if not remote then pcall(api.createFolder, folder, token) end
                -- Over the revision read; no file yet: only if there is still none.
                local up_rev = false
                -- 1.3.60: no revision with a file that came: not sent over it blind.
                if remote then
                    if not rev then out.error = "no revision with the goals file"; return end
                    up_rev = rev
                end
                local up, uerr = api.uploadFile(folder, token, work, up_rev)
                if up == 200 then out.sent = true
                elseif up == 409 then out.conflict = true
                else out.error = "upload: " .. tostring(up) .. " " .. tostring(uerr) end
            end
            out.ok = out.error == nil
        end)
        os.remove(work)
        if not ok then out.error = tostring(err) end
        File.write(result, out)
    end, { name = "goals sync" })
    if not pid then running = false; return false end
    Job.watch(pid, { every = 1, timeout = Goals.TIMEOUT, on_done = function(late)
        running = false
        local r = File.read(result) or {}
        os.remove(result)
        if r.token then try(function() A.keep(server, r.token, r.token_life) end) end
        try(function() require("aleph_sync_status").record("goals", r.ok, late and "took too long" or r.error) end) -- 1.3.951
        local changed = {}
        local now_settings = settingsTable()
        if type(r.apply) == "table" or type(r.stamp) == "table" then
            if type(now_settings.goal_ts) ~= "table" then now_settings.goal_ts = {} end
            for key, e in pairs(r.apply or {}) do
                -- A goal changed here while the look ran is left for the next one.
                local now_t = tonumber(now_settings.goal_ts[key]) or 0
                if Goals.isGoal(key) and now_t == (lts[key] or 0) and clean(key, e.v) then
                    now_settings[key] = clean(key, e.v)
                    now_settings.goal_ts[key] = tonumber(e.ts)
                    changed[#changed + 1] = key .. "=" .. now_settings[key]
                end
            end
            for key, ts in pairs(r.stamp or {}) do
                -- A first stamp (none yet), or a wrong time put right: only while the
                -- time is still the one the look started with (1.3.970: a goal
                -- changed here meanwhile keeps its own time).
                local cur = now_settings.goal_ts[key]
                if Goals.isGoal(key) and (cur == nil or (lts[key] ~= nil and tonumber(cur) == tonumber(lts[key]))) then
                    now_settings.goal_ts[key] = tonumber(ts)
                end
            end
            G_reader_settings:saveSetting("aleph", now_settings)
        end
        logger.info("Aleph: goals synced:", r.ok and "done" or ("failed: " .. tostring(late and "took too long" or r.error)),
            "- taken from Dropbox:", #changed > 0 and table.concat(changed, ", ") or "none",
            "- sent:", r.sent and "yes" or (r.conflict and "no (changed elsewhere, next sync)" or "no"))
        if #changed > 0 then try(function() require("aleph_local").othersChanged("goals taken from Dropbox") end) end
        if opts.on_done then pcall(opts.on_done) end
        if again then again = false; Goals.changedSoon() end
    end })
    return true
end

-- A goal was changed here: sent in a little while (a goal is often stepped
-- several times), when Aleph sync is on and Wi-Fi is on; otherwise with the
-- next Sync.
function Goals.changedSoon()
    local ok_c, Cloud = pcall(require, "aleph_cloud_sync")
    if not ok_c or not Cloud.enabled() then return end
    local UIManager = require("ui/uimanager")
    if scheduled then UIManager:unschedule(scheduled) end
    scheduled = function()
        scheduled = nil
        if online() then try(function() Goals.run({ silent = true }) end) end
    end
    UIManager:scheduleIn(Goals.DELAY, scheduled)
end

return Goals
