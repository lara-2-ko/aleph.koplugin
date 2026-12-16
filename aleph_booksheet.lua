-- Aleph modification, 2026-12-07 (1.4.5): The Booksheet's headlines on Home.
--[[--
The Booksheet (booksheet.koplugin, by ironicsans) makes a one-page paper of
book news. It keeps its last edition in cache/booksheet/edition.lua (a
KOReader settings file, key "edition"): `lead` and `news` (headlines: title,
domain, date), `section_data` (lists of books) and `updated_at`. Aleph copies
nothing of The Booksheet: it reads that file, keeps only the headlines, and
opens The Booksheet through its own action (booksheet_open). The Booksheet
updates its edition when it is opened, so the widget shows the last one.

  Booksheet.installed()  whether the plugin folder is there
  Booksheet.read()       { updated_at, stories = { { title, domain } … } } or nil
  Booksheet.open(ui)     opens The Booksheet; false when it could not
]]

local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local Booksheet = {}

local MAX_STORIES = 12
local MAX_FILE = 4 * 1024 * 1024

local function dataDir()
    local ok, DataStorage = pcall(require, "datastorage")
    return ok and DataStorage and DataStorage:getDataDir() or nil
end

function Booksheet.installed()
    local dir = dataDir()
    return dir ~= nil and lfs.attributes(dir .. "/plugins/booksheet.koplugin/main.lua", "mode") == "file"
end

function Booksheet.file()
    local dir = dataDir()
    return dir and (dir .. "/cache/booksheet/edition.lua") or nil
end

local function clean(s)
    if type(s) ~= "string" then return nil end
    s = s:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    return s ~= "" and s or nil
end

-- Only the headlines are kept (the edition also holds article bodies).
function Booksheet.summarize(edition)
    if type(edition) ~= "table" then return nil end
    local stories, seen = {}, {}
    local function add(story)
        if type(story) ~= "table" or #stories >= MAX_STORIES then return end
        local title = clean(story.title)
        if not title or seen[title] then return end
        seen[title] = true
        stories[#stories + 1] = { title = title, domain = clean(story.domain) or clean(story.source) }
    end
    add(edition.lead)
    if type(edition.news) == "table" then
        for _i, story in ipairs(edition.news) do add(story) end
    end
    return { updated_at = tonumber(edition.updated_at), stories = stories }
end

local cache = { mtime = nil, value = nil }

function Booksheet.read()
    local path = Booksheet.file()
    if not path then return nil end
    local attr = lfs.attributes(path)
    if not attr or attr.mode ~= "file" then return nil end
    if cache.mtime == attr.modification and cache.path == path then return cache.value end
    local value
    if (attr.size or 0) <= MAX_FILE then
        local ok, data = pcall(function()
            local chunk = loadfile(path, "t", {})
            return chunk and chunk()
        end)
        if ok and type(data) == "table" then value = Booksheet.summarize(data.edition) end
        if not ok then logger.warn("Aleph: The Booksheet's edition could not be read:", data) end
    end
    cache = { path = path, mtime = attr.modification, value = value }
    return value
end

-- Whether The Booksheet is loaded (installed and not turned off in
-- KOReader's plugin manager): one of KOReader's windows has it.
function Booksheet.loaded(ui)
    local found = false
    pcall(function()
        for _i, host in ipairs(require("aleph_plugins").hosts(ui)) do
            if type(host.booksheet) == "table" then found = true end
        end
    end)
    return found
end

function Booksheet.open(ui)
    if not Booksheet.loaded(ui) then return false end
    local done = false
    pcall(function() done = require("aleph_plugins").dispatch(ui, "booksheet_open") end)
    return done
end

-- 1.5.18: Book Marks' reviews were Aleph's own addition (1.4.60–1.5.17);
-- The Booksheet has them now. What Aleph kept for them is deleted once.
local forgot = false
function Booksheet.forgetBookMarks()
    if forgot then return end
    forgot = true
    pcall(function()
        local settings = require("datastorage"):getSettingsDir()
        local lfs = require("libs/libkoreader-lfs")
        os.remove(settings .. "/aleph_book_marks.lua")
        os.remove(settings .. "/aleph_book_marks.lua.new")
        local dir = settings .. "/aleph_book_marks"
        if lfs.attributes(dir, "mode") == "directory" then
            for f in lfs.dir(dir) do
                if f ~= "." and f ~= ".." then os.remove(dir .. "/" .. f) end
            end
            lfs.rmdir(dir)
        end
    end)
end

return Booksheet
