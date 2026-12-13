-- Aleph modification, 2026-12-09 (1.4.64): the Kindle's own books in the Library.
--[[--
On a Kindle, the books the Kindle itself lists (bought or sent to it: KFX,
AZW, MOBI) can be shown as a third source of the Library, beside this
device's and Calibre-Web's. Asked for on GitHub; it works with
kindle.koplugin ("Kindle Virtual Library", github.com/kaikozlov/kindle.koplugin),
which turns such a book into one KOReader can open when it is opened.

Aleph only reads the Kindle's list of books, /var/local/cc.db, read-only (no
change is made to it), and the covers the Kindle already keeps in
/mnt/us/system/thumbnails. It does not convert books or touch their DRM: a
tap hands the book's file to KOReader's usual way of opening a file
(filemanagerutil.openFile), where kindle.koplugin takes it.

    KL.offered()         true on a Kindle with cc.db and kindle.koplugin loaded
    KL.pluginReady()     kindle.koplugin's opener is in place
    KL.library(browser)  a library like aleph_local's of the Kindle's books
                         (made again when cc.db changes); nil when it cannot be read
    KL.book(id)          a book by its id ("kd:<uuid>")
    KL.open(browser, b)  opens the book (through kindle.koplugin)
    KL.state()           { err, count, ms }

A book: aleph_local's fields (title, authors, added, last_open,
progressPercentage, readStatus, format, size) plus kindle = { uuid, cde,
cde_type, path, mode ("convert", "direct" or "blocked"), why }.
]]

local Local = require("aleph_local")

local KL = {}

KL.DB = "/var/local/cc.db"
KL.THUMBS = "/mnt/us/system/thumbnails"
KL.MIMES = {
    ["application/x-kfx-ebook"] = "KFX",
    ["application/x-mobipocket-ebook"] = "AZW",
}
-- The columns read when the Kindle's database has them (older firmware may
-- lack some); the ones marked true are needed.
KL.COLUMNS = {
    p_uuid = true, p_type = true, p_location = true, p_titles_0_nominal = true, p_mimeType = true,
    j_credits = false, p_cdeKey = false, p_cdeType = false, p_isDRMProtected = false,
    p_isVisibleInHome = false, p_isArchived = false, p_percentFinished = false,
    p_lastAccess = false, p_diskUsage = false, p_contentSize = false, p_publicationDate = false,
    p_modificationTime = false,
}

local built, state = nil, {}

local function log(...)
    local args, n = { ... }, select("#", ...)
    local up = table.unpack or unpack
    pcall(function() require("logger").info("Aleph: Kindle library:", up(args, 1, n)) end)
end

local function clockMs()
    local ok, t = pcall(function() return require("ffi/util").getTimestamp() end)
    if ok and t then return math.floor(t * 1000) end
    return math.floor(os.clock() * 1000)
end

-- sqlite's numbers can come as 64-bit cdata; plain Lua numbers here.
local function num(v)
    if v == nil then return nil end
    local n = tonumber(v)
    if n then return n end
    local s = tostring(v):gsub("U?LL$", "")
    return tonumber(s)
end
KL._num = num

local function str(v)
    if v == nil then return nil end
    v = tostring(v)
    return v ~= "" and v or nil
end

-- Authors from cc.db's credits ([{"name":{"display":"Name"},"kind":"Author"}]).
function KL.authorsOf(credits)
    local out = {}
    if type(credits) ~= "string" or credits == "" then return out end
    local ok, list = pcall(function() return require("json").decode(credits) end)
    if ok and type(list) == "table" then
        for _i, c in ipairs(list) do
            local name = type(c) == "table" and type(c.name) == "table" and c.name.display
            local kind = type(c) == "table" and c.kind
            if type(name) == "string" and name ~= "" and (kind == nil or kind == "Author") then out[#out + 1] = name end
        end
        if #out > 0 then return out end
    end
    for name in credits:gmatch('"display"%s*:%s*"(.-)"') do out[#out + 1] = name end
    return out
end

-- How the book can be opened, as kindle.koplugin decides it: KFX through its
-- conversion; AZW/MOBI without DRM as it is; others not.
function KL.classify(mime, drm, path)
    if not path then return "blocked", "missing" end
    if mime == "application/x-kfx-ebook" then return "convert" end
    if mime == "application/x-mobipocket-ebook" then
        if drm then return "blocked", "drm" end
        return "direct"
    end
    return "blocked", "format"
end

-- The Kindle's covers by its book key: thumbnail_<key>_<type>_<shape>.jpg,
-- the portrait one first (1.4.65: any shape, and the key also in capitals).
function KL.thumbsOf(names, dir)
    local out, portrait = {}, {}
    for _i, name in ipairs(names or {}) do
        local key, shape = name:match("^thumbnail_(.+)_%u+_(%a+)%.[jJpP][pPnN][eE]?[gG]$")
        if key and (not out[key] or (shape == "portrait" and not portrait[key])) then
            out[key] = dir .. "/" .. name
            if shape == "portrait" then portrait[key] = true end
            local up = key:upper()
            if up ~= key and not out[up] then out[up] = out[key] end
        end
    end
    return out
end

local function listDir(dir)
    local names = {}
    local lfs = require("libs/libkoreader-lfs")
    local ok = pcall(function()
        for name in lfs.dir(dir) do
            if name:sub(1, 10) == "thumbnail_" then names[#names + 1] = name end
        end
    end)
    return ok and names or {}
end
KL._listDir = listDir

-- cc.db's rows, as columns (rows[column][i]) and their count. Read-only,
-- with no ORDER BY or comparison on the Kindle's ICU-collated columns (which
-- need the Kindle's own collation).
local function readDb(path)
    local SQ3 = require("lua-ljsqlite3/init")
    local conn = SQ3.open(path, "ro")
    if not conn then return nil, "open" end
    local rows, n
    local ok, err = pcall(function()
        local have = {}
        local info = conn:exec("PRAGMA table_info(Entries)")
        for i = 1, #((info and info.name) or {}) do have[tostring(info.name[i])] = true end
        local cols = {}
        for col, needed in pairs(KL.COLUMNS) do
            if have[col] then cols[#cols + 1] = col
            elseif needed then error("cc.db has no " .. col) end
        end
        table.sort(cols)
        rows, n = conn:exec("SELECT " .. table.concat(cols, ", ") .. " FROM Entries")
    end)
    pcall(function() conn:close() end)
    if not ok then return nil, tostring(err) end
    return rows or {}, n or 0
end
KL._readDb = readDb

-- The books among cc.db's rows: items the Kindle shows on its Home, in a
-- format kindle.koplugin knows, not archived (only in the Kindle's cloud).
function KL.booksOf(rows, n, thumbs, now)
    local books, by_id = {}, {}
    local function at(col, i) local c = rows[col]; return c and c[i] end
    now = now or os.time()
    for i = 1, n or 0 do
        local mime = str(at("p_mimeType", i))
        local visible = rows.p_isVisibleInHome == nil or num(at("p_isVisibleInHome", i)) == 1
        local archived = num(at("p_isArchived", i)) == 1
        local uuid = str(at("p_uuid", i))
        local path = str(at("p_location", i))
        -- 1.4.71: a download removed (by Aleph, or by hand) whose entry the
        -- Kindle has not marked yet: left out, as the Kindle's "Downloaded".
        local gone = path and KL._exists and not KL._exists(path)
        if str(at("p_type", i)) == "Entry:Item" and mime and KL.MIMES[mime] and visible and not archived and uuid and not gone then
            local drm = num(at("p_isDRMProtected", i)) == 1
            local mode, why = KL.classify(mime, drm, path)
            local cde = str(at("p_cdeKey", i))
            local pct = num(at("p_percentFinished", i)) or 0
            pct = math.max(0, math.min(100, pct))
            local last = num(at("p_lastAccess", i)) or 0
            -- A date in milliseconds (some firmware) to seconds.
            if last > 1e11 then last = math.floor(last / 1000) end
            local pub = num(at("p_publicationDate", i))
            if pub and pub > 1e11 then pub = math.floor(pub / 1000) end
            local added = num(at("p_modificationTime", i))
            if added and added > 1e11 then added = math.floor(added / 1000) end
            local b = {
                id = "kd:" .. uuid, title = str(at("p_titles_0_nominal", i)) or "?",
                authors = KL.authorsOf(str(at("j_credits", i))),
                added = added or (now - i), last_open = last, lastReadAt = last > 0 and os.date("!%Y-%m-%dT%H:%M:%SZ", last) or nil,
                progressPercentage = pct, readStatus = pct > 0 and "reading" or "unread",
                format = KL.MIMES[mime], size = num(at("p_diskUsage", i)) or num(at("p_contentSize", i)),
                year = pub and pub > 0 and tonumber(os.date("%Y", pub)) or nil,
                genres = {}, props = {},
                kindle = { uuid = uuid, cde = cde, cde_type = str(at("p_cdeType", i)), path = path, mode = mode, why = why },
            }
            local cover = cde and thumbs and (thumbs[cde] or thumbs[cde:upper()])
            b.cover_path, b.cover_checked = cover, true
            b.kindle.thumb, b.kindle.thumb_checked = cover, true
            if not by_id[b.id] then books[#books + 1] = b; by_id[b.id] = b end
        end
    end
    return books, by_id
end

-- kindle.koplugin is loaded (its opener's module), and its opener in place.
function KL.pluginLoaded()
    return package.loaded["lua/open_file_ext"] ~= nil or package.loaded["lua/virtual_library"] ~= nil
end
function KL.pluginReady()
    local ext = package.loaded["lua/open_file_ext"]
    return type(ext) == "table" and ext.applied == true
end

function KL._exists(path)
    local ok, mode = pcall(function() return require("libs/libkoreader-lfs").attributes(path, "mode") end)
    return ok and mode == "file"
end

local function isKindle()
    local ok, yes = pcall(function() return require("device"):isKindle() end)
    return ok and yes and true or false
end
KL._isKindle = isKindle

function KL.offered()
    if not KL._isKindle() then return false end
    if not KL.pluginLoaded() then return false end
    local ok, mode = pcall(function() return require("libs/libkoreader-lfs").attributes(KL.DB, "mode") end)
    return ok and mode == "file"
end

-- 1.4.66: where kindle.koplugin keeps a book's converted EPUB: asked of its
-- cache manager when it is loaded, else its usual folders.
KL.CACHE_DIRS = { "/mnt/us/koreader/cache/kindle.koplugin", "/tmp/kindle.koplugin.cache" }
function KL.cachePaths(uuid)
    local out = {}
    pcall(function()
        local ext = package.loaded["lua/open_file_ext"]
        local cm = type(ext) == "table" and ext.cache_manager
        if cm and cm.getCachePaths then
            local p = cm:getCachePaths({ id = "cc:" .. uuid })
            if type(p) == "string" then out[#out + 1] = p end
        end
    end)
    local safe = ("cc:" .. uuid):gsub("[^%w%-_]", "_")
    for _i, dir in ipairs(KL.CACHE_DIRS) do out[#out + 1] = dir .. "/" .. safe .. ".epub" end
    return out
end

-- 1.4.66: a Kindle book once opened is, to KOReader, kindle.koplugin's EPUB,
-- which Aleph's library knows from KOReader's history: the Kindle book takes
-- that book's cover (personal documents have no Kindle thumbnail), status,
-- stars and progress, and Continue reading's book is the same book.
function KL.link(books, local_books)
    local by_path = {}
    for _i, lb in ipairs(local_books or {}) do
        if lb.path then by_path[lb.path] = lb end
    end
    local n = 0
    for _i, b in ipairs(books) do
        local lb
        for _j, p in ipairs(KL.cachePaths(b.kindle.uuid)) do lb = lb or by_path[p] end
        b.local_book = lb
        if lb then
            n = n + 1
            b.kindle.epub = lb.path
            if lb.readStatus and lb.readStatus ~= "unread" then b.readStatus = lb.readStatus end
            if (tonumber(lb.progressPercentage) or 0) > 0 then b.progressPercentage = lb.progressPercentage end
            if (tonumber(lb.last_open) or 0) > (b.last_open or 0) then b.last_open, b.lastReadAt = lb.last_open, lb.lastReadAt end
            b.rating, b.finishedOn, b.highlights = lb.rating, lb.finishedOn, lb.highlights
        end
    end
    return n
end

local function stamp()
    local lfs = require("libs/libkoreader-lfs")
    local parts = {}
    for _i, f in ipairs({ KL.DB, KL.DB .. "-wal" }) do
        local a = lfs.attributes(f)
        parts[#parts + 1] = a and (tostring(a.modification) .. ":" .. tostring(a.size)) or "-"
    end
    return table.concat(parts, "|")
end
KL._stamp = stamp

local Lib = setmetatable({}, { __index = Local })
Lib.__index = Lib
-- 1.4.71: KOReader's collections hold a Kindle book by its Kindle file (the
-- path kindle.koplugin opens it from); one holding its converted copy counts
-- too. A collection filter keeps the Kindle books in it.
function KL.pathsOf(b)
    local out = {}
    if b and b.kindle then
        if b.kindle.path then out[#out + 1] = b.kindle.path end
        if b.kindle.epub then out[#out + 1] = b.kindle.epub end
    end
    return out
end
-- What KOReader's collections are given for a Kindle book.
function KL.proxy(b) return { path = b.kindle and b.kindle.path, title = b.title } end
-- 1.4.72: membership from one index of KOReader's collections made per
-- call (Local.collectionIndex), not by walking every collection for each
-- book and each collection.
local function indexOf(lib)
    if not Local.collectionIndex then return {} end
    local ok, index = pcall(Local.collectionIndex, lib)
    return ok and type(index) == "table" and index or {}
end
local function inCollection(index, b, name)
    for _i, p in ipairs(KL.pathsOf(b)) do
        if index[p] and index[p][name] then return true end
    end
    return false
end
function Lib:collections()
    local out, index = {}, indexOf(self)
    for _i, c in ipairs(Local.collectionList(self)) do
        local n = 0
        for _j, b in ipairs(self.books) do if inCollection(index, b, c.name) then n = n + 1 end end
        out[#out + 1] = { name = c.name, title = c.title, count = n }
    end
    return out
end
function Lib:collectionTitle(name) return Local.collectionTitle(self, name) end
-- How many of `books` are in each collection.
function Lib:collectionCounts(books)
    local counts, index = {}, indexOf(self)
    for _i, c in ipairs(Local.collectionList(self)) do
        local n = 0
        for _j, b in ipairs(books) do if inCollection(index, b, c.name) then n = n + 1 end end
        counts[c.name] = n
    end
    return counts
end
function Lib:setManyInCollection(books, name, member)
    local proxies = {}
    for _i, b in ipairs(books) do
        if member then
            if b.kindle and b.kindle.path then proxies[#proxies + 1] = KL.proxy(b) end
        else
            for _j, p in ipairs(KL.pathsOf(b)) do proxies[#proxies + 1] = { path = p } end
        end
    end
    return Local.setManyInCollection(self, proxies, name, member)
end
-- Calibre-Web's "where" filter does not apply here.
function Lib:query(params)
    local p = {}
    for k, v in pairs(params or {}) do p[k] = v end
    local coll = p.collection
    p.collection, p.where = nil, nil
    local out = Local.query(self, p)
    if not coll then return out end
    local kept, index = {}, indexOf(self)
    for _i, b in ipairs(out) do if inCollection(index, b, coll) then kept[#kept + 1] = b end end
    return kept
end

function KL.library(browser)
    local key = stamp()
    local loc = browser and browser.local_library
    local lkey = loc and (tostring(loc.books) .. ":" .. tostring(loc.revision) .. ":" .. #(loc.books or {})) or "-"
    local function linked(lib)
        if lib and loc and lib.lkey ~= lkey then
            lib.lkey = lkey
            local n = KL.link(lib.books, loc.books)
            if n > 0 then log(n, "book(s) linked to kindle.koplugin's EPUB in this device's library") end
        end
        return lib
    end
    if built and built.key == key then return linked(built.lib) end
    -- Not more than once a minute while the Kindle keeps writing to cc.db
    -- (it notes the time a book was opened).
    if built and built.at and os.time() - built.at < 60 then return linked(built.lib) end
    local t0 = clockMs()
    local rows, n = readDb(KL.DB)
    if not rows then
        state = { err = n }
        log("cc.db could not be read:", tostring(n))
        return built and built.lib or nil
    end
    local names = listDir(KL.THUMBS)
    local thumbs = KL.thumbsOf(names, KL.THUMBS)
    local books, by_id = KL.booksOf(rows, n, thumbs)
    local covers = 0
    for _i, b in ipairs(books) do if b.cover_path then covers = covers + 1 end end
    -- 1.4.65: what cc.db holds, to see why books are left out or lack covers.
    pcall(function() log(KL.census(rows, n, #names, books, names)) end)
    local lib = setmetatable({ books = books, by_id = by_id, settings = browser and browser.settings, revision = 0, kindle = true }, Lib)
    built = { key = key, lib = lib, at = os.time() }
    state = { count = #books, ms = clockMs() - t0 }
    log(#books, "books (of", n, "entries),", covers, "covers, read in", state.ms, "ms; kindle.koplugin",
        KL.pluginReady() and "ready" or (KL.pluginLoaded() and "loaded, opener off" or "not loaded"))
    return linked(lib)
end

-- One line: cc.db's items by kind and format, how many of each were kept,
-- the thumbnails found, and a few book keys without a cover.
function KL.census(rows, n, n_thumbs, books, names)
    local counts, order = {}, {}
    local function at(col, i) local c = rows[col]; return c and c[i] end
    for i = 1, n or 0 do
        local key = tostring(str(at("p_type", i)) or "?") .. " " .. tostring(str(at("p_mimeType", i)) or "-")
        if str(at("p_type", i)) == "Entry:Item" then
            if num(at("p_isArchived", i)) == 1 then key = key .. " archived" end
            if rows.p_isVisibleInHome and num(at("p_isVisibleInHome", i)) ~= 1 then key = key .. " hidden" end
        end
        if not counts[key] then counts[key] = 0; order[#order + 1] = key end
        counts[key] = counts[key] + 1
    end
    table.sort(order, function(a, b) return counts[a] > counts[b] end)
    local parts = {}
    for i = 1, math.min(12, #order) do parts[#parts + 1] = order[i] .. " = " .. counts[order[i]] end
    local missing = {}
    for _i, b in ipairs(books or {}) do
        if not b.cover_path and #missing < 5 then missing[#missing + 1] = tostring(b.kindle.cde) .. "/" .. tostring(b.kindle.cde_type) end
    end
    return "cc.db: " .. table.concat(parts, "; ") .. " | " .. tostring(n_thumbs) .. " thumbnails, e.g. "
        .. tostring(names and names[1]) .. " | no cover: " .. (#missing > 0 and table.concat(missing, ", ") or "none")
end

function KL.book(id, browser)
    if not built and browser then KL.library(browser) end
    return built and built.lib.by_id[id] or nil
end

function KL.state() return state end
function KL.forget() built, state = nil, {} end
KL._reset = KL.forget

local _ = require("aleph_gettext")

-- Aleph again, on the Kindle list, with kindle.koplugin's message on top.
function KL.cameBack(plugin, msg)
    local UIManager = require("ui/uimanager")
    local text = msg and msg.text
    if msg then pcall(function() UIManager:close(msg) end) end
    pcall(function()
        if plugin and plugin.onShowAleph then
            plugin:onShowAleph(true)
            local br = plugin.browser
            if br and not br.closed and br.loadBooks then br:loadBooks({}, nil, nil, "kindle") end
        end
    end)
    UIManager:show(require("ui/widget/infomessage"):new{ text = text or KL.whyText() })
end

-- 1.4.71: removing a Kindle book from this Kindle. The download: its file
-- and the folder beside it (<name>.sdr), only under /mnt/us/documents, as the
-- Kindle's own Remove download does; a book bought from Amazon can be
-- downloaded again on the Kindle. With the copy: also kindle.koplugin's
-- converted EPUB, its .json, and everything KOReader keeps about it.
--
-- 1.4.72: everything is checked before anything
-- goes, and a step that fails stops the rest:
--  * every target is checked against its own folder (no "..", no link, the
--    right kind), kindle.koplugin's copies only in its known cache folders
--    with their own names (cc_<id>.epub / .json);
--  * KOReader's data for the Kindle file (a book KOReader opened as it is,
--    an AZW or MOBI, keeps its place and highlights in that .sdr) is copied
--    to aleph-backup first, and nothing goes when that copy fails;
--  * the converted copy goes through aleph_delete.lua (its notes copied to
--    aleph-backup first); when that fails, or throws, nothing more goes, and
--    the copy is never deleted around it.
-- Returns true, or false and why ("open", "missing", "outside", "link",
-- "backup" or the error).
KL.DOCUMENTS = "/mnt/us/documents/"

local function attrs(path, link)
    local lfs = require("libs/libkoreader-lfs")
    local ok, mode = pcall(function()
        return link and lfs.symlinkattributes and lfs.symlinkattributes(path, "mode") or lfs.attributes(path, "mode")
    end)
    return ok and mode or nil
end
KL._attrs = attrs

-- Whether `path` is a plain path inside `root` (which ends in "/").
local function within(path, root)
    return type(path) == "string" and path:sub(1, #root) == root and #path > #root
        and not path:find("/%.%.?/") and not path:find("/%.%.?$") and not path:find("//", 1, true)
end
KL._within = within

-- kindle.koplugin's copy of a book, when it is where kindle.koplugin keeps
-- them: { epub, json } (either may not be there), or nil.
local function copiesOf(uuid)
    local out = {}
    for _i, epub in ipairs(KL.cachePaths(uuid)) do
        for _j, dir in ipairs(KL.CACHE_DIRS) do
            local name = within(epub, dir .. "/") and epub:sub(#dir + 2)
            if name and name:match("^cc_[%w%-_]+%.epub$") then
                out[#out + 1] = { epub = epub, json = epub:gsub("%.epub$", ".json") }
                break
            end
        end
    end
    return out
end
KL._copiesOf = copiesOf

-- 1.4.74: no link anywhere on the way from the
-- folder Aleph may delete in (`root`, itself included) to `path`; false also
-- when links cannot be checked here (fail closed).
local function noLinks(path, root)
    local lfs = require("libs/libkoreader-lfs")
    if type(lfs.symlinkattributes) ~= "function" then return false end
    local base = root:gsub("/$", "")
    if attrs(base, true) ~= "directory" then return false end
    local rest = path:sub(#root + 1)
    local at = base
    for part in rest:gmatch("[^/]+") do
        at = at .. "/" .. part
        local mode = attrs(at, true)
        if mode == "link" then return false end
        if mode == nil then return true end -- nothing further exists to follow
    end
    return true
end
KL._noLinks = noLinks

function KL.remove(b, with_copy, local_lib)
    local k = b and b.kindle
    if not (k and k.path) then return false, "missing" end
    local Delete = require("aleph_delete")
    -- Checked first, all of it.
    if not within(k.path, KL.DOCUMENTS) then return false, "outside" end
    local sdr = k.path:gsub("%.[^./]+$", "") .. ".sdr"
    if not within(sdr, KL.DOCUMENTS) or sdr == k.path then return false, "outside" end
    if not noLinks(k.path, KL.DOCUMENTS) or not noLinks(sdr, KL.DOCUMENTS) then return false, "link" end
    local file_mode, sdr_mode = attrs(k.path, true), attrs(sdr, true)
    if file_mode == "link" or sdr_mode == "link" then return false, "link" end
    -- 1.4.74: the Kindle file must be there (a plain file): nothing else is
    -- removed for a book whose download is already gone.
    if file_mode == nil then return false, "missing" end
    if file_mode ~= "file" then return false, "outside" end
    if sdr_mode and sdr_mode ~= "directory" then return false, "outside" end
    local copies = with_copy and copiesOf(k.uuid) or {}
    for _i, c in ipairs(copies) do
        local dir = c.epub:match("^(.*/)")
        if not noLinks(c.epub, dir) then return false, "link" end
        if attrs(c.epub, true) == "link" or attrs(c.json, true) == "link" then return false, "link" end
    end
    local lb = with_copy and b.local_book or nil
    if lb and lb.path then
        local known = false
        for _i, c in ipairs(copies) do if c.epub == lb.path then known = true end end
        if not known then lb = nil end -- only a copy where kindle.koplugin keeps them
    end
    -- The copies to delete, each once (the library's own entry when there is
    -- one: a finished book stays on the record of finished books).
    local targets, seen = {}, {}
    if lb then targets[1] = lb; seen[lb.path] = true end
    for _i, c in ipairs(copies) do
        if not seen[c.epub] and KL._exists(c.epub) then
            targets[#targets + 1] = { path = c.epub, title = b.title }
            seen[c.epub] = true
        end
    end
    local check = { k.path }
    if k.epub then check[#check + 1] = k.epub end
    for _i, t in ipairs(targets) do check[#check + 1] = t.path end
    for _i, p in ipairs(check) do
        if Delete.openInReader(p) then return false, "open" end
    end
    -- Everything KOReader keeps, copied to aleph-backup before anything goes:
    -- the Kindle file's and every converted copy's. One copy failing: nothing
    -- goes.
    local Safety = require("aleph_safety")
    local function kept(path)
        local ok, r = pcall(Safety.backupSidecar, path, true)
        return ok and r ~= false
    end
    if sdr_mode == "directory" and not kept(k.path) then return false, "backup" end
    for _i, t in ipairs(targets) do
        if not kept(t.path) then return false, "backup" end
    end
    -- The converted copies, through aleph_delete. A failure after one went:
    -- "partial" (and what went is in crash.log), the download kept.
    local gone = {}
    local function partial(why)
        log("removal stopped part way for", b.title, "-", tostring(why), "- already deleted:", table.concat(gone, ", "), "- the download is kept")
        KL.forget()
        return false, "partial"
    end
    for _i, t in ipairs(targets) do
        local ok, removed, why = pcall(Delete.run, local_lib, t, true)
        local failed = (not ok and tostring(removed)) or (not removed and why ~= "missing" and why) or nil
        if failed then
            if #gone == 0 then return false, failed end
            return partial(failed)
        end
        gone[#gone + 1] = t.path
    end
    for _i, c in ipairs(copies) do
        if attrs(c.json, true) == "file" then os.remove(c.json) end
    end
    -- The download.
    local ok, err = os.remove(k.path)
    if not ok then
        if #gone > 0 then return partial(err) end
        return false, tostring(err)
    end
    if sdr_mode == "directory" then
        pcall(function() require("ffi/util").purgeDir(sdr) end)
    end
    pcall(function() require("readhistory"):fileDeleted(k.path) end)
    pcall(function() require("readcollection"):removeItem(k.path) end)
    log("removed", b.title, with_copy and "(download and converted copy)" or "(download)")
    KL.forget()
    return true
end

function KL.whyText(why)
    if why == "missing" then return _("This book is only in your Kindle account, not on this Kindle. Download it on the Kindle first.") end
    if why == "drm" then return _("This book's DRM format cannot be opened in KOReader.") end
    if why == "format" then return _("This Kindle file format cannot be opened in KOReader.") end
    if why == "plugin" then return _("To open Kindle books, install the Kindle Virtual Library plugin (kindle.koplugin) and turn it on.") end
    if why == "gone" then return _("This book's file is no longer on this Kindle. Refresh the library.") end
    return _("This book cannot be opened.")
end

-- Opens the book: KFX through kindle.koplugin (which prepares it, then
-- KOReader opens it); a plain AZW/MOBI as it is.
function KL.open(browser, b)
    local k = b and b.kindle
    if not k then return false end
    if k.mode == "blocked" then return false, k.why end
    if k.mode == "convert" and not KL.pluginReady() then return false, "plugin" end
    if not (k.path and require("libs/libkoreader-lfs").attributes(k.path, "mode") == "file") then return false, "gone" end
    log("opening", b.title, "(" .. tostring(k.mode) .. ")")
    local ui = browser and browser.plugin and browser.plugin.ui
    local plugin = browser and browser.plugin
    if browser then browser:onClose() end
    local path = k.path
    local UIManager = require("ui/uimanager")
    UIManager:nextTick(function()
        -- 1.4.66: whether the reader was started, and kindle.koplugin's
        -- message if it was not (a book it could not prepare): Aleph comes
        -- back on the Kindle list with that message on top, instead of
        -- leaving the reader in KOReader's file browser.
        local RUI = require("apps/reader/readerui")
        local started, said = false, {}
        local orig_show, orig_ui_show = RUI.showReader, UIManager.show
        RUI.showReader = function(...) started = true; return orig_show(...) end
        UIManager.show = function(um, w, ...)
            if type(w) == "table" and type(w.text) == "string" and w.text ~= "" then said[#said + 1] = w end
            return orig_ui_show(um, w, ...)
        end
        local t0 = os.time()
        local ok, err = pcall(function() require("apps/filemanager/filemanagerutil").openFile(ui, path, nil, true) end)
        RUI.showReader, UIManager.show = orig_show, orig_ui_show
        if not ok then log("open failed:", tostring(err)) end
        log(started and "reader started" or "not opened", "after", os.time() - t0, "s")
        if started then return end
        KL.cameBack(plugin, said[#said])
    end)
    return true
end

return KL
