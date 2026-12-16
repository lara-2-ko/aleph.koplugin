-- Local library adapter. Statistics are read-only; sidecars are written only to change a book's rating or status (saveSummary); the rest is our cache.
local lfs = require("libs/libkoreader-lfs")
local DocSettings = require("docsettings")
local Registry = require("document/documentregistry")
local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local util = require("util")
local try = require("aleph_try").call
local _ = require("aleph_gettext")
local T = require("ffi/util").template
local Local = {}
Local.__index = Local

local function iso(t) return t and t > 0 and os.date("!%Y-%m-%dT%H:%M:%SZ", t) or nil end

-- Sorts `list` by a key worked out once per entry (not once per comparison,
-- as a key made inside the comparison would be): key(e) returns a string or
-- a number; ties keep a stable order by `tie(e)` when given.
local function sortByKey(list, key, tie)
    local keys, ties = {}, {}
    for _i, e in ipairs(list) do
        keys[e] = key(e)
        if tie then ties[e] = tie(e) end
    end
    table.sort(list, function(a, b)
        local x, y = keys[a], keys[b]
        if x ~= y then return x < y end
        if tie then return ties[a] < ties[b] end
        return false
    end)
    return list
end
Local.sortByKey = sortByKey
local function lowerTitle(e) return e.title:lower() end

-- 1.4.19: series sort without their article ("The Expanse" under E), unless
-- turned off (Settings > Library > Series).
function Local.seriesArticlesIgnored(settings)
    return not (type(settings) == "table" and settings.series_ignore_articles == false)
end
local function lowerName(e) return e.name:lower() end
local function names(value)
    if type(value) == "table" then return value end
    local out = {}
    for s in tostring(value or ""):gmatch("[^\n]+") do out[#out+1] = s end
    return out
end
-- Genres come from the book's tags: the keywords KOReader reads from the file
-- (EPUB subjects, which Calibre writes from its Tags column), or else the
-- subjects in a Calibre metadata.opf stored next to the book.
local function unescape(s)
    return (s:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'"):gsub("&amp;", "&"))
end
local function bookGenres(props, path)
    local out, seen = {}, {}
    local function add(s)
        s = util.trim(tostring(s or ""))
        local key = s:lower()
        -- "bingo: ..." tags are for Book bingo (aleph_bingo.lua), not genres.
        if key:match("^bingo%s*:") then return end
        if s ~= "" and not seen[key] then seen[key] = true; out[#out+1] = s end
    end
    local kw = props and props.keywords
    if type(kw) == "table" then
        for _i, s in ipairs(kw) do add(s) end
    else
        for s in tostring(kw or ""):gmatch("[^\n;,]+") do add(s) end
    end
    if #out == 0 then
        local dir = path:match("^(.*)/[^/]*$")
        local opf = dir and (dir .. "/metadata.opf")
        if opf and lfs.attributes(opf, "mode") == "file" then
            local f = io.open(opf, "r")
            if f then
                local xml = f:read("*a") or ""
                f:close()
                for s in xml:gmatch("<dc:subject[^>]*>(.-)</dc:subject>") do add(unescape(s)) end
            end
        end
    end
    return out
end
local function hasGenre(book, wanted)
    wanted = wanted:lower()
    for _i, g in ipairs(book.genres or {}) do
        if g:lower() == wanted then return true end
    end
    return false
end

-- The library is read from its index file once per session and kept: Home
-- is opened again each time a book closes, and reading the index (every
-- book's description and highlights) was the dearest part of that.
-- Local.new gives the same library each time, for the settings and the
-- reader or file browser now asking.
local shared

function Local.new(settings, ui)
    if shared then
        shared.settings, shared.ui, shared.errors = settings, ui, {}
        return shared
    end
    local cache = LuaSettings:open(DataStorage:getSettingsDir() .. "/aleph_index.lua")
    local books = cache:readSetting("books", {})
    -- "No cover was found" is good for one session only: a cover that could
    -- not be made once is tried again the next time KOReader starts.
    for _i, b in ipairs(books) do b.cover_checked = nil end
    shared = setmetatable({settings = settings, ui = ui, cache = cache,
        books = books, errors = {}, revision = 0, shape = 0}, Local)
    return shared
end

-- The library kept for this session, or nil when none was read yet.
function Local.shared() return shared end

-- Forgets the library kept (unsaved changes are written first): the next
-- Local.new reads the index file again.
function Local.forget()
    if shared and shared._index_dirty then pcall(shared.saveIndex, shared) end
    shared = nil
end

-- The books changed (entries replaced, added or removed): what was made
-- from the old entries is dropped, and whoever keeps a lookup of them
-- (Home's by_id) sees a new revision.
function Local:touch()
    self._group_cache = nil
    self.revision = (self.revision or 0) + 1
    -- 1.4.89: and the shape (which books, where): what is made from the books
    -- themselves (Calibre-Web's matched library) is made again only then.
    self.shape = (self.shape or 0) + 1
end

-- 1.4.101: books hidden from the library and Home (the book page's menu:
-- Hide from library and Home). Kept by file path in Aleph's settings
-- (settings.hidden_books[path] = true). A hidden book is left out of every
-- list of books (Local:query, unless params.hidden is "include" or "only";
-- Authors, Series and Genres; Home's shelves, Continue reading, Discover, Up
-- next, Highlight of the day) but still counts where reading is counted
-- (Reading goal, statistics widgets) and is synced as before. Menu > Hidden
-- books lists them, to show them again.
function Local:hiddenSet()
    local h = type(self.settings) == "table" and self.settings.hidden_books
    return type(h) == "table" and next(h) ~= nil and h or nil
end
function Local:isHidden(b)
    local h = self:hiddenSet()
    return (h and type(b) == "table" and b.path and h[b.path]) and true or false
end
-- Hidden books still on this device.
function Local:hiddenCount()
    local h = self:hiddenSet()
    if not h then return 0 end
    local n = 0
    for _i, b in ipairs(self.books or {}) do if b.path and h[b.path] then n = n + 1 end end
    return n
end
-- 1.5.13: comics kept apart (Settings > Library > Keep comics apart, on
-- unless turned off): left out of the Library list and listed in Comics
-- (Menu > Comics). Only the Library list: Home, Authors, Series, Genres,
-- searches, the reading goal and the statistics count them as before.
-- A comic: a CBZ, CBR, CB7 or CBT file, or any book in a folder named Comics,
-- Comic or Manga (any case, at any depth).
local COMIC_KINDS = { CBZ = true, CBR = true, CB7 = true, CBT = true }
local COMIC_FOLDERS = { comics = true, comic = true, manga = true }
function Local.isComic(b)
    if type(b) ~= "table" then return false end
    local fmt = b.format
    if type(fmt) ~= "string" and type(b.path) == "string" then fmt = b.path:match("%.([^%./]+)$") end
    if type(fmt) == "string" and COMIC_KINDS[fmt:upper()] then return true end
    if type(b.path) == "string" then
        local dir = b.path:match("^(.*)/[^/]*$") or ""
        for part in dir:gmatch("[^/]+") do
            if COMIC_FOLDERS[part:lower()] then return true end
        end
    end
    return false
end
function Local:comicsApart()
    return not (type(self.settings) == "table" and self.settings.comics_apart == false)
end
-- Comics on this device, not hidden.
function Local:comicCount()
    local h = self:hiddenSet()
    local n = 0
    for _i, b in ipairs(self.books or {}) do
        if Local.isComic(b) and not (h and b.path and h[b.path]) then n = n + 1 end
    end
    return n
end
-- Titles with their numbers padded, so "Ch. 2" comes before "Ch. 10".
function Local.naturalKey(title)
    return (tostring(title or ""):lower():gsub("%d+", function(d)
        if #d >= 12 then return d end
        return string.rep("0", 12 - #d) .. d
    end))
end
-- The books of `list` that are not hidden (the same list when none is).
function Local:visible(list)
    local h = self:hiddenSet()
    if not h or type(list) ~= "table" then return list end
    local out = {}
    for _i, b in ipairs(list) do if not (type(b) == "table" and b.path and h[b.path]) then out[#out + 1] = b end end
    return out
end
function Local:setHidden(b, on)
    if not (type(b) == "table" and b.path and type(self.settings) == "table") then return false end
    local h = type(self.settings.hidden_books) == "table" and self.settings.hidden_books or {}
    h[b.path] = on and true or nil
    self.settings.hidden_books = next(h) ~= nil and h or nil
    if G_reader_settings then pcall(function() G_reader_settings:saveSetting("aleph", self.settings) end) end
    self._discover_keep = nil
    self:touchState(nil)
    return true
end

-- 1.4.89 (crash.log 12 Dec 13:30: each star or status rebuilt Calibre-Web's
-- library of 8,292 books, 2-3 s each): a book's state changed (stars,
-- status, place), not which books there are. The revision moves (Home's
-- lookups), the shape does not; Calibre-Web's entry of the book, if any, is
-- brought up to date in place.
function Local:touchState(book)
    self._group_cache = nil
    self.revision = (self.revision or 0) + 1
    if book then
        local CL = package.loaded["aleph_cweb_library"]
        if CL and CL.localChanged then pcall(CL.localChanged, book) end
    end
end

-- The index file. Writing it means writing every book again, so a change
-- of state (a book read further, a status) only marks it: it is written
-- when KOReader saves its settings (closing a book, going to sleep,
-- leaving), and at once only when books were added or removed. An index
-- that missed a write is put right by the next scan, which reads the changed
-- books again.
--
-- KOReader's own writer (LuaSettings:flush) took about 12 seconds for a
-- library of several hundred books on a Kindle, every time a book closed
-- and when KOReader quit: it sorts every table's keys, checks every table
-- against all the ones around it, indents every line and copies the old
-- file aside first. The index is written here instead: compact, in one go,
-- to a new file put in place of the old one when complete. Where a
-- background process can be started (KOReader's runInSubProcess, as for
-- covers), it is written there, and nobody waits for it at all.

local LUA_KEYWORDS = {}
for w in ("and break do else elseif end false for function goto if in local nil not or repeat return then true until while"):gmatch("%a+") do
    LUA_KEYWORDS[w] = true
end

local function numberText(n)
    if n ~= n then return "0/0" end
    if n == math.huge then return "math.huge" end
    if n == -math.huge then return "-math.huge" end
    if n == math.floor(n) and math.abs(n) < 2^53 then return string.format("%d", n) end
    return string.format("%.17g", n)
end

-- Appends the Lua text of `v` to `out`. Functions, userdata and tables nested
-- deeper than any book entry are left out (written as nil).
local function serialize(v, out, depth)
    local t = type(v)
    if t == "string" then
        out[#out + 1] = string.format("%q", v)
    elseif t == "number" then
        out[#out + 1] = numberText(v)
    elseif t == "boolean" then
        out[#out + 1] = v and "true" or "false"
    elseif t == "table" and depth < 24 then
        out[#out + 1] = "{"
        local n = #v
        for i = 1, n do
            serialize(v[i], out, depth + 1)
            out[#out + 1] = ","
        end
        for k, x in pairs(v) do
            local kt = type(k)
            local is_index = kt == "number" and k >= 1 and k <= n and k == math.floor(k)
            if not is_index then
                local key
                if kt == "string" then
                    if k:match("^[%a_][%w_]*$") and not LUA_KEYWORDS[k] then key = k
                    else key = "[" .. string.format("%q", k) .. "]" end
                elseif kt == "number" then key = "[" .. numberText(k) .. "]"
                elseif kt == "boolean" then key = "[" .. tostring(k) .. "]"
                end
                local xt = type(x)
                if key and (xt == "string" or xt == "number" or xt == "boolean" or xt == "table") then
                    out[#out + 1] = key .. "="
                    serialize(x, out, depth + 1)
                    out[#out + 1] = ",\n"
                end
            end
        end
        out[#out + 1] = "}"
    else
        out[#out + 1] = "nil"
    end
end

-- The whole settings table of the index as Lua text, as LuaSettings reads it.
function Local.indexText(data)
    local out = { "-- Aleph's library index (aleph_local.lua). Made again by a library scan.\nreturn " }
    serialize(data, out, 0)
    out[#out + 1] = "\n"
    return table.concat(out)
end

-- Writes `text` to `file`: to a new file first, put in place of the old one
-- once complete, so a crash or a full disk never leaves half an index.
function Local.writeIndexFile(file, text)
    local tmp = file .. ".new"
    local f, err = io.open(tmp, "wb")
    if not f then return false, err end
    local ok, werr = f:write(text)
    local closed, cerr = f:close()
    if ok and not closed then ok, werr = false, cerr end
    if not ok then os.remove(tmp); return false, werr end
    local renamed, rerr = os.rename(tmp, file)
    if not renamed then os.remove(tmp); return false, rerr end
    return true
end

local writer_pid, writer_again

-- 1.3.73: the index is written in a background process (a copy of KOReader).
-- With little memory left it waits: crash.log 25 Nov, the Paperwhite started
-- one at 69 MB free as it went to sleep and KOReader was killed minutes
-- later. The index stays marked unwritten and is tried again after a
-- minute, up to Local.WRITE_WAITS times; then it is written anyway. (When
-- KOReader quits there is no background process: it is written at once.)
Local.WRITE_MIN_KB = 100 * 1024
Local.WRITE_WAIT = 60
Local.WRITE_WAITS = 5
local write_waits, write_retry = 0, false
local ack_serial, write_fails = 0, 0
Local.WRITE_FAILS = 4

-- The background writer has finished: writes again if asked to meanwhile.
-- (Looked for once a second, so it does not linger as a finished process:
-- aleph_job.lua.)
local function written(pid)
    if writer_pid ~= pid then return end
    writer_pid = nil
    if writer_again and shared then
        writer_again = false
        shared:saveIndex()
    end
end

function Local:saveIndex(opts)
    self.cache:saveSetting("books", self.books)
    local file = self.cache.file
    if type(file) ~= "string" then
        -- Not a file of ours (a test's stand-in): its own writer.
        self._index_dirty = nil
        if self.cache.flush then self.cache:flush() end
        return true
    end
    local Job = require("aleph_job")
    if not (opts and opts.wait) and Job.available() then
        if writer_pid and not Job.finished(writer_pid) then
            -- One is being written: this one follows when it is done.
            writer_again = true
            self._index_dirty = true
            return true
        end
        if write_waits < Local.WRITE_WAITS and require("aleph_mem").low(Local.WRITE_MIN_KB) then
            write_waits = write_waits + 1
            self._index_dirty = true
            pcall(function()
                require("logger").info("Aleph: library index not written now, memory low:",
                    require("aleph_mem").describe(), "left; try", write_waits, "of", Local.WRITE_WAITS)
            end)
            if not write_retry then
                write_retry = true
                require("ui/uimanager"):scheduleIn(Local.WRITE_WAIT, function()
                    write_retry = false
                    Local.flushIfDirty()
                end)
            end
            return true
        end
        write_waits = 0
        local data = self.cache.data
        -- 1.3.963: the writer says it is done by writing an acknowledgment
        -- with its own number after the index is in place; what was changed
        -- meanwhile (a later generation) stays unwritten, and a failure is
        -- tried again a few times, not taken for success.
        ack_serial = ack_serial + 1
        local op = os.time() .. "-" .. ack_serial .. "-" .. math.random(1000000)
        local ack_file = file .. ".ack"
        os.remove(ack_file)
        local gen = self._gen or 0
        local pid = Job.start(function()
            if Local.writeIndexFile(file, Local.indexText(data)) then
                local h = io.open(ack_file, "wb")
                if h then h:write(op); h:close() end
            end
        end)
        if pid then
            writer_pid = pid
            self._index_dirty = true
            Job.watch(pid, { on_done = function()
                local h = io.open(ack_file, "rb")
                local said = h and h:read("*a")
                if h then h:close() end
                os.remove(ack_file)
                if said == op then
                    write_fails = 0
                    if (self._gen or 0) > gen then writer_again = true end   -- one successor write
                    self._index_dirty = writer_again and true or nil
                else
                    self._index_dirty = true
                    write_fails = write_fails + 1
                    pcall(function() require("logger").warn("Aleph: library index not written (no acknowledgment), try", write_fails) end)
                    if write_fails < Local.WRITE_FAILS and not write_retry then
                        write_retry = true
                        require("ui/uimanager"):scheduleIn(Local.WRITE_WAIT * write_fails, function()
                            write_retry = false
                            Local.flushIfDirty()
                        end)
                    end
                end
                written(pid)
            end })
            return true
        end
    end
    local ok, err = Local.writeIndexFile(file, Local.indexText(self.cache.data))
    if ok then
        self._index_dirty = nil
    else
        self._index_dirty = true
        require("aleph_try").report("aleph_local.lua saveIndex", err)
    end
    return ok
end
function Local:markDirty()
    self.cache:saveSetting("books", self.books)
    self._gen = (self._gen or 0) + 1
    self._index_dirty = true
end
function Local.flushIfDirty()
    if shared and shared._index_dirty then return pcall(shared.saveIndex, shared) end
    return true
end

-- The library folders' own modification times, as one string: a file put
-- straight into one of them, or a new folder in it, changes it.
local function rootStamp(roots)
    local parts = {}
    for _i, dir in ipairs(roots or {}) do
        parts[#parts + 1] = tostring(dir) .. "@" .. tostring(lfs.attributes(dir, "modification") or 0)
    end
    return table.concat(parts, "|")
end

-- Whether the library should be scanned now: never scanned this session,
-- scanned more than Local.SCAN_EVERY seconds ago, or a library folder
-- changed since. In between, the book that closes is read again by itself
-- (Local.refreshClosing), so Home is right without a scan.
-- 1.3.97: 600 -> 3600. Each scan reads every book's sidecar (about 20 a
-- second, ~18 s of busy screen for 360 books); what changes between scans is
-- already caught: a book that closes is read again by itself, downloads and
-- Aleph sync start a scan of their own, and a change in a library folder's
-- own time starts one at once. Only the hourly backstop for files put deep in
-- a sub-folder is slower.
Local.SCAN_EVERY = 3600
function Local:scanDue(now)
    now = now or os.time()
    if not self.scanned_at then return true end
    if now - self.scanned_at >= Local.SCAN_EVERY or now < self.scanned_at then return true end
    return self.root_stamp ~= rootStamp(self.settings and self.settings.library_roots)
end

-- The metadata set by hand in KOReader (Book information > Set custom):
-- its file, or nil.
local function customFile(path)
    local file
    try(function() file = DocSettings:findCustomMetadataFile(path) end)
    return type(file) == "string" and file or nil
end

-- Where KOReader keeps the book's own settings (its sidecar) and when that
-- file last changed, as one string; "none" when the book has no sidecar.
-- The custom metadata file counts too: editing it changes the book's entry.
local function sidecarStamp(path)
    local file
    try(function()
        if DocSettings.findSidecarFile then file = DocSettings:findSidecarFile(path)
        elseif DocSettings.getSidecarFile then file = DocSettings:getSidecarFile(path) end
    end)
    local stamp = "none"
    if type(file) == "string" then
        local modified = lfs.attributes(file, "modification")
        if modified then stamp = file .. "@" .. modified end
    end
    local custom = customFile(path)
    local custom_mod = custom and lfs.attributes(custom, "modification")
    if custom_mod then stamp = stamp .. "|" .. custom .. "@" .. custom_mod end
    return stamp
end

-- ------------------------------------------------------------ comic books
-- KOReader reads no metadata from comic archives (CBZ and the like), so a
-- comic shows as its file name. Most comic tools write a ComicInfo.xml inside
-- the archive; this reads its title, series, number, writers, genres and
-- summary. Read once per file (kept in the index until the file changes).
local COMIC_FORMATS = { cbz = true, cbr = true, cb7 = true, cbt = true }
Local.COMIC_FORMATS = COMIC_FORMATS

local function xmlField(xml, name)
    local v = xml:match("<" .. name .. "[^>]*>(.-)</" .. name .. ">")
    if not v then return nil end
    v = v:gsub("^%s*<!%[CDATA%[(.-)%]%]>%s*$", "%1")
    v = util.trim(unescape(v))
    return v ~= "" and v or nil
end

local function listOf(...)
    local out, seen = {}, {}
    for _i, value in ipairs({ ... }) do
        for item in tostring(value or ""):gmatch("[^,;]+") do
            item = util.trim(item)
            if item ~= "" and not seen[item:lower()] then seen[item:lower()] = true; out[#out + 1] = item end
        end
    end
    return out
end

-- ComicInfo.xml's text as KOReader-style props (title, authors, series,
-- series_index, keywords, description, language); nil when there is none.
function Local.parseComicInfo(xml)
    if type(xml) ~= "string" or not xml:find("<ComicInfo", 1, true) then return nil end
    local props = {}
    local series = xmlField(xml, "Series")
    local number = xmlField(xml, "Number")
    local volume = xmlField(xml, "Volume")
    props.series = series
    props.series_index = tonumber(number) or tonumber(volume)
    local title = xmlField(xml, "Title")
    if not title and series then
        -- An issue with no title of its own: "Saga #12".
        if number then title = series .. " #" .. number
        elseif volume then title = series .. " " .. volume end
    end
    props.title = title
    local writers = listOf(xmlField(xml, "Writer"))
    if #writers == 0 then writers = listOf(xmlField(xml, "Penciller")) end
    if #writers > 0 then props.authors = table.concat(writers, "\n") end
    local tags = listOf(xmlField(xml, "Genre"), xmlField(xml, "Tags"))
    if #tags > 0 then props.keywords = table.concat(tags, "\n") end
    props.description = xmlField(xml, "Summary")
    props.language = xmlField(xml, "LanguageISO")
    local year = tonumber(xmlField(xml, "Year"))
    if year and year >= 1000 and year <= 2200 then props.year = math.floor(year) end
    if not next(props) then return nil end
    return props
end

-- The ComicInfo.xml inside a comic archive, as props, or false when it has
-- none (so the archive is not opened again).
function Local.comicInfo(path)
    local ok, result = pcall(function()
        local Archiver = require("ffi/archiver")
        local arc = Archiver.Reader:new()
        if not arc:open(path) then return false end
        local key
        for entry in arc:iterate() do
            local name = entry.path:match("([^/\\]+)$") or entry.path
            if entry.mode == "file" and name:lower() == "comicinfo.xml" and entry.size > 0 and entry.size < 1048576 then
                key = entry.path
                break
            end
        end
        local xml = key and arc:extractToMemory(key)
        arc:close()
        return xml and Local.parseComicInfo(xml) or false
    end)
    return ok and result or false
end

-- The page count (Calibre's, else KOReader's) and the release year, for the
-- library's filters. A book's OPF is read once per file (kept in book.opf,
-- false when there is nothing).
-- read: whether to open the book's OPF (Settings > Library > Extra
-- filters); without it, only what is known already is used.
function Local:extraFilters()
    return type(self.settings) == "table" and (self.settings.extra_filters == true or self.settings.library_dates == true)
end

function Local.fillOpf(book, path, koreader_pages, read)
    if book.opf == nil and read then
        local ok, info = pcall(function() return require("aleph_pages").bookInfo(path) end)
        book.opf = (ok and info and (info.pages or info.year or info.isbn)) and info or false
    end
    local opf = book.opf or {}
    book.koreader_pages = koreader_pages
    book.pages = opf.pages or koreader_pages
    book.year = opf.year or (book.comic and book.comic.year) or nil
end

-- What a book shows: the props KOReader stored for it (or read from it), the
-- gaps filled from a comic's ComicInfo.xml, then the metadata set by hand in
-- KOReader on top, as KOReader's own book information does.
local PROP_KEYS = { "title", "authors", "series", "series_index", "language", "keywords", "description" }
local function blank(v) return v == nil or v == "" end
function Local.mergeProps(base, comic, custom)
    local props = {}
    for k, v in pairs(base or {}) do props[k] = v end
    for _i, k in ipairs(PROP_KEYS) do
        if blank(props[k]) and comic and not blank(comic[k]) then props[k] = comic[k] end
        if custom and not blank(custom[k]) then props[k] = custom[k] end
    end
    if blank(props.title) then props.title = nil end
    return props
end
Local.sidecarStamp = sidecarStamp

-- What a scan compares to tell whether the board needs drawing again.
local function sameBook(a, b)
    return a.title == b.title and a.readStatus == b.readStatus and a.mark == b.mark and a.progressPercentage == b.progressPercentage
        and a.rating == b.rating and a.last_open == b.last_open and #(a.highlights or {}) == #(b.highlights or {})
        and a.series == b.series and a.seriesIndex == b.seriesIndex
        and #(a.genres or {}) == #(b.genres or {})
end
Local.sameBook = sameBook

-- 1.3.923: entries made before this, from an EPUB's OPF, had no description or
-- tags; those lacking either are read again, once.
-- 1.3.933: those whose title names another book than the file name does (the
-- title of a file since replaced) are read once more too.
-- 1.5.12: those with no series are read once more, for the EPUB 3 series
-- (belongs-to-collection) that was not read before (GitHub issue 21).
local PROPS_VERSION = 4
-- 1.4.80: highlights keep their colour (for Highlight of the day's colours):
-- a book with highlights kept from before is read again once.
-- 1.5.13: and where they are in the book (pos, page), for Open in book.
local HL_VERSION = 3

local function otherTitle(path, title, authors)
    if type(authors) == "table" then authors = table.concat(authors, "\n") end
    return require("aleph_repair").holdsOther(path, title, authors)
end

-- 1.3.933: a saved title that contradicts the file name gives way to the
-- file's own details, when those agree with the name. A file replaced over an
-- older one kept the older book's title in its sidecar.
local function fileDetails(path, props)
    if not (props and otherTitle(path, props.title, props.authors)) then return props end
    local ok, opf = pcall(function() local Pages = require("aleph_pages"); return Pages.propsFromOpf(Pages.epubOpf(path)) end)
    if not (ok and opf and opf.authors) or otherTitle(path, opf.title, opf.authors) then return props end
    local out = {}
    for k, v in pairs(props) do out[k] = v end
    for _i, k in ipairs({ "title", "authors", "language", "description", "keywords", "series", "series_index", "identifiers" }) do
        out[k] = opf[k]
    end
    return out
end

-- 1.5.14: a comic with no series of its own (no ComicInfo.xml, or one
-- without a series) is given one from its title or file name, so its
-- chapters make one series: "Naruto - Vol. 1, Ch. 2 - Masashi Kishimoto" is
-- "Naruto", number 2. The number is the chapter's (or issue's), else the
-- volume's, else a number at the end ("One Piece 001"); a letter after it
-- ("Ch. 1a") adds a hundredth per letter. Kept only in Aleph's library
-- (book.series_guessed), never written to the book.
local VOL_MARKS = { "vol%.?%s*", "volume%s*", "v", "tome%s*", "tomo%s*", "том%s*", "Том%s*", "т%.%s*", "Т%.%s*" }
local CH_MARKS = { "ch%.?%s*", "chapter%s*", "chap%.?%s*", "c", "#%s*", "issue%s*", "no%.%s*", "cap%.?%s*", "глава%s*", "Глава%s*", "гл%.%s*" }
local NUM = "(%d+%.?%d*)(%a?)"

local function markNumber(low, marks)
    local best, num, letter
    for _i, m in ipairs(marks) do
        local at, _e, n, l = low:find("[^%w]" .. m .. NUM)
        if at and (not best or at < best) then best, num, letter = at, n, l end
    end
    if not best then return nil end
    local value = tonumber((num:gsub("%.$", "")))
    if value and letter and letter ~= "" then value = value + (letter:lower():byte() - 96) / 100 end
    return best, value
end

function Local.guessComicSeries(title)
    if type(title) ~= "string" then return nil end
    local t = title:gsub("%.[Cc][Bb][ZzRrTt7]$", ""):gsub("_", " ")
    -- Trailing bits in brackets: "(2019)", "[Digital]".
    local prev
    repeat prev = t; t = t:gsub("%s*%b()%s*$", ""):gsub("%s*%b[]%s*$", "") until t == prev
    local low = " " .. t:lower()
    local vat, vol = markNumber(low, VOL_MARKS)
    local cat, ch = markNumber(low, CH_MARKS)
    local cut, index
    if vat or cat then
        cut = math.min(vat or math.huge, cat or math.huge)
        index = ch or vol
    else
        local head, n = t:match("^(.-)[%s%-]+(%d+%.?%d*)%s*$")
        if not head then return nil end
        cut, index = #head + 2, tonumber((n:gsub("%.$", "")))
    end
    if cut - 2 < 1 then return nil end
    local series = t:sub(1, cut - 2):gsub("[%s%-,%.:;~]+$", ""):gsub("^%s+", "")
    if series == "" or not series:find("%S") then return nil end
    return series, index
end

-- Sets or clears a comic's guessed series (again on every scan: cheap).
function Local.applyComicSeries(b)
    if type(b) ~= "table" then return b end
    if b.series_guessed then b.series, b.seriesIndex, b.series_guessed = nil, nil, nil end
    if blank(b.series) and Local.isComic(b) then
        local series, index = Local.guessComicSeries(b.title)
        if not series and type(b.path) == "string" then series, index = Local.guessComicSeries(b.path:match("([^/]+)$")) end
        if series then b.series, b.seriesIndex, b.series_guessed = series, index, true end
    end
    return b
end

-- 1.5.14: the Comics list with each series of two or more comics as one
-- entry ({ group = true, series_of, members, group_first, ... }), where its
-- first comic in the list stood. Its state: read when all are, reading when
-- any is read or begun (progress: the share read), else unread.
function Local.groupComics(books)
    local count = {}
    for _i, b in ipairs(books or {}) do
        if not blank(b.series) then count[b.series] = (count[b.series] or 0) + 1 end
    end
    local out, groups = {}, {}
    for _i, b in ipairs(books or {}) do
        local name = b.series
        if not blank(name) and count[name] >= 2 then
            local g = groups[name]
            if not g then
                g = { group = true, id = "comics-series:" .. name, title = name, series_of = name, members = {},
                    authors = b.authors, format = b.format }
                groups[name] = g
                out[#out + 1] = g
            end
            g.members[#g.members + 1] = b
        else
            out[#out + 1] = b
        end
    end
    for _name, g in pairs(groups) do
        local n, read, sum, begun = #g.members, 0, 0, false
        local first
        for _i, b in ipairs(g.members) do
            if not first or (tonumber(b.seriesIndex) or math.huge) < (tonumber(first.seriesIndex) or math.huge) then first = b end
            local done = b.readStatus == "read"
            if done then read = read + 1 end
            local pct = done and 100 or (tonumber(b.progressPercentage) or 0)
            if pct > 0 then begun = true end
            sum = sum + pct
            if (b.last_open or 0) > (g.last_open or 0) then g.last_open, g.lastReadAt = b.last_open, b.lastReadAt end
            if b.finishedOn and (not g.finishedOn or tostring(b.finishedOn) > tostring(g.finishedOn)) then g.finishedOn = b.finishedOn end
            if (b.added or 0) > (g.added or 0) then g.added = b.added end
        end
        g.group_first, g.count = first, n
        if read == n then g.readStatus = "read"; g.progressPercentage = 100
        elseif begun then g.readStatus = "reading"; g.progressPercentage = math.floor(sum / n + 0.5)
        else g.readStatus = "unread"; g.progressPercentage = 0; g.finishedOn = nil end
        if g.readStatus ~= "read" then g.finishedOn = nil end
    end
    return out
end

function Local:readBook(path, attr, history, old)
    local open_here = self.ui and self.ui.document and self.ui.document.file == path
    -- Neither the book nor its sidecar changed since the last scan: the entry
    -- stands as it is (reading a sidecar is the slow part of a scan).
    local stamp = not open_here and sidecarStamp(path) or nil
    local epub = path:lower():match("%.epub$") ~= nil
    local stale = epub and old ~= nil and (
        ((old.dv or 1) < 2 and (blank((old.props or {}).description) or blank((old.props or {}).keywords)))
        or ((old.dv or 1) < 3 and otherTitle(path, old.title, old.authors))
        or ((old.dv or 1) < 4 and blank(old.series) and blank((old.props or {}).series)))
    local hl_old = old ~= nil and type(old.highlights) == "table" and #old.highlights > 0 and (old.hv or 1) < HL_VERSION
    if not stale and not hl_old and stamp and old and old.sidecar == stamp and old.modified == attr.modification and old.size == attr.size then
        old.last_open = history[path] or 0
        old.lastReadAt = iso(history[path])
        -- Entries from before the page count and release year were kept:
        -- read once, and the index saved.
        if old.opf == nil and self:extraFilters() then
            Local.fillOpf(old, path, old.koreader_pages, true)
            old._refreshed = true
        end
        return Local.applyComicSeries(old)
    end
    local ds = open_here and self.ui.doc_settings or DocSettings:open(path)
    local props = ds:readSetting("doc_props")
    local cached = old and old.modified == attr.modification and old.size == attr.size
    local untitled = not props or blank(props.title)
    -- 1.3.923: an EPUB whose stored details lack a description or tags (stored
    -- from an older file, since replaced) has the gaps filled from its OPF.
    if untitled or (epub and (blank(props.description) or blank(props.keywords))) then
        -- No title stored (a book never opened, or one whose file has none):
        -- the cached entry's, or what KOReader's book information has.
        local fallback = cached and not stale and old.props or nil
        if not fallback then
            -- 1.3.78 (diagnostic, crash.log 25 Nov 13:06: the scan opens books
            -- here, about one a second): why this book is opened, five times a session.
            Local._props_opened = (Local._props_opened or 0) + 1
            if Local._props_opened <= 5 or Local._props_opened % 50 == 0 then
                pcall(function() require("logger").info("Aleph: scan opens a book for its details (" .. Local._props_opened .. "):",
                    path, "- earlier entry:", old and "yes" or "no", "- sidecar:", tostring(stamp), "was", old and tostring(old.sidecar) or "-",
                    "- file changed:", tostring(old and (old.modified ~= attr.modification or old.size ~= attr.size))) end)
            end
            -- 1.3.79: an EPUB's details are read from its OPF (milliseconds), not by
            -- opening the book (about a second each: 400 books never finished a scan).
            if path:lower():match("%.epub$") then
                -- The archive library's memory is not Lua's, so Lua's collector
                -- does not see it pile up: collected every 25 books (the scan of
                -- 950 books took KOReader from 91 to 285 MB, crash.log 25 Nov 13:32).
                Local._opf_reads = (Local._opf_reads or 0) + 1
                if Local._opf_reads % 25 == 0 then collectgarbage() end
                local okp, opf = pcall(function() return require("aleph_pages").propsFromOpf(require("aleph_pages").epubOpf(path)) end)
                if okp and opf then fallback = opf end
            end
            if not fallback and untitled then
                local Info = require("apps/filemanager/filemanagerbookinfo")
                local ok, got = pcall(Info.getDocProps, {ui = self.ui or {}}, path)
                fallback = ok and got or nil
            end
        end
        if fallback then
            local merged = {}
            for k, v in pairs(fallback) do merged[k] = v end
            for k, v in pairs(props or {}) do if not blank(v) then merged[k] = v end end
            props = merged
        end
    end
    props = props or {}
    if epub then props = fileDetails(path, props) end
    -- A comic's ComicInfo.xml, read once per file.
    local ext = (path:match("%.([^%.]+)$") or ""):lower()
    local comic = nil
    if COMIC_FORMATS[ext] then
        if cached and old.comic ~= nil then comic = old.comic else comic = Local.comicInfo(path) end
    end
    local custom = nil
    local custom_path = customFile(path)
    if custom_path then
        try(function() custom = DocSettings.openSettingsFile(custom_path):readSetting("custom_props") end)
        if type(custom) ~= "table" then custom = nil end
    end
    props = Local.mergeProps(props, comic or nil, custom)
    local summary = ds:readSetting("summary", {})
    local progress = tonumber(ds:readSetting("percent_finished")) or 0
    local status = summary.status
    if status == "complete" then status = "read"
    elseif status == "abandoned" then status = "on_hold"
    elseif status == "new" then status = "unread"
    elseif status == "reading" or progress > 0 then status = "reading"
    else status = "unread" end
    local mark = Local.markOf(summary, status)
    local book = { id = path, path = path, title = props.title or path:match("([^/]+)$"),
        authors = names(props.authors), series = props.series, seriesIndex = tonumber(props.series_index),
        props = props, comic = comic, modified = attr.modification, size = attr.size,
        added = old and old.added or os.time(), last_open = history[path] or 0,
        lastReadAt = iso(history[path]), progressPercentage = math.max(0, math.min(100, progress * 100)),
        readStatus = status, rating = Local.ratingOf(summary),
        mark = mark,
        finishedOn = (status == "read" and summary.modified) or (mark == "rereading" and summary.aleph_finished) or nil,
        format = (path:match("%.([^%.]+)$") or ""):upper(),
        md5 = ds:readSetting("partial_md5_checksum"), highlights = {}, sidecar = stamp,
        dv = PROPS_VERSION, hv = HL_VERSION, _refreshed = stale or nil }
    local koreader_pages = tonumber(ds:readSetting("doc_pages"))
    if cached and old.opf ~= nil then book.opf = old.opf end
    Local.fillOpf(book, path, koreader_pages, self:extraFilters())
    if comic and comic.year then book.year = book.year or comic.year end
    local ok_genres, genres = pcall(bookGenres, props, path)
    book.genres = ok_genres and genres or {}
    -- KOReader's current annotation format; legacy highlights remain readable too.
    for _i, a in ipairs(ds:readSetting("annotations", {})) do
        if a.pos0 and a.text and a.text ~= "" then
            book.highlights[#book.highlights+1] = {text = a.text, note = a.note, bookId = path,
                bookTitle = book.title, chapter = a.chapter, chapterTitle = a.chapter, datetime = a.datetime,
                color = a.color, pos = a.pos0, page = a.page}
        end
    end
    if #book.highlights == 0 then
        for page_no, page in pairs(ds:readSetting("highlight", {})) do
            for _i, a in pairs(page) do
                if type(a) == "table" and a.text then
                    book.highlights[#book.highlights+1] = {text = a.text, note = a.note, bookId = path, bookTitle = book.title,
                        chapter = a.chapter, chapterTitle = a.chapter, datetime = a.datetime, color = a.color,
                        pos = a.pos0, page = page_no}
                end
            end
        end
    end
    return Local.applyComicSeries(book)
end

-- Aleph modification, 2026-12-05 (1.3.955): a long scan saves and shows what
-- it has found as it goes (it kept nothing until the end, so one closed part
-- way started over): first after SHOW_AFTER seconds, then every SHOW_EVERY,
-- and when it is stopped. Books are only added or brought up to date then;
-- those gone are taken out when the whole scan is done.
Local.SHOW_AFTER = 15
Local.SHOW_EVERY = 60

-- 1.3.960: real time, not the processor's: a slow storage read (waiting, not
-- computing) counted as nothing, so the screen could wait for seconds.
function Local.nowMs()
    local ok, t = pcall(function() local time = require("ui/time"); return time.to_ms(time.now()) end)
    return ok and tonumber(t) or math.floor(os.clock() * 1000)
end

-- Coroutine yields after about 100 ms of real time, keeping scans cancellable.
-- The books gone are dropped only when the complete scan succeeds.
function Local:scanCoroutine()
    return coroutine.create(function()
        pcall(function() require("aleph_mem").mark("library scan") end)
        local history, old, seen, result = {}, {}, {}, {}
        local before = {}
        local added = false
        for _i, b in ipairs(self.books) do
            old[b.path] = b
            before[b.path] = { genres = b.genres, title = b.title, readStatus = b.readStatus, progressPercentage = b.progressPercentage,
                rating = b.rating, last_open = b.last_open, highlights = b.highlights, series = b.series, seriesIndex = b.seriesIndex }
        end
        -- changed: the board must be drawn again; dirty: the index file must
        -- be saved (a book read again, e.g. for its new sidecar stamp).
        local changed, dirty = false, false
        for _i, h in ipairs(require("readhistory").hist or {}) do history[h.file] = h.time end
        self.errors = {}
        -- Yield to the UI only after ~100 ms of work. Yielding after every entry
        -- cost a 10 ms timer round trip per file, which dominated large scans.
        local slice = Local.nowMs()
        -- 1.3.955: new or changed files read since the last save.
        local unsaved, since, gap = 0, os.time(), Local.SHOW_AFTER
        local function keep(now)
            if unsaved == 0 or not (now or os.time() - since >= gap) then return end
            local list, have = {}, {}
            for _i, b in ipairs(result) do list[#list + 1] = b; have[b.path] = true end
            for _i, b in ipairs(self.books) do
                if not have[b.path] then list[#list + 1] = b end
            end
            sortByKey(list, lowerTitle)
            self.books = list
            self:touch()
            self:saveIndex()
            unsaved, since, gap = 0, os.time(), Local.SHOW_EVERY
            self.partial_saves = (self.partial_saves or 0) + 1
            pcall(function() require("logger").info("Aleph: library scan so far:", #result, "files read,", #list, "books saved") end)
        end
        -- For a scan stopped part way (the library closed): what it has is kept.
        self.keepScan = function() keep(true) end
        local function tick()
            if Local.nowMs() - slice >= 100 then
                keep()
                coroutine.yield(#result)
                slice = Local.nowMs()
            end
        end
        local function add(path)
            if seen[path] then return end
            seen[path] = true
            local attr = lfs.attributes(path)
            if attr and attr.mode == "file" and Registry:hasProvider(path) and not Registry:isImageFile(path) then
                local ok, book = pcall(self.readBook, self, path, attr, history, old[path])
                if ok then
                    result[#result+1] = book
                    if not changed and not (before[path] and sameBook(before[path], book)) then changed = true end
                    if not old[path] then added = true end
                    local was_read = old[path]
                    if not was_read or was_read.modified ~= book.modified or was_read.size ~= book.size then unsaved = unsaved + 1 end
                    -- 1.5.12: a changed file with no sidecar too (its new date
                    -- was never saved, so every scan read it again).
                    if not old[path] or (book ~= old[path] and (book.sidecar ~= old[path].sidecar
                        or book.modified ~= old[path].modified or book.size ~= old[path].size)) then dirty = true end
                    -- An entry read again keeps the cover found for the same file.
                    local was = old[path]
                    if was and book ~= was and was.modified == book.modified and was.size == book.size then
                        book.cover_path = book.cover_path or was.cover_path
                        book.cover_checked = book.cover_checked or was.cover_checked
                    end
                    if book._refreshed then book._refreshed = nil; dirty = true end
                else
                    self.errors[#self.errors+1] = path .. ": " .. tostring(book)
                    if old[path] then result[#result+1] = old[path] end
                end
            end
            tick()
        end
        local function walk(dir)
            local ok, iter, obj = pcall(lfs.dir, dir)
            if not ok then error("Cannot read library folder: " .. dir) end
            local aside = {}
            for name in iter, obj do
                if name:sub(1,1) ~= "." and not name:match("%.sdr$") then
                    local path = dir:gsub("/$", "") .. "/" .. name
                    local mode = lfs.symlinkattributes(path, "mode")
                    if mode == "directory" then walk(path)
                    elseif mode == "file" then
                        add(path)
                        if name:match("%.aleph%-old$") then aside[#aside + 1] = path:sub(1, -11) end
                    end
                end
                tick()
            end
            -- 1.3.927: a book a cut-short update left under another name
            -- (not one being downloaded now).
            local CW = package.loaded["aleph_cweb"]
            for _i, path in ipairs(aside) do
                if not (CW and CW.downloading(path)) then
                    local ok_r, back = pcall(function() return require("aleph_safety").restoreAside(path) end)
                    if ok_r and back then add(path) end
                end
            end
        end
        for _i, dir in ipairs(self.settings.library_roots or {}) do walk(dir) end
        -- History contributes existing books even outside the selected folders.
        for path in pairs(history) do add(path) end
        -- Books added or removed: the index is written at once (a new book's
        -- details are dear to read again). Otherwise it is only marked.
        local structural = added or #result ~= #self.books
        if #result ~= #self.books then changed = true end
        self.last_scan_changed = changed
        self.keepScan = nil
        self.scanned_at = os.time()
        -- 1.3.81: what the scan left behind is freed, and the memory said in crash.log.
        collectgarbage()
        pcall(function() require("aleph_mem").markEnd("library scan") end)
        pcall(function() require("logger").info("Aleph: library scan done:", #result, "books;", require("aleph_mem").describe()) end)
        -- 1.4.42: thumbnails no book here uses any more, once a day.
        if #self.errors == 0 and #result > 0 and os.time() - (self.thumbs_pruned_at or 0) >= Local.PRUNE_EVERY then
            self.thumbs_pruned_at = os.time()
            pcall(Local.pruneThumbs, result)
        end
        self.root_stamp = rootStamp(self.settings.library_roots)
        if not changed and #self.errors == 0 then
            -- Same books, same state: the index stands (already sorted) and
            -- nothing is redrawn. Books read again keep their new entries.
            if dirty then
                local fresh = {}
                for _i, b in ipairs(result) do fresh[b.path] = b end
                for i, b in ipairs(self.books) do self.books[i] = fresh[b.path] or b end
                -- New entries: the lists made from the old ones go.
                self:touch()
                self:markDirty()
            end
            try(require("aleph_finished_log").sync, self.books)
            return #result
        end
        sortByKey(result, lowerTitle)
        self.books = result
        self:touch()
        if structural then self:saveIndex() else self:markDirty() end
        -- Finished books are kept on record, for when their file is deleted.
        try(require("aleph_finished_log").sync, result)
        return #result
    end)
end

-- The book open in the reader, as it closes: its entry is made again from
-- the reader's own settings (the position, status, rating and highlights
-- as they are now), so Home is right the first time it is drawn and no scan
-- of the whole library is needed to find what changed. False when there is
-- nothing to do it with: no library kept, or a book not in it (the scan
-- adds it).
function Local.refreshClosing(ui)
    local lib = shared
    if not lib or not ui or not ui.document or not ui.doc_settings then return false end
    local path = ui.document.file
    if type(path) ~= "string" then return false end
    local index
    for i, b in ipairs(lib.books) do
        if b.path == path then index = i; break end
    end
    if not index then return false end
    local attr = lfs.attributes(path)
    if not attr or attr.mode ~= "file" then return false end
    local old = lib.books[index]
    local history = {}
    for _i, h in ipairs(require("readhistory").hist or {}) do
        if h.file == path then history[path] = h.time; break end
    end
    if not history[path] then history[path] = os.time() end
    local settings_ui = lib.ui
    lib.ui = ui
    local ok, book = pcall(lib.readBook, lib, path, attr, history, old)
    lib.ui = settings_ui
    if not ok or type(book) ~= "table" then return false end
    if book ~= old then
        -- The sidecar as it stands (KOReader has just written it): the next
        -- scan finds the entry up to date.
        book.sidecar = sidecarStamp(path)
        if old.modified == book.modified and old.size == book.size then
            book.cover_path, book.cover_checked = old.cover_path, old.cover_checked
        end
        lib.books[index] = book
        -- Aleph modification, 2026-11-18: finished as it closed: a square of
        -- the Book bingo card (aleph_bingo.lua).
        if book.readStatus == "read" and old.readStatus ~= "read" then
            try(function() require("aleph_bingo").onFinished(book) end)
        end
        -- Aleph modification, 2026-11-18: a status set in the reader goes to
        -- Goodreads (aleph_gr.lua; it is sent once however often it is heard).
        if book.readStatus ~= old.readStatus then
            try(function() require("aleph_gr").statusChanged(path, book.readStatus,
                { rating = book.rating, finishedOn = book.finishedOn }) end)
        end
    end
    lib:touchState(lib.books[index])
    lib:markDirty()
    return true
end

-- KOReader's own collections (the ones File manager > Collections edits).
-- Newer KOReader keeps a collection as {path = item}, older as a list of items.
local function readCollections()
    local ok, RC = pcall(require, "readcollection")
    if not ok or type(RC) ~= "table" then return {} end
    if type(RC.coll) ~= "table" or next(RC.coll) == nil then
        if type(RC._read) == "function" then pcall(RC._read, RC) end
    end
    return type(RC.coll) == "table" and RC.coll or {}
end
local function collectionPaths(name)
    local set = {}
    local coll = readCollections()[name]
    for key, item in pairs(type(coll) == "table" and coll or {}) do
        local path = type(key) == "string" and key or (type(item) == "table" and item.file)
        if path then set[path] = true end
    end
    return set
end

-- How KOReader names a collection on screen ("favorites" is shown as Favorites).
local function collectionTitle(name)
    local ok, RC = pcall(require, "readcollection")
    if ok and type(RC) == "table" then
        if RC.getCollectionTitle then
            local ok2, title = pcall(RC.getCollectionTitle, RC, name)
            if ok2 and type(title) == "string" and title ~= "" then return title end
        end
        if name == RC.default_collection_name then return _("Favorites") end
    end
    return name
end
function Local:collectionTitle(name) return collectionTitle(name) end

-- Every collection with how many of the indexed books it holds.
function Local:collections()
    local result = {}
    for name in pairs(readCollections()) do
        local set, count = collectionPaths(name), 0
        for _i, b in ipairs(self.books) do if set[b.path] then count = count + 1 end end
        result[#result+1] = {name = name, title = collectionTitle(name), count = count}
    end
    sortByKey(result, lowerTitle)
    return result
end

-- The collections without counting their books: cheap enough for every draw.
function Local:collectionList()
    local result = {}
    for name in pairs(readCollections()) do result[#result+1] = {name = name, title = collectionTitle(name)} end
    sortByKey(result, lowerTitle)
    return result
end

-- The set of collection names a book is in.
-- 1.4.72: every path in KOReader's collections and the collections it is
-- in ({ [path] = { [name] = true } }), made in one pass, for callers that
-- look up many books at once (one collectionsOf
-- a book walked every collection again).
function Local:collectionIndex()
    local index = {}
    for name in pairs(readCollections()) do
        for path in pairs(collectionPaths(name)) do
            index[path] = index[path] or {}
            index[path][name] = true
        end
    end
    return index
end

function Local:collectionsOf(book)
    local out = {}
    for name in pairs(readCollections()) do
        if collectionPaths(name)[book.path] then out[name] = true end
    end
    return out
end

-- Puts a book in a collection or takes it out, through KOReader's own
-- collections so the file browser shows the same.
function Local:setInCollection(book, name, member)
    local ok, RC = pcall(require, "readcollection")
    if not ok or type(RC) ~= "table" then error("KOReader's collections are not available") end
    readCollections()
    if member then
        if not RC.addItem then error("This KOReader cannot add to collections") end
        RC:addItem(book.path, name)
    else
        if not RC.removeItem then error("This KOReader cannot remove from collections") end
        RC:removeItem(book.path, name)
    end
    -- KOReader's versions differ on whether the change is written by itself;
    -- writing it again does no harm.
    if not pcall(RC.write, RC, {[name] = true}) then pcall(RC.write, RC, name) end
end

-- For a set of books: how many of them are in each collection, by name.
function Local:collectionCounts(books)
    local counts = {}
    for name in pairs(readCollections()) do
        local set, n = collectionPaths(name), 0
        for _i, b in ipairs(books) do if set[b.path] then n = n + 1 end end
        counts[name] = n
    end
    return counts
end

-- Puts many books in a collection or takes them out, writing it once.
function Local:setManyInCollection(books, name, member)
    local ok, RC = pcall(require, "readcollection")
    if not ok or type(RC) ~= "table" then error("KOReader's collections are not available") end
    readCollections()
    local fn = member and RC.addItem or RC.removeItem
    if not fn then error("This KOReader cannot change collections") end
    for _i, book in ipairs(books) do fn(RC, book.path, name) end
    if not pcall(RC.write, RC, {[name] = true}) then pcall(RC.write, RC, name) end
end

function Local:createCollection(name)
    local ok, RC = pcall(require, "readcollection")
    if not ok or type(RC) ~= "table" or not RC.addCollection then error("KOReader's collections are not available") end
    readCollections()
    if RC.coll and RC.coll[name] then return end
    RC:addCollection(name)
end

-- Aleph modification, 2026-11-19: renaming and deleting a collection
-- (held in the Collection list), through KOReader's own collections.
-- Favorites, KOReader's own, is neither.
function Local.isFavorites(name)
    local ok, RC = pcall(require, "readcollection")
    return ok and type(RC) == "table" and name == RC.default_collection_name or false
end

function Local:renameCollection(name, new_name)
    local ok, RC = pcall(require, "readcollection")
    if not ok or type(RC) ~= "table" or not RC.renameCollection then error("This KOReader cannot rename collections") end
    readCollections()
    if Local.isFavorites(name) then error("Favorites cannot be renamed") end
    if RC.coll[new_name] then error("A collection of that name already exists") end
    RC:renameCollection(name, new_name)
    if not pcall(RC.write, RC, { [name] = true, [new_name] = true }) then pcall(RC.write, RC) end
end

function Local:deleteCollection(name)
    local ok, RC = pcall(require, "readcollection")
    if not ok or type(RC) ~= "table" or not RC.removeCollection then error("This KOReader cannot delete collections") end
    readCollections()
    if Local.isFavorites(name) then error("Favorites cannot be deleted") end
    RC:removeCollection(name)
    if not pcall(RC.write, RC, { [name] = true }) then pcall(RC.write, RC) end
end

-- Every file format in the library with its number of books.
-- comics: as in Local:query ("only", "exclude" or nil).
function Local:formats(comics)
    local counts, result = {}, {}
    for _i, b in ipairs(self.books) do
        if b.format and b.format ~= "" and (not comics or (comics == "only") == Local.isComic(b)) then counts[b.format] = (counts[b.format] or 0) + 1 end
    end
    for name, count in pairs(counts) do result[#result+1] = {name = name, count = count} end
    table.sort(result, function(a, b) return a.name < b.name end)
    return result
end

-- What a search looks through, lower-cased, kept per book (weakly, so a
-- book dropped from the index takes it along) and redone when the title,
-- authors or series change.
local search_cache = setmetatable({}, { __mode = "k" })
local function searchText(b)
    local hit = search_cache[b]
    if hit and hit.title == b.title and hit.authors == b.authors and hit.series == b.series then return hit.text end
    local text = (b.title .. " " .. table.concat(b.authors or {}, "\n") .. " " .. (b.series or "")):lower()
    search_cache[b] = { title = b.title, authors = b.authors, series = b.series, text = text }
    return text
end

local function authorOf(b, name)
    for _i, a in ipairs(b.authors or {}) do
        if a == name then return true end
    end
    return false
end

-- Orders that read newest or biggest first unless `params.order` flips them.
local DESCENDING = {recently_added = true, last_read = true, recently_read = true, progress = true, published = true}

function Local:query(params)
    params = params or {}
    local out = {}
    local q = tostring(params.search or ""):lower()
    local members = params.collection and collectionPaths(params.collection) or nil
    local status = params.read_status or params.readStatus
    -- 1.4.101: hidden books left out, unless asked for.
    local hidden, show_hidden = self:hiddenSet(), params.hidden
    if show_hidden == "only" and not hidden then return {} end
    -- 1.5.13: "only" (Comics) or "exclude" (the Library list).
    local comics = params.comics
    -- The cheap tests first; the joined and lower-cased text only for a search
    -- or an author filter, and the search text kept per book between queries
    -- (not in the index file).
    for _i, b in ipairs(self.books) do
        local is_hidden = hidden and b.path and hidden[b.path] and true or false
        local match = (not hidden or show_hidden == "include" or (show_hidden == "only") == is_hidden)
            and (not params.ids or params.ids[b.id])
            and (not members or members[b.path])
            and (not status or status == "all" or b.readStatus == status)
            and (not params.series or b.series == params.series)
            and (not params.format or b.format == params.format)
            and (not comics or (comics == "only") == Local.isComic(b))
            and (not params.author or authorOf(b, params.author))
            and (q == "" or searchText(b):find(q, 1, true))
            and (not params.genre or hasGenre(b, params.genre))
            and (not params.language or Local.languageOf(b) == params.language)
            and (not params.pages or Local.inPages(b, params.pages))
            and (not params.released or Local.decadeOf(b) == params.released)
        if match then out[#out+1] = b end
    end
    local sort = params.sort or "title"
    local no_articles = sort == "series" and Local.seriesArticlesIgnored(self.settings)
    local descending = DESCENDING[sort] or false
    if params.order == "desc" then descending = true elseif params.order == "asc" then descending = false end
    local function key(b)
        if sort == "recently_added" then return b.added
        elseif sort == "last_read" or sort == "recently_read" then return b.last_open
        elseif sort == "progress" then return b.progressPercentage
        elseif sort == "published" then return tonumber(b.year) or 0
        elseif sort == "author" then return table.concat(b.authors or {}, ", "):lower() .. "\1" .. Local.withinAuthor(b)
        elseif sort == "author_last" then
            -- By the first author's surname ("Le Guin", "King"), then the
            -- whole name, then the title.
            local first = b.authors and b.authors[1] or ""
            return (Local.surnameOf(first) .. " " .. first):lower() .. "\1" .. Local.withinAuthor(b)
        elseif sort == "series" then
            -- By series, then volume; books outside a series come last.
            -- 1.4.19: the series without its article, like the Series list.
            local s = b.series and (no_articles and require("aleph_articles").sortName(b.series) or b.series:lower()) or "\255"
            return s .. "\1" .. string.format("%09.2f", b.seriesIndex or 0) .. "\1" .. b.title:lower()
        end
        if comics == "only" then return Local.naturalKey(b.title) end
        return b.title:lower()
    end
    local keys = {}
    for _i, b in ipairs(out) do keys[b] = key(b) end
    table.sort(out, function(a, b)
        local x, y = keys[a], keys[b]
        -- 1.3.951: by year published, books with no year last either way, and
        -- the books of one year by title.
        if sort == "published" then
            if x ~= y and (x == 0 or y == 0) then return y == 0 end
            if x == y and a.title:lower() ~= b.title:lower() then return a.title:lower() < b.title:lower() end
        end
        if x == y then return (a.path or a.id) < (b.path or b.id) end
        if descending then return x > y end
        return x < y
    end)
    return out
end

-- Authors or series as list entries: how many books, how many read or being
-- read, a few books to show as covers, and for a series who wrote it and the
-- state of each book in order. `sort` is "name", "name_desc" or "books". The
-- lists are built once per index and kept until the books change.
-- 1.4.1: inside one author, the books of a series stay together and in volume
-- order (by series name, then number); a book outside a series sorts by its
-- title among them. The title decides between equal numbers.
function Local.withinAuthor(b)
    local title = b.title:lower()
    if b.series and b.series ~= "" then
        return b.series:lower() .. "\1" .. string.format("%09.2f", tonumber(b.seriesIndex) or 0) .. "\1" .. title
    end
    return title .. "\1" .. string.format("%09.2f", 0) .. "\1" .. title
end

-- An author's surname, for sorting by last name: "Collins, Suzanne" and
-- "Suzanne Collins" both give "Collins"; "Martin Luther King Jr." gives
-- "King", "Ursula K. Le Guin" "Le Guin". A single name is its own surname.
local SUFFIXES = { jr = true, sr = true, ii = true, iii = true, iv = true, phd = true, md = true }
local PARTICLES = { le = true, la = true, de = true, du = true, des = true, del = true, della = true, di = true, da = true,
    van = true, von = true, der = true, den = true, ["st."] = true, st = true }
function Local.surnameOf(name)
    name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local before = name:match("^([^,]+),")
    if before and not SUFFIXES[(name:match(",%s*(.-)%.?$") or ""):lower()] then
        return (before:gsub("%s+$", ""))
    end
    local words = {}
    for w in name:gsub(",", " "):gmatch("%S+") do words[#words + 1] = w end
    while #words > 1 and SUFFIXES[words[#words]:lower():gsub("%.", "")] do table.remove(words) end
    local last = #words
    local first = last
    while first > 2 and PARTICLES[words[first - 1]:lower()] do first = first - 1 end
    if last == 0 then return name end
    return table.concat(words, " ", first, last)
end

function Local:groupEntries(kind, sort)
    sort = sort or "name"
    local cache = self._group_cache
    if not cache or cache.books ~= self.books or cache.count ~= #self.books then
        cache = { books = self.books, count = #self.books }
        self._group_cache = cache
    end
    local key = kind .. ":" .. sort
    if cache[key] then return cache[key] end
    local ListData = require("aleph_list_data")
    local by_name = cache[kind .. ":*"]
    if not by_name then
        local map, list = {}, {}
        for _i, b in ipairs(self:visible(self.books)) do
            local names = kind == "authors" and b.authors or { b.series }
            for _i, name in ipairs(names) do
                if name and name ~= "" then
                    local e = map[name]
                    if not e then
                        e = { title = name, books = {}, letter = ListData.letterOf(name) }
                        -- 1.4.19: a series under the letter after its article.
                        if kind == "series" and Local.seriesArticlesIgnored(self.settings) then
                            local Articles = require("aleph_articles")
                            e.sort_key = Articles.sortName(name)
                            e.letter = ListData.letterOf(Articles.withoutArticle(name))
                        end
                        if kind == "authors" then
                            local last = Local.surnameOf(name)
                            e.last_letter = ListData.letterOf(last)
                            e.last_key = (last .. " " .. name):lower()
                        end
                        map[name] = e
                        list[#list + 1] = e
                    end
                    e.books[#e.books + 1] = b
                end
            end
        end
        -- Each book's lower-cased series and title, once for every list.
        local low = {}
        local function lowOf(b)
            local l = low[b]
            if not l then l = { series = (b.series or ""):lower(), title = b.title:lower() }; low[b] = l end
            return l
        end
        for _i, e in ipairs(list) do
            local books = e.books
            table.sort(books, function(a, b)
                local la, lb = lowOf(a), lowOf(b)
                if kind == "authors" and la.series ~= lb.series then return la.series < lb.series end
                local ia, ib = tonumber(a.seriesIndex) or 1e9, tonumber(b.seriesIndex) or 1e9
                if ia ~= ib then return ia < ib end
                return la.title < lb.title
            end)
            e.count, e.readingCount, e.finishedCount = #books, 0, 0
            e.previewBooks = {}
            e.memberStates = {}
            local who, who_seen, series_count = {}, {}, {}
            for i, b in ipairs(books) do
                local state = ListData.stateOf(b)
                if state == "finished" then e.finishedCount = e.finishedCount + 1; e.memberStates[i] = "finished"
                elseif state == "reading" then e.readingCount = e.readingCount + 1; e.memberStates[i] = "reading"
                else e.memberStates[i] = "unread" end
                if i <= 3 then e.previewBooks[i] = b end
                local first = b.authors and b.authors[1]
                if first and not who_seen[first] then who_seen[first] = true; who[#who + 1] = first end
                if b.series and b.series ~= "" then series_count[b.series] = (series_count[b.series] or 0) + 1 end
            end
            if kind == "series" then e.authorNames = who
            else
                -- The series an author has the most books in, for the line under the name.
                local best, best_n
                for name, n in pairs(series_count) do
                    if not best_n or n > best_n or (n == best_n and name < best) then best, best_n = name, n end
                end
                e.seriesName = best
            end
        end
        sortByKey(list, function(e) return e.sort_key or e.title:lower() end, lowerTitle)
        cache[kind .. ":*"] = list
        by_name = list
    end
    local out = {}
    for i, e in ipairs(by_name) do out[i] = e end
    if sort == "last" or sort == "last_desc" then
        -- By surname (authors), then by the whole name.
        sortByKey(out, function(e) return e.last_key or e.title:lower() end, function(e) return e.title end)
        if sort == "last_desc" then
            for i = 1, math.floor(#out / 2) do out[i], out[#out - i + 1] = out[#out - i + 1], out[i] end
        end
    elseif sort == "name_desc" then
        for i = 1, math.floor(#out / 2) do out[i], out[#out - i + 1] = out[#out - i + 1], out[i] end
    elseif sort == "books" then
        -- Most books first, then by name.
        sortByKey(out, function(e) return -e.count end, lowerTitle)
    end
    cache[key] = out
    return out
end

function Local:groups(kind)
    local counts, result = {}, {}
    for _i, b in ipairs(self:visible(self.books)) do
        for _i, name in ipairs(kind == "authors" and b.authors or {b.series}) do
            if name and name ~= "" then counts[name] = (counts[name] or 0) + 1 end
        end
    end
    for name,count in pairs(counts) do result[#result+1] = {name = name, count = count} end
    sortByKey(result, lowerName)
    return result
end

-- Changes a book's summary (rating, status) in KOReader's own sidecar, the same
-- place the file browser and the reader keep it. A book open in the reader is
-- changed through the reader's settings so closing it does not undo the change.
function Local:saveSummary(book, change)
    local DocSettings = require("docsettings")
    local open = self.ui and self.ui.document and self.ui.document.file == book.path and self.ui.doc_settings
    local ds = open or DocSettings:open(book.path)
    local original = ds:readSetting("summary", {})
    -- 1.3.963: the change is made on a copy: the settings and the book are
    -- touched only once the file is really saved (KOReader's flush answers
    -- the folder it wrote to, and nothing when no write worked).
    local function clone(t)
        local out = {}
        for k, v in pairs(t) do out[k] = type(v) == "table" and clone(v) or v end
        return out
    end
    local summary = clone(type(original) == "table" and original or {})
    change(summary)
    ds:saveSetting("summary", summary)
    local flushed, result = pcall(function() return ds:flush() end)
    if not flushed or not result then
        ds:saveSetting("summary", original)
        pcall(function() require("aleph_try").report("aleph_local.lua saveSummary", tostring(result)) end)
        return original, false
    end
    -- The file browser keeps a copy of each book's status.
    try(function() require("ui/widget/booklist").setBookInfoCacheProperty(book.path, "status", summary.status) end)
    self:touchState()
    -- 1.3.48: Aleph sync sends it (finished, the stars, the date) to the other e-reader.
    if not open and G_reader_settings and G_reader_settings:readSetting("aleph_cloud_server") then
        try(function() require("aleph_cloud_sync").statusChanged(book.path) end)
    end
    return summary
end

-- KOReader keeps whole stars (summary.rating, 1 to 5); a half star is kept
-- beside it (summary.aleph_rating), with KOReader's own value the whole
-- stars below it, so KOReader's screens show 4 for 4.5. A rating changed
-- in KOReader since wins over Aleph's half.
function Local.ratingOf(summary)
    if type(summary) ~= "table" then return nil end
    local whole = tonumber(summary.rating)
    local exact = tonumber(summary.aleph_rating)
    if exact and math.floor(exact) == (whole or 0) then return exact end
    return whole
end

function Local:setRating(book, rating)
    rating = tonumber(rating)
    local _s, saved = self:saveSummary(book, function(summary)
        if not rating then
            summary.rating, summary.aleph_rating = nil, nil
        else
            local whole = math.floor(rating)
            summary.rating = whole >= 1 and whole or nil
            summary.aleph_rating = (rating ~= whole) and rating or nil
        end
    end)
    if saved == false then return false end
    book.rating = rating
    self:touchState(book)
    -- Aleph modification, 2026-11-18: the stars of a Read book, to Goodreads.
    if rating then try(function() require("aleph_gr").ratingChanged(book.path, rating) end) end
end

local STATUS_IN_SIDECAR = { unread = "new", reading = "reading", read = "complete", on_hold = "abandoned" }
-- 1.3.951: Rereading and Skimmed. KOReader has neither, so the sidecar keeps
-- KOReader's Reading or Finished with Aleph's own word beside it
-- (summary.aleph_status), ignored once KOReader's status no longer matches.
local MARKS = { rereading = "reading", skimmed = "read" }
function Local.markOf(summary, status)
    local mark = type(summary) == "table" and summary.aleph_status or nil
    return mark and MARKS[mark] == status and mark or nil
end
-- opts.bulk: one of many set at once (no question from Book bingo).
function Local:setStatus(book, chosen, opts)
    local mark = MARKS[chosen] and chosen or nil
    local status = MARKS[chosen] or chosen
    -- A book read again keeps the day it was first finished, so that it still
    -- counts for that year.
    local finished_before = mark == "rereading" and book.finishedOn or nil
    local again
    local summary, saved = self:saveSummary(book, function(summary)
        if mark == "rereading" and summary.status == "complete" then finished_before = summary.modified end
        -- 1.4.56: a book being read again, now Finished: it keeps its first
        -- finished day, and today is kept as a read again (below).
        local first = status == "read" and summary.aleph_status == "rereading"
            and type(summary.aleph_finished) == "string" and summary.aleph_finished or nil
        summary.status = STATUS_IN_SIDECAR[status]
        summary.aleph_status = mark
        summary.aleph_finished = finished_before
        if status == "read" then
            summary.modified = first or os.date("%Y-%m-%d")
            again = first and os.date("%Y-%m-%d") or nil
        end
    end)
    if saved == false then return false end
    if again then try(function() require("aleph_finished_log").addReread(book, again) end) end
    local was = book.readStatus
    book.readStatus = status
    book.mark = mark
    book.finishedOn = (status == "read" and summary.modified) or finished_before or nil
    self:touchState(book)
    try(require("aleph_finished_log").update, book)
    -- Aleph modification, 2026-11-18: a square of the Book bingo card.
    if status == "read" and was ~= "read" then
        try(function() require("aleph_bingo").onFinished(book, { no_ask = opts and opts.bulk }) end)
    end
    -- Aleph modification, 2026-11-18: and to Goodreads (aleph_gr.lua). Not
    -- for many books at once: that would date them all today.
    if status ~= was and not (opts and opts.bulk) then
        try(function() require("aleph_gr").statusChanged(book.path, status,
            { rating = book.rating, finishedOn = book.finishedOn }) end)
    end
end

-- Up to `limit` books sharing genres with `book`, best match first. Books of
-- the same series are left out (the series has its own link).
function Local:similar(book, limit)
    local mine, scored = {}, {}
    for _i, g in ipairs(book.genres or {}) do mine[g:lower()] = true end
    if next(mine) == nil then return {} end
    for _i, b in ipairs(self:visible(self.books)) do
        if b.id ~= book.id and not (book.series and b.series == book.series) then
            local score = 0
            for _i, g in ipairs(b.genres or {}) do
                if mine[g:lower()] then score = score + 1 end
            end
            if score > 0 then scored[#scored+1] = {book = b, score = score} end
        end
    end
    sortByKey(scored, function(e) return -e.score end, function(e) return e.book.title:lower() end)
    local out = {}
    for i = 1, math.min(limit or 5, #scored) do out[i] = scored[i].book end
    return out
end

-- Every genre (tag) in the library with the number of books that have it.
-- ------------------------------------------------ language, pages, released
-- A book's language by name ("English" for en, en-US, eng), or nil.
function Local.languageOf(b)
    local code = b.props and b.props.language
    if not code or code == "" then return nil end
    local ok, name = pcall(function() return require("aleph_language").name(code) end)
    return ok and name or code
end

-- Page-count bands for the filter: id, label, lowest, highest.
Local.PAGE_BANDS = {
    { id = "short", label = "Under 200 pages", lo = 1, hi = 199 },
    { id = "medium", label = "200 – 399 pages", lo = 200, hi = 399 },
    { id = "long", label = "400 – 599 pages", lo = 400, hi = 599 },
    { id = "epic", label = "600 pages or more", lo = 600, hi = math.huge },
}
local BAND_BY_ID = {}
for _i, band in ipairs(Local.PAGE_BANDS) do BAND_BY_ID[band.id] = band end
function Local.inPages(b, id)
    local band, n = BAND_BY_ID[id], tonumber(b.pages)
    return band ~= nil and n ~= nil and n >= band.lo and n <= band.hi
end
-- (The labels are translated where they are shown, not in the table above.)
function Local.pageBandLabel(id) return BAND_BY_ID[id] and _(BAND_BY_ID[id].label) or nil end

-- The decade a book came out in (2020 for 2024), or nil.
function Local.decadeOf(b)
    local year = tonumber(b.year)
    if not year then return nil end
    -- Everything before 1900 is one group.
    return year < 1900 and 1890 or (math.floor(year / 10) * 10)
end
function Local.decadeLabel(decade)
    decade = tonumber(decade)
    if not decade then return nil end
    if decade < 1900 then return _("Before 1900") end
    return T(_("%1s"), decade)
end

-- Languages, page bands and decades found in the library, with counts.
function Local:languages()
    local counts, result = {}, {}
    for _i, b in ipairs(self.books) do
        local name = Local.languageOf(b)
        if name then counts[name] = (counts[name] or 0) + 1 end
    end
    for name, count in pairs(counts) do result[#result+1] = {name = name, count = count} end
    -- Most books first, then by name. (Written as "a and b or c" this was
    -- not a valid order: with fewer books, a name earlier in the alphabet
    -- still came first, and table.sort stopped with an error.)
    table.sort(result, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.name < b.name
    end)
    return result
end
function Local:pageBands()
    local result = {}
    for _i, band in ipairs(Local.PAGE_BANDS) do
        local n = 0
        for _i, b in ipairs(self.books) do if Local.inPages(b, band.id) then n = n + 1 end end
        if n > 0 then result[#result+1] = {id = band.id, name = _(band.label), count = n} end
    end
    return result
end
function Local:decades()
    local counts, result = {}, {}
    for _i, b in ipairs(self.books) do
        local d = Local.decadeOf(b)
        if d then counts[d] = (counts[d] or 0) + 1 end
    end
    for d, count in pairs(counts) do result[#result+1] = {decade = d, name = Local.decadeLabel(d), count = count} end
    table.sort(result, function(a, b) return a.decade > b.decade end)
    return result
end

function Local:genres()
    local counts, names, result = {}, {}, {}
    for _i, b in ipairs(self:visible(self.books)) do
        for _i, g in ipairs(b.genres or {}) do
            local key = g:lower()
            counts[key] = (counts[key] or 0) + 1
            names[key] = names[key] or g
        end
    end
    for key, count in pairs(counts) do result[#result+1] = {name = names[key], count = count} end
    sortByKey(result, lowerName)
    return result
end

-- The books Discover (and the "pick a book to start" card) offers: unread
-- ones only (not finished, not being read, not on hold), and in a series
-- only the next one to read: every earlier book of the series on the device
-- must be finished. Earlier books that are not here (read and deleted, or
-- never had) do not hold a series back. Books without a series number are
-- offered as they are. Shuffled.
local function seriesKey(s)
    return type(s) == "string" and s ~= "" and s:lower():gsub("^%s+", ""):gsub("%s+$", "") or nil
end
function Local.discoverable(books)
    -- Per series: the lowest index not yet finished.
    local first_open = {}
    local function note(b, done)
        local key, idx = seriesKey(b.series), tonumber(b.seriesIndex)
        if not key or not idx or done then return end
        if not first_open[key] or idx < first_open[key] then first_open[key] = idx end
    end
    for _i, b in ipairs(books or {}) do note(b, b.readStatus == "read") end
    local out = {}
    for _i, b in ipairs(books or {}) do
        if b.readStatus == "unread" then
            local key, idx = seriesKey(b.series), tonumber(b.seriesIndex)
            if not key or not idx or idx <= (first_open[key] or idx) then out[#out + 1] = b end
        end
    end
    for i = #out, 2, -1 do local j = math.random(i); out[i], out[j] = out[j], out[i] end
    return out
end

-- A number that changes when a book's state that Home's lists depend on
-- changes in place (status, progress, last opened, added, finished day):
-- those changes do not always pass through the scan or saveSummary.
local STATUS_NUM = { unread = 1, reading = 2, read = 3, on_hold = 4 }
local MARK_NUM = { rereading = 5000011, skimmed = 5000023 }
local MOD = 2147483647
function Local.stateSignature(books)
    local h = #books % MOD
    for _i, b in ipairs(books) do
        local v = (STATUS_NUM[b.readStatus] or 0) + (MARK_NUM[b.mark] or 0)
            + (tonumber(b.last_open) or 0) % 1000003 * 5
            + math.floor((tonumber(b.progressPercentage) or 0) * 100) * 7
            + (tonumber(b.added) or 0) % 1000003 * 11
            + (type(b.finishedOn) == "string" and (tonumber((b.finishedOn:gsub("%D", ""):sub(1, 8))) or 1) or 0) % 1000003 * 13
        h = (h * 31 + v % MOD) % MOD
    end
    return h
end

-- Home's lists that only depend on the books (sorted queries, the next book
-- of each series being read, every highlight, the author and series names),
-- kept until the books change: a scan or a status change (which drop
-- _group_cache) or a change of state in place (stateSignature).
-- Up next in series: for each series with a book already finished (on the
-- device, or finished and deleted since: aleph_finished_log.lua), the first
-- book in series order that is not finished, shown only when it is unread
-- and every earlier book of the series on the device is finished. A series
-- whose next book is being read (or put on hold) shows nothing: that book
-- is in Continue reading, and the one after it waits until it is finished.
-- Books without a series number are left out; earlier books that are not on
-- the device do not hold a series back.
function Local.upNext(books, removed)
    if removed == nil then
        local ok, r = pcall(function() return require("aleph_finished_log").removed(books) end)
        removed = ok and type(r) == "table" and r or {}
    end
    local series, any_read = {}, {}
    for _i, b in ipairs(books or {}) do
        local key, idx = seriesKey(b.series), tonumber(b.seriesIndex)
        if key and idx then
            series[key] = series[key] or {}
            table.insert(series[key], b)
            if b.readStatus == "read" then any_read[key] = true end
        end
    end
    for _i, e in ipairs(removed) do
        local key = seriesKey(e.series)
        if key then any_read[key] = true end
    end
    local out = {}
    for key, list in pairs(series) do
        if any_read[key] then
            sortByKey(list, function(b) return tonumber(b.seriesIndex) end, lowerTitle)
            for _i, b in ipairs(list) do
                if b.readStatus ~= "read" then
                    if b.readStatus == "unread" then out[#out + 1] = b end
                    break
                end
            end
        end
    end
    -- Series with the most recently read first, then by title.
    local last = {}
    for _i, b in ipairs(books or {}) do
        local key = seriesKey(b.series)
        if key and (tonumber(b.last_open) or 0) > (last[key] or 0) then last[key] = tonumber(b.last_open) end
    end
    sortByKey(out, function(b) return -(last[seriesKey(b.series)] or 0) end, lowerTitle)
    return out
end

-- Aleph modification, 2026-11-24 (1.3.43): Continue reading with the other
-- e-reader's reading (Aleph sync's files, aleph_cloud_sync.lua Cloud.others):
-- a book here that was read later on the other e-reader takes that time
-- (and its place, when this copy has not caught up: copies laid out
-- differently), and a book not started here but read there lately joins
-- the list. The same book is matched as Aleph sync matches it (Calibre's
-- UUID, the Goodreads id, the MD5), so it is never there twice. A book
-- changed so is a copy of the library's entry (elsewhere = the other
-- e-reader's name).
local OTHERS_DAYS = 60
local function cloudModule()
    if not G_reader_settings or not G_reader_settings:readSetting("aleph_cloud_server") then return nil end
    local ok, Cloud = pcall(require, "aleph_cloud_sync")
    return ok and type(Cloud) == "table" and Cloud.others and Cloud or nil
end
function Local.othersVersion()
    local Cloud = cloudModule()
    return Cloud and Cloud.othersVersion() or 0
end
function Local:withOtherDevices(reading)
    local Cloud = cloudModule()
    if not Cloud or next(Cloud.others()) == nil then return reading end
    local since = os.time() - OTHERS_DAYS * 86400
    -- 1.3.58: read there = a place there (a book at 0% there, looked at only
    -- by Send every book's state, is not "read there": The Shining, 24 Nov),
    -- and read lately or marked as being read. A book started there months ago
    -- and still being read is read there (92 here, 95 there: the 60 days
    -- counted it on one e-reader and not on the other).
    local function readingThere(e)
        if not e or e.status == "complete" or e.status == "abandoned" then return false end
        if (tonumber(e.percent) or 0) <= 0.005 then return false end
        return (tonumber(e.pos_ts) or 0) > since or e.status == "reading"
    end
    local function moved(b, e)
        if not readingThere(e) or (tonumber(e.pos_ts) or 0) <= (tonumber(b.last_open) or 0) then return b end
        local c = {}
        for k, v in pairs(b) do c[k] = v end
        c.last_open, c.lastReadAt, c.elsewhere = tonumber(e.pos_ts), iso(tonumber(e.pos_ts)), e.label
        local there = (tonumber(e.percent) or 0) * 100
        if there > (tonumber(c.progressPercentage) or 0) + 0.5 then c.progressPercentage = math.min(100, there) end
        return c
    end
    local out, seen, used = {}, {}, {}
    for _i, b in ipairs(reading) do
        seen[b] = true
        local e = Cloud.otherFor(b)
        if e then used[e] = b.readStatus end
        out[#out + 1] = moved(b, e)
    end
    for _i, b in ipairs(self.books) do
        -- (1.3.50: on hold here too: read there again since.)
        if not seen[b] and (b.readStatus == "unread" or b.readStatus == "on_hold") then
            local e = Cloud.otherFor(b)
            if e then used[e] = b.readStatus end
            if readingThere(e) and (tonumber(e.percent) or 0) > 0.005 then
                local c = moved(b, e)
                if c ~= b then c.readStatus = "reading"; out[#out + 1] = c end
            end
        end
    end
    -- 1.3.50: books the other device is reading that are not on this one
    -- (Iron Flame, read on the Colorsoft, not on the Paperwhite: 24 Nov): in
    -- the list too, as Calibre-Web's book when it has an id (tapping opens
    -- its Calibre-Web page, with Download).
    -- 1.3.945: any entry of a book that is here, not only its newest: an
    -- older one (the book polished since, a second copy there) was shown as
    -- another book, with a blank cover. Nor two entries of one book not here.
    local here_matched, known = {}, {}
    local function note(keys) for _i, k in ipairs(keys) do known[k] = true end end
    local function isKnown(keys)
        for _i, k in ipairs(keys) do if known[k] then return true end end
        return false
    end
    for _i, b in ipairs(self.books) do
        local e = Cloud.otherFor(b)
        if e then here_matched[e] = true end
        note(Cloud.knownKeys(b))
    end
    local others = {}
    for _k, e in pairs(Cloud.others()) do
        if type(e) == "table" then others[#others + 1] = e end
    end
    table.sort(others, function(a, b) return (tonumber(a.pos_ts) or 0) > (tonumber(b.pos_ts) or 0) end)
    for _i, e in ipairs(others) do
        if not here_matched[e] and readingThere(e) and (tonumber(e.percent) or 0) > 0.005 and e.title
                and not isKnown(Cloud.knownKeys(e)) then
            note(Cloud.knownKeys(e))
            local authors = {}
            for a in tostring(e.authors or ""):gmatch("[^\n]+") do authors[#authors + 1] = a end
            out[#out + 1] = { id = e.uuid and ("cw:" .. e.uuid) or ("other:" .. tostring(e.device) .. ":" .. tostring(e.title)),
                title = e.title, authors = authors, readStatus = "reading", remote_only = true, elsewhere = e.label,
                progressPercentage = math.min(100, (tonumber(e.percent) or 0) * 100), last_open = tonumber(e.pos_ts),
                lastReadAt = iso(tonumber(e.pos_ts)), cover_checked = true, highlights = {} }
            used[e] = "not on this device"
        end
    end
    table.sort(out, function(a, b)
        local x, y = tonumber(a.last_open) or 0, tonumber(b.last_open) or 0
        if x ~= y then return x > y end
        return lowerTitle(a) < lowerTitle(b)
    end)
    -- 1.3.48: the first ones in crash.log, with where they were read last.
    pcall(function()
        local parts = {}
        for i = 1, math.min(4, #out) do
            local b = out[i]
            parts[#parts + 1] = tostring(b.title) .. " (" .. (b.elsewhere or "here") .. ", " .. os.date("%d %b %H:%M", tonumber(b.last_open) or 0) .. ")"
        end
        require("logger").info("Aleph: Continue reading:", table.concat(parts, "; "))
        -- 1.3.50: what the other devices read in the last week and where it went.
        local week = os.time() - 7 * 86400
        local notes = {}
        for _k, e in pairs(Cloud.others()) do
            if type(e) == "table" and (tonumber(e.pos_ts) or 0) > week then
                notes[#notes + 1] = tostring(e.title) .. " (" .. tostring(e.label) .. ", " .. os.date("%d %b %H:%M", tonumber(e.pos_ts))
                    .. ", " .. tostring(e.status or "-") .. "): " .. (used[e] and ("here " .. tostring(used[e])) or "not matched here, or read here or finished")
            end
        end
        -- 1.3.86: five examples and the count (the line was 41,000 characters long, twice a start).
        if #notes > 0 then
            local few = {}
            for i = 1, math.min(5, #notes) do few[i] = notes[i] end
            require("logger").info("Aleph: read on the other device this week:", #notes, "books; first:", table.concat(few, "; "))
        end
        -- 1.3.58: how the list is made up (92 and 95, 24 Nov).
        local mine, lifted, only_there = 0, 0, 0
        for _i, b in ipairs(out) do
            if b.remote_only then only_there = only_there + 1 elseif b.elsewhere then lifted = lifted + 1 else mine = mine + 1 end
        end
        local sig = #out .. "/" .. mine .. "/" .. lifted .. "/" .. only_there
        if Local._reading_sig ~= sig then
            Local._reading_sig = sig
            require("logger").info("Aleph: Also reading:", #out, "=", mine, "reading here (status or place) +", lifted,
                "last read on the other e-reader +", only_there, "only on the other e-reader (not here)")
        end
    end)
    return out
end

-- Aleph sync read the other devices' files, or the statistics were synced:
-- Home's lists are made again.
-- 1.3.47: Home's data itself is made again (refreshData): only redrawing
-- kept the dashboard made before the pull (24 Nov: East of Eden, read last on
-- the Paperwhite, not first on the Colorsoft).
function Local.othersChanged(why)
    if shared and shared._group_cache then shared._group_cache.dashboard = nil end
    pcall(function()
        local fm = require("apps/filemanager/filemanager").instance
        local plugin = fm and (rawget(fm, "aleph") or (fm.modules and fm.modules.aleph))
        local b = plugin and plugin.browser
        if b and not b.closed then
            if b.refreshData then b:refreshData(why or "other e-reader or sync") else b:updateItems() end
        end
    end)
end

function Local:dashboardLists()
    local cache = self._group_cache
    if not cache or cache.books ~= self.books or cache.count ~= #self.books then
        cache = { books = self.books, count = #self.books }
        self._group_cache = cache
    end
    local sig = Local.stateSignature(self.books)
    local others_v = Local.othersVersion()
    local lists = cache.dashboard
    if lists and lists.sig == sig and lists.others_v == others_v then return lists end
    -- 1.4.101: reading and finished with hidden books (the goal and the
    -- statistics count them); *_shown without, for what Home shows.
    local reading = self:withOtherDevices(self:query{read_status = "reading", sort = "last_read", hidden = "include"})
    local highlights = {}
    for _i, b in ipairs(self:visible(self.books)) do
        for _i, h in ipairs(b.highlights or {}) do highlights[#highlights+1] = h end
    end
    local next_books = self:visible(Local.upNext(self.books))
    local finished = self:query{read_status = "read", sort = "last_read", hidden = "include"}
    lists = {
        sig = sig, others_v = others_v, reading = reading,
        reading_shown = self:visible(reading), finished_shown = self:visible(finished),
        unread = self:query{read_status = "unread"},
        finished = finished,
        recent = self:query{sort = "recently_added"},
        highlights = highlights, next_books = next_books,
        authors = self:groups("authors"), series = self:groups("series"),
    }
    cache.dashboard = lists
    return lists
end

-- Aleph modification, 2026-11-18: the goals of the Goals widget, as set
-- (Settings > Profile), their defaults until then; 0 is off.
Local.GOAL_DEFAULTS = { day_goal = 30, week_goal = 5, month_goal = 2, pages_goal = 0 }
function Local.goalSetting(settings, key)
    local v = type(settings) == "table" and tonumber(settings[key])
    if v == nil then return Local.GOAL_DEFAULTS[key] end
    return math.max(0, math.floor(v))
end

-- 1.3.58: books finished this year on the other e-reader that this list does
-- not count: not on this device (a book sent to one Kindle only), or here but
-- not marked finished yet. 50 on one Kindle and 60 on the other (24 Nov) were
-- each device counting only its own books. The same book is never counted
-- twice (matched as Aleph sync matches it, else by title and authors).
-- done: this device's finished-this-year books. Returns a list of the other
-- e-reader's entries (title, done = the day).
function Local:finishedElsewhere(done)
    local Cloud = cloudModule()
    if not Cloud then return {} end
    local others = Cloud.others()
    if next(others) == nil then return {} end
    local year = os.date("%Y")
    local counted, titles = {}, {}
    local function titleOf(b) return b.title and Cloud.titleKey(b.title, b.authors) or nil end
    for _i, b in ipairs(done) do
        local e = Cloud.otherFor(b)
        if e then counted[e] = true end
        local tk = titleOf(b)
        if tk then titles[tk] = true end
    end
    -- 1.4.23: an entry the other e-reader sent without a title (a book never
    -- opened there) takes it from the same book here, found by its MD5.
    local by_md5
    local function named(e)
        if e.title or not e.md5 then return e end
        if not by_md5 then
            by_md5 = {}
            for _i, b in ipairs(self.books or {}) do if b.md5 then by_md5[b.md5] = b end end
        end
        local b = by_md5[e.md5]
        if not b then return e end
        local copy = {}
        for k, v in pairs(e) do copy[k] = v end
        copy.title = b.title
        copy.authors = type(b.authors) == "table" and table.concat(b.authors, "\n") or b.authors
        return copy
    end
    local out = {}
    local untitled = 0
    for _k, e0 in pairs(others) do
        local e = type(e0) == "table" and named(e0) or e0
        -- 1.4.24: still without a title (no book here has its MD5) is an old
        -- report of a file the other e-reader no longer has in that form
        -- (updated, downloaded again, renamed; or from before that e-reader's
        -- Aleph had a new identity): 1.4.23 and newer send every book with
        -- its title, so a real book finished there has one. Neither listed
        -- nor counted: it duplicated a book already counted.
        if type(e) == "table" and not e.title and e.status == "complete" then
            untitled = untitled + 1
            e = nil
        end
        if type(e) == "table" and e.status == "complete" and type(e.done) == "string" and e.done:sub(1, 4) == year
                and not counted[e0] then
            local tk = e.title and Cloud.titleKey(e.title, e.authors) or nil
            if not (tk and titles[tk]) then
                if tk then titles[tk] = true end
                out[#out + 1] = e
            end
        end
    end
    table.sort(out, function(a, b) return tostring(a.done) > tostring(b.done) end)
    -- crash.log, when the count changes.
    pcall(function()
        local sig = #done .. "+" .. #out
        if Local._finished_sig ~= sig then
            Local._finished_sig = sig
            local names = {}
            for i = 1, math.min(15, #out) do names[#names + 1] = tostring(out[i].title) .. " (" .. tostring(out[i].done) .. ")" end
            require("logger").info("Aleph: finished this year:", #done, "here +", #out, "finished only on the other e-reader, as the goal counts",
                untitled > 0 and ("(" .. untitled .. " old reports without a title left out)") or "",
                #done + #out, #out > 0 and (": " .. table.concat(names, "; ")) or "")
        end
    end)
    return out
end

-- 1.3.70: the order Discover had is kept: books still offered stay where they
-- were, new ones go at the end (in their shuffled order).
function Local:keepDiscoverOrder(list)
    local function key(b) return b.id or b.path end
    local prev = self._discover_keep
    local out = list
    if prev then
        local by = {}
        for _i, b in ipairs(list) do by[key(b)] = b end
        out = {}
        for _i, k in ipairs(prev) do
            local b = by[k]
            if b then out[#out + 1] = b; by[k] = nil end
        end
        for _i, b in ipairs(list) do
            if by[key(b)] then out[#out + 1] = b end
        end
    end
    local keep = {}
    for i, b in ipairs(out) do keep[i] = key(b) end
    self._discover_keep = keep
    return out
end
-- The Shuffle button: the next dashboard picks again.
function Local:reshuffleDiscover() self._discover_keep = nil end

-- The books finished in `year` ("YYYY"): on the device (and those finished
-- and being read again), off it since (aleph_finished_log.lua), and what the
-- other e-reader finished that is not among them. 1.4.18: books in a folder
-- left out are not among them; `counted` and `elsewhere_counted` leave out
-- the books marked not to count (the goal's count).
function Local:yearFinished(year, lists)
    lists = lists or self:dashboardLists()
    local Log = require("aleph_finished_log")
    local done = {}
    local function add(b)
        if type(b.finishedOn) == "string" and b.finishedOn:sub(1, 4) == year and not Log.skipped(b.path) then done[#done + 1] = b end
    end
    for _i, b in ipairs(lists.finished) do add(b) end
    -- 1.3.951: finished this year and being read again.
    for _i, b in ipairs(lists.reading) do
        if b.mark == "rereading" then add(b) end
    end
    -- Books finished this year and deleted since still count
    -- (aleph_finished_log.lua).
    local ok_log, removed = pcall(function() return Log.removed(self.books) end)
    -- 1.4.21: a read again of a book still here is that book (its page, its
    -- cover), on the day of that read.
    local by_path
    -- 1.4.22: an entry kept for a book "no longer here" that is here after
    -- all, under another fingerprint (the file updated from Calibre or
    -- Calibre-Web, downloaded again, renamed or moved: a new partial MD5):
    -- found by title and author. Counted once: left out when that book
    -- already counts this year, else shown as the device's book on the
    -- entry's day.
    local here_paths = {}
    for _i, b in ipairs(done) do if b.path then here_paths[b.path] = true end end
    local idx
    local function onDevice(b)
        if b.reread or b.source == "manual" then return nil end
        local found
        try(function()
            local Import = require("aleph_goodreads_import")
            idx = idx or Import.index(self.books)
            found = Import.find(idx, b)
        end)
        return found
    end
    for _i, b in ipairs(ok_log and removed or {}) do
        local same = onDevice(b)
        if same and same.path and here_paths[same.path] then
            b = nil -- already counted, as itself
        elseif same then
            local copy = {}
            for k, v in pairs(same) do copy[k] = v end
            copy.finishedOn, copy.key, copy.record_entry = b.finishedOn, b.key, true
            if type(copy.finishedOn) == "string" and copy.finishedOn:sub(1, 4) == year and copy.path then here_paths[copy.path] = true end
            b = copy
        end
        if b and b.reread and b.path then
            if not by_path then
                by_path = {}
                for _j, lb in ipairs(self.books or {}) do if lb.path then by_path[lb.path] = lb end end
            end
            local here = by_path[b.path]
            if here then
                local copy = {}
                for k, v in pairs(here) do copy[k] = v end
                copy.finishedOn, copy.key, copy.source, copy.reread = b.finishedOn, b.key, "reread", true
                b = copy
            end
        end
        if b then add(b) end
    end
    -- 1.3.58: and what the other e-reader finished that is not counted here.
    local ok_el, elsewhere = pcall(function() return self:finishedElsewhere(done) end)
    elsewhere = ok_el and elsewhere or {}
    local counted, elsewhere_counted = {}, {}
    for _i, b in ipairs(done) do if Log.counts(Log.goalKey(b)) then counted[#counted + 1] = b end end
    for _i, e in ipairs(elsewhere) do
        if Log.counts(e.md5 and ("md5:" .. e.md5) or nil) then elsewhere_counted[#elsewhere_counted + 1] = e end
    end
    return { done = done, elsewhere = elsewhere, counted = counted, elsewhere_counted = elsewhere_counted }
end

-- 1.4.18: a finished book's day, changed by hand (the Reading goal page).
-- Written into the book's own settings (KOReader's summary, where the
-- finished day is kept and read back at every scan), so it stays, and
-- Aleph sync takes it to the other e-reader. A book being read again keeps
-- its first finished day beside the status (summary.aleph_finished).
function Local:setFinishedDay(book, day)
    if not tostring(day or ""):match("^%d%d%d%d%-%d%d%-%d%d$") then return false end
    local summary, saved = self:saveSummary(book, function(summary)
        if summary.status == "complete" then summary.modified = day
        elseif summary.aleph_finished then summary.aleph_finished = day end
    end)
    if saved == false then return false end
    book.finishedOn = (summary.status == "complete" and summary.modified) or summary.aleph_finished or book.finishedOn
    if self.touchState then self:touchState(book) end -- (1.4.90: Calibre-Web's entry too)
    try(require("aleph_finished_log").update, book)
    return true
end

-- 1.4.80: Highlight of the day from the colours chosen in Settings > Home
-- (a list of KOReader colour ids; none chosen: every colour). A highlight
-- without a colour is KOReader's gray. One a day, the same all day.
function Local.highlightColour(h)
    local c = type(h) == "table" and h.color
    return (type(c) == "string" and c ~= "") and c:lower() or "gray"
end

-- The highlights Highlight of the day picks from.
function Local.highlightPool(highlights, colours)
    local pool = highlights or {}
    if type(colours) == "table" and #colours > 0 then
        local want = {}
        for _i, c in ipairs(colours) do want[tostring(c):lower()] = true end
        pool = {}
        for _i, h in ipairs(highlights or {}) do
            if want[Local.highlightColour(h)] then pool[#pool + 1] = h end
        end
    end
    return pool
end

-- 1.5.13: skip, the times Next quote was tapped today, moves along the pool.
function Local.highlightOfTheDay(highlights, colours, day, skip)
    local pool = Local.highlightPool(highlights, colours)
    if #pool == 0 then return nil end
    return pool[((tonumber(day) or 1) - 1 + (tonumber(skip) or 0)) % #pool + 1]
end

-- How many times Next quote was tapped on the day given ("YYYY-MM-DD").
function Local.hotdSkip(settings, today)
    local s = type(settings) == "table" and settings.hotd_skip
    if type(s) == "table" and s.day == today then return tonumber(s.n) or 0 end
    return 0
end

function Local:dashboard()
    local lists = self:dashboardLists()
    local reading, unread, finished = lists.reading, lists.unread, lists.finished
    local highlights = lists.highlights
    local year = os.date("%Y")
    local yf = self:yearFinished(year, lists)
    local done = yf.done
    -- 1.4.18: the goal counts only the books not marked "don't count".
    local counted, elsewhere = yf.counted, yf.elsewhere_counted
    -- Discover: unread books, and in a series only the next one to read.
    -- 1.3.70: shuffled when Home opens and when Shuffle is tapped, not on
    -- every refresh: each refresh showed other books, whose covers then had to
    -- be made and drawn (Home rebuilt again as each batch arrived).
    local random = self:keepDiscoverOrder(self:visible(Local.discoverable(self.books)))
    local reading_shown = lists.reading_shown or reading
    local finished_shown = lists.finished_shown or finished
    local done_shown = self:visible(done)
    local next_books = lists.next_books
    local daily = require("aleph_stats_reader").getDailySeconds(0) or {}
    local dates, longest, run, prev = {}, 0, 0, nil
    for day, seconds in pairs(daily) do if seconds > 0 then dates[#dates+1] = day end end
    table.sort(dates)
    local function previous(day)
        local y,m,d = day:match("(%d+)-(%d+)-(%d+)")
        return os.date("%Y-%m-%d", os.time{year=y,month=m,day=d-1,hour=12})
    end
    for _i, day in ipairs(dates) do
        run = prev == previous(day) and run + 1 or 1
        longest = math.max(longest,run); prev = day
    end
    local day, current = os.date("%Y-%m-%d"), 0
    if not daily[day] or daily[day] <= 0 then day = previous(day) end
    while (daily[day] or 0) > 0 do current = current+1; day = previous(day) end
    local authors, series = lists.authors, lists.series
    local function labels(groups) local a = {}; for _i, g in ipairs(groups) do a[#a+1]=g.name end; return a end
    return {displayName = self.settings.display_name, generatedAt = iso(os.time()),
        totalBooks = #self.books - self:hiddenCount(), continueReading = reading_shown, discover = random,
        finishedThisYear = done, finishedThisYearShown = done_shown, readingGoal = {year=tonumber(year), goalBooks=self.settings.year_goal or 12, completedBooks=#counted + #elsewhere,
            -- Aleph modification, 2026-11-18: the day's, week's and month's
            -- goals (Settings > Profile; 0 is off) and this month's books.
            dayMinutes = Local.goalSetting(self.settings, "day_goal"), dayPages = Local.goalSetting(self.settings, "pages_goal"), weekDays = Local.goalSetting(self.settings, "week_goal"),
            monthBooks = Local.goalSetting(self.settings, "month_goal"),
            monthDone = (function()
                local month, n = os.date("%Y-%m"), 0
                for _i, b in ipairs(counted) do if b.finishedOn:sub(1, 7) == month then n = n + 1 end end
                for _i, e in ipairs(elsewhere) do if tostring(e.done):sub(1, 7) == month then n = n + 1 end end
                return n
            end)()},
        readingStreak = {currentStreak=current, longestStreak=longest},
        -- Aleph modification, 2026-11-18: Reading DNA's books part (aleph_dna.lua).
        dnaBooks = require("aleph_dna").fromBooks(finished),
        -- And for Monthly challenge, Year projection and Diversity score
        -- (aleph_more_stats.lua): the books themselves, not copied.
        finishedBooks = finished, readingBooks = reading, libraryGenres = #self:genres(),
        highlightOfTheDay = Local.highlightOfTheDay(highlights, self.settings and self.settings.hotd_colours, tonumber(os.date("%j")),
            Local.hotdSkip(self.settings, os.date("%Y-%m-%d"))),
        browseCounts = {authors=#authors,series=#series,inProgress=#reading_shown,read=#finished_shown,libraries=#(self.settings.library_roots or {}),
            collections=#self:collectionList()},
        boardNames = {authors=labels(authors),series=labels(series),collections=(function()
            local t = {}
            for _i, c in ipairs(self:collectionList()) do t[#t+1] = c.title end
            return t
        end)()},
        boardShelves = { ["random"]=random, ["recently-added"]=lists.recent,
            ["in-progress"]=reading_shown, ["want-to-read"]=unread, ["unopened"]=unread,
            ["pick-back-up"]=reading_shown, ["up-next-in-series"]=next_books, ["finished"]=done_shown, ["read"]=finished_shown } }
end

-- Covers are stored as thumbnails no taller than this, so writing, reading and
-- decoding them is far cheaper than with full-size cover images.
local function thumbHeight()
    local h = require("device").screen:getHeight()
    return math.max(360, math.min(720, math.floor(h * 0.4)))
end

-- 1.4.42: a thumbnail is named after its book's
-- path, file date, size and the thumbnail height, so a book updated or
-- replaced (Calibre, Calibre-Web) leaves its old thumbnail behind, for good.
-- After a library scan (no errors, at most once a day) the thumbnails (and
-- their "no cover" marks) that no book here would use, at either screen
-- orientation, are deleted, but only ones left untouched PRUNE_AGE seconds,
-- so a cover being made now is never taken away. Returns how many went.
Local.PRUNE_EVERY, Local.PRUNE_AGE = 24 * 3600, 7 * 24 * 3600
function Local.thumbHeights()
    local hs = {}
    pcall(function()
        local screen = require("device").screen
        for _i, h in ipairs({ screen:getHeight(), screen:getWidth() }) do
            hs[math.max(360, math.min(720, math.floor(h * 0.4)))] = true
        end
    end)
    local out = {}
    for h in pairs(hs) do out[#out + 1] = h end
    if #out == 0 then out[1] = thumbHeight() end
    return out
end
function Local.pruneThumbs(books, now)
    now = now or os.time()
    local dir = DataStorage:getDataDir() .. "/cache/aleph/thumbs"
    if lfs.attributes(dir, "mode") ~= "directory" then return 0 end
    local md5 = require("ffi/sha2").md5
    local keep = {}
    local heights = Local.thumbHeights()
    for _i, b in ipairs(books or {}) do
        if b.path and b.modified and b.size then
            for _j, th in ipairs(heights) do keep[md5(b.path .. ":" .. b.modified .. ":" .. b.size .. ":" .. th)] = true end
        end
    end
    if next(keep) == nil then return 0 end
    local gone, kept = 0, 0
    for name in lfs.dir(dir) do
        local key = name:match("^(%x+)%.png") -- name.png, name.png.none, name.png.part
        if key and not keep[key] then
            local path = dir .. "/" .. name
            local at = tonumber(lfs.attributes(path, "modification")) or now
            if now - at >= Local.PRUNE_AGE and os.remove(path) then gone = gone + 1 else kept = kept + 1 end
        end
    end
    if gone > 0 or kept > 0 then
        pcall(function() require("logger").info("Aleph: covers: " .. gone .. " old thumbnail(s) no book uses any more deleted" .. (kept > 0 and (", " .. kept .. " newer kept a while") or "")) end)
    end
    return gone
end

-- A cover already on disk (a custom cover or a saved thumbnail), without
-- opening the book; nil when none was made yet.
function Local.cachedCover(book)
    if book.cover_path and lfs.attributes(book.cover_path,"mode") == "file" then return book.cover_path end
    local ok, custom = pcall(function() return DocSettings:findCustomCoverFile(book.path) end)
    if ok and custom then return custom end
    if not (book.modified and book.size) then return nil end
    local path = DataStorage:getDataDir() .. "/cache/aleph/thumbs/"
        .. require("ffi/sha2").md5(book.path .. ":" .. book.modified .. ":" .. book.size .. ":" .. thumbHeight()) .. ".png"
    if lfs.attributes(path,"mode") == "file" then return path end
end

-- A cover that takes no work: the one already known, a custom cover, or a
-- thumbnail saved earlier. Returns its path; or nil, then the thumbnail's
-- path and height when one can be made from the book (Local.extractCover).
function Local:coverQuick(book)
    if book.cover_path then
        if lfs.attributes(book.cover_path,"mode") == "file" then return book.cover_path end
        book.cover_path = nil
    end
    local ok_custom, custom = pcall(DocSettings.findCustomCoverFile, DocSettings, book.path)
    if ok_custom and custom then book.cover_path = custom; return custom end
    if not (book.modified and book.size) then return nil end
    local dir = DataStorage:getDataDir() .. "/cache/aleph/thumbs"
    util.makePath(dir)
    local th = thumbHeight()
    local key = require("ffi/sha2").md5(book.path .. ":" .. book.modified .. ":" .. book.size .. ":" .. th)
    local path = dir .. "/" .. key .. ".png"
    if lfs.attributes(path,"mode") == "file" then book.cover_path=path; return path end
    -- 1.4.82: a cover KOReader's Cover browser already made is taken from
    -- its cache, without opening the book (Local.coverFromBrowser).
    if Local.coverFromBrowser(book.path, path, th) then book.cover_path = path; return path end
    -- Aleph modification, 2026-11-25 (1.3.75): a book that was opened for its
    -- cover and has none is remembered (a small ".none" file beside the
    -- thumbnail's place), so it is not opened again at every Home build.
    -- 1.4.38 (GitHub issue 17: some covers only a title): the mark is final
    -- only after NONE_TRIES looks, a day apart; a mark from before 1.4.38
    -- (empty) counts as one look, so those books are looked at again.
    if not Local.coverDue(path) then return nil end
    return nil, path, th
end

-- 1.4.82 (Reddit, Kindle Paperwhite: every cover on Home only a title,
-- while KOReader's Cover browser showed them all). Making a cover opens the
-- book in a background process, and on a small device that waits for 190 MB
-- of free memory (aleph_cover_job.lua), which a Paperwhite running the
-- Kindle interface beside KOReader may never have. The Cover browser keeps
-- the covers it made in its own cache (bookinfo_cache.sqlite3); one found
-- there is written as Aleph's thumbnail at once: no book opened, no process,
-- no memory wait. Used only when the Cover browser is on (its
-- bookinfomanager loaded) and its picture is at least half Aleph's height,
-- scaled down when taller. A book it has nothing for is not asked again this
-- session. True when the thumbnail `target` is there.
Local.browser_misses = {}
function Local.coverFromBrowser(book_path, target, th)
    if not book_path or not target then return false end
    local BIM = package.loaded["bookinfomanager"]
    if type(BIM) ~= "table" or type(BIM.getBookInfo) ~= "function" then return false end
    local key = book_path .. ":" .. tostring(th)
    if Local.browser_misses[key] then return false end
    local bb
    local ok = pcall(function()
        local info = BIM:getBookInfo(book_path, true)
        bb = info and info.cover_bb
        if not bb then return end
        local h = bb:getHeight()
        if not h or h < math.floor(th / 2) then return end
        if h > th then
            local nw = math.max(1, math.floor(bb:getWidth() * th / h + 0.5))
            local scaled = require("ui/renderimage"):scaleBlitBuffer(bb, nw, th, true)
            bb = scaled
        end
        local part = target .. ".part"
        bb:writePNG(part)
        if lfs.attributes(part, "mode") == "file" then os.rename(part, target) end
    end)
    if bb then pcall(bb.free, bb) end
    local made = ok and lfs.attributes(target, "mode") == "file" or false
    if made then
        pcall(function() require("logger").dbg("Aleph: cover: taken from the Cover browser:", book_path) end)
    else
        Local.browser_misses[key] = true
    end
    return made
end

-- 1.4.89 (crash.log 12 Dec 13:25, Colorsoft): a book just finished and
-- closed had only its title on Home for minutes: its cover waited for
-- memory (covers are made in a background process, which waits for 190 MB
-- on a small device), and Home showed it with no cover meanwhile. The book
-- is still open as it closes, so its cover is made then, from the open
-- document, in KOReader's own process: no book opened again, no process, no
-- memory wait (a picture of a few MB, skipped when memory is very short).
-- Where its thumbnail goes: the path coverQuick looks at.
function Local.thumbTarget(path)
    local attr = lfs.attributes(path)
    if type(attr) ~= "table" or attr.mode ~= "file" then return nil end
    local th = thumbHeight()
    local dir = DataStorage:getDataDir() .. "/cache/aleph/thumbs"
    return dir .. "/" .. require("ffi/sha2").md5(path .. ":" .. attr.modification .. ":" .. attr.size .. ":" .. th) .. ".png", th, dir
end
Local.CLOSE_COVER_MIN_KB = 40 * 1024
-- 1.4.90: the cover is decoded whole before it is
-- made smaller, so a very large one could slow the closing down or take
-- more memory than is free. Its size is read first from the EPUB (the OPF's
-- cover image, only the picture's first bytes looked at: PNG, JPEG, GIF,
-- BMP, WebP, SVG); the cover is made here only when its decoded picture
-- (4 bytes a pixel) leaves CLOSE_COVER_SPARE_KB free; one too large, or of
-- unknown size with less than CLOSE_COVER_UNKNOWN_KB free, is left to the
-- covers process (as before 1.4.89).
Local.CLOSE_COVER_SPARE_KB = 60 * 1024
Local.CLOSE_COVER_UNKNOWN_KB = 140 * 1024
Local.CLOSE_COVER_MAX_ENTRY = 20 * 1024 * 1024
-- (1.4.92: in aleph_opf_cover.lua, shared with the WebDAV library)
function Local.opfCoverHref(opf) return require("aleph_opf_cover").href(opf) end
-- The EPUB's cover picture's width and height, or nil when they cannot be
-- told cheaply.
function Local.epubCoverSize(path)
    if not tostring(path):lower():match("%.epub$") then return nil end
    local arc
    local ok, w, h = pcall(function()
        local ZipRead = require("aleph_zip_read")
        local Archiver = require("ffi/archiver")
        arc = Archiver.Reader:new()
        if not arc:open(path) then return nil end
        local container = ZipRead.extract(arc, "META-INF/container.xml")
        local opf_path = container and container:match('full%-path%s*=%s*"([^"]+)"')
        if not opf_path then return nil end
        local opf = ZipRead.extract(arc, opf_path)
        local href = Local.opfCoverHref(opf)
        if not href then return nil end
        href = href:gsub("%%(%x%x)", function(x) return string.char(tonumber(x, 16)) end)
        local base = opf_path:match("^(.*/)") or ""
        local name = base .. href
        -- "../" in the href, as zips name entries without them
        local parts = {}
        for seg in name:gmatch("[^/]+") do
            if seg == ".." then table.remove(parts) elseif seg ~= "." then parts[#parts + 1] = seg end
        end
        name = table.concat(parts, "/")
        local size
        for entry in arc:iterate() do
            if entry.path == name then size = tonumber(entry.size); break end
        end
        if not size or size > Local.CLOSE_COVER_MAX_ENTRY then return nil end
        local data = ZipRead.extract(arc, name)
        if type(data) ~= "string" then return nil end
        return require("aleph_picture_widget").dimensions(data:sub(1, 512 * 1024))
    end)
    if arc then pcall(function() arc:close() end) end
    if ok then return w, h end
    return nil
end
-- Whether a cover of w x h (nil: unknown) may be decoded here with `free_kb`.
function Local.closeCoverFits(w, h, free_kb)
    if not free_kb then return false end
    if w and h then return free_kb - (w * h * 4) / 1024 >= Local.CLOSE_COVER_SPARE_KB end
    return free_kb >= Local.CLOSE_COVER_UNKNOWN_KB
end

function Local.coverOnClose(ui)
    local doc = ui and ui.document
    local path = doc and doc.file
    if type(path) ~= "string" then return false end
    local target, th, dir = Local.thumbTarget(path)
    if not target or lfs.attributes(target, "mode") == "file" then return false end
    if DocSettings:findCustomCoverFile(path) then return false end
    local okm, low = pcall(function() return require("aleph_mem").low(Local.CLOSE_COVER_MIN_KB) end)
    if okm and low then return false end
    -- 1.4.90: only a cover whose decoded picture fits the free memory.
    local okf, free = pcall(function() return require("aleph_mem").availableKB() end)
    local w, h = Local.epubCoverSize(path)
    if not Local.closeCoverFits(w, h, okf and free or nil) then
        pcall(function() require("logger").info("Aleph: cover left to the covers process as the book closed:", path,
            w and (w .. "x" .. h) or "size unknown", "-", okf and free and math.floor(free / 1024) or "?", "MB free") end)
        return false
    end
    util.makePath(dir)
    local bb
    local ok = pcall(function()
        bb = require("apps/filemanager/filemanagerbookinfo"):getCoverImage(doc)
        if bb and bb:getHeight() > th then
            local nw = math.max(1, math.floor(bb:getWidth() * th / bb:getHeight() + 0.5))
            bb = require("ui/renderimage"):scaleBlitBuffer(bb, nw, th, true)
        end
        if bb then
            local part = target .. ".part"
            bb:writePNG(part)
            if lfs.attributes(part, "mode") == "file" then os.rename(part, target) end
        end
    end)
    if bb then pcall(bb.free, bb) end
    local made = ok and lfs.attributes(target, "mode") == "file" or false
    if made then
        os.remove(target .. ".none")
        pcall(function() require("logger").info("Aleph: cover made as the book closed:", path) end)
    end
    return made
end

-- 1.4.38: how a book without a cover is looked at again.
Local.NONE_TRIES, Local.NONE_AGAIN = 3, 24 * 3600
function Local.noneTries(target)
    local f = io.open(target .. ".none", "r")
    if not f then return 0 end
    local n = tonumber((f:read("*a") or ""):match("%d+"))
    f:close()
    return n or 1
end
-- One more look on the "no cover" mark (also for a book that stopped the
-- covers process when made alone: aleph_cover_job.lua).
function Local.markNoCover(target)
    local tries = Local.noneTries(target) + 1
    local f = io.open(target .. ".none", "w")
    if f then f:write(tostring(tries)); f:close() end
    return tries
end
-- Whether the thumbnail `target` may be made (again) now.
function Local.coverDue(target)
    local none = target .. ".none"
    if lfs.attributes(none, "mode") ~= "file" then return true end
    if Local.noneTries(target) >= Local.NONE_TRIES then return false end
    local at = tonumber(lfs.attributes(none, "modification")) or 0
    return os.time() - at >= Local.NONE_AGAIN
end

-- Makes the thumbnail `target` (no taller than th) from the book's own
-- cover: the book is opened for it, the slow part. Takes only paths, so it
-- can run in a background process (aleph_cover_job.lua). The picture is
-- written beside its place and moved there whole, so a half-written file
-- is never taken for a cover. True when the thumbnail is there.
function Local.extractCover(book_path, target, th)
    local bb
    local looked = false
    local ok = pcall(function()
        bb = require("apps/filemanager/filemanagerbookinfo"):getCoverImage(nil, book_path)
        looked = true
        if bb and bb:getHeight() > th then
            local nw = math.max(1, math.floor(bb:getWidth() * th / bb:getHeight() + 0.5))
            -- true: the full-size original is released as it is scaled.
            bb = require("ui/renderimage"):scaleBlitBuffer(bb, nw, th, true)
        end
        if bb then
            local part = target .. ".part"
            bb:writePNG(part)
            if lfs.attributes(part,"mode") == "file" then os.rename(part, target) end
        end
    end)
    if bb then pcall(bb.free, bb) end
    local made = ok and lfs.attributes(target,"mode") == "file" or false
    -- The book was read and has no cover: remember it (1.3.75).
    -- 1.4.38 (GitHub issue 17): KOReader answers "no cover" also when it
    -- could not open the book at that moment (memory short, the file busy):
    -- such a book was marked for good and kept showing only its title. Now
    -- the mark is made only when the book opens, and counts the looks
    -- (final after Local.NONE_TRIES, a day apart); a book that does not open
    -- is tried again later, unmarked.
    if ok and looked and not bb and not made then
        local opened = false
        pcall(function()
            local doc = Registry:openDocument(book_path)
            if doc then opened = true; doc:close() end
        end)
        if opened then
            local tries = Local.markNoCover(target)
            pcall(function() require("logger").info("Aleph: cover: none in this book (look " .. tries .. " of " .. Local.NONE_TRIES .. "):", book_path) end)
        else
            pcall(function() require("logger").warn("Aleph: cover: the book could not be opened for its cover, tried again later:", book_path) end)
        end
    elseif not ok then
        pcall(function() require("logger").warn("Aleph: cover: making the cover failed, tried again later:", book_path) end)
    end
    return made
end

-- The book's cover, made now if need be (the screen waits for it). Home
-- makes covers in the background instead (Browser:queueCovers); this is for
-- where that cannot be done.
function Local:cover(book)
    if book.cover_path and lfs.attributes(book.cover_path,"mode") == "file" then return book.cover_path end
    if book.cover_checked then return nil end
    book.cover_checked = true
    local path, target, th = self:coverQuick(book)
    if path then return path end
    if target and Local.extractCover(book.path, target, th) then book.cover_path = target; return target end
end

return Local
