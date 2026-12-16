-- Aleph modification, 2026-11-10: a book's page count, from Calibre first.
--[[--
Calibre keeps a page count in a custom column (the Count Pages plugin's
"#pages", or any column whose name says pages). It reaches the device in
three ways, tried in this order:

  1. metadata.opf next to the book (a Calibre library folder, or Save to disk)
  2. the OPF inside an EPUB: Calibre writes its custom columns there when it
     sends or saves a book with its metadata
  3. metadata.calibre (or .metadata.calibre) in a folder above the book,
     written by Calibre's device driver, when it still has the columns

Without any of them, KOReader's own count is used (it depends on the font
and margins), and the caption says so. Looked up when a book's page opens,
and kept until the files change.
]]

local lfs = require("libs/libkoreader-lfs")
local try = require("aleph_try").call

local Pages = {}

local function unescape(s)
    return (s:gsub("&quot;", '"'):gsub("&apos;", "'"):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&amp;", "&"))
end

-- Whether a Calibre column name is a page count.
local function pageColumn(name)
    name = tostring(name or ""):lower():gsub("^#", "")
    return name:find("page", 1, true) ~= nil or name == "pgs"
end
Pages.pageColumn = pageColumn

local function positive(v)
    v = tonumber(v)
    if v and v >= 1 and v < 1e6 then return math.floor(v + 0.5) end
end

-- A Calibre column's value, when it is a plain number. A column of text that
-- merely starts with digits (the "#npages" column of page-count buckets holds
-- "300s") is not a page count.
local function numberValue(body)
    return positive(body:match('"#value#"%s*:%s*"?([%d%.]+)"?%s*[,}]'))
end

-- The tag name may carry a namespace prefix: Calibre writes <opf:meta ...> as
-- well as <meta ...>.
local META_TAG = "<[%w_]*:?meta%s[^>]*>"

-- The page count in an OPF's text, or nil.
function Pages.fromOpf(xml)
    if type(xml) ~= "string" or xml == "" then return nil end
    -- OPF 2: one <meta name="calibre:user_metadata:#pages" content="{json}"/>
    -- per column (attributes in either order).
    local best, best_rank
    local function offer(name, n)
        if not n then return end
        -- A column named just "pages" wins over one that only mentions pages.
        local rank = tostring(name):lower():gsub("^#", ""):match("^pages?$") and 0 or 1
        if not best_rank or rank < best_rank then best, best_rank = n, rank end
    end
    for tag in xml:gmatch(META_TAG) do
        local name = tag:match('name%s*=%s*"calibre:user_metadata:([^"]+)"') or tag:match("name%s*=%s*'calibre:user_metadata:([^']+)'")
        if name and pageColumn(name) then
            local content = tag:match('content%s*=%s*"([^"]*)"') or tag:match("content%s*=%s*'([^']*)'")
            offer(name, content and numberValue(unescape(content)))
        end
    end
    if best then return best end
    -- OPF 3: all columns in one <meta property="calibre:user_metadata">{json}</meta>
    -- (or <opf:meta ...>).
    local blob = xml:match('<[%w_]*:?meta[^>]-property%s*=%s*"calibre:user_metadata"[^>]*>(.-)</[%w_]*:?meta>')
    if blob then
        blob = unescape(blob)
        for key, body in blob:gmatch('"(#[^"]+)"%s*:%s*(%b{})') do
            if pageColumn(key) then offer(key, numberValue(body)) end
        end
    end
    return best
end

local function readFile(path, limit)
    local f = io.open(path, "r")
    if not f then return nil end
    local data = f:read(limit or "*a")
    f:close()
    return data
end

-- 2. The OPF inside an EPUB, found through META-INF/container.xml.
-- Aleph modification, 2026-11-25 (1.3.81): the archive is closed whatever
-- happens (it was left open when a step failed), and the last answer is kept:
-- the scan asks twice for the same book (its details, then its page count).
-- crash.log 6ca48d76: the 950-book scan of 1.3.80 took KOReader from 91 to 285 MB.
local last_path, last_stamp, last_xml
-- 1.3.960: an entry bigger than this is not read into memory.
Pages.MAX_OPF_BYTES = 4 * 1024 * 1024
Pages.MAX_OPF_DIR = 2 * 1024 * 1024
function Pages.epubOpf(path)
    local stamp = (lfs.attributes(path, "modification") or 0) .. ":" .. (lfs.attributes(path, "size") or 0)
    if last_path == path and last_stamp == stamp then return last_xml end
    local arc
    local ok, xml = pcall(function()
        local Archiver = require("ffi/archiver")
        arc = Archiver.Reader:new()
        -- The sizes first, from the zip's directory (a huge directory, or a
        -- huge entry, is left alone).
        local ents, why
        local okb, Check = pcall(require, "aleph_bookcheck")
        if okb and (Check.entriesFor or Check.zipEntries) then ents, why = (Check.entriesFor or Check.zipEntries)(path, Pages.MAX_OPF_DIR) end
        if not ents and why == "directory too big" then return nil end
        local function small(name, size)
            size = size or (ents and ents[name] and ents[name].size)
            -- 1.3.963: a size that is not known is not taken for small.
            return type(size) == "number" and size >= 0 and size <= Pages.MAX_OPF_BYTES
        end
        if not arc:open(path) then return nil end
        local container = small("META-INF/container.xml") and require("aleph_zip_read").extract(arc, "META-INF/container.xml")
        local opf_path = container and container:match('full%-path%s*=%s*"([^"]+)"')
        local opf
        if opf_path and small(opf_path) then opf = require("aleph_zip_read").extract(arc, opf_path) end
        if not opf then
            -- No container: the first .opf in the archive.
            for entry in arc:iterate() do
                if entry.mode == "file" and entry.path:lower():match("%.opf$") then
                    if small(entry.path, tonumber(entry.size)) then opf = arc:extractToMemory(entry.path) end
                    break
                end
            end
        end
        return opf
    end)
    if arc then pcall(arc.close, arc) end
    xml = ok and xml or nil
    last_path, last_stamp, last_xml = path, stamp, xml
    return xml
end

-- A numbered XML entity (&#233; or &#xE9;) as UTF-8.
local function codepoint(n)
    if not n or n < 1 or n > 0x10FFFF then return nil end
    if n < 0x80 then return string.char(n) end
    local function cont(shift) return 0x80 + math.floor(n / shift) % 64 end
    if n < 0x800 then return string.char(0xC0 + math.floor(n / 64), cont(1)) end
    if n < 0x10000 then return string.char(0xE0 + math.floor(n / 4096), cont(64), cont(1)) end
    return string.char(0xF0 + math.floor(n / 262144), cont(4096), cont(64), cont(1))
end

-- An OPF element's text as written: CDATA taken out, XML entities decoded once
-- (a description is usually HTML, escaped), cut at 6000 bytes.
local function elementText(v)
    local cdata = v:match("^%s*<!%[CDATA%[(.-)%]%]>%s*$")
    if cdata then
        v = cdata
    else
        v = v:gsub("&#[xX](%x+);", function(h) return codepoint(tonumber(h, 16)) end)
        v = v:gsub("&#(%d+);", function(d) return codepoint(tonumber(d)) end)
        v = unescape(v)
    end
    v = v:gsub("^%s+", ""):gsub("%s+$", "")
    if #v > 6000 then
        local cut = 6000
        while cut > 0 and (v:byte(cut + 1) or 0) >= 0x80 and (v:byte(cut + 1) or 0) < 0xC0 do cut = cut - 1 end
        v = v:sub(1, cut)
    end
    return v ~= "" and v or nil
end

-- The title, authors, series, language, description and tags (keywords, one
-- per line) in an OPF's text, or nil when it has
-- no title. Aleph modification, 2026-11-25 (1.3.79): reading these from the
-- EPUB's OPF takes a few milliseconds; KOReader's way (opening the book) took
-- about a second each, and a library of 400 books never finished its first
-- scan (crash.log 25 Nov 13:20).
function Pages.propsFromOpf(xml)
    if type(xml) ~= "string" or xml == "" then return nil end
    local function clean(v)
        v = unescape((v or ""):gsub("<[^>]*>", ""))
        v = v:gsub("^%s+", ""):gsub("%s+$", "")
        return v ~= "" and v or nil
    end
    local title = clean(xml:match("<dc:title[^>]*>(.-)</dc:title>"))
    if not title then return nil end
    local authors = {}
    for body in xml:gmatch("<dc:creator[^>]*>(.-)</dc:creator>") do
        local a = clean(body)
        if a then authors[#authors + 1] = a end
    end
    local props = { title = title, authors = #authors > 0 and table.concat(authors, "\n") or nil,
        language = clean(xml:match("<dc:language[^>]*>(.-)</dc:language>")) }
    -- 1.3.923: the description and the tags too. Without them, every EPUB read
    -- this way (since 1.3.79) had an empty information page.
    local description = xml:match("<dc:description[^>]*[^/>]>(.-)</dc:description>")
        or xml:match("<dc:description>(.-)</dc:description>")
    props.description = description and elementText(description) or nil
    local tags = {}
    for body in xml:gmatch("<dc:subject[^>]*>(.-)</dc:subject>") do
        local tag = elementText(body)
        if tag then tags[#tags + 1] = (tag:gsub("%s*\n%s*", " ")) end
    end
    props.keywords = #tags > 0 and table.concat(tags, "\n") or nil
    for tag in xml:gmatch(META_TAG) do
        local name = tag:match('name%s*=%s*"([^"]*)"') or tag:match("name%s*=%s*'([^']*)'")
        local content = tag:match('content%s*=%s*"([^"]*)"') or tag:match("content%s*=%s*'([^']*)'")
        if name == "calibre:series" and content then props.series = clean(content)
        elseif name == "calibre:series_index" and content then props.series_index = tonumber(clean(content)) end
    end
    -- Aleph modification, 2026-12-16 (1.5.12): the EPUB 3 way, which Calibre
    -- writes in place of calibre:series: <meta property="belongs-to-collection"
    -- id="x">Series</meta>, refined by collection-type and group-position.
    -- Books never opened lost their series (GitHub issue 21).
    if not props.series and xml:find("belongs-to-collection", 1, true) then
        local function attr(attrs, key)
            return attrs:match("%s" .. key .. '%s*=%s*"([^"]*)"') or attrs:match("%s" .. key .. "%s*=%s*'([^']*)'")
        end
        -- Each <meta ...>text</meta> with text (self-closing ones have none).
        local metas = {}
        for attrs, body in xml:gmatch("<[%w_]*:?meta(%s[^>]*)>([^<]*)<") do
            if not attrs:match("/%s*$") then metas[#metas + 1] = { attrs = attrs, text = clean(body) } end
        end
        local refines = {}
        for _i, m in ipairs(metas) do
            local ref, prop = attr(m.attrs, "refines"), attr(m.attrs, "property")
            if ref and prop then
                ref = ref:gsub("^#", "")
                refines[ref] = refines[ref] or {}
                refines[ref][prop] = m.text
            end
        end
        local first
        for _i, m in ipairs(metas) do
            local name = m.text
            if attr(m.attrs, "property") == "belongs-to-collection" and name then
                local id = attr(m.attrs, "id")
                local r = id and refines[id] or {}
                local kind = r["collection-type"]
                -- A collection marked as a set (not a series) is not taken;
                -- an unmarked one is, if no marked series comes.
                if kind == "series" then first = { name, r["group-position"] }; break end
                if kind == nil and not first then first = { name, r["group-position"] } end
            end
        end
        if first then
            props.series = first[1]
            props.series_index = tonumber(first[2])
        end
    end
    return props
end

-- 3. Calibre's device file: lpath -> pages, read once per file and change.
local device_files = {}
local function deviceIndex(file)
    local mtime = lfs.attributes(file, "modification")
    if not mtime then return nil end
    local hit = device_files[file]
    if hit and hit.mtime == mtime then return hit.map end
    local map = {}
    try(function()
        local books
        local ok_rj, rapidjson = pcall(require, "rapidjson")
        if ok_rj and rapidjson.load_calibre then books = rapidjson.load_calibre(file)
        elseif ok_rj and rapidjson.load then books = rapidjson.load(file)
        else books = require("json").decode(readFile(file)) end
        for _i, b in ipairs(books or {}) do
            local um = type(b) == "table" and b.user_metadata
            if type(b.lpath) == "string" and type(um) == "table" then
                for key, col in pairs(um) do
                    if pageColumn(key) and type(col) == "table" then
                        local n = positive(col["#value#"])
                        if n then map[b.lpath] = n; break end
                    end
                end
            end
        end
    end)
    device_files[file] = { mtime = mtime, map = map }
    return map
end

function Pages.fromDevice(path)
    local dir = path:match("^(.*)/[^/]*$")
    for _level = 1, 8 do
        if not dir or dir == "" then break end
        for _i, name in ipairs({ "metadata.calibre", ".metadata.calibre" }) do
            local file = dir .. "/" .. name
            if lfs.attributes(file, "mode") == "file" then
                local map = deviceIndex(file)
                local lpath = path:sub(#dir + 2)
                local n = map and map[lpath]
                if n then return n end
            end
        end
        dir = dir:match("^(.*)/[^/]*$")
    end
    return nil
end

-- KOReader's count: the sidecar's, as the book was last laid out.
local function koreaderPages(book)
    local n
    try(function()
        local ds = require("docsettings"):open(book.path)
        n = positive(ds:readSetting("doc_pages"))
        if not n then
            local stats = ds:readSetting("stats")
            n = positive(type(stats) == "table" and stats.pages)
        end
    end)
    return n or positive(book.props and book.props.pages)
end

-- The year a book came out, from an OPF's dc:date (the publication date,
-- not a modification date), or nil. Calibre writes 0101-01-01 for "none".
function Pages.yearFromOpf(xml)
    if type(xml) ~= "string" then return nil end
    local best
    for attrs, value in xml:gmatch("<dc:date([^>]*)>(.-)</dc:date>") do
        local event = attrs:match('event%s*=%s*"([^"]+)"')
        local year = tonumber(value:match("^%s*(%d%d%d%d)"))
        if year and year >= 1000 and year <= 2200 and (not event or event == "publication" or event == "original-publication") then
            if not best or event then best = year end
        end
    end
    return best
end

-- The ISBN in an OPF's dc:identifier (opf:scheme="ISBN", urn:isbn:, or a
-- 13-digit 978/979 number), or nil.
function Pages.isbnFromOpf(xml)
    if type(xml) ~= "string" then return nil end
    for attrs, value in xml:gmatch("<dc:identifier([^>]*)>(.-)</dc:identifier>") do
        local v = value:gsub("^%s*urn:isbn:", ""):gsub("[%s%-]", "")
        local scheme = (attrs:match('scheme%s*=%s*"([^"]+)"') or ""):lower()
        if (scheme == "isbn" or value:lower():find("isbn", 1, true) or v:match("^97[89]%d%d%d%d%d%d%d%d%d%d$"))
                and (v:match("^%d%d%d%d%d%d%d%d%d[%dXx]$") or v:match("^%d%d%d%d%d%d%d%d%d%d%d%d%d$")) then
            return v:upper()
        end
    end
    return nil
end

-- What the library keeps of a book's OPF: { pages = n|nil, year = n|nil },
-- from metadata.opf next to the book or the OPF inside an EPUB. Read once
-- per file, when the library is scanned.
function Pages.bookInfo(path)
    local dir = path:match("^(.*)/[^/]*$") or ""
    local opf = dir .. "/metadata.opf"
    local info = {}
    if lfs.attributes(opf, "mode") == "file" then
        local xml = readFile(opf, 262144)
        info.pages, info.year, info.isbn = Pages.fromOpf(xml), Pages.yearFromOpf(xml), Pages.isbnFromOpf(xml)
    end
    if (not info.pages or not info.year) and path:lower():match("%.epub$") then
        local xml = Pages.epubOpf(path)
        info.pages = info.pages or Pages.fromOpf(xml)
        info.year = info.year or Pages.yearFromOpf(xml)
        info.isbn = info.isbn or Pages.isbnFromOpf(xml)
    end
    return info
end

local memo = {}

-- { pages = n, calibre = true|false } or nil.
function Pages.of(book)
    if type(book) ~= "table" or type(book.path) ~= "string" then return nil end
    local path = book.path
    local dir = path:match("^(.*)/[^/]*$") or ""
    local opf = dir .. "/metadata.opf"
    local opf_mtime = lfs.attributes(opf, "modification")
    local key = table.concat({ tostring(book.modified), tostring(opf_mtime) }, "|")
    local hit = memo[path]
    if hit and hit.key == key then
        if hit.result and hit.result.calibre then return hit.result end
        -- KOReader's own count changes as books are opened: asked again.
        local n = koreaderPages(book)
        return n and { pages = n, calibre = false } or nil
    end
    local n = book.opf and book.opf.pages
    if not n and opf_mtime then n = Pages.fromOpf(readFile(opf, 262144)) end
    if not n and path:lower():match("%.epub$") then n = Pages.fromOpf(Pages.epubOpf(path)) end
    if not n then n = Pages.fromDevice(path) end
    local result
    if n then result = { pages = n, calibre = true }
    else
        local k = koreaderPages(book)
        result = k and { pages = k, calibre = false } or false
    end
    memo[path] = { key = key, result = result }
    return result or nil
end

return Pages
