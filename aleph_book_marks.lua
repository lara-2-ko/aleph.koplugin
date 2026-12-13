-- Aleph modification, 2026-12-08 (1.4.60): Book Marks (bookmarks.reviews,
-- Literary Hub's book review site) in The Booksheet widget.
--[[--
The Booksheet widget showed only the headlines The Booksheet plugin
(booksheet.koplugin, by ironicsans) had fetched. The user asked for Book
Marks too. Aleph reads Book Marks' own RSS feed itself, in a background
process (aleph_job.lua), never on KOReader's own loop, at most once every
MAX_AGE while the widget is on Home and the e-reader is online; The
Booksheet's files are not touched. What it keeps (settings/aleph_book_marks.lua):

    { at = <time>, items = { { title, link, date (time), summary, text }, … } }

`text` is the review's body as plain text, cut at MAX_TEXT, so a tap on a
headline opens it without the internet. Settings > Home > "Book Marks in The
Booksheet" turns it off (settings.booksheet_bookmarks_off).

    BookMarks.enabled(settings)
    BookMarks.items(host)      the kept items; a fetch started when they are old
    BookMarks.parse(xml, now)  the feed's items (tests)
    BookMarks.fetch(host, force)
    BookMarks.open(index)      the review in a text viewer
    BookMarks.sig()            what changes the drawing
]]

local BookMarks = {}

BookMarks.URL = "https://bookmarks.reviews/feed/"
BookMarks.DOMAIN = "bookmarks.reviews"
BookMarks.MAX_ITEMS = 10
BookMarks.MAX_TEXT = 40 * 1024
BookMarks.MAX_FEED = 2 * 1024 * 1024
BookMarks.MAX_AGE = 6 * 3600   -- a new look after this long
BookMarks.RETRY = 30 * 60      -- and not more often than this after a failed one
BookMarks.TIMEOUT = 60

local cache   -- nil: not read yet; false: nothing kept
local busy, last_try = false, 0

local function cacheFile()
    return require("datastorage"):getSettingsDir() .. "/aleph_book_marks.lua"
end

local function readCache()
    if cache == nil then
        local ok, data = pcall(function() return require("aleph_file").read(cacheFile()) end)
        cache = ok and type(data) == "table" and type(data.items) == "table" and data or false
    end
    return cache or nil
end

function BookMarks._reset(value) cache, busy, last_try = value, false, 0 end -- (tests)

function BookMarks.enabled(settings)
    return not (type(settings) == "table" and settings.booksheet_bookmarks_off == true)
end

-- ---------------------------------------------------------------- reading
local ENTITIES = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ", hellip = "…",
    mdash = "—", ndash = "–", rsquo = "’", lsquo = "‘", rdquo = "”", ldquo = "“" }

local function utf8char(n)
    n = tonumber(n)
    if not n or n < 0 or n > 0x10FFFF then return "" end
    if n < 0x80 then return string.char(n) end
    if n < 0x800 then return string.char(0xC0 + math.floor(n / 0x40), 0x80 + n % 0x40) end
    if n < 0x10000 then
        return string.char(0xE0 + math.floor(n / 0x1000), 0x80 + math.floor(n / 0x40) % 0x40, 0x80 + n % 0x40)
    end
    return string.char(0xF0 + math.floor(n / 0x40000), 0x80 + math.floor(n / 0x1000) % 0x40,
        0x80 + math.floor(n / 0x40) % 0x40, 0x80 + n % 0x40)
end

local function decode(s)
    s = s:gsub("&#[xX](%x+);", function(h) return utf8char(tonumber(h, 16)) end)
    s = s:gsub("&#(%d+);", function(d) return utf8char(d) end)
    s = s:gsub("&(%a+);", function(name) return ENTITIES[name] or ("&" .. name .. ";") end)
    return s
end

local function cdata(s)
    if type(s) ~= "string" then return nil end
    local inner = s:match("^%s*<!%[CDATA%[(.-)%]%]>%s*$")
    return inner or s
end

-- HTML to plain text: paragraphs kept as blank lines.
function BookMarks.plain(html)
    if type(html) ~= "string" then return nil end
    local s = html
    s = s:gsub("<[Ss][Cc][Rr][Ii][Pp][Tt].-</[Ss][Cc][Rr][Ii][Pp][Tt]>", "")
    s = s:gsub("<[Ss][Tt][Yy][Ll][Ee].-</[Ss][Tt][Yy][Ll][Ee]>", "")
    s = s:gsub("<[Bb][Rr]%s*/?>", "\n")
    s = s:gsub("</[Pp]>", "\n\n"):gsub("</[Hh]%d>", "\n\n"):gsub("</[Ll][Ii]>", "\n"):gsub("</[Bb][Ll][Oo][Cc][Kk][Qq][Uu][Oo][Tt][Ee]>", "\n\n")
    s = s:gsub("<[^>]*>", "")
    s = decode(s)
    s = s:gsub("[ \t\r]+", " "):gsub(" *\n *", "\n"):gsub("\n\n\n+", "\n\n")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    return s ~= "" and s or nil
end

local MONTHS = { Jan = 1, Feb = 2, Mar = 3, Apr = 4, May = 5, Jun = 6, Jul = 7, Aug = 8, Sep = 9, Oct = 10, Nov = 11, Dec = 12 }
-- "Fri, 04 Dec 2026 09:45:48 +0000" to a time (UTC, close enough for a date).
function BookMarks.date(s)
    if type(s) ~= "string" then return nil end
    local d, mon, y, hh, mm = s:match("(%d+)%s+(%a+)%s+(%d%d%d%d)%s+(%d+):(%d+)")
    if not d or not MONTHS[mon] then return nil end
    return os.time{ year = tonumber(y), month = MONTHS[mon], day = tonumber(d), hour = tonumber(hh), min = tonumber(mm) }
end

local function tag(item, name)
    return item:match("<" .. name .. "[^>]*>(.-)</" .. name .. ">")
end

function BookMarks.parse(xml, now)
    if type(xml) ~= "string" or not xml:find("<item", 1, true) then return nil end
    local items = {}
    for item in xml:gmatch("<item[%s>].-</item>") do
        if #items >= BookMarks.MAX_ITEMS then break end
        local title = BookMarks.plain(cdata(tag(item, "title")))
        if title then
            local text = BookMarks.plain(cdata(tag(item, "content:encoded")))
            if text and #text > BookMarks.MAX_TEXT then
                text = text:sub(1, BookMarks.MAX_TEXT):gsub("[\128-\191]*$", ""):gsub("[\192-\255]$", "") .. "…"
            end
            items[#items + 1] = {
                title = title,
                link = (cdata(tag(item, "link")) or ""):gsub("^%s+", ""):gsub("%s+$", ""),
                date = BookMarks.date(tag(item, "pubDate")),
                summary = BookMarks.plain(cdata(tag(item, "description"))),
                text = text,
            }
        end
    end
    if #items == 0 then return nil end
    return { at = now or os.time(), items = items }
end

-- ---------------------------------------------------------------- asking
local function get(url)
    local socketutil = require("socketutil")
    local body, size = {}, 0
    local function sink(chunk)
        if chunk then
            size = size + #chunk
            if size > BookMarks.MAX_FEED then return nil, "too big" end
            body[#body + 1] = chunk
        end
        return 1
    end
    socketutil:set_timeout(15, 30)
    local ok, code = pcall(function()
        local https = require("aleph_https")
        local _r, status = https.request{
            url = url, method = "GET", sink = sink,
            headers = { ["User-Agent"] = "Aleph-KOReader (e-reader home screen; book news)", ["Accept"] = "application/rss+xml, application/xml" },
        }
        return status
    end)
    socketutil:reset_timeout()
    if ok and code == 200 then return table.concat(body) end
    return nil
end

local function online()
    local ok, on = pcall(function() return require("ui/network/manager"):isConnected() end)
    return ok and on and true or false
end

function BookMarks.fetch(host, force)
    if busy then return false end
    if not force and os.time() - last_try < BookMarks.RETRY then return false end
    if not online() then return false end
    local Job = require("aleph_job")
    if not Job.available() then return false end
    busy, last_try = true, os.time()
    local File = require("aleph_file")
    local out = cacheFile() .. ".new"
    os.remove(out)
    local url = BookMarks.URL
    local pid = Job.start(function()
        local body = get(url)
        local answer = body and BookMarks.parse(body, os.time())
        if answer then File.write(out, answer) end
    end, { optional = true, name = "book marks" })
    if not pid then busy = false; return false end
    Job.watch(pid, { every = 1, timeout = BookMarks.TIMEOUT, on_done = function()
        busy = false
        local answer = File.read(out)
        os.remove(out)
        if type(answer) == "table" and type(answer.items) == "table" and #answer.items > 0 then
            cache = answer
            pcall(File.write, cacheFile(), answer)
            pcall(function() require("logger").info("Aleph: Book Marks:", #answer.items, "reviews") end)
            if host and not host.closed and host.mode == "home" and host.updateItems then pcall(host.updateItems, host) end
        else
            pcall(function() require("logger").info("Aleph: Book Marks: no answer this time") end)
        end
    end })
    return true
end

-- The kept items; a fetch is started after this draw when they are old.
function BookMarks.items(host)
    local c = readCache()
    local at = c and tonumber(c.at) or 0
    if host and os.time() - at > BookMarks.MAX_AGE then
        pcall(function()
            require("ui/uimanager"):nextTick(function() BookMarks.fetch(host) end)
        end)
    end
    return c and c.items or {}
end

function BookMarks.sig()
    local c = readCache()
    return tostring(c and c.at)
end

-- ---------------------------------------------------------------- reading one
function BookMarks.open(index)
    local c = readCache()
    local it = c and c.items and c.items[tonumber(index) or 0]
    if not it then return false end
    local parts = {}
    if it.date then parts[#parts + 1] = require("aleph_dates").dayMonthYear(it.date) end
    parts[#parts + 1] = (it.text or it.summary or "")
    if it.link and it.link ~= "" then parts[#parts + 1] = it.link end
    local ok = pcall(function()
        require("ui/uimanager"):show(require("ui/widget/textviewer"):new{
            title = it.title .. " · Book Marks",
            text = table.concat(parts, "\n\n"),
            justified = false,
        })
    end)
    return ok
end

-- The Booksheet's headlines and Book Marks', taken in turn (one of each),
-- each Book Marks one carrying its index for the tap. Pure (tests).
function BookMarks.merge(stories, items, max)
    local out = {}
    local a, b = stories or {}, items or {}
    local i, j = 1, 1
    while (#out < (max or 12)) and (i <= #a or j <= #b) do
        if i <= #a then out[#out + 1] = a[i]; i = i + 1 end
        if j <= #b and #out < (max or 12) then
            out[#out + 1] = { title = b[j].title, domain = BookMarks.DOMAIN, book_marks = j }
            j = j + 1
        end
    end
    return out
end

return BookMarks
