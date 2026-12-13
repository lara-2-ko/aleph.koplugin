-- Aleph modification, 2026-12-12 (1.4.98): the file browser under Home is
-- not left in KOReader's cache folder.
--[[--
crash.log 12 Dec 20:49 (Colorsoft): the screen was blocked for 477 s after a
book was closed. Books opened from the Kindle library are converted by
kindle.koplugin into cache/kindle.koplugin/cc_<id>.epub, a new file each time.
On closing one, KOReader shows its file browser in the book's folder, under
Aleph's Home, and the Cover browser starts a process that opens the whole new
book to take its cover (Aleph had already made it as the book closed). That
happened after every book that evening (4 s each), and the eighth time, with
KOReader at 255 MB, it took the device's memory with it for 8 minutes.

So when Aleph's Home covers the file browser and KOReader would show a folder
inside its own cache folder, the browser opens in the home folder instead
(KOReader's Home folder setting, else its default folder). Nothing in the cache
is listed, so nothing there is opened for a cover.
]]

local FmPath = {}

local function norm(p)
    if type(p) ~= "string" or p == "" then return nil end
    p = p:gsub("/+$", "")
    return p ~= "" and p or "/"
end

local function real(p)
    local ok, util = pcall(require, "ffi/util")
    if ok and util and util.realpath then
        local r = util.realpath(p)
        if r then return r end
    end
    return p
end

function FmPath.cacheDir()
    local ok, DataStorage = pcall(require, "datastorage")
    if not ok or not DataStorage or not DataStorage.getDataDir then return nil end
    local data = DataStorage:getDataDir()
    if not data then return nil end
    return norm(real(data .. "/cache"))
end

-- True when path (a folder) is the cache folder or inside it. Pure when
-- cache is given (tests).
function FmPath.inCache(path, cache)
    path, cache = norm(path), norm(cache)
    if not path or not cache then return false end
    return path == cache or path:sub(1, #cache + 1) == cache .. "/"
end

function FmPath.homeDir()
    local home = G_reader_settings and G_reader_settings:readSetting("home_dir")
    if not home then
        local ok, fmu = pcall(require, "apps/filemanager/filemanagerutil")
        if ok and fmu and fmu.getDefaultDir then home = fmu.getDefaultDir() end
    end
    if type(home) == "string" then
        local lok, lfs = pcall(require, "libs/libkoreader-lfs")
        if lok and lfs and lfs.attributes(home, "mode") == "directory" then return home end
    end
    return nil
end

-- The folder KOReader is about to show (path, else the focused file's folder,
-- else lastdir). When it is in the cache: the home folder to show instead,
-- else nil (leave it).
function FmPath.instead(path, focused_file, o)
    o = o or {}
    local folder = path
    if not folder and type(focused_file) == "string" then folder = focused_file:match("^(.*)/[^/]*$") end
    if not folder and G_reader_settings then folder = G_reader_settings:readSetting("lastdir") end
    if type(folder) ~= "string" then return nil end
    local cache = o.cache or FmPath.cacheDir()
    if not FmPath.inCache(o.cache and folder or real(folder), cache) then return nil end
    local home = o.home or FmPath.homeDir()
    if not home or FmPath.inCache(home, cache) then return nil end
    return home
end

return FmPath
