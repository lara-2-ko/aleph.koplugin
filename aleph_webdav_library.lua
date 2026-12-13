-- Aleph modification, 2026-12-12 (1.4.85): a WebDAV folder as a library.
--[[--
The books in a folder of a WebDAV server (Nextcloud, Koofr, a NAS…) as a
source of the Library, beside this device's, Calibre-Web's and the Kindle's.
Set in Settings > WebDAV library (address, user name, password and the
books' folder; aleph_webdav_connect.lua's form). Uses aleph_webdav.lua.

The folder and its subfolders are read in a background process (at most
WL.MAX_FOLDERS folders, WL.MAX_DEPTH deep, WL.MAX_BOOKS books) and the list
kept in the cache, so the Library opens at once next time; it is read again
when it is older than WL.FRESH seconds, or on Refresh.

A book's title and author: from Calibre's own folder layout when the folder
is a Calibre library (Author/Title (id)/file), else the file's name. Its
cover: the picture beside it (cover.jpg in a Calibre library, or a picture
with the book's name), fetched a few at a time for the books on screen.

A tap: a book already downloaded opens; another is downloaded (into
Calibre-Web's download folder, the file checked as Calibre-Web's are) and
opened. Hold: select, then Download (n).

    WL.config(settings)        the server entry, or nil when not set
    WL.offered(settings)       set
    WL.library(browser)        a library like aleph_local's, or nil while the
                               first list is being read (the browser is told)
    WL.book(id)                a book by its id ("wd:<md5 of path>")
    WL.refresh(browser)        read the folder again now
    WL.state()                 { busy, err, at, count, folders }
    WL.prepareCover(browser, book, prefetch)
    WL.open(browser, b)        open, or download and open
    WL.downloadMany(browser, books)

A book: aleph_local's fields (title, authors, added, last_open,
progressPercentage, readStatus, format, size, genres, props) plus
webdav = { path, size, cover }, and on_device / path once downloaded.
]]

local Local = require("aleph_local")
local _ = require("aleph_gettext")
local T = require("ffi/util").template

local WL = {}

WL.MAX_FOLDERS = 600
WL.MAX_DEPTH = 6
WL.MAX_BOOKS = 20000
WL.FRESH = 30 * 60
WL.COVERS_PER_JOB = 8
-- 1.4.86: what a server may make Aleph keep. A cover is read
-- up to COVER_MAX bytes; the covers kept are trimmed, oldest first, to
-- COVERS_KEEP files and COVERS_KEEP_BYTES; a book is read up to its listed
-- size (plus a little) or BOOK_MAX, and only with room for it and SPARE left.
WL.COVER_MAX = 5 * 1024 * 1024
WL.COVERS_KEEP = 400
WL.COVERS_KEEP_BYTES = 80 * 1024 * 1024
WL.BOOK_MAX = 500 * 1024 * 1024
WL.SPARE = 20 * 1024 * 1024
WL.EXT = { epub = "EPUB", pdf = "PDF", mobi = "MOBI", azw3 = "AZW3", azw = "AZW", fb2 = "FB2", cbz = "CBZ",
    cbr = "CBR", djvu = "DJVU", txt = "TXT", rtf = "RTF", docx = "DOCX", html = "HTML", htm = "HTML", kepub = "EPUB", xps = "XPS", chm = "CHM" }
WL.COVER_NAMES = { "cover.jpg", "cover.jpeg", "cover.png", "folder.jpg" }

local built, state = nil, {}
local reading = false
local covers_busy = false
local covers_tried = {}

local function lfs() return require("libs/libkoreader-lfs") end
local function md5(s) return require("ffi/sha2").md5(s) end
local function log(...)
    local args, n = { ... }, select("#", ...)
    local up = table.unpack or unpack
    pcall(function() require("logger").info("Aleph: WebDAV library:", up(args, 1, n)) end)
end

local function cacheDir(sub)
    local dir = require("datastorage"):getDataDir() .. "/cache/aleph/webdav_lib" .. (sub and ("/" .. sub) or "")
    pcall(function() require("util").makePath(dir) end)
    return dir
end

-- ------------------------------------------------------------ settings
function WL.config(settings)
    settings = settings or require("aleph_prefs").get()
    local s = type(settings) == "table" and settings.webdav_library
    if type(s) ~= "table" or type(s.address) ~= "string" or not s.address:match("^[Hh][Tt][Tt][Pp][Ss]?://[^/]") then return nil end
    -- 1.4.87: a plain http:// one only once the reader agreed (plain_ok).
    if s.address:match("^[Hh][Tt][Tt][Pp]://") and s.plain_ok ~= true then return nil end
    return { type = "webdav", name = s.name, address = s.address, username = s.username, password = s.password,
        url = type(s.url) == "string" and s.url or "", no_verify = s.no_verify == true or nil, plain_ok = s.plain_ok }
end
function WL.offered(settings) return WL.config(settings) ~= nil end
function WL.describe(settings)
    local s = WL.config(settings)
    if not s then return nil end
    local host = s.address:match("^%a+://([^/]+)") or s.address
    return host .. (s.url ~= "" and s.url or "/")
end
-- Which server and folder the list in the cache is for.
local function sourceKey(s) return md5(tostring(s.address) .. "|" .. tostring(s.url) .. "|" .. tostring(s.username)) end

-- ------------------------------------------------------------ reading the folder
local function trim(p) return (tostring(p or ""):gsub("^/+", ""):gsub("/+$", "")) end
local function extOf(name)
    local e = tostring(name):match("%.([%w]+)$")
    return e and e:lower() or nil
end

-- A book's title and authors from where it is: Calibre's layout
-- (<root>/Author/Title (12)/Title - Author.epub), else the file's name.
function WL.describeFile(rel)
    local parts = {}
    for seg in trim(rel):gmatch("[^/]+") do parts[#parts + 1] = seg end
    local file = parts[#parts] or ""
    local base = file:gsub("%.[%w]+$", "")
    local book_dir, author_dir = parts[#parts - 1], parts[#parts - 2]
    local ctitle = book_dir and book_dir:match("^(.-) %(%d+%)$")
    if ctitle and author_dir then
        local authors = {}
        for a in author_dir:gmatch("[^&]+") do
            a = a:gsub("^%s+", ""):gsub("%s+$", "")
            if a ~= "" then authors[#authors + 1] = a end
        end
        return ctitle, authors, true
    end
    local title = base:gsub("_", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    return title ~= "" and title or file, {}, false
end

-- Walks the folder (in the background process). Returns { books, folders,
-- truncated } or nil, why. Each book: { p = path, s = size, m = ISO time, c = cover path }.
function WL.walk(server, list)
    local W = require("aleph_webdav")
    list = list or W.listFolder
    local token, why = W.credentials(server)
    if not token then return nil, why end
    local root = trim(server.url)
    local queue, head = { { path = root, depth = 0 } }, 1
    local books, folders, truncated, failed, deep = {}, 0, false, 0, false
    local sample
    while head <= #queue do
        local f = queue[head]; head = head + 1
        if folders >= WL.MAX_FOLDERS or #books >= WL.MAX_BOOKS then truncated = true; break end
        folders = folders + 1
        local entries, err = list(f.path, token)
        if f.depth == 0 then sample = W.last_sample end
        if not entries then
            if f.depth == 0 then return nil, err end
            -- 1.4.86: said, not skipped silently.
            failed = failed + 1
        else
            local pics = {}
            for _i, e in ipairs(entries) do
                if e[".tag"] == "file" then
                    local lower = tostring(e.name):lower()
                    if lower:match("%.jpe?g$") or lower:match("%.png$") then pics[lower] = e.path_display end
                end
            end
            local folder_cover
            for _i, n in ipairs(WL.COVER_NAMES) do if pics[n] then folder_cover = pics[n]; break end end
            for _i, e in ipairs(entries) do
                if e[".tag"] == "folder" then
                    if f.depth < WL.MAX_DEPTH then queue[#queue + 1] = { path = trim(e.path_display), depth = f.depth + 1 }
                    else deep = true end -- (1.4.87: said, not skipped silently)
                elseif WL.EXT[extOf(e.name) or ""] and #books >= WL.MAX_BOOKS then
                    truncated = true
                elseif WL.EXT[extOf(e.name) or ""] then
                    local stem = tostring(e.name):lower():gsub("%.[%w]+$", "")
                    local cover = pics[stem .. ".jpg"] or pics[stem .. ".jpeg"] or pics[stem .. ".png"] or folder_cover
                    books[#books + 1] = { p = e.path_display, s = e.size, m = e.server_modified, c = cover }
                end
            end
        end
    end
    if head <= #queue then truncated = true end
    return { books = books, folders = folders, truncated = truncated, failed = failed, deep = deep, sample = sample }
end

-- "2026-12-12T10:20:30Z" -> seconds (UTC), or nil.
local function isoSeconds(iso)
    local y, mo, d, h, mi, s = tostring(iso or ""):match("^(%d+)%-(%d+)%-(%d+)T(%d+):(%d+):(%d+)")
    if not y then return nil end
    local t = os.time{ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h), min = tonumber(mi), sec = tonumber(s) }
    local now = os.time()
    local offset = os.difftime(os.time(os.date("*t", now)), os.time(os.date("!*t", now)))
    return t and math.floor(t + offset) or nil
end

local function fileName(path) return tostring(path):match("([^/]+)$") or tostring(path) end

-- Free bytes where `dir` is, or nil when it cannot be told.
function WL.freeBytes(dir)
    local ok, usage = pcall(function() return require("util").diskUsage(dir) end)
    if ok and type(usage) == "table" and tonumber(usage.available) then return tonumber(usage.available) end
    return nil
end

-- A file name made safe for the e-reader's storage.
function WL.safeFileName(name)
    name = tostring(name or ""):gsub('[\\/:*?"<>|%c]', "_"):gsub("^%.+", "_")
    if name == "" or name == "_" then name = "book" end
    return name
end

-- Where a book is saved when downloaded (Calibre-Web's download folder).
-- 1.4.86: never a file already there that is not this
-- book's: then the name gets the book's id ("Title (a1b2c3).epub").
function WL.targetOf(browser, b, exists)
    exists = exists or function(p) return lfs().attributes(p, "mode") ~= nil end
    local folder = require("aleph_cweb").folder(browser)
    if not folder then return nil end
    local recorded = browser and browser.settings and type(browser.settings.webdav_downloaded) == "table" and browser.settings.webdav_downloaded[b.id]
    local name = WL.safeFileName(fileName(b.webdav.path))
    local target = folder .. "/" .. name
    if recorded == target or not exists(target) then return target end
    local stem, ext = name:match("^(.*)(%.[%w]+)$")
    stem, ext = stem or name, ext or ""
    local tag = tostring(b.id):gsub("^wd:", ""):sub(1, 6)
    target = folder .. "/" .. stem .. " (" .. tag .. ")" .. ext
    if recorded == target or not exists(target) then return target end
    return nil
end

-- The books from a list read from the server.
-- 1.4.86: a book's id holds its server and folder too, so
-- the same path on two servers is two books.
function WL.idOf(key, path) return "wd:" .. md5(tostring(key or "") .. "|" .. tostring(path)) end

-- 1.4.103: what every server book has the same (nothing read yet, no genres
-- or details) is not kept in each: asked for, it is the default, and a
-- book's own genres or props table is made the first time it is asked for
-- (it may be filled then). Copies field by field use __aleph_fields.
local DEFAULTS = { last_open = 0, progressPercentage = 0, readStatus = "unread" }
local RECORD = { __index = function(t, k)
    local v = DEFAULTS[k]
    if v ~= nil then return v end
    if k == "genres" or k == "props" then
        local own = {}
        rawset(t, k, own)
        return own
    end
end, __aleph_fields = { "genres", "last_open", "progressPercentage", "props", "readStatus" } }
WL.RECORD = RECORD

function WL.booksOf(list, root, browser, key)
    local books, by_id = {}, {}
    local now = os.time()
    local downloaded = (browser and browser.settings and type(browser.settings.webdav_downloaded) == "table") and browser.settings.webdav_downloaded or {}
    root = trim(root)
    for i, x in ipairs(list or {}) do
        local rel = trim(x.p)
        if root ~= "" and rel:sub(1, #root + 1) == root .. "/" then rel = rel:sub(#root + 2) end
        local title, authors, calibre = WL.describeFile(rel)
        local ext = extOf(x.p) or ""
        local id = WL.idOf(key, x.p)
        local b = setmetatable({
            id = id, title = title, authors = authors,
            added = isoSeconds(x.m) or (now - i),
            format = WL.EXT[ext], size = x.s,
            webdav = { path = x.p, size = x.s, cover = x.c, calibre = calibre },
        }, RECORD)
        -- 1.4.86: on the device only when Aleph downloaded
        -- it there for this book (a file with the same name may be another).
        local here = downloaded[id]
        if type(here) == "string" and lfs().attributes(here, "mode") == "file" then b.on_device, b.path = true, here end
        if not by_id[id] then books[#books + 1] = b; by_id[id] = b end
    end
    return books, by_id
end

local Lib = setmetatable({}, { __index = Local })
Lib.__index = Lib
-- Collections and Calibre-Web's "where" do not apply to the server's books.
function Lib:query(params)
    local p = {}
    for k, v in pairs(params or {}) do p[k] = v end
    p.collection, p.where = nil, nil
    return Local.query(self, p)
end

local function make(browser, list, key)
    local s = WL.config(browser and browser.settings)
    local books, by_id = WL.booksOf(list.books, s and s.url or "", browser, key)
    local lib = setmetatable({ books = books, by_id = by_id, settings = browser and browser.settings, revision = 0, webdav = true }, Lib)
    built = { key = key, lib = lib, at = list.at or os.time() }
    state.count = #books
    return lib
end

local function listFile(key) return cacheDir() .. "/list-" .. key .. ".lua" end

-- Reads the folder again in the background; the browser's Library is drawn
-- again when it is done.
function WL.refresh(browser, quiet)
    local s = WL.config(browser and browser.settings)
    if not s or reading then return false end
    local online = false
    pcall(function() online = require("ui/network/manager"):isConnected() and true or false end)
    if not online then
        state.err = "offline"
        return false
    end
    local Job = require("aleph_job")
    local File = require("aleph_file")
    local key = sourceKey(s)
    local result = cacheDir() .. "/read-" .. os.time() .. ".lua"
    os.remove(result)
    reading = true
    state.busy, state.err = true, nil
    local t0 = os.time()
    local pid = Job.start(function()
        local ok, out, why = pcall(WL.walk, s)
        if not ok then File.write(result, { err = tostring(out) }); return end
        if not out then File.write(result, { err = tostring(why) }); return end
        out.at = os.time()
        File.write(listFile(key), out)
        File.write(result, { ok = true, count = #out.books, folders = out.folders, truncated = out.truncated, failed = out.failed, deep = out.deep, sample = out.sample })
    end, { optional = true, name = "webdav library", nogc = true })
    if not pid then
        reading, state.busy = false, false
        state.err = "not started"
        return false
    end
    Job.watch(pid, { every = 1, timeout = 300, on_done = function(late)
        reading, state.busy = false, false
        local r = File.read(result) or {}
        os.remove(result)
        if late then r.err = "took too long" end
        if r.ok then
            state.at, state.folders, state.truncated, state.failed = os.time(), r.folders, r.truncated, r.failed
            -- 1.4.86: a list that is not the whole folder says so.
            local warn = WL.partialText(r)
            if warn then pcall(function() require("aleph_toast").show(warn) end) end
            local list = File.read(listFile(key))
            if list then make(browser, list, key) end
            log(r.count, "books in", r.folders, "folder(s), read in", os.time() - t0, "s", r.truncated and "(stopped at the limit)" or "",
                (r.failed or 0) > 0 and ("- " .. r.failed .. " folder(s) could not be read") or "")
            -- 1.4.92: how the server writes its entries (one folder only read: was a folder not seen?)
            if r.sample then log("an entry as the server wrote it:", r.sample) end
        else
            state.err = r.err or "failed"
            log("the folder could not be read:", tostring(state.err))
        end
        if browser and not browser.closed and browser.mode == "library" and browser.library_source == "webdav" then
            browser:updateItems()
        end
    end })
    return true
end

function WL.library(browser)
    local s = WL.config(browser and browser.settings)
    if not s then return nil end
    local key = sourceKey(s)
    if not built or built.key ~= key then
        built = nil
        local list = require("aleph_file").read(listFile(key))
        if type(list) == "table" and type(list.books) == "table" then
            make(browser, list, key)
            state.at = list.at
        end
    end
    -- (Offline, refresh says so at once and costs nothing; with Wi-Fi back
    -- the folder is read the next time the Library is drawn.)
    if not reading and (not built or os.time() - (built.at or 0) > WL.FRESH) then
        WL.refresh(browser, true)
    end
    return built and built.lib or nil
end

function WL.book(id, browser)
    if not built and browser then WL.library(browser) end
    return built and built.lib.by_id[id] or nil
end
function WL.state() return state end
function WL.forget() built, state, reading = nil, {}, false end

-- What a list that is not the whole folder says, or nil.
function WL.partialText(r)
    local parts = {}
    if r and (tonumber(r.failed) or 0) > 0 then parts[#parts + 1] = T(_("%1 folder(s) of your WebDAV library could not be read: their books are missing from the list."), r.failed) end
    if r and r.truncated then parts[#parts + 1] = T(_("Your WebDAV library is larger than Aleph lists (%1 books, %2 folders): only part of it shows."), WL.MAX_BOOKS, WL.MAX_FOLDERS) end
    if r and r.deep then parts[#parts + 1] = T(_("Folders more than %1 levels down are not listed: their books are missing."), WL.MAX_DEPTH) end
    return #parts > 0 and table.concat(parts, "\n") or nil
end

-- What went wrong, for the reader.
function WL.whyText(why)
    why = tostring(why or "")
    if why == "offline" then return _("Turn on Wi-Fi to see the books on your WebDAV server.") end
    if why == "not_found" then return _("That folder is not on the WebDAV server.") end
    if why:match("^list folder: 401") or why:match("^list folder: 403") then return _("The server did not accept the user name or password.") end
    local ok, cert = pcall(function() return require("aleph_https").isCertificateError(why) end)
    if ok and cert then return _("The server's certificate could not be checked.") end
    return why
end

-- ------------------------------------------------------------ covers
-- 1.4.92 (Koofr, 12 Dec: no covers for books with no picture beside them):
-- the cover from inside the EPUB (the OPF's cover image) or CBZ (its first
-- picture), on the server, read in pieces (HTTP Range): the zip's directory
-- at the end of the file, the OPF, the picture. Each piece is made into a
-- zip of its own for KOReader's archiver (a compressed one), or taken as it
-- is (a stored one). Never the whole book. `get(from, to)` gives bytes.
local function le16(d, i) return d:byte(i) + d:byte(i + 1) * 256 end
local function le32(d, i) return le16(d, i) + le16(d, i + 2) * 65536 end
local function w16(n) return string.char(n % 256, math.floor(n / 256) % 256) end
local function w32(n) return w16(n % 65536) .. w16(math.floor(n / 65536)) end
WL.INSIDE_TAIL = 64 * 1024 + 22
WL.INSIDE_DIR_MAX = 2 * 1024 * 1024
WL.INSIDE_OPF_MAX = 1024 * 1024

-- The zip's directory: { name = { method, crc, csize, usize, offset, raw } } and names in order.
function WL.zipDirectory(get, size)
    local from = math.max(0, size - WL.INSIDE_TAIL)
    local tail = get(from, size - 1)
    if not tail then return nil, "tail" end
    local at
    for i = #tail - 21, 1, -1 do
        if tail:byte(i) == 0x50 and tail:sub(i, i + 3) == "PK\5\6" then at = i; break end
    end
    if not at then return nil, "no zip directory" end
    local cd_size, cd_off = le32(tail, at + 12), le32(tail, at + 16)
    if cd_size > WL.INSIDE_DIR_MAX or cd_off + cd_size > size then return nil, "directory too big" end
    local cd
    if cd_off >= from then cd = tail:sub(cd_off - from + 1, cd_off - from + cd_size)
    else cd = get(cd_off, cd_off + cd_size - 1) end
    if not cd or #cd < cd_size then return nil, "directory" end
    local entries, names, i = {}, {}, 1
    while i + 45 <= #cd and cd:sub(i, i + 3) == "PK\1\2" do
        local nlen, elen, clen = le16(cd, i + 28), le16(cd, i + 30), le16(cd, i + 32)
        local name = cd:sub(i + 46, i + 45 + nlen)
        entries[name] = { method = le16(cd, i + 10), csize = le32(cd, i + 20), usize = le32(cd, i + 24),
            offset = le32(cd, i + 42), raw = cd:sub(i, i + 45 + nlen) }
        names[#names + 1] = name
        i = i + 46 + nlen + elen + clen
    end
    return entries, names
end

-- An entry's bytes, uncompressed (`unzip(zipfile, name)` for a compressed one).
function WL.zipEntry(get, entries, name, max, unzip, tmp)
    local e = entries[name]
    if not e then return nil, "missing" end
    if e.csize > max or e.usize > max * 4 then return nil, "too big" end
    local head = get(e.offset, e.offset + 30 + 1024 + e.csize - 1)
    if not head or head:sub(1, 4) ~= "PK\3\4" then return nil, "local header" end
    local start = 30 + le16(head, 27) + le16(head, 29)
    if #head < start + e.csize then
        local more = get(e.offset + #head, e.offset + start + e.csize - 1)
        if not more then return nil, "data" end
        head = head .. more
    end
    local data = head:sub(start + 1, start + e.csize)
    if e.method == 0 then return data end
    -- A zip of this one entry: its local header, its data, a directory, the end.
    local loc = head:sub(1, start)
    local cdr = e.raw:sub(1, 30) .. w16(0) .. w16(0) .. w16(0) .. w16(0) .. w32(0) .. w32(0) .. e.raw:sub(47)
    cdr = cdr:sub(1, 28) .. w16(#name) .. cdr:sub(31)
    local zip = loc .. data .. cdr .. "PK\5\6" .. w16(0) .. w16(0) .. w16(1) .. w16(1) .. w32(#cdr) .. w32(#loc + #data) .. w16(0)
    local f = io.open(tmp, "wb")
    if not f then return nil, "tmp" end
    f:write(zip); f:close()
    local ok, out = pcall(unzip, tmp, name)
    os.remove(tmp)
    if ok and type(out) == "string" then return out end
    return nil, "inflate"
end

local function archiverUnzip(file, name)
    local Archiver = require("ffi/archiver")
    local arc = Archiver.Reader:new()
    if not arc:open(file) then return nil end
    local data = require("aleph_zip_read").extract(arc, name)
    pcall(function() arc:close() end)
    return data
end

local PICTURE = { jpg = true, jpeg = true, png = true, gif = true, webp = true }
-- The cover picture's bytes from inside an EPUB or CBZ, or nil and why.
function WL.insideCover(get, size, ext, tmp, unzip)
    unzip = unzip or archiverUnzip
    local entries, names = WL.zipDirectory(get, size)
    if not entries then return nil, names end
    local pick
    if ext == "cbz" then
        local pics = {}
        for _i, n in ipairs(names) do if PICTURE[(n:match("%.(%w+)$") or ""):lower()] then pics[#pics + 1] = n end end
        table.sort(pics)
        pick = pics[1]
    else
        local opf_name
        for _i, n in ipairs(names) do if n:lower():match("%.opf$") then opf_name = n; break end end
        local opf = opf_name and WL.zipEntry(get, entries, opf_name, WL.INSIDE_OPF_MAX, unzip, tmp)
        local href = opf and require("aleph_opf_cover").href(opf)
        if href then
            href = href:gsub("%%(%x%x)", function(x) return string.char(tonumber(x, 16)) end)
            local parts = {}
            for seg in ((opf_name:match("^(.*/)") or "") .. href):gmatch("[^/]+") do
                if seg == ".." then table.remove(parts) elseif seg ~= "." then parts[#parts + 1] = seg end
            end
            pick = table.concat(parts, "/")
        end
        if not (pick and entries[pick]) then
            pick = nil
            for _i, n in ipairs(names) do
                if n:lower():find("cover", 1, true) and PICTURE[(n:match("%.(%w+)$") or ""):lower()] then pick = n; break end
            end
        end
    end
    if not pick then return nil, "no cover" end
    return WL.zipEntry(get, entries, pick, WL.COVER_MAX, unzip, tmp)
end

-- 1.4.87: named after the server and folder too, so two
-- servers with the same paths never share a cover.
local function coverFileOf(key, cover_path) return cacheDir("covers") .. "/" .. md5(tostring(key) .. "|" .. tostring(cover_path)) .. ".img" end
WL._coverFileOf = coverFileOf

-- 1.4.86: the covers kept, trimmed oldest first to
-- COVERS_KEEP files and COVERS_KEEP_BYTES. `files` is for tests:
-- { { path, size, at }, ... }. Returns how many went.
function WL.trimCovers(files)
    if not files then
        files = {}
        local dir = cacheDir("covers")
        local ok, iter, st = pcall(lfs().dir, dir)
        if ok then
            for name in iter, st do
                if name:match("^%x+%.img$") then
                    local a = lfs().attributes(dir .. "/" .. name)
                    if type(a) == "table" then files[#files + 1] = { path = dir .. "/" .. name, size = a.size or 0, at = a.modification or 0 } end
                end
            end
        end
    end
    table.sort(files, function(a, b) return a.at > b.at end)
    local n, bytes, gone = 0, 0, 0
    for _i, f in ipairs(files) do
        n, bytes = n + 1, bytes + (f.size or 0)
        if n > WL.COVERS_KEEP or bytes > WL.COVERS_KEEP_BYTES then
            os.remove(f.path); gone = gone + 1
        end
    end
    return gone
end

-- 1.4.93: what a covers job needs free (it fetches small files and
-- collects nothing, so it copies little of KOReader's memory).
WL.COVERS_RETRY_SECONDS = 8
WL.COVERS_RETRY_MAX = 40
function WL.COVERS_NEED_KB()
    local Mem = require("aleph_mem")
    return Mem.need(70 * 1024, 90 * 1024)
end

local pending_covers = {}
local retry_set, retries = false, 0
local fetchCovers
function WL.retryCovers(browser, ui)
    if retry_set or retries >= WL.COVERS_RETRY_MAX then return false end
    local ok, UIManager = pcall(require, "ui/uimanager")
    UIManager = ui or (ok and UIManager)
    if type(UIManager) ~= "table" or not UIManager.scheduleIn then return false end
    retry_set, retries = true, retries + 1
    UIManager:scheduleIn(WL.COVERS_RETRY_SECONDS, function()
        retry_set = false
        if browser and not browser.closed and browser.mode == "library" and browser.library_source == "webdav" then
            fetchCovers(browser)
        end
    end)
    return true
end
local inside_meta = {} -- "#inside:<path>" -> { path, size, ext }
fetchCovers = function(browser)
    if covers_busy or #pending_covers == 0 then return end
    local s = WL.config(browser and browser.settings)
    if not s then pending_covers = {}; return end
    local key = sourceKey(s)
    local want = {}
    while #pending_covers > 0 and #want < WL.COVERS_PER_JOB do
        local c = table.remove(pending_covers, 1)
        if not lfs().attributes(coverFileOf(key, c), "mode") then want[#want + 1] = { remote = c, path = coverFileOf(key, c), inside = inside_meta[c] } end
    end
    if #want == 0 then return end
    local Job = require("aleph_job")
    covers_busy = true
    local pid = Job.start(function()
        local W = require("aleph_webdav")
        local token = W.credentials(s)
        if not token then return end
        for _i, w in ipairs(want) do
            local part = w.path .. ".part"
            if w.inside then
                -- 1.4.92: from inside the book, in pieces.
                local get = function(a, b) return W.getRange(token, w.inside.path, a, b) end
                local ok, data = pcall(WL.insideCover, get, w.inside.size, w.inside.ext, w.path .. ".zip")
                if ok and type(data) == "string" and #data > 0 then
                    local f = io.open(part, "wb")
                    if f then f:write(data); f:close(); os.rename(part, w.path) end
                end
            else
                local code = W.downloadFile(w.remote, token, part, WL.COVER_MAX)
                if code == 200 then os.rename(part, w.path) else os.remove(part) end
            end
        end
    end, { optional = true, name = "webdav covers", nogc = true, need_kb = WL.COVERS_NEED_KB() })
    if not pid then
        -- 1.4.93 (crash.log 12 Dec 15:45: "put off, memory low", and the
        -- covers never came): the covers go back in the queue and are
        -- asked for again a little later while the library is open.
        covers_busy = false
        for i = #want, 1, -1 do table.insert(pending_covers, 1, want[i].remote) end
        WL.retryCovers(browser)
        return
    end
    retries = 0
    Job.watch(pid, { every = 1, timeout = 120, on_done = function()
        covers_busy = false
        pcall(WL.trimCovers)
        for _i, w in ipairs(want) do
            if not lfs().attributes(w.path, "mode") then covers_tried[key .. "|" .. w.remote] = true end
        end
        if browser and not browser.closed and browser.mode == "library" and browser.library_source == "webdav" then
            browser:updateItems()
        end
        if #pending_covers > 0 then fetchCovers(browser) end
    end })
end

-- The device's book at `path` (an index made again when the library changes).
local path_index = { books = nil, n = -1, rev = nil, by = {} }
local function localAt(browser, path)
    local lib = browser and browser.local_library
    if not (lib and path) then return nil end
    local books = lib.books or {}
    if path_index.books ~= books or path_index.n ~= #books or path_index.rev ~= lib.revision then
        local by = {}
        for _i, x in ipairs(books) do if x.path then by[x.path] = x end end
        path_index = { books = books, n = #books, rev = lib.revision, by = by }
    end
    return path_index.by[path]
end

function WL.prepareCover(browser, book, prefetch)
    -- Downloaded: the device's own cover, made as for any book here.
    local lb = localAt(browser, book.path)
    if lb then
        browser:prepareCover(lb, prefetch)
        if lb.cover_path then book.cover_path = lb.cover_path; return book end
    end
    local c = book.webdav and book.webdav.cover
    -- 1.4.92: no picture beside it: the cover inside an EPUB or CBZ.
    if not c and book.webdav then
        local ext = (tostring(book.webdav.path):match("%.(%w+)$") or ""):lower()
        if (ext == "epub" or ext == "kepub" or ext == "cbz") and tonumber(book.webdav.size) and book.webdav.size > 22 then
            c = "#inside:" .. book.webdav.path
            inside_meta[c] = { path = book.webdav.path, size = tonumber(book.webdav.size), ext = ext == "cbz" and "cbz" or "epub" }
        end
    end
    if not c then book.cover_checked = true; return book end
    local s = WL.config(browser and browser.settings)
    if not s then book.cover_checked = true; return book end
    local key = sourceKey(s)
    local f = coverFileOf(key, c)
    if lfs().attributes(f, "mode") == "file" then book.cover_path, book.cover_checked = f, true; return book end
    book.cover_path = nil
    if covers_tried[key .. "|" .. c] then book.cover_checked = true; return book end
    for _i, p in ipairs(pending_covers) do if p == c then return book end end
    if prefetch then pending_covers[#pending_covers + 1] = c else table.insert(pending_covers, 1, c) end
    require("ui/uimanager"):nextTick(function() fetchCovers(browser) end)
    return book
end

-- ------------------------------------------------------------ downloading
local downloading = {}

-- The book's file to the download folder; cb(ok, why, path).
function WL.download(browser, b, cb)
    local s = WL.config(browser and browser.settings)
    if not s then return cb(false, "not set") end
    local target = WL.targetOf(browser, b)
    if not target then return cb(false, "folder") end
    local recorded = browser and browser.settings and type(browser.settings.webdav_downloaded) == "table" and browser.settings.webdav_downloaded[b.id]
    if recorded == target and lfs().attributes(target, "mode") == "file" then return cb(true, "already", target) end
    -- 1.4.86: read only up to the listed size (or BOOK_MAX),
    -- and only with room for it.
    local max = tonumber(b.size) and (tonumber(b.size) + 1024 * 1024) or WL.BOOK_MAX
    max = math.min(max, WL.BOOK_MAX)
    local room = WL.freeBytes(target:match("^(.*)/") or ".")
    if room and room < max + WL.SPARE then return cb(false, "space") end
    if downloading[target] then return cb(false, "busy") end
    local online = false
    pcall(function() online = require("ui/network/manager"):isConnected() and true or false end)
    if not online then return cb(false, "offline") end
    local Job = require("aleph_job")
    if not Job.available() then return cb(false, "network") end
    local File = require("aleph_file")
    local result = cacheDir() .. "/download-" .. md5(target) .. ".lua"
    os.remove(result)
    downloading[target] = true
    local remote = b.webdav.path
    local pid = Job.start(function()
        local W = require("aleph_webdav")
        W.TOTAL_TIMEOUT = 600
        local token = W.credentials(s)
        local part = target .. ".part"
        local code, why = W.downloadFile(remote, token, part, max)
        if why == "too big" then os.remove(part); File.write(result, { err = "too big" }); return end
        if code ~= 200 then os.remove(part); File.write(result, { err = tostring(code) .. " " .. tostring(why or ""):sub(1, 120) }); return end
        -- Checked as Calibre-Web's downloads are: whole, and an EPUB or CBZ
        -- that opens as an archive.
        local Check = require("aleph_bookcheck")
        local ext = (target:match("%.([%w]+)$") or ""):lower()
        local ok_c, whole = pcall(Check.wholeFile, part, ext)
        if not (ok_c and whole) then os.remove(part); File.write(result, { err = "damaged" }); return end
        if ext == "epub" or ext == "cbz" then
            -- 1.4.86: a check that could not be made refuses
            -- the file too (it was kept unless the check said "damaged").
            local ok_v, good = pcall(function() return Check.contents(part, require("ffi/archiver"), result:match("^(.*)/")) end)
            if not (ok_v and good == true) then
                os.remove(part)
                File.write(result, { err = (ok_v and good == false) and "damaged" or "unchecked" })
                return
            end
        end
        if not os.rename(part, target) then os.remove(part); File.write(result, { err = "folder" }); return end
        File.write(result, { ok = true })
    end, { name = "webdav download", nogc = true })
    if not pid then downloading[target] = nil; return cb(false, "not started") end
    Job.watch(pid, { every = 1, timeout = 660, on_done = function(late)
        downloading[target] = nil
        local r = File.read(result) or {}
        os.remove(result)
        if late then r.err = "took too long" end
        if r.ok then
            b.on_device, b.path = true, target
            if browser and browser.settings then
                local d = type(browser.settings.webdav_downloaded) == "table" and browser.settings.webdav_downloaded or {}
                local copy = {}
                for k, v in pairs(d) do if type(v) == "string" and lfs().attributes(v, "mode") == "file" then copy[k] = v end end
                copy[b.id] = target
                pcall(function() browser:persistSetting("webdav_downloaded", copy) end)
            end
            log("downloaded", remote, "to", target)
            pcall(function() require("aleph_cweb_library").scanSoon(browser) end)
            cb(true, nil, target)
        else
            log("download failed:", remote, tostring(r.err))
            cb(false, r.err)
        end
    end })
end

local function downloadWhy(why)
    why = tostring(why or "")
    if why == "offline" then return _("Turn on Wi-Fi first, then try again.") end
    if why == "folder" then return _("Choose a download folder first (Settings > Calibre-Web).") end
    if why == "damaged" then return _("The file that arrived is damaged; nothing was kept.") end
    if why == "busy" then return _("This book is already being downloaded.") end
    if why == "space" then return _("There is not enough room on this e-reader for this book.") end
    if why == "too big" then return _("The file is larger than the server said, or too large; nothing was kept.") end
    if why == "unchecked" then return _("The book could not be checked after it arrived (memory short?); nothing was kept. Try again.") end
    return T(_("The book could not be downloaded.\n%1"), why)
end
WL.downloadWhy = downloadWhy

local function sizeText(n)
    n = tonumber(n)
    if not n then return nil end
    if n >= 1024 * 1024 then return string.format("%.1f MB", n / 1024 / 1024) end
    return string.format("%d KB", math.max(1, math.floor(n / 1024 + 0.5)))
end

-- A tap: open (downloaded), or download and open.
function WL.open(browser, b)
    if b.on_device and b.path and lfs().attributes(b.path, "mode") == "file" then
        return browser:openBook({ path = b.path })
    end
    local size = sizeText(b.size)
    require("aleph_confirm").show{
        title = b.title or "?",
        text = size and T(_("Download this book (%1, %2) from your WebDAV server and open it?"), b.format or "?", size)
            or _("Download this book from your WebDAV server and open it?"),
        ok_label = _("Download and open"),
        on_ok = function()
            pcall(function() require("aleph_toast").show(_("Downloading…")) end)
            WL.download(browser, b, function(ok, why, path)
                if not ok then return browser:message(downloadWhy(why)) end
                if browser.closed then return end
                browser:openBook({ path = path })
            end)
        end,
    }
end

-- Selected books, one after another.
function WL.downloadMany(browser, books)
    local todo = {}
    for _i, b in ipairs(books or {}) do if b.webdav and not b.on_device then todo[#todo + 1] = b end end
    if #todo == 0 then return browser:message(_("Already on this device")) end
    local done, failed, last_why = 0, 0, nil
    local i = 0
    local function step()
        i = i + 1
        if i > #todo then
            local text = T(_("Downloaded: %1."), done)
            if failed > 0 then text = text .. "\n" .. T(_("Not downloaded: %1."), failed) .. "\n" .. downloadWhy(last_why) end
            pcall(function() require("aleph_toast").show(text) end)
            if browser and not browser.closed then browser:updateItems() end
            return
        end
        pcall(function() require("aleph_toast").show(T(_("Downloading %1 of %2…"), i, #todo)) end)
        WL.download(browser, todo[i], function(ok, why)
            if ok then done = done + 1 else failed = failed + 1; last_why = why end
            require("ui/uimanager"):nextTick(step)
        end)
    end
    step()
end

return WL
