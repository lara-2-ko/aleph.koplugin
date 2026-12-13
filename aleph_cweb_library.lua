-- Aleph modification, 2026-11-21 (1.3.17): Calibre-Web in the Library.
--[[--
The Library shows either the books on this device or the books in
Calibre-Web (Sort and filter → Library). For Calibre-Web it needs the whole
catalogue at hand, to sort and filter it as the local library is: the
catalogue is read once in a background process (every page of the server's
"Recently added" list, which is also the order the books were added in),
kept in a file; later only the new books are added to it (1.3.954), and all of
it is read again when asked for or once a week, the books kept showing at once.

    CL.library(browser)     a library like aleph_local's (query, genres,
                            formats, languages, decades…) of the
                            catalogue's books; nil while there is none yet
    CL.sync(force, done, progress)
                            reads the catalogue again in the background
                            (not more than every few minutes unless forced);
                            progress() as more books arrive, done(ok)
    CL.state()              { syncing, count (books read so far), err, at }
    CL.book(id)             a catalogue book by its id ("cw:<uuid>")
    CL.download(browser, b, file, mode, done)
                            the book's file to the device (or replacing the
                            one there), the library told of it

A book: the fields of aleph_local's books (title, authors, series,
seriesIndex, added, genres, format, props.language, props.description,
year, rating) plus cw (the catalogue's entry), on_device, update, and, when
on the device, path, local_book (that book in the local library) and its
reading status and progress.

Series: Calibre's lines before the description ("SERIES: Name [3]") give
them when the books have them; otherwise the server's Series lists are read
once, in the same background process, and kept until the catalogue changes.
]]

local CW = require("aleph_cweb")
local Local = require("aleph_local")

local CL = {}

CL.SYNC_EVERY = 10 * 60   -- seconds between background reads, at most
CL.SERIES_EVERY = 7 * 86400
CL.MAX_PAGES = 400        -- pages of the server's list, at most
CL.MAX_SERIES = 600       -- series lists read, at most
CL.TIMEOUT = 30 * 60
CL.RETRY_AFTER = 5 * 60
-- Aleph modification, 2026-11-23 (1.3.25): memory. A large catalogue read
-- whole into memory (each book with its description, all of it written out
-- at the end) took the Kindle from 351 MB free to 42 MB, and the system
-- closed KOReader. Now the background process keeps each book small (no
-- description; that goes to a file per page, read when the book's page
-- opens), stops at CL.MIN_FREE_KB (the books read so far are kept and shown;
-- it reads again the next time), is not started below CL.START_KB, and in between
-- full reads only looks at the first page for something new.
-- Aleph modification, 2026-12-05 (1.3.954): in between, only the new books are
-- fetched and added to the saved list (it read all of it again: 494 s for
-- 8,286 books on the Colorsoft); the whole list is read again when asked for
-- (Check Calibre-Web now) or after a week. Why each read starts is logged.
CL.MIN_FREE_KB = 90 * 1024   -- the background read stops below this
CL.START_KB = 140 * 1024     -- and does not start below this
CL.START_SMALL_KB = 200 * 1024  -- on a device with little memory (1.3.32)
CL.RETRY_MAX = 60 * 60       -- 1.4.100: failed reads wait 5, 10, 20, 40, then 60 minutes at most
CL.KILLED_RETRY = 30 * 60    -- after a read the system stopped (memory), not again on its own before this
CL.FULL_EVERY = 7 * 86400    -- a full read once a week, or when asked for
CL.MAX_NEW_PAGES = 25        -- more new books than these pages: all of it again
CL.KNOWN_RUN = 5             -- saved books in a row that end the new ones
CL.MAX_GONE = 50             -- more books gone from the newest than this: all again
CL.FORMAT = 2                -- the catalogue file's layout

local catalogue          -- { at, books = { entries }, series = { [uuid] = { name, index } }, sig, series_at }
local loaded = false
local state = { syncing = false, count = 0 }
local built              -- the library made from the catalogue
local desc_cache = {}     -- { key, t }: the descriptions of one page, the last read
local downloaded = {}    -- [uuid or title] = path, books downloaded this session

local function file() return CW.cacheDir() .. "/catalogue.lua" end
-- 1.3.941
local function orbitFile() return CW.cacheDir() .. "/bookorbit_downloads.lua" end
local orbit_read
local function readOrbit()
    if orbit_read then return end
    orbit_read = true
    pcall(function()
        for k, v in pairs(require("aleph_file").read(orbitFile()) or {}) do downloaded[k] = downloaded[k] or v end
    end)
end
local function keepOrbit()
    pcall(function()
        local t = {}
        for k, v in pairs(downloaded) do if CW.fromBookOrbit(k) then t[k] = v end end
        require("aleph_file").write(orbitFile(), t)
    end)
end
local function progressFile() return CW.cacheDir() .. "/catalogue_progress.lua" end
-- The descriptions of the books on page `n` of a read (gen: when it began).
local function descFile(gen, n) return CW.cacheDir() .. "/desc_" .. tostring(gen) .. "_" .. tostring(n) .. ".lua" end
CL._descFile = descFile

-- 1.3.91: a read cut short (the Paperwhite's Wi-Fi; or KOReader closed) goes on
-- from where it stopped next time: each page's books in a file of its own
-- (chunk_<gen>_<n>.lua) and, in resume.lua, where the next page is.
local function resumeFile() return CW.cacheDir() .. "/catalogue_resume.lua" end
local function chunkFile(gen, n) return CW.cacheDir() .. "/chunk_" .. tostring(gen) .. "_" .. tostring(n) .. ".lua" end
CL._chunkFile, CL._resumeFile = chunkFile, resumeFile
local generation = 0 -- 1.3.931: changes with the server or the account
local function dropChunks()
    pcall(function()
        local lfs = require("libs/libkoreader-lfs")
        local dir = CW.cacheDir()
        for name in lfs.dir(dir) do
            if name:match("^chunk_%d+_%d+%.lua$") then os.remove(dir .. "/" .. name) end
        end
        os.remove(resumeFile())
    end)
end
CL._dropChunks = dropChunks
-- The read that can go on, with its books: { gen, url, pages, books } or nil.
local function loadResume(root_url)
    local File = require("aleph_file")
    local rs = File.read(resumeFile())
    if type(rs) ~= "table" or rs.root ~= root_url or not rs.url or not rs.gen or not rs.pages
        or os.time() - (tonumber(rs.at) or 0) > 24 * 3600 then return nil end
    local books = {}
    for n = 1, rs.pages do
        local chunk = File.read(chunkFile(rs.gen, n))
        if type(chunk) ~= "table" then return nil end
        for _i, b in ipairs(chunk) do books[#books + 1] = b end
    end
    return { gen = rs.gen, url = rs.url, pages = rs.pages, books = books, first = rs.first }
end
CL._loadResume = loadResume

-- Description files of other reads than `keep` (and than the read that can go on).
local function dropDescriptions(keep)
    pcall(function()
        local lfs = require("libs/libkoreader-lfs")
        local dir = CW.cacheDir()
        local rs = require("aleph_file").read(resumeFile())
        local keep2 = type(rs) == "table" and rs.gen or nil
        for name in lfs.dir(dir) do
            local gen = name:match("^desc_(%d+)_%d+%.lua$")
            if gen and gen ~= tostring(keep) and gen ~= tostring(keep2) then os.remove(dir .. "/" .. name) end
        end
    end)
end

-- Aleph modification, 2026-11-24 (1.3.38): the catalogue (4,440 books on
-- the user's server) is let go IDLE_RELEASE seconds after the Calibre-Web
-- library was last used, and read from its file again when it is next
-- needed; what CL.state() and the time between reads ask (when it was read,
-- whether it is whole) is kept meanwhile, so Home does not read it back.
-- 1.3.39: reading it back took 15-18 s on the Colorsoft (8,281 books; crash
-- logs of 24 Nov), so it is let go only on a device with little memory (a
-- Paperwhite: Mem.small), and only after 15 minutes unused.
CL.IDLE_RELEASE = 15 * 60
local function clockMs()
    local ok, t = pcall(function() local time = require("ui/time"); return time.to_ms(time.now()) end)
    return ok and tonumber(t) or math.floor(os.clock() * 1000)
end
local kept_meta          -- { at, partial } of a catalogue let go
local release_task

-- Aleph modification, 2026-11-24 (1.3.41): the links in the catalogue kept
-- packed. Every book's download link (".../opds/download/1234/epub/") looks
-- the same to LuaJIT's string hash, which reads only a few bytes of a long
-- string (its start, end, middle and a quarter in): 8,281 of them landed in
-- the same few buckets, and making each cost a look through all the others
-- (15 s on the Colorsoft, whatever the file's form; 0.1 s on a desktop).
-- Now each link is kept as what differs between books ("1234"), with the
-- part shared by all of them kept once in catalogue.urls; the whole link is
-- made only when a book's cover or file is asked for.
local PACK_KEYS = { "thumb", "cover", "id" }
local function sharedEnds(vals)
    local p, sfx = vals[1], vals[1]
    for i = 2, #vals do
        local v = vals[i]
        local n = 0
        while n < #p and n < #v and p:byte(n + 1) == v:byte(n + 1) do n = n + 1 end
        p = p:sub(1, n)
        local m = 0
        while m < #sfx and m < #v and sfx:byte(#sfx - m) == v:byte(#v - m) do m = m + 1 end
        sfx = sfx:sub(#sfx - m + 1)
    end
    return p, sfx
end
-- Packs the books' links in place (the background read, or an old catalogue
-- once). Returns true when something was packed.
function CL._pack(cat)
    if type(cat) ~= "table" or type(cat.books) ~= "table" or cat.urls then return false end
    local groups = {}
    local function add(key, v) if type(v) == "string" then groups[key] = groups[key] or {}; table.insert(groups[key], v) end end
    for _i, e in ipairs(cat.books) do
        for _j, k in ipairs(PACK_KEYS) do add(k, e[k]) end
        for _j, f in ipairs(e.files or {}) do add("f:" .. tostring(f.ext), f.href) end
    end
    local urls = {}
    for key, vals in pairs(groups) do
        if #vals >= 20 then
            local p, sfx = sharedEnds(vals)
            local shortest = math.huge
            for _i, v in ipairs(vals) do if #v < shortest then shortest = #v end end
            if #p + #sfx > shortest then sfx = sfx:sub(#p + #sfx - shortest + 1) end
            if #p + #sfx >= 8 then urls[key] = { p, sfx } end
        end
    end
    if next(urls) == nil then return false end
    local function cut(v, u) return v:sub(#u[1] + 1, #v - #u[2]) end
    for _i, e in ipairs(cat.books) do
        for _j, k in ipairs(PACK_KEYS) do
            local u, v = urls[k], e[k]
            if u and type(v) == "string" and v:sub(1, #u[1]) == u[1] and v:sub(#v - #u[2] + 1) == u[2] then
                e["~" .. k], e[k] = cut(v, u), nil
            end
        end
        for _j, f in ipairs(e.files or {}) do
            local u, v = urls["f:" .. tostring(f.ext)], f.href
            if u and type(v) == "string" and v:sub(1, #u[1]) == u[1] and v:sub(#v - #u[2] + 1) == u[2] then
                f["~href"], f.href = cut(v, u), nil
            end
        end
    end
    cat.urls = urls
    return true
end
-- Packed links made whole when asked for (e.thumb, e.files[i].href).
function CL._unpackOnRead(cat)
    local urls = type(cat) == "table" and cat.urls
    if type(urls) ~= "table" then return end
    local entry_mt = { __index = function(t, k)
        local u = urls[k]
        local m = u and rawget(t, "~" .. k)
        if m then return u[1] .. m .. u[2] end
    end }
    for _i, e in ipairs(cat.books) do
        setmetatable(e, entry_mt)
        for _j, f in ipairs(rawget(e, "files") or {}) do
            local u = urls["f:" .. tostring(f.ext)]
            if u then setmetatable(f, { __index = function(t, k)
                if k == "href" then local m = rawget(t, "~href"); if m then return u[1] .. m .. u[2] end end
            end }) end
        end
    end
end

-- Aleph modification, 2026-11-24 (1.3.40): the catalogue is also kept in
-- LuaJIT's own binary form (string.buffer), read back in a fraction of the
-- time: the Lua file of 8,281 books (5.4 MB) took 15 s to read on the
-- Colorsoft (crash.log 24 Nov 11:34). The Lua file stays as it was (any
-- KOReader can read it); the binary copy is made from it when missing or
-- older, and used while it is at least as new. Without string.buffer, the
-- Lua file as before.
local function binFile() return file() .. ".bin" end
local function sbuf()
    local ok, b = pcall(require, "string.buffer")
    return ok and type(b) == "table" and b.encode and b.decode and b or nil
end
-- Writes `value` in binary form beside `path` (path .. ".part" moved there).
function CL._writeBin(path, value)
    local b = sbuf()
    if not b then return false end
    local ok, data = pcall(b.encode, value)
    if not ok or type(data) ~= "string" then return false end
    local f = io.open(path .. ".part", "wb")
    if not f then return false end
    local w = f:write(data)
    local closed = f:close()
    if not w or not closed then os.remove(path .. ".part"); return false end
    return os.rename(path .. ".part", path) and true or false
end
local function readBin(path)
    local b = sbuf()
    if not b then return nil end
    local f = io.open(path, "rb")
    if not f then return nil end
    local data = f:read("*a")
    f:close()
    local ok, value = pcall(b.decode, data)
    return ok and type(value) == "table" and value or nil
end

local function load()
    if loaded then return catalogue end
    loaded = true
    kept_meta = nil
    local t0 = clockMs()
    local lfs_ok, lfs = pcall(require, "libs/libkoreader-lfs")
    local function mtime(p) return lfs_ok and lfs.attributes(p, "modification") or nil end
    local lua_m, bin_m = mtime(file()), mtime(binFile())
    local got, how
    if bin_m and lua_m and bin_m >= lua_m then
        got = readBin(binFile())
        how = got and "binary copy" or nil
    end
    if not got then
        got = require("aleph_file").read(file())
        how = "Lua file"
        -- The binary copy for next time (a fraction of a second to write).
        if got and lua_m then
            local ok_w = CL._writeBin(binFile(), got)
            if not ok_w then os.remove(binFile()) end
        end
    end
    -- 1.3.39: how long reading the catalogue takes, for the crash log.
    pcall(function()
        local size = lfs_ok and lfs.attributes(how == "binary copy" and binFile() or file(), "size") or 0
        require("logger").info("Aleph: Calibre-Web: catalogue read from its", how or "file", "in", clockMs() - t0, "ms,",
            math.floor(size / 1024), "KB,", type(got) == "table" and type(got.catalogue) == "table" and type(got.catalogue.books) == "table"
            and #got.catalogue.books or "?", "books")
    end)
    -- Kept as the background process wrote it: { catalogue = { … } }.
    if type(got) == "table" and type(got.catalogue) == "table" then got = got.catalogue end
    if type(got) == "table" and type(got.books) == "table" then
        if got.v == CL.FORMAT then
            catalogue = got
            -- 1.3.41: a catalogue of before, links whole: packed and written
            -- again once, so the next reading is quick.
            if not got.urls and CL._pack(got) then
                pcall(function()
                    require("aleph_file").write(file(), { catalogue = got })
                    if not CL._writeBin(binFile(), { catalogue = got }) then os.remove(binFile()) end
                    require("logger").info("Aleph: Calibre-Web: catalogue links packed for quicker reading")
                end)
            end
            CL._unpackOnRead(got)
        else
            -- 1.3.17–1.3.24's layout, every description inside: read again.
            got = nil
            os.remove(file())
            os.remove(binFile())
            collectgarbage()
        end
    end
    return catalogue
end

-- The catalogue, or what was kept of one let go (no reading back).
-- 1.3.41: before the catalogue is first read, its file's date stands in
-- (the time of the read that wrote it), so asking about it costs no reading.
local function metaOf()
    if not loaded and kept_meta then return kept_meta end
    if not loaded then
        local ok, lfs = pcall(require, "libs/libkoreader-lfs")
        local m = ok and lfs.attributes(file(), "modification")
        if m then kept_meta = { at = m, partial = false }; return kept_meta end
    end
    return load()
end

function CL.state()
    local c = metaOf()
    return { syncing = state.syncing, count = state.count, err = state.err, err_code = state.err_code,
        at = state.checked_at or (c and c.at), has = c ~= nil,
        partial = c and c.partial or false }
end

-- 1.3.41: the catalogue read a moment from now (after the library has been
-- drawn with "Loading Calibre-Web's books…"), then done().
local load_waiters
function CL.loadSoon(done)
    if loaded then if done then done() end; return end
    if load_waiters then table.insert(load_waiters, done); return end
    load_waiters = { done }
    local ok, UIManager = pcall(require, "ui/uimanager")
    local function go()
        load()
        local w = load_waiters
        load_waiters = nil
        for _i, f in ipairs(w or {}) do if f then pcall(f) end end
    end
    if ok then UIManager:scheduleIn(0.3, go) else go() end
end
function CL.loading() return load_waiters ~= nil end

-- Whether showing the Calibre-Web library first reads the catalogue from its
-- file (1.3.39: the library says so before that wait).
function CL.needsLoad()
    if loaded then return false end
    local lfs_ok, lfs = pcall(require, "libs/libkoreader-lfs")
    return lfs_ok and lfs.attributes(file(), "mode") == "file" or false
end

-- Lets the catalogue, the library made from it and the descriptions go
-- (not while a read is under way, then later; only on a small device).
local last_use = os.time()
local function letGo(why)
    if state.syncing then CL.touch(); return false end
    if not (loaded and catalogue) then return false end
    kept_meta = { at = catalogue.at, partial = catalogue.partial }
    catalogue, built, desc_cache, loaded = nil, nil, {}, false
    collectgarbage()
    pcall(function() require("logger").info("Aleph: Calibre-Web: catalogue let go from memory (" .. why .. ")") end)
    return true
end
function CL.release()
    local small = false
    pcall(function() small = require("aleph_mem").small() end)
    if not small then return false end
    return letGo("not used for a while")
end

-- 1.3.97: memory is short (Mem.relieve): the catalogue goes on any device,
-- unless it was used in the last CL.BUSY seconds or a read is going on.
-- It is read back from its binary copy (85 ms on the Colorsoft).
CL.BUSY = 60
function CL.releaseIfLow()
    if os.time() - last_use < CL.BUSY then return false end
    return letGo("memory low")
end

-- The Calibre-Web library was used: let go IDLE_RELEASE seconds from now.
function CL.touch()
    last_use = os.time()
    local ok, UIManager = pcall(require, "ui/uimanager")
    if not ok then return end
    if release_task then UIManager:unschedule(release_task) end
    release_task = function() release_task = nil; CL.release() end
    UIManager:scheduleIn(CL.IDLE_RELEASE, release_task)
end

-- Forgets the catalogue kept (another server was set).
function CL.forget()
    generation = generation + 1
    downloaded, orbit_read = {}, nil
    pcall(function() os.remove(orbitFile()) end)
    dropChunks()
    os.remove(file())
    os.remove(binFile())
    dropDescriptions(nil)
    catalogue, loaded, built, kept_meta = nil, true, nil, nil
    state.err, state.err_code, state.failed_at = nil, nil, nil
end

-- For tests.
function CL._reset() catalogue, loaded, built, state, kept_meta = nil, false, nil, { syncing = false, count = 0 }, nil; downloaded = {}; desc_cache = {} end

-- ------------------------------------------------------------ the books
local function idOf(e, i) return "cw:" .. tostring(e.uuid or e.id or i) end

-- Whether the entries' dates read as the dates the books were added
-- (Calibre-Web's): newest first, as the list is. Calibre's content server
-- gives the date the book last changed instead, out of that order.
local function datesAreAdded(entries)
    local bad, n = 0, 0
    for i = 2, #entries do
        local a, b = entries[i - 1].updated, entries[i].updated
        if a and b then
            n = n + 1
            if b > a + 60 then bad = bad + 1 end
        end
    end
    return n > 0 and bad <= n * 0.05
end

-- Calibre's tags as genres: "bingo: ..." tags are for Book bingo
-- (aleph_bingo.lua), not genres, as on the device (1.3.18).
local function genresOf(tags)
    local out = {}
    for _i, t in ipairs(tags or {}) do
        if not tostring(t):lower():match("^%s*bingo%s*:") then out[#out + 1] = t end
    end
    return out
end
CL._genresOf = genresOf

-- e: a book as the background process kept it (1.3.25: rating, series
-- and series_index taken from Calibre's lines already; no description).
-- 1.4.103: a book of the catalogue keeps only what is its own (id, its
-- entry, its place in the list, and what this device adds); the rest is read
-- from its entry when asked for (RECORD). 8,292 books took about 9 MB as
-- full records beside their entries' 8.5 MB; lean, about 1.5 MB. A table
-- read once (genres, props) is then kept. Code that copies a book field by
-- field (Home's widgets) asks RECORD.__aleph_fields for the rest.
local function seriesOf(e)
    local all = catalogue and catalogue.series
    return all and e.uuid and all[e.uuid] or nil
end
local function bestOf(t)
    local best = rawget(t, "~best")
    if best == nil then
        best = CW.bestFile(rawget(t, "cw")) or false
        rawset(t, "~best", best)
    end
    return best or nil
end
local FROM_ENTRY = {
    title = function(_t, e) return (e.title and e.title ~= "") and e.title or "?" end,
    authors = function(_t, e) return e.authors or {} end,
    series = function(_t, e)
        if e.series and e.series ~= "" then return e.series end
        local s = seriesOf(e)
        return s and s.name or nil
    end,
    seriesIndex = function(_t, e)
        if e.series_index then return e.series_index end
        local s = seriesOf(e)
        return s and s.index or nil
    end,
    rating = function(_t, e) return e.rating end,
    year = function(_t, e) return e.year end,
    genres = function(t, e) local g = genresOf(e.tags); rawset(t, "genres", g); return g end,
    props = function(t, e) local p = { language = e.language, publisher = e.publisher }; rawset(t, "props", p); return p end,
    format = function(t) local best = bestOf(t); return best and best.ext and best.ext:upper() or nil end,
    size = function(t) local best = bestOf(t); return best and best.size or nil end,
    last_open = function() return 0 end,
    progressPercentage = function() return 0 end,
    readStatus = function() return "unread" end,
    added_real = function() return false end,
}
local RECORD = { __index = function(t, k)
    local f = FROM_ENTRY[k]
    if not f then return nil end
    return f(t, rawget(t, "cw"))
end }
RECORD.__aleph_fields = {}
for k in pairs(FROM_ENTRY) do table.insert(RECORD.__aleph_fields, k) end
table.sort(RECORD.__aleph_fields)
CL.RECORD = RECORD

local function record(e, i, total, real_dates, series, idx) -- luacheck: ignore series
    local b = setmetatable({
        id = idOf(e, i), cw = e,
        -- In the list's order, newest first; the date itself when it is one.
        added = real_dates and e.updated or ((catalogue and catalogue.at or os.time()) - i),
    }, RECORD)
    if real_dates and e.updated then b.added_real = true end
    local m = CW.match(e, idx)
    local path = m and m.path
    if not path then
        path = downloaded[e.uuid or ""] or downloaded["t:" .. (e.title or "")]
        if path and CW.fromBookOrbit(e.uuid) then path = CW.realPath(path) end
    end
    if path then
        b.on_device, b.path, b.update, b.local_ext = true, path, m and m.update or false, m and m.ext or nil
        local lb = idx and idx.by_path[path]
        if lb then
            b.local_book = lb
            b.readStatus, b.progressPercentage = lb.readStatus, lb.progressPercentage
            b.last_open, b.lastReadAt, b.finishedOn = lb.last_open, lb.lastReadAt, lb.finishedOn
            b.highlights, b.md5 = lb.highlights, lb.md5
            if lb.rating then b.rating = lb.rating end
        end
    end
    return b
end

local Lib = setmetatable({}, { __index = Local })
Lib.__index = Lib
-- No collections in Calibre-Web here: the filter is not offered, and one set
-- for the device's books is left out.
function Lib:collections() return {} end
function Lib:collectionTitle() return nil end
-- 1.3.44: where = "device" (on this device), "elsewhere" (not on it) or
-- "update" (on it, with a newer file in Calibre-Web).
CL.WHERE = { device = function(b) return b.on_device and true or false end,
    elsewhere = function(b) return not b.on_device end,
    update = function(b) return (b.on_device and b.update and b.path) and true or false end }
function Lib:query(params)
    local p = {}
    for k, v in pairs(params or {}) do p[k] = v end
    p.collection, p.where = nil, nil
    local out = Local.query(self, p)
    local keep = params and CL.WHERE[params.where]
    if not keep then return out end
    local kept = {}
    for _i, b in ipairs(out) do if keep(b) then kept[#kept + 1] = b end end
    return kept
end
-- How many books each `where` shows.
function Lib:whereCounts()
    local n = { device = 0, elsewhere = 0, update = 0 }
    for _i, b in ipairs(self.books) do
        for k, f in pairs(CL.WHERE) do if f(b) then n[k] = n[k] + 1 end end
    end
    return n
end
-- The books on the device with a newer file in Calibre-Web, in the same format.
function Lib:updatable()
    local out = {}
    for _i, b in ipairs(self.books) do if CL.WHERE.update(b) then out[#out + 1] = b end end
    return out
end

-- The library of the catalogue's books, made again when the catalogue, the
-- device's books or Calibre's record of them change.
function CL.library(browser)
    load()
    if not catalogue then return nil end
    CL.touch()
    local t0 = clockMs()
    local was_built = built
    if CW.bookorbit() then readOrbit() end
    local local_books = browser and browser.local_library and browser.local_library.books or {}
    local idx = CW.localIndex(local_books, function()
        built = nil
        if browser and not browser.closed then browser:updateItems() end
    end)
    -- 1.4.89: the shape of this device's library (which books, where), not
    -- its revision: a star or a status no longer makes all 8,292 books again
    -- (CL.localChanged brings the book's entry up to date in place).
    local loc = browser and browser.local_library
    local rev = loc and (loc.shape or loc.revision) or 0
    local key = table.concat({ tostring(catalogue), tostring(local_books), #local_books, rev, tostring(idx.uuid), tostring(next(downloaded) ~= nil) }, "|")
    if built and built.key == key then return built.lib end
    local entries = catalogue.books
    local real = datesAreAdded(entries)
    local books, by_id = {}, {}
    for i, e in ipairs(entries) do
        local b = record(e, i, #entries, real, catalogue.series, idx)
        if not by_id[b.id] then books[#books + 1] = b; by_id[b.id] = b end
    end
    local lib = setmetatable({ books = books, by_id = by_id, settings = browser and browser.settings, revision = 0, cweb = true }, Lib)
    built = { key = key, lib = lib }
    pcall(function() require("logger").info("Aleph: Calibre-Web: library made from the catalogue in", clockMs() - t0,
        "ms,", #books, "books", was_built and "(made again)" or "") end)
    return lib
end

-- 1.4.89: a book of this device changed state (stars, status, place, or
-- its entry made again as it closed): the library's entries matched to it
-- take it, and the device index points at it. Returns how many.
function CL.localChanged(lb)
    if not (lb and type(lb.path) == "string") then return 0 end
    pcall(function() CW.indexReplace(lb) end)
    if not built then return 0 end
    local n = 0
    for _i, b in ipairs(built.lib.books) do
        local cur = b.local_book
        if cur and (cur == lb or cur.path == lb.path) then
            b.local_book = lb
            b.readStatus, b.progressPercentage = lb.readStatus, lb.progressPercentage
            b.last_open, b.lastReadAt, b.finishedOn = lb.last_open, lb.lastReadAt, lb.finishedOn
            b.highlights, b.md5 = lb.highlights, lb.md5
            b.rating = lb.rating or (b.cw and b.cw.rating) or nil
            n = n + 1
        end
    end
    return n
end

-- 1.3.95: the catalogue's entries (read first if need be), or nil.
function CL.entries()
    load()
    return catalogue and catalogue.books or nil
end

-- A book's description, read from its page's file when its page opens.
function CL.fillDescription(b)
    if not (b and b.cw) or b.desc_done then return end
    b.desc_done = true
    b.props = b.props or {}
    if b.props.description then return end
    local e = b.cw
    load() -- let go meanwhile (1.3.38): its generation names the file
    if catalogue then CL.touch() end
    if not (e.dp and e.uuid and catalogue and catalogue.gen) then return end
    local key = tostring(catalogue.gen) .. "_" .. tostring(e.dp)
    if desc_cache.key ~= key then
        local t = require("aleph_file").read(descFile(catalogue.gen, e.dp))
        desc_cache = { key = key, t = type(t) == "table" and t or {} }
    end
    b.props.description = desc_cache.t[e.uuid]
end

function CL.book(id, browser)
    if not built and browser then CL.library(browser) end
    return built and built.lib.by_id[id] or nil
end

-- ------------------------------------------------------------ reading it
-- The newest-first list among the catalogue's first page: Calibre-Web's
-- /opds/new, Calibre's "By newest", else the alphabetical list.
local function newestOf(feed)
    local by = {}
    for _i, e in ipairs(feed.entries or {}) do
        if e.nav then
            local href, title = e.nav:gsub("[?#].*$", ""), (e.title or ""):lower()
            -- 1.3.941: BookOrbit's "Recent Books" and "All Books".
            if href:match("/api/v1/opds/recent/?$") then by.recent = e.nav
            elseif href:match("/api/v1/opds/catalog/?$") then by.catalog = e.nav
            elseif href:match("/api/v1/opds/series/?$") then by.orbit_series = true
            elseif href:match("/new/?$") or title:find("newest", 1, true) or title:find("recently added", 1, true) then by.new = by.new or e.nav
            elseif href:match("/books/?$") or title:find("alphabetical", 1, true) or title:find("by title", 1, true) then by.all = by.all or e.nav
            elseif href:match("/series/?$") or title == "series" or title:find("by series", 1, true) then by.series = by.series or e.nav end
        end
    end
    -- BookOrbit: the whole catalogue is read (each book says its series, so no
    -- series lists), and "Recent Books" says whether something is new.
    if by.catalog then return by.catalog, nil, by.recent end
    return by.new or by.all, by.series, nil, by.new ~= nil
end
CL._newestOf = newestOf

local function signature(books)
    local h = 5381
    for _i, e in ipairs(books) do
        local s = tostring(e.uuid or e.id or e.title)
        for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
    end
    return #books .. ":" .. h
end
CL._signature = signature

-- A book kept small: its description out (into `descs`, by uuid), the
-- rating and series from Calibre's lines before it kept.
local function slim(e, page, descs)
    local split = CW.splitSummary(e.summary)
    e.summary, e.content = nil, nil
    if split.rating then e.rating = split.rating end
    if not (e.series and e.series ~= "") and split.series then e.series = split.series end
    if split.series_index then e.series_index = split.series_index end
    if split.block then e.block = true end
    local d = split.description
    if d and e.uuid then
        if #d > 6000 then d = d:sub(1, 6000) end
        descs[e.uuid] = d
        e.dp = page
    end
    return e
end
CL._slim = slim

-- What the first page shows: when it is the same as last time, nothing was
-- added or changed (the newest-first list puts those at the top).
local function firstOf(entries)
    local parts = {}
    for _i, e in ipairs(entries) do
        if not e.nav then parts[#parts + 1] = tostring(e.uuid or e.id or e.title) .. "@" .. tostring(e.updated) end
    end
    return #parts .. ":" .. table.concat(parts, ",")
end
CL._firstOf = firstOf

-- In the background process: every book of the list at `url`, page after
-- page. on_page(n) after each. o.page(n, descs) with each page's
-- descriptions; o.stop() true stops it (low memory): the books so far,
-- and true for "not all".
local function readAll(get, url, on_page, o)
    o = o or {}
    local books, seen = {}, {}
    local pages = 0
    local cut = false
    if o.resume then
        books, pages, url = o.resume.books, o.resume.pages, o.resume.url
        books.first = o.resume.first
    end
    while url and not seen[url] and pages < CL.MAX_PAGES do
        if pages > 0 and o.stop and o.stop() then cut = true; break end
        seen[url] = true
        pages = pages + 1
        local feed, code, err = get(url)
        if not feed then
            if pages == 1 then return nil, code, err end
            cut = true
            break
        end
        if pages == 1 then books.first = firstOf(feed.entries) end
        local descs = {}
        local mine = {}
        for _i, e in ipairs(feed.entries) do
            if not e.nav then local b = slim(e, pages, descs); books[#books + 1] = b; mine[#mine + 1] = b end
        end
        if o.page and next(descs) then o.page(pages, descs) end
        url = feed.next
        if o.chunk then o.chunk(pages, mine, url, books.first) end
        feed, descs = nil, nil
        collectgarbage()
        if on_page then on_page(#books) end
    end
    -- 1.3.931: stopped by the page limit, or a next page already read: not all
    -- of it either, and going on from there would find nothing more.
    local final = false
    if url and not cut then cut, final = true, true end
    return books, nil, nil, cut, final
end
CL._readAll = readAll

-- 1.3.954: the same key for a book of the server's list and one saved (whose
-- id may be kept packed).
local function keyOf(e, urls)
    if e.uuid then return e.uuid end
    local id = e.id
    if not id and e["~id"] and urls and urls.id then id = urls.id[1] .. e["~id"] .. urls.id[2] end
    return tostring(id or e.title)
end

-- 1.3.954, in the background process: the books at the top of the newest-first
-- list at `url`, page after page until the saved ones (`cat`) are reached, put
-- together with those. o.page1: the first page, already read. o.orbit: the
-- list is BookOrbit's Recent Books (the saved list is its whole catalogue).
-- Returns { books, added, changed, removed, descs, dp }, or nil and why all of
-- it has to be read again, or nil, nil, code, err (the server did not answer).
local function readNew(get, url, cat, o)
    local old, urls = cat.books, cat.urls
    local at, dp = {}, 0
    for i, e in ipairs(old) do
        local k = keyOf(e, urls)
        if not at[k] then at[k] = i end
        if e.dp and e.dp > dp then dp = e.dp end
    end
    dp = dp + 1 -- the new descriptions' file, beside those of the full read
    local head, seen, descs, fresh, newer = {}, {}, {}, {}, {}
    local added, changed, run, last = 0, 0, 0, 0
    local asked, visited, ended = 0, {}, false
    local u, feed = url, o.page1
    while true do
        if asked >= CL.MAX_NEW_PAGES then return nil, "too many new or changed books to add one by one" end
        asked, visited[u] = asked + 1, true
        if not feed then
            local code, err
            feed, code, err = get(u)
            if not feed then return nil, nil, code or "network", err end
        end
        for _i, e in ipairs(feed.entries) do
            local k = not e.nav and keyOf(e)
            if k and not seen[k] then
                seen[k] = true
                local i = at[k]
                if i and old[i].updated == e.updated then
                    head[#head + 1] = old[i]
                    run, last = run + 1, i
                else
                    local b = slim(e, dp, descs)
                    head[#head + 1] = b
                    run = 0
                    if i then changed = changed + 1; fresh[k] = b else added = added + 1; newer[#newer + 1] = b end
                end
            end
        end
        u, feed = feed.next, nil
        if not u or visited[u] then ended = true; break end
        if run >= CL.KNOWN_RUN then break end
    end
    local books, removed = {}, 0
    if o.orbit then
        -- Recent Books is not the catalogue's order, and may stop short.
        if run == 0 then return nil, "none of the saved books among the recently added ones" end
        for _i, b in ipairs(newer) do books[#books + 1] = b end
        for _i, e in ipairs(old) do books[#books + 1] = fresh[keyOf(e, urls)] or e end
    else
        if #head == 0 then return nil, "the newest books' list came back empty" end
        books = head
        for i, e in ipairs(old) do
            if not seen[keyOf(e, urls)] then
                -- Past the last saved book reached: as it was. Before it, or
                -- when the whole list was read: gone from the server.
                if not ended and i > last then books[#books + 1] = e else removed = removed + 1 end
            end
        end
        if not ended and last == 0 then return nil, "none of the saved books among the newest" end
        if removed > CL.MAX_GONE then return nil, "many books gone from the server" end
    end
    return { books = books, added = added, changed = changed, removed = removed, descs = descs, dp = dp }
end
CL._readNew = readNew

-- The catalogue as saved, read afresh (the background process's own copy).
local function readSaved()
    local lfs_ok, lfs = pcall(require, "libs/libkoreader-lfs")
    local function mtime(p) return lfs_ok and lfs.attributes(p, "modification") or nil end
    local lua_m, bin_m = mtime(file()), mtime(binFile())
    local got = bin_m and lua_m and bin_m >= lua_m and readBin(binFile()) or nil
    got = got or require("aleph_file").read(file())
    if type(got) == "table" and type(got.catalogue) == "table" then got = got.catalogue end
    if type(got) == "table" and got.v == CL.FORMAT and type(got.books) == "table" then return got end
end

-- In the background process: uuid -> { name, index } from the server's
-- series lists (a list of letters first, on newer Calibre-Web).
local function readSeries(get, url)
    local out, asked, seen = {}, 0, {}
    local function walk(u, depth, name)
        if not u or seen[u] or asked >= CL.MAX_SERIES or depth > 3 then return end
        seen[u] = true
        local n = 0
        while u and asked < CL.MAX_SERIES do
            asked = asked + 1
            local feed = get(u)
            if not feed then return end
            local navs = {}
            for _i, e in ipairs(feed.entries) do
                if e.nav then navs[#navs + 1] = e
                elseif name and e.uuid and not out[e.uuid] then
                    n = n + 1
                    out[e.uuid] = { name = name, index = n }
                end
            end
            -- Letters: "All" alone when the server has it.
            local all
            for _i, e in ipairs(navs) do
                if e.nav:match("/letter/00/?$") or (e.title or ""):lower() == "all" then all = e end
            end
            for _i, e in ipairs(all and { all } or navs) do
                local is_letter = e.nav:match("/letter/") ~= nil
                walk(e.nav, depth + 1, (not is_letter) and e.title or nil)
            end
            u = feed.next
            if u and seen[u] then break end
            if u then seen[u] = true end
        end
    end
    walk(url, 0, nil)
    return out
end
CL._readSeries = readSeries

local function wantsSeries(books)
    local with = 0
    for _i, e in ipairs(books) do
        if (e.series and e.series ~= "") or e.block then with = with + 1 end
    end
    return with < #books * 0.5
end
CL._wantsSeries = wantsSeries

-- 1.4.100: the wait after `fails` failed reads in a row.
function CL.retryAfter(fails)
    local n = math.max(1, tonumber(fails) or 1)
    return math.min(CL.RETRY_MAX, CL.RETRY_AFTER * 2 ^ (n - 1))
end
-- For tests.
function CL._state() return state end

-- Reads the catalogue again in the background. done(ok) on the main side.
function CL.sync(force, done, progress)
    local c = metaOf()
    if state.syncing then return false end
    state.busy = nil
    if not CW.configured() then return false end
    if not CW.online() then return false end
    -- 1.3.97: a read Aleph starts by itself waits for a battery above the sync limit.
    if not force and not require("aleph_sync_options").batteryOk() then return false end
    if not force and (state.checked_at or (c and c.at)) and os.time() - (state.checked_at or c.at) < CL.SYNC_EVERY then return false end
    -- A read compares with the catalogue kept: read it first, after the
    -- library has been drawn (1.3.41), then this read.
    if not loaded then
        CL.loadSoon(function() CL.sync(force, done, progress) end)
        return true
    end
    -- After a failure, not again on its own for a while (each redraw asks).
    if not force and state.failed_at and os.time() - state.failed_at < (state.retry_after or CL.RETRY_AFTER) then return false end
    local Job = require("aleph_job")
    if not Job.available() then state.err = "network"; return false end
    local Mem = require("aleph_mem")
    -- 1.3.32: more on a small device (a Paperwhite: killed at 147 MB free).
    if Mem.low(Mem.need and Mem.need(CL.START_KB, CL.START_SMALL_KB) or CL.START_KB) then
        state.err, state.err_code, state.failed_at = "memory", nil, os.time()
        pcall(function() require("logger").info("Aleph: Calibre-Web: catalogue put off, memory low:", Mem.describe()) end)
        return false
    end
    local File = require("aleph_file")
    local out, prog = file() .. ".result", progressFile()
    local nextFile = file() .. ".new"
    os.remove(out); os.remove(prog); os.remove(nextFile); os.remove(nextFile .. ".bin")
    local root = CW.rootURL()
    local hdrs = CW._headers()
    local old = catalogue
    local started = os.time()
    -- Only the new books, when the catalogue is whole, read in full within
    -- the week and not asked for. Else all of it, and why is logged.
    local why = (force and "asked for (Check Calibre-Web now)")
        or (not old and "no saved list yet")
        or (old.partial and "the saved list is not complete")
        or (not (old.first and old.full_at and old.gen) and "the saved list is from an older version")
        or (os.time() - old.full_at >= CL.FULL_EVERY and "the last full read is a week old")
        or nil
    local quick = not why
    local function say(...)
        pcall(function(...) require("logger").info("Aleph: Calibre-Web:", ...) end, ...)
    end
    if why then say("full read:", why) end
    local gen = tostring(started)
    local asked_for = generation
    state.syncing, state.count, state.err, state.err_code = true, 0, nil, nil
    local pid, why_not = Job.start(function()
        -- 1.3.90: a page that does not answer ("wantread": the read waited too long, on
        -- the Paperwhite's Wi-Fi, crash.log 630ae5b3: the whole read was lost, or cut
        -- at 60 books) is asked for again, up to three times, with longer waits each time.
        local function get(url)
            local code, err, final, holder
            for attempt = 1, 3 do
                holder = {}
                code, err, final = CW._request(url, CW._tableSink(holder), hdrs, 15 * attempt, 60 * attempt)
                if code == 200 then break end
                pcall(function() require("logger").info("Aleph: Calibre-Web: a page did not answer (try", attempt, "of 3):", tostring(code), tostring(err)) end)
                if type(code) == "number" and code >= 400 and code < 500 then break end
                if require("aleph_https").isCertificateError(code) then break end
                if attempt < 3 then pcall(function() require("socket").sleep(2 * attempt) end) end
            end
            if code ~= 200 then return nil, code, err end
            local text = table.concat(holder.body or {})
            if not CW.isFeed(text) then return nil, "invalid", "not a list of books" end
            return CW.parse(text, final or url)
        end
        local first, code, err = get(root)
        if not first then File.write(out, { code = code, err = err }); return end
        local newest, series_url, recent, by_new = newestOf(first)
        first = nil
        -- 1.3.941: BookOrbit: its newest books, and how many there are in all.
        local probe, recent1
        if recent then
            recent1 = get(recent)
            local all = recent1 and get(newest)
            if all then probe = firstOf(recent1.entries) .. "#" .. tostring(all.total) end
        end
        if quick then
            -- 1.3.954: something new: only that is fetched.
            local url = recent or newest or root
            local page1, c1, e1 = recent1, nil, nil
            if not recent then page1, c1, e1 = get(url)
            elseif not probe then page1, c1 = nil, "network" end
            if not page1 then File.write(out, { code = c1, err = e1 }); return end
            local first_sig = firstOf(page1.entries)
            if recent then
                if probe == old.probe then File.write(out, { same = true }); return end
            elseif first_sig == old.first then File.write(out, { same = true }); return end
            local reason
            if not (recent or by_new) then reason = "this server has no list of newest books"
            else
                local saved = readSaved()
                if not saved or saved.gen ~= old.gen then reason = "the saved list could not be read"
                else
                    say("the newest books changed: fetching only those")
                    local got, whynot, c2, e2 = readNew(get, url, saved, { page1 = page1, orbit = recent and true or false })
                    if not got and not whynot then File.write(out, { code = c2, err = e2 }); return end
                    reason = whynot
                    if got then
                        if next(got.descs) then File.write(descFile(saved.gen, got.dp), got.descs) end
                        -- Read in full when it was: gen, full_at, series and sig stay.
                        saved.books, saved.at, saved.probe = got.books, os.time(), probe
                        if not recent then saved.first = first_sig end
                        local whole = { catalogue = saved }
                        pcall(CL._pack, saved)
                        local ok = File.write(nextFile, whole)
                        if ok then CL._writeBin(nextFile .. ".bin", whole) end
                        File.write(out, ok and { ready = true, n = #got.books, added = got.added,
                            changed = got.changed, removed = got.removed } or { code = "write" })
                        return
                    end
                end
            end
            say("full read:", reason)
        end
        local start_url = newest or root
        local resume = loadResume(start_url)
        -- 1.3.939: books added or removed since move the later pages along, so
        -- an earlier read goes on only while the first page is as it was.
        if resume and resume.first then
            local page1, c1, e1 = get(start_url)
            -- (1.3.940: no answer is no proof; what was read is kept for later)
            if not page1 then File.write(out, { code = c1, err = e1 }); return end
            if firstOf(page1.entries) ~= resume.first then resume = nil end
        end
        local rgen = resume and resume.gen or gen
        if resume then
            pcall(function() require("logger").info("Aleph: Calibre-Web: goes on from page", resume.pages + 1, "(", #resume.books, "books already read )") end)
            File.write(prog, { n = #resume.books })
        else
            dropChunks()
        end
        local books, c2, e2, cut, final = readAll(get, start_url, function(n) File.write(prog, { n = n }) end, {
            page = function(n, descs) File.write(descFile(rgen, n), descs) end,
            chunk = function(n, mine, next_url, first_sig)
                File.write(chunkFile(rgen, n), mine)
                File.write(resumeFile(), { gen = rgen, root = start_url, url = next_url, pages = n, at = os.time(), first = first_sig })
            end,
            stop = function() return Mem.low(CL.MIN_FREE_KB) end,
            resume = resume,
        })
        if not books then File.write(out, { code = c2, err = e2 }); return end
        local first_sig = books.first
        books.first = nil
        local sig = signature(books)
        local series, series_at = nil, nil
        if old and old.series and old.sig == sig and old.series_at and os.time() - old.series_at < CL.SERIES_EVERY then
            series, series_at = old.series, old.series_at
        elseif series_url and not cut and wantsSeries(books) and not Mem.low(CL.MIN_FREE_KB) then
            series, series_at = readSeries(get, series_url), os.time()
        end
        -- The catalogue in a file of its own, a small note in `out`: the
        -- main side lets go of the old one before reading the new.
        local whole = { catalogue = { v = CL.FORMAT, gen = rgen, at = os.time(), full_at = os.time(), first = first_sig, probe = probe,
            partial = cut or nil, books = books, sig = sig, series = series, series_at = series_at } }
        pcall(CL._pack, whole.catalogue)
        local ok = File.write(nextFile, whole)
        -- 1.3.40: its binary copy too, so the main side reads it fast.
        if ok then CL._writeBin(nextFile .. ".bin", whole) end
        -- Whole: nothing left to go on from. Cut short: kept, to go on from there.
        if ok and (final or not cut) then dropChunks() end
        File.write(out, ok and { ready = true, n = #books } or { code = "write" })
    end, { name = "calibre-web catalogue", heavy = true })
    if not pid and why_not == "busy" then
        -- Covers are being made: the catalogue is read once they are done
        -- (tried again in 20 s), with nothing said meanwhile.
        state.syncing = false
        state.failed_at, state.retry_after = os.time(), 20
        -- 1.3.936: said as such (it said the server could not be reached).
        state.busy = true
        return false
    end
    if not pid then state.syncing = false; state.err = "network"; return false end
    Job.watch(pid, { every = 1, timeout = CL.TIMEOUT,
        on_tick = function()
            local p = File.read(prog)
            if type(p) == "table" and p.n and p.n ~= state.count then
                state.count = p.n
                if progress then pcall(progress) end
            end
        end,
        on_done = function(late)
            state.syncing = false
            os.remove(prog)
            if asked_for ~= generation then
                os.remove(out); os.remove(nextFile); os.remove(nextFile .. ".bin")
                dropChunks()
                if done then done(false) end
                return
            end
            local got = not late and File.read(out) or nil
            if type(got) == "table" and got.same then
                os.remove(out)
                state.checked_at, state.err, state.failed_at, state.retry_after = os.time(), nil, nil, nil
                state.fails = nil
                pcall(function() require("logger").info("Aleph: Calibre-Web: nothing new") end)
                if done then done(true) end
            elseif type(got) == "table" and got.ready then
                os.remove(out)
                -- 1.3.931: renamed over the old one, which stays if that fails.
                local placed = os.rename(nextFile, file())
                -- 1.3.940: and that is a failure, not a finished read.
                if not placed then
                    os.remove(nextFile); os.remove(nextFile .. ".bin")
                    dropDescriptions(old and old.gen)
                    state.err, state.err_code, state.failed_at, state.retry_after = "write", nil, os.time(), nil
                    pcall(function() require("logger").warn("Aleph: Calibre-Web: the new catalogue could not be saved") end)
                    if done then done(false) end
                    return
                end
                catalogue, built, desc_cache = nil, nil, {}
                collectgarbage()
                os.remove(binFile())
                -- Its binary copy, newer than the Lua file it goes with.
                if os.rename(nextFile .. ".bin", binFile()) then
                    pcall(function() require("libs/libkoreader-lfs").touch(binFile()) end)
                end
                loaded = false
                load()
                if not catalogue then
                    state.fails = (state.fails or 0) + 1
                    state.err, state.failed_at, state.retry_after = "network", os.time(), CL.retryAfter(state.fails)
                    if done then done(false) end
                    return
                end
                dropDescriptions(catalogue.gen)
                state.checked_at, state.err, state.failed_at, state.retry_after = nil, nil, nil, nil
                state.fails = nil
                if got.added then
                    say("added to the saved list:", got.added, "new,", got.changed, "changed,", got.removed, "gone;",
                        #catalogue.books, "books, in", os.time() - started, "s")
                else
                    pcall(function() require("logger").info("Aleph: Calibre-Web: catalogue read,", #catalogue.books, "books in", os.time() - started, "s",
                        catalogue.partial and "(not all of it: memory low, or a page did not answer)" or "", require("aleph_mem").describe(), "left") end)
                end
                if done then done(true) end
            else
                dropDescriptions(old and old.gen)
                os.remove(out); os.remove(nextFile); os.remove(nextFile .. ".bin")
                local code = type(got) == "table" and got.code or nil
                state.err, state.err_code = late and "network" or CW._why(code), code
                -- 1.4.100: each failure in a row doubles the wait before Aleph
                -- tries again by itself (a tap on Sync still reads at once).
                state.fails = (state.fails or 0) + 1
                state.failed_at, state.retry_after = os.time(), CL.retryAfter(state.fails)
                -- 1.3.32: no answer at all (not too long, no error written):
                -- the system stopped the process, nearly always for memory.
                -- Said so, and not tried again on its own for half an hour.
                local killed = not late and got == nil
                if killed then state.err, state.err_code, state.retry_after = "killed", nil, CL.KILLED_RETRY; state.fails = state.fails - 1 end
                pcall(function() require("logger").warn("Aleph: Calibre-Web: catalogue not read:",
                    killed and ("the background process was stopped (memory, most likely); " .. require("aleph_mem").describe() .. " left")
                    or (tostring(code) .. " " .. tostring(got and got.err or (late and "too long" or "")))) end)
                if done then done(false) end
            end
        end })
    return true
end

-- ----------------------------------------------------------- downloading
-- The book's file to the device: a new one into the download folder, or
-- (mode "update") over the one there. done(ok).
-- 1.3.35 (diagnostic): what the Calibre-Web library holds in memory.
function CL.memStats()
    local descs = 0
    for _k in pairs(desc_cache or {}) do descs = descs + 1 end
    return { books = catalogue and catalogue.books and #catalogue.books or 0, built = built ~= nil, descs = descs }
end

local downloads_this_run = 0

CL.SCAN_AFTER_DOWNLOADS = 15
local scan_task
local scan_deferred = 0
-- One library scan once downloads stop (each download moves it later).
function CL.scanSoon(browser, after)
    local ok, UIManager = pcall(require, "ui/uimanager")
    if not ok then return end
    if scan_task then UIManager:unschedule(scan_task) end
    scan_task = function()
        scan_task = nil
        -- 1.3.59: not while updates or downloads go on, nor while memory is
        -- short: the scan and the library made again from the catalogue,
        -- together with a download's process, took the Paperwhite's last
        -- memory (killed, 24 Nov 19:05, right after a scan in the middle of
        -- Update all). Looked at again a little later.
        local running = (browser and browser.cweb_bulk) or CW.busy()
        local Mem = require("aleph_mem")
        local short = Mem.low(Mem.need(150 * 1024, 200 * 1024))
        if (running or short) and (browser and not browser.closed) then
            scan_deferred = scan_deferred + 1
            if scan_deferred <= 120 then
                if scan_deferred == 1 then
                    pcall(function() require("logger").info("Aleph: library scan put off:", running and "downloads going on" or "memory short", "-", Mem.describe(), "left") end)
                end
                CL.scanSoon(browser, 10)
                return
            end
        end
        scan_deferred = 0
        CW.forgetIndex()
        built = nil
        if browser and not browser.closed and browser.startScan then pcall(browser.startScan, browser) end
    end
    UIManager:scheduleIn(after or CL.SCAN_AFTER_DOWNLOADS, scan_task)
end

-- 1.3.65: a book with this title by this author already on the device (any
-- file, whatever it is called), or nil. A second copy was made when the
-- catalogue entry was not matched to the book on the device (Calibre's device
-- file is too big to read, so matching is by title and author only), 24 Nov.
-- 1.3.939: the device's books by title, made once (every download read and
-- normalised the whole library).
local have_index -- { books, revision, n, by = { title = { book, ... } } }
local function byTitle(lib)
    local books = lib and lib.books or {}
    local at = have_index
    if at and at.books == books and at.revision == lib.revision and at.n == #books then return at.by end
    local by = {}
    for _i, x in ipairs(books) do
        local k = CW.norm(x.title)
        by[k] = by[k] or {}
        table.insert(by[k], x)
    end
    have_index = { books = books, revision = lib and lib.revision, n = #books, by = by }
    return by
end

function CL.haveOnDevice(browser, b)
    local lib = browser and browser.local_library
    local tk = CW.norm(b.cw and b.cw.title or b.title)
    if tk == "" then return nil end
    local ak = CW.authorKey(b.cw and b.cw.authors and b.cw.authors[1] or (b.authors and b.authors[1]) or "")
    for _i, lb in ipairs(byTitle(lib)[tk] or {}) do
        -- 1.3.968: any of the file's authors (a translator may be listed first)
        local key_ok = ak == ""
        for _n, name in ipairs(CW.authorList(lb.authors, 6)) do
            if CW.authorKey(name) == ak then key_ok = true end
        end
        if lb.path and lb ~= b and CW.norm(lb.title) == tk
            and require("aleph_bookcheck").sameVolume(lb.title, b.cw and b.cw.title or b.title)
            and (ak == "" or (key_ok
                -- 1.3.940: and the whole name, not only that word of it
                and require("aleph_bookcheck").sameAuthor(lb.authors, b.cw and b.cw.authors or b.authors))) then
            local attr = require("libs/libkoreader-lfs").attributes(lb.path, "mode")
            if attr == "file" then return lb.path end
        end
    end
end

function CL.download(browser, b, fmt, mode, done)
    local target
    if mode == "update" then
        -- 1.3.83: an update only replaces a file that is there; it never makes a new one.
        target = CW.realPath(b.path)
        if not target then return done(false, "folder") end
        -- 1.3.94: a file is only replaced by the same book. If the book on the
        -- device and the catalogue's entry differ in title AND author, the
        -- match is wrong and nothing is touched. Every replacement is logged
        -- (file, device's title, catalogue's title) so a log shows exactly what
        -- was replaced by what.
        local lb = b.local_book
        local ltitle = lb and lb.title or nil
        local ctitle = b.cw and b.cw.title or b.title
        local lauthor = lb and lb.authors and lb.authors[1] or nil
        local cauthor = b.cw and b.cw.authors and b.cw.authors[1] or nil
        -- 1.3.926: the same Calibre identifier, or title AND author; the same
        -- author alone is not enough.
        local same = false
        pcall(function()
            local uuid = require("aleph_cloud_sync").parseOpfIds(require("aleph_pages").epubOpf(target))
            local want = tostring(b.cw and b.cw.uuid or ""):lower():gsub("^urn:uuid:", "")
            same = uuid ~= nil and want ~= "" and uuid == want
        end)
        if not same and ltitle then
            -- (1.3.939: an author listed on one side only is not enough)
            -- 1.3.970: all the creators of both sides, and the same people (the first
            -- creator alone may be the translator on one side and the author on the other)
            local dev = lb and lb.authors
            local cat = b.cw and b.cw.authors
            same = (lauthor == nil or lauthor == "") == (cauthor == nil or cauthor == "")
                and require("aleph_bookcheck").sameBookStrict(ltitle, dev, ctitle, cat)
        end
        if not same then
            pcall(function() require("logger").warn("Aleph: Calibre-Web: update refused, not the same book:", target, "- device:", ltitle, "/", lauthor, "- catalogue:", ctitle, "/", cauthor) end)
            return done(false, "different")
        end
        pcall(function() require("logger").info("Aleph: Calibre-Web: updating", target, "- device:", ltitle, "- catalogue:", ctitle, "-", b.cw and b.cw.uuid) end)
    else
        local folder = CW.folder(browser)
        if not folder then return done(false, "folder") end
        target = folder .. "/" .. CW.fileName(b.cw, fmt.ext)
        local there
        target, there = CW.freeTarget(target, { title = b.cw and b.cw.title or b.title,
            author = CW.creators(b.cw and b.cw.authors, b.authors), uuid = b.cw and b.cw.uuid,
            size = fmt.size })
        if not target then return done(false, "taken") end
        local have = there and target or CL.haveOnDevice(browser, b)
        if have then
            b.on_device, b.path, b.update = true, have, false
            pcall(function() require("logger").info("Aleph: Calibre-Web: not downloaded again, already on the device:", have) end)
            -- 1.3.934 (diagnostic): such a book was not marked as on the
            -- device; what the catalogue, the file and the library each say.
            pcall(function()
                local Pages = require("aleph_pages")
                local p = Pages.propsFromOpf(Pages.epubOpf(have)) or {}
                local lb
                for _i, x in ipairs(browser.local_library and browser.local_library.books or {}) do
                    if x.path == have then lb = x; break end
                end
                require("logger").info("Aleph: Calibre-Web: it was not marked - catalogue:", b.cw and b.cw.title or b.title,
                    "/", b.cw and b.cw.authors and b.cw.authors[1], "- file:", p.title, "/", p.authors,
                    "- library:", lb and lb.title or "not listed", "/", lb and lb.authors and lb.authors[1])
            end)
            CL.scanSoon(browser)
            return done(true, "already")
        end
    end
    local asked_for = generation
    return CW.download(fmt, target, function(ok, why, code)
        -- 1.3.940: the server or account changed meanwhile: nothing noted for it.
        if ok and asked_for ~= generation then
            CL.scanSoon(browser)
        elseif ok then
            if CW.fromBookOrbit(b.cw.uuid) then readOrbit() end
            downloaded[b.cw.uuid or ("t:" .. (b.cw.title or ""))] = target
            if CW.fromBookOrbit(b.cw.uuid) then keepOrbit() end
            -- 1.3.38: the entry shown is marked on the device in place; the
            -- library scan (and the device-file index, and the Calibre-Web
            -- library built again from the catalogue) waits until downloads
            -- stop: one scan SCAN_AFTER_DOWNLOADS seconds after the last
            -- (it was a full scan after every download: 42 in a row, 23 Nov).
            b.on_device, b.path = true, target
            if mode ~= "update" then b.update = false end
            CL.scanSoon(browser)
            -- 1.3.35 (diagnostic): a memory line per download, a few seconds
            -- after it (the library scan comes once downloads stop, 1.3.38).
            downloads_this_run = downloads_this_run + 1
            local n = downloads_this_run
            pcall(function()
                require("ui/uimanager"):scheduleIn(5, function()
                    pcall(require("aleph_mem").diagnose, "after download " .. n)
                end)
            end)
        end
        done(ok, why, code)
    end, { title = b.cw and b.cw.title or b.title, author = CW.creators(b.cw and b.cw.authors, b.authors),
        uuid = b.cw and b.cw.uuid, update = mode == "update" })
end

return CL
