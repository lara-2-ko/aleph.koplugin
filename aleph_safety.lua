-- Aleph modification, 2026-11-25 (1.3.81): copies kept before Aleph changes or
-- removes a book's own data. KOReader keeps a book's highlights, notes,
-- position and status in its sidecar file; a sync merge, or "Delete book and its
-- data", rewrites or removes it. Before that a copy goes to
-- <KOReader data>/aleph-backup/sidecars/, named after the book. Two copies are
-- kept per book (the newest, and the one before), a new one at most every
-- SIDE_EVERY seconds, so a run of bad syncs cannot push out the good copy.
local Safety = {}
Safety.SIDE_EVERY = 6 * 3600

local function copy(from, to)
    local f = io.open(from, "rb")
    if not f then return false end
    local data = f:read("*a")
    f:close()
    local t = io.open(to .. ".part", "wb")
    if not t then return false end
    local ok = t:write(data)
    local closed = t:close()
    if not ok or not closed then os.remove(to .. ".part"); return false end
    return os.rename(to .. ".part", to) and true or false
end
Safety.copy = copy

function Safety.dir()
    local DataStorage = require("datastorage")
    local dir = DataStorage:getDataDir() .. "/aleph-backup/sidecars"
    pcall(function() require("util").makePath(dir) end)
    return dir
end

local function nameFor(path)
    local base = (path:match("([^/]+)$") or "book"):gsub("[^%w%.%-_ ]", "_"):sub(1, 60)
    return base .. "-" .. require("ffi/sha2").md5(path):sub(1, 8)
end

-- Copies the book's sidecar file aside. `force`: even when the last copy is
-- recent (before a deletion). Returns true when there is a good copy (made now,
-- or recent), false when it could not be made or (1.3.944) the sidecar could
-- not be looked for, nil when no sidecar was found.
function Safety.backupSidecar(path, force)
    local lfs = require("libs/libkoreader-lfs")
    local DocSettings = require("docsettings")
    local file
    local looked = pcall(function()
        if DocSettings.findSidecarFile then file = DocSettings:findSidecarFile(path)
        elseif DocSettings.getSidecarFile then file = DocSettings:getSidecarFile(path) end
    end)
    -- "Could not look" is not "there is none".
    if not looked then return false end
    if type(file) ~= "string" or lfs.attributes(file, "mode") ~= "file" then return nil end
    local dest = Safety.dir() .. "/" .. nameFor(path) .. ".lua"
    local made = lfs.attributes(dest, "modification")
    if made and not force and os.time() - made < Safety.SIDE_EVERY then
        return (lfs.attributes(dest, "size") or 1) > 0
    end
    if made then
        os.remove(dest .. ".prev2"); os.rename(dest .. ".prev", dest .. ".prev2")
        os.rename(dest, dest .. ".prev")
    end
    local ok = copy(file, dest)
    if not ok and made then os.rename(dest .. ".prev", dest) end
    return ok
end

-- 1.3.926: a book file Aleph replaced, kept in aleph-backup/books: the newest
-- first, at most BOOKS_BYTES of them (the newest one always).
Safety.BOOKS_BYTES = 200 * 1024 * 1024

local function bigCopy(from, to)
    local lfs = require("libs/libkoreader-lfs")
    local f = io.open(from, "rb")
    if not f then return false end
    local tmp = to .. ".part"
    local t = io.open(tmp, "wb")
    if not t then f:close(); return false end
    local ok, total = true, 0
    while ok do
        local part, err = f:read(65536)
        if not part then
            if err then ok = false end  -- a read error is not the end of the file
            break
        end
        ok = t:write(part) and true or false
        total = total + #part
    end
    f:close()
    ok = t:close() and ok
    if ok and total ~= (lfs.attributes(from, "size") or -1) then ok = false end
    if ok and (lfs.attributes(tmp, "size") or -1) ~= total then ok = false end
    if ok then ok = os.rename(tmp, to) and true or false end
    if not ok then os.remove(tmp) end
    return ok
end

-- Pure. files: { { name, size, at } }: the names to remove.
function Safety.tooMany(files, cap)
    table.sort(files, function(a, b) return a.at > b.at end)
    local total, out = 0, {}
    for i, f in ipairs(files) do
        total = total + f.size
        if i > 1 and total > cap then out[#out + 1] = f.name end
    end
    return out
end

-- Moves `file` (the old copy of the book at `path`) into the backup folder.
-- When that fails it stays where it is, next to the book.
function Safety.keepBook(file, path)
    local lfs = require("libs/libkoreader-lfs")
    local dir = require("datastorage"):getDataDir() .. "/aleph-backup/books"
    require("util").makePath(dir)
    local ext = path:match("(%.[%w]+)$") or ""
    local dest = dir .. "/" .. os.time() .. "-" .. nameFor(path) .. ext
    if not os.rename(file, dest) then
        if not bigCopy(file, dest) then return false end
        os.remove(file)
    end
    local files = {}
    for name in lfs.dir(dir) do
        local at = tonumber(name:match("^(%d+)%-"))
        if at then files[#files + 1] = { name = name, at = at, size = lfs.attributes(dir .. "/" .. name, "size") or 0 } end
    end
    for _i, name in ipairs(Safety.tooMany(files, Safety.BOOKS_BYTES)) do os.remove(dir .. "/" .. name) end
    return true
end

-- 1.3.927: a replacement cut short between its two steps (KOReader closed,
-- the battery) left only "<book>.aleph-old": the book gets its name back.
Safety.ASIDE = ".aleph-old"
function Safety.restoreAside(path)
    local lfs = require("libs/libkoreader-lfs")
    local aside = path .. Safety.ASIDE
    if lfs.attributes(path, "mode") == "file" or lfs.attributes(aside, "mode") ~= "file" then return false end
    if not os.rename(aside, path) then return false end
    os.remove(path .. ".part")
    pcall(function() require("logger").warn("Aleph: a replacement had been cut short, the book is back:", path) end)
    return true
end

return Safety
