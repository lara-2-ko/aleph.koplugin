-- Aleph modification, 2026-12-05: the sync's records, in a file of their own.
--[[--
What the Dropbox sync has seen and still has to send (one entry per file or
book, thousands after a while) was kept in KOReader's settings file, which
KOReader writes whole and often. It is now settings/aleph_cloud_state.lua.
What was in KOReader's settings is moved over the first time.

    local State = require("aleph_cloud_state")
    State.readSetting(key)          -- the value, or nil
    State.saveSetting(key, value)   -- written soon after, once for many
    State.flush()                   -- written now, if anything changed
]]

local File = require("aleph_file")

local KEYS = { "aleph_cloud_dirty", "aleph_cloud_seen", "aleph_cloud_others_seen",
    "aleph_cloud_others_v", "aleph_cloud_owner" }

local State = {}
local data, changed, queued

local function filePath()
    local ok, p = pcall(function() return require("datastorage"):getSettingsDir() .. "/aleph_cloud_state.lua" end)
    return ok and p or nil
end

local function write()
    local p = filePath()
    local ok, done = pcall(File.write, p, data)
    return p ~= nil and ok and done == true
end

local function load()
    if data then return data end
    local p = filePath()
    local ok, kept = pcall(File.read, p)
    data = ok and type(kept) == "table" and kept or {}
    local old = {}
    for _i, key in ipairs(KEYS) do
        local v = G_reader_settings:readSetting(key)
        if v ~= nil then
            old[#old + 1] = key
            if data[key] == nil then data[key] = v end
        end
    end
    -- Taken out of KOReader's settings only once they are safely in the file.
    if #old > 0 then
        if write() then
            for _i, key in ipairs(old) do G_reader_settings:delSetting(key) end
        else
            changed = true
        end
    end
    return data
end

function State.readSetting(key)
    return load()[key]
end

function State.flush()
    queued = nil
    if changed and data and write() then changed = nil end
end

function State.saveSetting(key, value)
    load()[key] = value
    changed = true
    if not queued then
        queued = pcall(function() require("ui/uimanager"):nextTick(State.flush) end) or nil
    end
end

return State
