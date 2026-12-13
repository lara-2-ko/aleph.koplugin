-- Aleph modification, 2026-11-21: Calibre-Web (or Calibre's content server)
-- through its OPDS catalogue.
--[[--
Nothing here runs until the reader opens Calibre-Web (the Go to entry in
Aleph's menu, or the Calibre-Web widget), and nothing is asked of the
server unless Wi-Fi is already on. Every request runs in a background
process (aleph_job.lua), so Aleph never waits on the network.

    CW.configured()                 a server address is set
    CW.fetch(url, cb)               cb(feed) or cb(nil, why): one OPDS page
    CW.covers(entries, cb)          the covers of these books, fetched into
                                    the cache; cb() when some arrived
    CW.download(entry, path, cb)    the book's file saved at path; cb(ok, why)
    CW.match(entry, index)          the book on the device: { path, update }
    CW.localIndex(books)            what match looks in, built once a session

A feed: { title, entries = { ... }, next = url, search = template }. An
entry: { id, uuid, title, authors = { }, updated = epoch, summary, tags,
nav = url (a list of more entries), cover, thumb, files = { { href,
type, ext, size } } }.

Saved in Aleph's settings: cweb = { url, user, pass, folder, count }.
The password is kept as typed in KOReader's settings file.
]]

local lfs = require("libs/libkoreader-lfs")
local Prefs = require("aleph_prefs")

local CW = {}

CW.TIMEOUT = 60        -- seconds for one page of the catalogue
CW.MAX_DEVICE_FILE = 40 * 1048576 -- metadata.calibre bigger than this is not read
CW.DOWNLOAD_TIMEOUT = 600

-- ------------------------------------------------------------ settings
function CW.config()
    local c = Prefs.get().cweb
    return type(c) == "table" and c or {}
end

function CW.set(key, value)
    local c = {}
    for k, v in pairs(CW.config()) do c[k] = v end
    if value == "" then value = nil end
    local changed = c[key] ~= value
    c[key] = value
    -- (another address: checked again)
    if changed and key == "url" then c.no_verify = nil end
    Prefs.set("cweb", next(c) and c or nil)
    -- Another server (or another account on it): the catalogue kept for the
    -- Library is the old one's (1.3.17).
    if changed and (key == "url" or key == "user" or key == "server") then
        pcall(function() require("aleph_cweb_library").forget() end)
    end
    -- Written to the settings file now, not when KOReader next saves: a
    -- device restarted by hand would otherwise lose them (1.3.12).
    -- 1.3.74: only when something changed (the file is all of KOReader's settings).
    if changed then pcall(function() G_reader_settings:flush() end) end
end

function CW.configured()
    local url = CW.config().url
    return type(url) == "string" and url ~= ""
end

-- The catalogue's first page: the address as given, with /opds added when
-- it is a server's address.
-- Aleph modification, 2026-12-05 (1.3.941): the server can be BookOrbit,
-- read through its OPDS catalogue. Chosen in Settings, or told by the address.
function CW.bookorbit()
    local c = CW.config()
    return c.server == "bookorbit" or tostring(c.url or ""):find("/api/v1/opds", 1, true) ~= nil
end
-- A text that names Calibre-Web, naming the server in use.
function CW.label(s)
    if CW.bookorbit() then return (s:gsub("Calibre%-Web", "BookOrbit")) end
    return s
end
-- BookOrbit's books are known by its number, not by Calibre's identifier.
function CW.fromBookOrbit(uuid) return tostring(uuid or ""):match("^bookorbit%-%d+$") ~= nil end

function CW.rootURL()
    local url = tostring(CW.config().url or ""):gsub("%s+", ""):gsub("/+$", "")
    if url == "" then return nil end
    if not url:match("^https?://") then url = "http://" .. url end
    if not url:match("/opds") then url = url .. (CW.bookorbit() and "/api/v1/opds" or "/opds") end
    return url
end

-- Where downloads go: the folder chosen, else the first library folder,
-- else KOReader's home folder.
function CW.folder(browser)
    local f = CW.config().folder
    if type(f) == "string" and f ~= "" and lfs.attributes(f, "mode") == "directory" then return f end
    local roots = browser and browser.settings and browser.settings.library_roots
    if type(roots) == "table" and roots[1] and lfs.attributes(roots[1], "mode") == "directory" then return roots[1] end
    local home = G_reader_settings and G_reader_settings:readSetting("home_dir")
    if home and lfs.attributes(home, "mode") == "directory" then return home end
    return nil
end

function CW.online()
    local ok, on = pcall(function() return require("ui/network/manager"):isConnected() end)
    return ok and on and true or false
end

-- -------------------------------------------------------------- reading
-- A code point as UTF-8 (LuaJIT has no utf8 library).
local function utf8char(n)
    n = tonumber(n)
    if not n or n < 0 or n > 0x10FFFF then return "" end
    local char = string.char
    if n < 0x80 then return char(n) end
    if n < 0x800 then return char(0xC0 + math.floor(n / 0x40), 0x80 + n % 0x40) end
    if n < 0x10000 then
        return char(0xE0 + math.floor(n / 0x1000), 0x80 + math.floor(n / 0x40) % 0x40, 0x80 + n % 0x40)
    end
    return char(0xF0 + math.floor(n / 0x40000), 0x80 + math.floor(n / 0x1000) % 0x40,
        0x80 + math.floor(n / 0x40) % 0x40, 0x80 + n % 0x40)
end

local function unescape(s)
    if not s then return nil end
    s = s:gsub("<!%[CDATA%[(.-)%]%]>", "%1")
    s = s:gsub("&#(%d+);", utf8char)
    s = s:gsub("&#x(%x+);", function(n) return utf8char(tonumber(n, 16)) end)
    return (s:gsub("&quot;", '"'):gsub("&apos;", "'"):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&nbsp;", " "):gsub("&amp;", "&"))
end
CW.unescape = unescape

local function stripTags(s)
    if not s then return nil end
    s = unescape(s)
    s = s:gsub("<br%s*/?>", "\n"):gsub("</p>", "\n\n"):gsub("<[^>]+>", "")
    s = unescape(s) -- summaries are often escaped HTML, escaped once more
    s = s:gsub("<br%s*/?>", "\n"):gsub("</p>", "\n\n"):gsub("<[^>]+>", "")
    s = s:gsub("\r", ""):gsub("[ \t]+", " "):gsub("\n%s*\n%s*\n+", "\n\n")
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end
CW.stripTags = stripTags

local function attr(tag, name)
    return unescape(tag:match("%f[%w]" .. name .. '%s*=%s*"([^"]*)"') or tag:match("%f[%w]" .. name .. "%s*=%s*'([^']*)'"))
end

local function inner(xml, tag)
    return xml:match("<" .. tag .. "[^>]*>(.-)</" .. tag .. ">")
end

-- An ISO date ("2024-03-01T10:20:30+00:00" or "...Z") as seconds since 1970, UTC.
function CW.isoTime(s)
    if type(s) ~= "string" then return nil end
    local y, mo, d, h, mi, sec = s:match("(%d%d%d%d)-(%d%d)-(%d%d)[T ](%d%d):(%d%d):?(%d*)")
    if not y then
        y, mo, d = s:match("(%d%d%d%d)-(%d%d)-(%d%d)")
        if not y then return nil end
        h, mi, sec = 0, 0, 0
    end
    -- Days since 1970 from the date itself (no time zone of the device in it).
    y, mo, d = tonumber(y), tonumber(mo), tonumber(d)
    local yy = mo <= 2 and y - 1 or y
    local era = math.floor(yy / 400)
    local yoe = yy - era * 400
    local doy = math.floor((153 * (mo + (mo > 2 and -3 or 9)) + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    local days = era * 146097 + doe - 719468
    local secs = days * 86400 + tonumber(h) * 3600 + tonumber(mi) * 60 + (tonumber(sec) or 0)
    local sign, oh, om = s:match("([%+%-])(%d%d):?(%d%d)$")
    if sign then
        local off = (tonumber(oh) * 3600 + tonumber(om) * 60) * (sign == "+" and 1 or -1)
        secs = secs - off
    end
    return secs
end

-- A link's address against the page it is on.
function CW.resolve(base, href)
    if not href or href == "" then return nil end
    if href:match("^%a[%w+.-]*://") then return href end
    local scheme_host = base:match("^(%a[%w+.-]*://[^/]+)")
    if href:sub(1, 2) == "//" then return (base:match("^(%a[%w+.-]*:)") or "http:") .. href end
    if href:sub(1, 1) == "/" then return (scheme_host or "") .. href end
    if href:sub(1, 1) == "?" then return (base:gsub("[?#].*$", "")) .. href end
    local dir = base:gsub("[?#].*$", ""):match("^(.*/)") or (base .. "/")
    return dir .. href
end

local EXT = {
    ["application/epub+zip"] = "epub", ["application/pdf"] = "pdf", ["application/x-mobipocket-ebook"] = "mobi",
    ["application/vnd.amazon.ebook"] = "azw3", ["application/x-mobi8-ebook"] = "azw3", ["application/fb2+zip"] = "fb2.zip",
    ["application/x-fictionbook+xml"] = "fb2", ["text/plain"] = "txt", ["application/x-cbz"] = "cbz", ["application/vnd.comicbook+zip"] = "cbz",
    ["application/x-cbr"] = "cbr", ["application/rtf"] = "rtf", ["application/x-mobi"] = "mobi", ["application/kepub+zip"] = "kepub.epub",
    ["application/vnd.comicbook-rar"] = "cbr",
    ["text/html"] = "html", ["application/djvu"] = "djvu", ["image/vnd.djvu"] = "djvu", ["application/vnd.ms-htmlhelp"] = "chm",
}

local function extOf(link_type, href)
    local t = tostring(link_type or ""):match("^([^;%s]+)")
    if t and EXT[t] then return EXT[t] end
    local from_href = tostring(href or ""):lower():match("/(%a+%d?)$") or tostring(href or ""):lower():match("%.(%a+%d?)$")
    return from_href or "epub"
end

-- 1.3.940: "<atom:entry>" read as "<entry>" (such a feed gave no books).
local function plainAtom(xml)
    local p = xml:match("<(%a[%w]*):feed[%s>]")
    if not p then return xml end
    return (xml:gsub("<" .. p .. ":", "<"):gsub("</" .. p .. ":", "</"))
end

-- 1.3.931: a whole Atom feed, not a sign-in page or half an answer (1.3.940:
-- with every entry closed).
function CW.isFeed(xml)
    if type(xml) ~= "string" then return false end
    xml = plainAtom(xml)
    if not (xml:find("<feed[%s>]") and xml:find("</feed%s*>")) then return false end
    local _a, opened = xml:gsub("<entry[%s>]", "")
    local _b, closed = xml:gsub("</entry%s*>", "")
    return opened == closed
end

-- One OPDS page (Atom XML) read into a feed.
function CW.parse(xml, base)
    local feed = { entries = {} }
    if type(xml) ~= "string" then return feed end
    xml = plainAtom(xml)
    local head = xml:match("^(.-)<entry[%s>]") or xml
    feed.title = stripTags(inner(head, "title"))
    feed.total = tonumber(inner(head, "opensearch:totalResults"))
    for tag in head:gmatch("<link%s[^>]*>") do
        local rel, href, ltype = attr(tag, "rel"), attr(tag, "href"), attr(tag, "type") or ""
        if rel == "next" then feed.next = CW.resolve(base, href)
        elseif rel == "search" then
            if ltype:find("atom", 1, true) and href and href:find("{searchTerms}", 1, true) then feed.search = CW.resolve(base, href)
            elseif not feed.search_doc then feed.search_doc = CW.resolve(base, href) end
        end
    end
    for body in xml:gmatch("<entry[%s>](.-)</entry>") do
        local e = { files = {}, tags = {}, authors = {} }
        e.title = stripTags(inner(body, "title")) or ""
        e.id = stripTags(inner(body, "id"))
        e.uuid = e.id and (e.id:match("urn:uuid:([%w%-]+)") or e.id:match("^([%x%-]+)$"))
        local orbit = e.id and e.id:match("^urn:bookorbit:book:(%d+)$")
        if orbit then e.uuid = "bookorbit-" .. orbit end
        e.updated = CW.isoTime(stripTags(inner(body, "updated")))
        for a in body:gmatch("<author[^>]*>(.-)</author>") do
            local name = stripTags(inner(a, "name"))
            if name and name ~= "" then e.authors[#e.authors + 1] = name end
        end
        e.summary = stripTags(inner(body, "summary") or inner(body, "content"))
        for tag in body:gmatch("<category%s[^>]*>") do
            local label = attr(tag, "label") or attr(tag, "term")
            if label and label ~= "" then e.tags[#e.tags + 1] = label end
        end
        e.series = stripTags(inner(body, "calibre:series") or inner(body, "series"))
        if e.series == "" then e.series = nil end
        -- 1.3.17: what the Library's filters and the book page use.
        e.language = stripTags(inner(body, "dcterms:language") or inner(body, "dc:language"))
        local issued = stripTags(inner(body, "dcterms:issued") or inner(body, "dc:date") or inner(body, "published"))
        e.year = tonumber(issued and issued:match("^(%d%d%d%d)"))
        if e.year and (e.year < 1000 or e.year == 101) then e.year = nil end -- Calibre's "no date" (0101)
        local pub = body:match("<publisher[^>]*>(.-)</publisher>")
        e.publisher = pub and stripTags(inner(pub, "name") or pub) or nil
        if e.publisher == "" then e.publisher = nil end
        for tag in body:gmatch("<link%s[^>]*>") do
            local rel, href, ltype = attr(tag, "rel") or "", attr(tag, "href"), attr(tag, "type") or ""
            local url = CW.resolve(base, href)
            if rel:find("opds-spec.org/acquisition", 1, true) and url then
                local ext = extOf(ltype, href)
                -- (BookOrbit's other formats say only their name, in the title;
                -- sound files are not books here)
                if orbit and ltype == "application/octet-stream" then
                    local named = (attr(tag, "title") or ""):lower()
                    ext = ({ djvu = "djvu", txt = "txt", kepub = "kepub.epub", azw = "azw" })[named]
                end
                if ext then
                    e.files[#e.files + 1] = { href = url, type = ltype, ext = ext, size = tonumber(attr(tag, "length")) }
                end
            elseif rel == "http://opds-spec.org/sort/series" then
                local name = attr(tag, "title")
                if name and name ~= "" then
                    local n, i = name:match("^(.-)%s+#([%d%.]+)$")
                    e.series, e.series_index = n or name, tonumber(i)
                end
            -- (1.4.81: also the older names, http://opds-spec.org/thumbnail and /cover)
            elseif rel == "http://opds-spec.org/image/thumbnail" or rel == "x-stanza-cover-image-thumbnail" or rel == "http://opds-spec.org/thumbnail" then e.thumb = url
            elseif rel == "http://opds-spec.org/image" or rel == "x-stanza-cover-image" or rel == "http://opds-spec.org/cover" then e.cover = url
            elseif ltype:find("atom", 1, true) and url and not e.nav then e.nav = url
            end
        end
        e.thumb = e.thumb or e.cover
        if #e.files > 0 then e.nav = nil end
        -- (a BookOrbit book with no file to read here, an audiobook, is not listed)
        if (e.nav and not orbit) or #e.files > 0 then feed.entries[#feed.entries + 1] = e end
    end
    return feed
end

-- 1.3.17: Calibre (and Calibre-Web, from books whose comments came from
-- Calibre's catalogue) puts lines before the description: "RATING: ★★★★",
-- "TAGS: a, b", "SERIES: Name [3]", then custom columns ("Genre:" and its
-- values). Taken apart: { rating, series, series_index, fields = { { name,
-- value } }, description, block = true when there were such lines }.
local LEADS = { RATING = true, TAGS = true, SERIES = true }
function CW.splitSummary(s)
    local out = { fields = {} }
    if type(s) ~= "string" or s == "" then return out end
    local lines = {}
    for line in (s .. "\n"):gmatch("([^\n]*)\n") do
        line = line:gsub("^%s+", ""):gsub("%s+$", "")
        if line ~= "" then lines[#lines + 1] = line end
    end
    local first = lines[1] and lines[1]:match("^(%u+):")
    if not (first and LEADS[first]) then out.description = s; return out end
    out.block = true
    local i = 1
    while i <= #lines do
        local name, value = lines[i]:match("^([^:%.]+):%s*(.-)$")
        -- A field's name is short and no sentence; the description starts
        -- at the first line that is not one.
        if not name or #name > 32 or name:find("[!?\"]") then break end
        i = i + 1
        if value == "" and lines[i] and not lines[i]:match("^[^:%.]+:%s*") then value = lines[i]; i = i + 1 end
        while value:match(",$") and lines[i] and not lines[i]:match("^[^:%.]+:%s") do
            value = value .. " " .. lines[i]; i = i + 1
        end
        value = value:gsub(",$", "")
        if name == "RATING" then
            local n = 0
            for _star in value:gmatch("\226\152\133") do n = n + 1 end -- ★
            if value:find("\194\189") or value:find("\226\175\168") then n = n + 0.5 end -- ½, ⯨
            out.rating = n > 0 and math.min(5, n) or nil
        elseif name == "SERIES" then
            local series, index = value:match("^(.-)%s*%[([%d%.]+)%]$")
            out.series = series or value
            out.series_index = tonumber(index)
        end
        out.fields[#out.fields + 1] = { name = name, value = value }
    end
    local rest = {}
    for j = i, #lines do rest[#rest + 1] = lines[j] end
    if #rest > 0 then out.description = table.concat(rest, "\n\n") end
    return out
end

-- ---------------------------------------------------------- the network
local function b64(s)
    local ok, mime = pcall(require, "mime")
    if ok and mime and mime.b64 then return (mime.b64(s)) end
    local chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    return ((s:gsub(".", function(x)
        local r, b = "", x:byte()
        for i = 8, 1, -1 do r = r .. (b % 2 ^ i - b % 2 ^ (i - 1) > 0 and "1" or "0") end
        return r
    end) .. "0000"):gsub("%d%d%d?%d?%d?%d?", function(x)
        if #x < 6 then return "" end
        local c = 0
        for i = 1, 6 do c = c + (x:sub(i, i) == "1" and 2 ^ (6 - i) or 0) end
        return chars:sub(c + 1, c + 1)
    end) .. ({ "", "==", "=" })[#s % 3 + 1])
end
CW.b64 = b64

-- 1.4.81: Calibre's content server signs in with "Digest" unless told
-- otherwise (a Basic login gets 400, "Unsupported authentication method").
-- The server's challenge is answered here (RFC 7616, MD5, qop=auth). A
-- server known to want Digest (a small mark in the cache) is not sent the
-- Basic login first, so the password never goes out in plain form to it.
local function md5hex(s) return require("ffi/sha2").md5(s) end

-- The parts of a WWW-Authenticate challenge: scheme ("digest"/"basic") and
-- its parameters, names in lower case.
function CW.challenge(text)
    text = tostring(text or "")
    local scheme, rest = text:match("^%s*(%a+)%s*(.*)$")
    if not scheme then return nil end
    local p = { scheme = scheme:lower() }
    for k, v in rest:gmatch('([%w%-]+)%s*=%s*"([^"]*)"') do p[k:lower()] = v end
    for k, v in rest:gmatch('([%w%-]+)%s*=%s*([^",%s]+)') do
        if p[k:lower()] == nil then p[k:lower()] = v end
    end
    return p
end

-- The Authorization line answering a Digest challenge `ch`, for `method`
-- and `uri` (the path and query as asked). nc counts the uses of a nonce.
function CW.digestLine(ch, user, pass, method, uri, nc, cnonce)
    local function q(s) return (tostring(s or ""):gsub('[\\"]', "\\%0")) end
    local alg = tostring(ch.algorithm or "MD5"):upper()
    local qop
    for word in tostring(ch.qop or ""):gmatch("[^,%s]+") do
        if word:lower() == "auth" then qop = "auth" end
    end
    local ncs = string.format("%08x", nc or 1)
    local ha1 = md5hex(user .. ":" .. (ch.realm or "") .. ":" .. (pass or ""))
    if alg == "MD5-SESS" then ha1 = md5hex(ha1 .. ":" .. (ch.nonce or "") .. ":" .. cnonce) end
    local ha2 = md5hex(method .. ":" .. uri)
    local resp = qop and md5hex(table.concat({ ha1, ch.nonce or "", ncs, cnonce, qop, ha2 }, ":"))
        or md5hex(ha1 .. ":" .. (ch.nonce or "") .. ":" .. ha2)
    local out = { 'Digest username="' .. q(user) .. '"', 'realm="' .. q(ch.realm) .. '"',
        'nonce="' .. q(ch.nonce) .. '"', 'uri="' .. q(uri) .. '"', 'response="' .. resp .. '"' }
    if ch.algorithm then out[#out + 1] = "algorithm=" .. ch.algorithm end
    if ch.opaque then out[#out + 1] = 'opaque="' .. q(ch.opaque) .. '"' end
    if qop then out[#out + 1] = "qop=auth, nc=" .. ncs .. ', cnonce="' .. cnonce .. '"' end
    return table.concat(out, ", ")
end

-- The path and query of an address, as a Digest login names it.
function CW.uriOf(url)
    local rest = tostring(url or ""):match("^%a+://[^/?#]+([^#]*)") or ""
    if rest == "" then return "/" end
    if rest:sub(1, 1) ~= "/" then rest = "/" .. rest end
    return rest
end

local digest = {} -- host -> { ch = challenge, nc = uses }
local function digestMark(host)
    local h = 5381
    for i = 1, #host do h = (h * 33 + host:byte(i)) % 4294967296 end
    local ok, dir = pcall(function() return require("datastorage"):getDataDir() end)
    if not ok or type(dir) ~= "string" then return nil end
    return dir .. "/cache/aleph/cweb/digest-" .. string.format("%08x", h)
end
local function wantsDigest(host)
    if host == nil then return false end
    if digest[host] ~= nil then return true end
    local path = digestMark(host)
    return path ~= nil and lfs.attributes(path, "mode") == "file"
end
local function markDigest(host, on)
    local path = digestMark(host)
    if not path then if not on then digest[host] = nil end; return end
    if on then
        pcall(function() require("util").makePath(path:match("^(.*)/")) end)
        local f = io.open(path, "w")
        if f then f:write("digest\n"); f:close() end
    else
        os.remove(path)
        digest[host] = nil
    end
end
local function cnonce()
    local f = io.open("/dev/urandom", "rb")
    local raw = f and f:read(8)
    if f then f:close() end
    if raw and #raw == 8 then return (raw:gsub(".", function(c) return string.format("%02x", c:byte()) end)) end
    return md5hex(tostring(os.time()) .. tostring(os.clock()) .. tostring({})):sub(1, 16)
end

local function headers()
    local c = CW.config()
    local h = { ["User-Agent"] = "Aleph-KOReader (OPDS)", ["Accept"] = "application/atom+xml, application/xml, */*" }
    if type(c.user) == "string" and c.user ~= "" then
        h["Authorization"] = "Basic " .. b64(c.user .. ":" .. tostring(c.pass or ""))
    end
    return h
end

-- An address's server, as "host" or "host:port" (the usual port left out).
local function serverOf(url)
    local scheme, host = tostring(url or ""):match("^(%a+)://([^/?#]+)")
    if not scheme then return nil end
    scheme = scheme:lower()
    host = host:gsub("^.*@", ""):lower()
    host = host:gsub(scheme == "https" and ":443$" or ":80$", "")
    return host, scheme
end

-- 1.3.927: where the login may go: to the server set up in Aleph, and never
-- unprotected (http) when it was set up with https. A link in a catalogue to
-- another address used to get the password too.
function CW.mayLogin(url, root)
    local host, scheme = serverOf(url)
    local own, own_scheme = serverOf(root)
    return host ~= nil and host == own and not (own_scheme == "https" and scheme ~= "https")
end

-- In the background process: one GET into `sink`; the status code.
-- open_sink() gives a fresh sink for each try. Redirections are followed
-- here (up to five), as LuaSec does not follow them for https: a server
-- behind a proxy often sends /opds on to /opds/ or to its own address.
-- The login goes along only where CW.mayLogin says, and not on from https to
-- http. Returns the status, an error, and the address the answer came from.
local function request(url, open_sink, hdrs, block, total)
    local socketutil = require("socketutil")
    socketutil:set_timeout(block or 15, total or 60)
    local root = CW.rootURL() or url
    -- A catalogue behind a proxy may write its own links with http: asked for
    -- with https, as the server was set up.
    local host, scheme = serverOf(url)
    local own, own_scheme = serverOf(root)
    if scheme == "http" and own_scheme == "https" and host == own then
        url = (url:gsub("^%a+://", "https://")):gsub("^(https://[^/]-):80%f[/%z]", "%1")
    end
    local code, err
    local was_secure = false
    local hops, logins = 0, 0
    local probing = false -- asked once without the Basic login, for the challenge
    local basic = hdrs["Authorization"]
    local c = CW.config()
    while hops < 6 and logins < 4 do
        local this_hdrs = hdrs
        local secure = url:match("^https:") ~= nil
        local host = serverOf(url)
        local may = basic ~= nil and CW.mayLogin(url, root) and not (was_secure and not secure)
        -- 1.4.81: Digest where the server wants it; no Basic login sent to it.
        local how = may and (wantsDigest(host) and "digest" or (probing and "none" or "basic")) or "none"
        if how ~= "basic" then
            this_hdrs = {}
            for k, v in pairs(hdrs) do if k ~= "Authorization" then this_hdrs[k] = v end end
            local d = how == "digest" and digest[host]
            if d then
                d.nc = d.nc + 1
                this_hdrs["Authorization"] = CW.digestLine(d.ch, c.user, tostring(c.pass or ""), "GET", CW.uriOf(url), d.nc, cnonce())
            end
        end
        was_secure = was_secure or secure
        local ok, status, answer_headers = pcall(function()
            -- 1.3.932: certificate checked; the user can turn that off for
            -- their own server only.
            local off = CW.config().no_verify and serverOf(url) == own
            local _r, st, h = require("aleph_https").request({ url = url, method = "GET", sink = open_sink(), headers = this_hdrs, redirect = false },
                off and "off" or nil)
            return st, h
        end)
        if not ok then code, err = nil, tostring(status); break end
        code = status
        local ah = type(answer_headers) == "table" and answer_headers or {}
        local location = ah.location or ah.Location
        local ch = CW.challenge(ah["www-authenticate"] or ah["WWW-Authenticate"])
        if (code == 301 or code == 302 or code == 303 or code == 307 or code == 308) and location then
            hops = hops + 1
            url = CW.resolve(url, location)
        elseif may and code == 401 and ch and ch.scheme == "digest" and ch.nonce
            and (how ~= "digest" or not digest[host] or tostring(ch.stale):lower() == "true") then
            -- The challenge: answered on the next try (a stale nonce: again).
            logins = logins + 1
            if not wantsDigest(host) or not digest[host] then
                pcall(function() require("logger").info("Aleph: Calibre-Web: the server asks for a Digest login") end)
            end
            digest[host] = { ch = ch, nc = 0 }
            markDigest(host, true)
        elseif may and code == 401 and ch and ch.scheme == "basic" and how ~= "basic" then
            -- Marked Digest, but the server now asks for Basic.
            logins = logins + 1
            markDigest(host, false)
            probing = false
        elseif may and code == 400 and how == "basic" and not probing then
            -- Calibre's answer to a Basic login it does not take: ask
            -- again without one, to hear which login it wants.
            logins = logins + 1
            probing = true
        else
            break
        end
    end
    socketutil:reset_timeout()
    return code, err, url
end

-- A sink into a table, made again for each try.
local function tableSink(holder)
    return function()
        holder.body = {}
        return require("ltn12").sink.table(holder.body)
    end
end

-- A sink into a file, opened again (emptied) for each try.
local function fileSink(path)
    return function()
        local f = io.open(path, "wb")
        if not f then error("cannot write " .. path) end
        return require("ltn12").sink.file(f)
    end
end

local cache_dir
local function cacheDir()
    if not cache_dir then
        cache_dir = require("datastorage"):getDataDir() .. "/cache/aleph/cweb"
        pcall(function() require("util").makePath(cache_dir) end)
    end
    return cache_dir
end
CW.cacheDir = cacheDir

local function hash(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
    return string.format("%08x%04x", h, #s % 65536)
end

-- 1.4.81: Calibre's content server gives a 60x80 thumbnail at
-- /get/thumb/<id>[/<library>], blurry in the Library; /get/thumb_300x400/
-- is the same picture at a size that looks sharp. Other servers' links are
-- left as they are.
function CW.thumbURL(url)
    if type(url) ~= "string" then return nil end
    return (url:gsub("(/get/thumb)(/%d+)", "%1_300x400%2", 1))
end
local function thumbOf(e) return e and CW.thumbURL(e.thumb) end

-- The cached cover of a book, if it is there.
function CW.coverFile(e)
    local url = thumbOf(e)
    if not url then return nil end
    local path = cacheDir() .. "/" .. hash(url) .. ".img"
    if lfs.attributes(path, "mode") == "file" then return path end
    return nil
end

local busy = 0
function CW.busy() return busy > 0 end

-- 1.3.927: each background job answers in a file of its own (two at once
-- read each other's), and a book is not downloaded twice at once.
local answers = 0
local function answerFile(kind)
    answers = answers + 1
    return cacheDir() .. "/" .. kind .. "-" .. os.time() .. "-" .. answers .. ".lua"
end
local downloading = {}
function CW.downloading(path) return downloading[path] == true end

local function why(code)
    if require("aleph_https").isCertificateError(code) then return "certificate" end
    if code == 401 or code == 403 then return "login" end
    if code == 404 then return "notfound" end
    if code == nil then return "network" end
    if code == "different" then return "different" end
    if code == "exists" then return "exists" end
    if code == "damaged" or code == "unreadable" or code == "unchecked" then return code end
    return "server"
end

-- For the Library's catalogue (aleph_cweb_library.lua), in its own
-- background process.
CW._request, CW._tableSink, CW._headers, CW._attr = request, tableSink, headers, attr
CW._why = why

function CW.fetch(url, cb)
    if not CW.online() then cb(nil, "offline"); return false end
    pcall(function() require("logger").info("Aleph: Calibre-Web: asking", (url:gsub("^(%a+://[^/]+).*$", "%1"))) end)
    local Job = require("aleph_job")
    if not Job.available() then cb(nil, "network"); return false end
    local File = require("aleph_file")
    local out = answerFile("page")
    os.remove(out)
    local hdrs = headers()
    busy = busy + 1
    local pid = Job.start(function()
        local holder = {}
        local code, err, final = request(url, tableSink(holder), hdrs)
        if code == 200 then
            local text = table.concat(holder.body or {})
            if not CW.isFeed(text) then File.write(out, { code = "invalid", final = final }); return end
            local feed = CW.parse(text, final or url)
            -- A search address from the OpenSearch description, when the
            -- page only points to one.
            if not feed.search and feed.search_doc then
                local doc = {}
                if request(feed.search_doc, tableSink(doc), hdrs) == 200 then
                    for tag in table.concat(doc.body or {}):gmatch("<Url%s[^>]*>") do
                        local t = attr(tag, "template")
                        if t and t:find("{searchTerms}", 1, true) then feed.search = CW.resolve(feed.search_doc, t); break end
                    end
                end
            end
            File.write(out, { feed = feed })
        else
            File.write(out, { code = code, err = err, final = final })
        end
    end, { name = "calibre-web" })
    if not pid then busy = busy - 1; cb(nil, "network"); return false end
    Job.watch(pid, { every = 0.5, timeout = CW.TIMEOUT, on_done = function(late)
        busy = busy - 1
        local answer = File.read(out)
        os.remove(out)
        if late then cb(nil, "network") return end
        if type(answer) == "table" and type(answer.feed) == "table" then cb(answer.feed)
        else
            local code = type(answer) == "table" and answer.code or nil
            pcall(function()
                require("logger").warn("Aleph: Calibre-Web answered", tostring(code), tostring(answer and answer.err or ""),
                    "at", tostring(answer and answer.final and answer.final:gsub("^(%a+://)[^/@]*@", "%1") or url))
            end)
            cb(nil, why(code), code)
        end
    end })
    return true
end

-- The search address for words, from the feed's template, or Calibre-Web's
-- and Calibre's own /opds/search/<words>.
function CW.searchURL(feed, words)
    local q = tostring(words or ""):gsub("[^%w%-_%.~]", function(ch) return string.format("%%%02X", ch:byte()) end)
    if feed and feed.search then return (feed.search:gsub("{searchTerms}", (q:gsub("%%", "%%%%")))) end
    local root = CW.rootURL()
    return root and (root:match("^(.-/opds)") or root) .. "/search/" .. q
end

-- Fetches the covers of `entries` not cached yet, one process for them all.
-- A cover asked for once this session is not asked for again (1.3.17: the
-- Library asks each time it is drawn; one the server has not would be
-- asked for over and over).
local covers_busy = false
local covers_tried = {} -- url -> times asked for without arriving
-- 1.3.939: twice before a cover is given up (those a stopped job never got to
-- were given up with the rest, until KOReader was started again).
CW.COVER_TRIES, CW.COVER_BUDGET = 2, 80
local function givenUp(url) return (covers_tried[url] or 0) >= CW.COVER_TRIES end
function CW.coverTried(e) local t = thumbOf(e); return t and givenUp(t) or false end
function CW.coversBusy() return covers_busy end
function CW.covers(entries, cb)
    if covers_busy or not CW.online() then return false end
    local want, seen = {}, {}
    for _i, e in ipairs(entries or {}) do
        local t = thumbOf(e)
        if t and not givenUp(t) and not seen[t] and not CW.coverFile(e) then
            seen[t] = true
            want[#want + 1] = { url = t, path = cacheDir() .. "/" .. hash(t) .. ".img" }
            if #want >= 24 then break end
        end
    end
    if #want == 0 then return false end
    local Job = require("aleph_job")
    if not Job.available() then return false end
    local hdrs = headers()
    covers_busy = true
    local pid = Job.start(function()
        local started = os.time()
        for _i, w in ipairs(want) do
            -- (the rest wait for the next job, rather than be killed with this one)
            if os.time() - started > CW.COVER_BUDGET then break end
            -- (1.3.940: noted as asked for; the ones never reached do not count)
            local mark = io.open(w.path .. ".tried", "w")
            if mark then mark:close() end
            local part = w.path .. ".part"
            local code = request(w.url, fileSink(part), hdrs, 10, 30)
            if code == 200 then os.rename(part, w.path) else os.remove(part) end
        end
    end, { optional = true, name = "calibre-web covers", nogc = true })
    if not pid then covers_busy = false; return false end
    Job.watch(pid, { every = 1, timeout = 120, on_done = function()
        covers_busy = false
        for _i, w in ipairs(want) do
            if lfs.attributes(w.path .. ".tried", "mode") then
                os.remove(w.path .. ".tried")
                if not lfs.attributes(w.path, "mode") then covers_tried[w.url] = (covers_tried[w.url] or 0) + 1 end
            end
        end
        cb()
    end })
    return true
end

-- The book's file, saved at `path` (replacing what is there only once the
-- whole file has arrived). cb(ok, why).
function CW.download(file, path, cb, expect)
    if not CW.online() then cb(false, "offline"); return false end
    local Job = require("aleph_job")
    if not Job.available() then cb(false, "network"); return false end
    local File = require("aleph_file")
    if downloading[path] then cb(false, "busy"); return false end
    pcall(function() require("aleph_safety").restoreAside(path) end)
    -- 1.3.931: a file is only ever replaced by an update (of the same book) or
    -- by the repair (of a file known to hold another one).
    local may_replace = expect and (expect.update or expect.repair)
    if not may_replace and lfs.attributes(path, "mode") == "file" then cb(false, "exists"); return false end
    local out = answerFile("download")
    os.remove(out)
    local hdrs = headers()
    hdrs["Accept"] = "*/*"
    busy = busy + 1
    local pid = Job.start(function()
        local part = path .. ".part"
        local f = io.open(part, "wb")
        if not f then File.write(out, { err = "folder" }); return end
        f:close()
        -- 1.3.89: the file is closed here whatever the sink did, so what is checked
        -- below is all on disk.
        local handle
        local function sinkFactory()
            handle = io.open(part, "wb")
            if not handle then error("cannot write " .. part) end
            return require("ltn12").sink.file(handle)
        end
        local code, err = request(file.href, sinkFactory, hdrs, 30, CW.DOWNLOAD_TIMEOUT)
        if handle then pcall(function() handle:close() end) end
        local size = lfs.attributes(part, "size") or 0
        -- Aleph modification, 2026-11-25 (1.3.81): a book already there (an
        -- Update) is never lost to a bad download. An EPUB that does not open as
        -- an archive (cut short, or an error page) is refused, and the old file
        -- is moved aside while the new one is put in place, and put back if that
        -- fails.
        local valid = code == 200 and size > 0
        local unchecked = false
        -- 1.3.926: whole before anything else, and any doubt refuses it (a
        -- check that failed used to leave the file accepted).
        local Check = require("aleph_bookcheck")
        local ext = (path:match("%.([%w]+)$") or ""):lower()
        if valid then
            local ok_c, whole = pcall(Check.wholeFile, part, ext)
            if not (ok_c and whole) then valid = false; code = "damaged" end
        end
        -- 1.3.940: every chapter and picture inside, not only the zip's list.
        if valid and (ext == "epub" or ext == "cbz") then
            local ok_v, good, name = pcall(function()
                return Check.contents(part, require("ffi/archiver"), out:match("^(.*)/") or ".")
            end)
            if ok_v and good == false then
                valid = false; code = "damaged"
                pcall(function() require("logger").warn("Aleph: Calibre-Web: the file received is damaged at:", tostring(name)) end)
            elseif not (ok_v and good) then
                -- 1.3.942: a book already there is never replaced by one that
                -- could not be checked; a new download is kept, noted, and
                -- (1.3.943) said on screen.
                if lfs.attributes(path, "mode") == "file" then valid = false; code = "unchecked"
                else unchecked = true end
                pcall(function() require("logger").warn("Aleph: Calibre-Web: the file's contents could not be checked:", tostring(name or good)) end)
            end
        end
        local replacing = lfs.attributes(path, "mode") == "file"
        if valid and replacing and not may_replace then valid = false; code = "exists" end
        -- The file being updated must be that book too. 1.3.940: one that cannot
        -- be read is not replaced (only the repair does that).
        if valid and replacing and ext == "epub" and expect and expect.update and not expect.repair then
            local ok_o, verdict = pcall(function()
                local opf = require("aleph_pages").epubOpf(path)
                local props = opf and require("aleph_pages").propsFromOpf(opf)
                if not (props and expect.title) then return "unreadable" end
                local uuid = require("aleph_cloud_sync").parseOpfIds(opf)
                if CW.mayReplace(props, uuid, expect) then return "same" end
                return props.title and "different" or "unreadable"
            end)
            if not ok_o then verdict = "unreadable" end
            if verdict ~= "same" then valid = false; code = verdict end
        end
        -- 1.3.95: the file received must be the book asked for. 1.3.926: by
        -- Calibre's identifier, or by title AND author (the same author alone
        -- was enough); an update never changes the book's Goodreads id.
        -- (1.3.941: BookOrbit sends a book by its number, and details edited
        -- there need not be in the file: a new download is not compared)
        local by_number = not replacing and expect and CW.fromBookOrbit(expect.uuid)
        if valid and ext == "epub" and (replacing or (expect and expect.title)) then
            local ok_x = pcall(function()
                local Pages = require("aleph_pages")
                local Cloud = require("aleph_cloud_sync")
                local opf = Pages.epubOpf(part)
                local props = Pages.propsFromOpf(opf)
                if not (props and props.title) then valid = false; code = "damaged"; return end
                if not (expect and expect.title) or by_number then return end
                local uuid, gr = Cloud.parseOpfIds(opf)
                local fits = replacing and CW.mayReplace or CW.isExpected
                if not fits(props, uuid, expect) then valid = false; code = "different"; return end
                if expect.update and replacing and gr then
                    local _u, old_gr = Cloud.parseOpfIds(Pages.epubOpf(path))
                    if old_gr and old_gr ~= gr then valid = false; code = "different" end
                end
            end)
            if not ok_x then valid = false; code = "damaged" end
        end
        if valid then
            local Safety = require("aleph_safety")
            local aside
            if replacing then
                aside = path .. ".aleph-old"
                -- 1.3.931: an earlier copy that cannot be archived stays,
                -- and nothing is replaced (it was removed).
                if lfs.attributes(aside, "mode") == "file" then
                    local ok_k, kept = pcall(Safety.keepBook, aside, path)
                    if not (ok_k and kept) then
                        os.remove(part)
                        File.write(out, { err = "folder" })
                        return
                    end
                end
                -- 1.3.926: the original cannot be set aside: it stays, and
                -- nothing is put over it (it was removed).
                if not os.rename(path, aside) then
                    os.remove(part)
                    File.write(out, { err = "folder" })
                    return
                end
            end
            local moved = os.rename(part, path)
            if moved then
                -- 1.3.926: the replaced file is kept (aleph-backup/books).
                if aside then pcall(Safety.keepBook, aside, path) end
            elseif aside then
                os.rename(aside, path)
            end
            File.write(out, { ok = moved and true or false, err = (not moved) and "folder" or nil,
                unchecked = unchecked or nil })
        else
            os.remove(part)
            File.write(out, { code = code, err = err })
        end
    end, { name = "calibre-web download", nogc = true })
    if not pid then busy = busy - 1; cb(false, "network"); return false end
    downloading[path] = true
    Job.watch(pid, { every = 0.5, timeout = CW.DOWNLOAD_TIMEOUT + 30, on_done = function(late)
        busy = busy - 1
        downloading[path] = nil
        -- (the job stopped between its two renames)
        pcall(function() require("aleph_safety").restoreAside(path) end)
        local answer = File.read(out)
        os.remove(out)
        if late then os.remove(path .. ".part"); cb(false, "network") return end
        if type(answer) == "table" and answer.ok then cb(true, answer.unchecked and "unchecked" or nil)
        elseif type(answer) == "table" and answer.err == "folder" then cb(false, "folder")
        else
            local code = type(answer) == "table" and answer.code or nil
            pcall(function() require("logger").warn("Aleph: Calibre-Web download answered", tostring(code), tostring(answer and answer.err or "")) end)
            cb(false, why(code), code)
        end
    end })
    return true
end

-- A file name for a downloaded book: "Title - Author.ext", safe on any card.
function CW.fileName(e, ext)
    local name = (e.title or "Book") .. ((e.authors and e.authors[1]) and (" - " .. e.authors[1]) or "")
    name = name:gsub('[%c<>:"/\\|%?%*]', ""):gsub("%s+", " "):gsub("^%s+", ""):gsub("[%s%.]+$", "")
    if #name > 120 then name = name:sub(1, 120):gsub("[\128-\191]+$", ""):gsub("[\192-\255]$", "") end
    if name == "" then name = "Book" end
    return name .. "." .. ext
end

-- The format to download: EPUB when there is one, else the first.
-- 1.3.931: where a new download of `expect` can go when `path` is the name it
-- would have: path, true when the book is already there; another name when that
-- file holds a different book ("A: B" and "A B" make one file name).
-- 1.3.940: "already there" only when it is known to be that book; nil when ten
-- names are all taken. 1.3.942: only an EPUB says which book it is (the same
-- size does not).
function CW.freeTarget(path, expect)
    local stem, ext = path:match("^(.*)%.([%w]+)$")
    for n = 1, 10 do
        local at = (n == 1 or not stem) and path or (stem .. " (" .. n .. ")." .. ext)
        if lfs.attributes(at, "mode") ~= "file" then return at, false end
        local ok, same = pcall(function()
            if not ext or ext:lower() ~= "epub" then return false end
            local opf = require("aleph_pages").epubOpf(at)
            local props = opf and require("aleph_pages").propsFromOpf(opf)
            if not props then return false end
            local uuid = require("aleph_cloud_sync").parseOpfIds(opf)
            return CW.mayReplace(props, uuid, expect)
        end)
        if ok and same then return at, true end
        if not stem then break end
    end
    return nil
end

function CW.bestFile(e, ext)
    for _i, f in ipairs(e.files or {}) do if ext and f.ext == ext then return f end end
    for _i, f in ipairs(e.files or {}) do if f.ext == "epub" then return f end end
    for _i, f in ipairs(e.files or {}) do if f.ext == "kepub.epub" then return f end end
    return (e.files or {})[1]
end

-- ------------------------------------------------- already on the device
local function norm(s)
    s = tostring(s or ""):lower()
    s = s:gsub("%b()", ""):gsub("%b[]", "")
    s = s:gsub("[%p%s]+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    return s
end

local function authorKey(name)
    name = norm(name)
    -- "Sanderson, Brandon" and "Brandon Sanderson" are one: the longest word.
    local best = ""
    -- 1.3.65: on a tie the same word whichever way round the name is written
    -- ("Gillian Daniels" and "Daniels, Gillian" both gave their first word).
    for w in name:gmatch("%S+") do
        if #w > #best or (#w == #best and w < best) then best = w end
    end
    return best
end
CW.norm, CW.authorKey = norm, authorKey
-- 1.3.968: the separate names of an author list (an entry may hold several
-- joined by a line break or "&"), at most `max`.
function CW.authorList(authors, max)
    local out = {}
    local function add(a)
        for one in tostring(a):gsub("&", "\n"):gmatch("[^\n]+") do
            one = one:match("^%s*(.-)%s*$")
            if one ~= "" and #out < (max or 6) then out[#out + 1] = one end
        end
    end
    if type(authors) == "table" then for _i, a in ipairs(authors) do add(a) end
    elseif type(authors) == "string" then add(authors) end
    return out
end

-- 1.3.971: the creators for an `expect`: all of them, as a list (the strict
-- check compares the whole list with the file's; the first alone failed a
-- book with two authors), or nil when none is known. Takes the first list
-- that has a name.
function CW.creators(...)
    for _i = 1, select("#", ...) do
        local list = select(_i, ...)
        if type(list) == "table" then
            for _j, a in ipairs(list) do
                if tostring(a):gsub("%s", "") ~= "" then return list end
            end
        elseif type(list) == "string" and list:gsub("%s", "") ~= "" then
            return list
        end
    end
    return nil
end

-- 1.3.926: is a downloaded file the catalogue's book? expect = { title,
-- author, uuid }.
-- 1.3.939: to put a file over another, an author listed on one side only is
-- not enough to go by the title (Calibre's identifier still is).
function CW.mayReplace(props, uuid, expect)
    local want = tostring(expect.uuid or ""):lower():gsub("^urn:uuid:", "")
    if uuid and want ~= "" and uuid == want then return true end
    local function blank(a) return tostring(a or ""):gsub("%s", "") == "" end
    if blank(props.authors) ~= blank(expect.author) then return false end
    -- (neither lists an author: the title, as before)
    if blank(props.authors) then return CW.isExpected(props, uuid, expect) end
    -- 1.3.970: to overwrite, the same people, not a creator in common (it may be
    -- the translator); Calibre's identifier above is what settles the rest.
    return require("aleph_bookcheck").sameBookStrict(props.title, props.authors, expect.title, expect.author)
end

function CW.isExpected(props, uuid, expect)
    local want = tostring(expect.uuid or ""):lower():gsub("^urn:uuid:", "")
    if uuid and want ~= "" and uuid == want then return true end
    return require("aleph_bookcheck").sameBook(props.title, props.authors, expect.title, expect.author)
end

-- What CW.match looks in: the library's titles and authors (made here, at
-- once: a few lines a book), and Calibre's device files (metadata.calibre:
-- each book's uuid, place and when Calibre last changed it). Those files
-- can be very large, so they are read in a background process, once for
-- each change of them, into a small file (cweb_index.lua) that is kept;
-- on_ready() when what they add has arrived.
-- (1.3.11: 1.3.9 read them right away and could stop the device.)
local index_cache
local index_busy = false

local function indexFile() return cacheDir() .. "/index.lua" end

-- The device files above the books, with their date and size.
local function deviceFiles(books)
    local seen_dirs, files = {}, {}
    for _i, b in ipairs(books or {}) do
        local dir = b.path and b.path:match("^(.*)/[^/]*$")
        for _level = 1, 6 do
            if not dir or dir == "" or seen_dirs[dir] then break end
            seen_dirs[dir] = true
            -- 1.3.66: Calibre keeps a copy of the file under both names in the
            -- same folder (23 MB each on the user's Kindle, added up to 46 MB,
            -- over the 40 MB limit: no book was matched by Calibre's id and a
            -- book on the device was downloaded a second time, 24 Nov). Only
            -- the newer one is read.
            local pick
            for _j, name in ipairs({ "metadata.calibre", ".metadata.calibre" }) do
                local f = dir .. "/" .. name
                local at = lfs.attributes(f)
                if at and at.mode == "file" and (not pick or (at.modification or 0) > (pick.m or 0)) then
                    pick = { file = f, dir = dir, m = at.modification, s = at.size }
                end
            end
            if pick then files[#files + 1] = pick end
            dir = dir:match("^(.*)/[^/]*$")
        end
    end
    return files
end

CW.deviceFiles = deviceFiles -- (for tests)

local function sameFiles(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then return false end
    for i, f in ipairs(a) do
        local g = b[i]
        if type(g) ~= "table" or g.file ~= f.file or g.m ~= f.m or g.s ~= f.s then return false end
    end
    return true
end

-- 1.3.66: Calibre's file read in pieces, without decoding it (a 23 MB file
-- decoded takes some hundred MB, on a Kindle that is the whole memory). Only
-- three things of each book are wanted: lpath, uuid and last_modified. A book
-- ends at its uuid (the object's other keys that matter come before it in
-- both orders Calibre and its Kindle driver write them), so the text between
-- one uuid and the next holds one lpath and one last_modified.
local function jsonUnescape(v)
    if not v:find("\\", 1, true) then return v end
    v = v:gsub("\\u(%x%x%x%x)", function(h)
        local n = tonumber(h, 16)
        if n < 0x80 then return string.char(n) end
        if n < 0x800 then return string.char(0xC0 + math.floor(n / 64), 0x80 + n % 64) end
        return string.char(0xE0 + math.floor(n / 4096), 0x80 + math.floor(n / 64) % 64, 0x80 + n % 64)
    end)
    local map = { ["\\"] = "\\", ['"'] = '"', ["/"] = "/", n = "\n", t = "\t", r = "\r", b = "\b", f = "\f" }
    return (v:gsub("\\(.)", function(c) return map[c] or c end))
end

local function stringAfter(text, key)
    local _, e = text:find('"' .. key .. '"%s*:%s*"')
    if not e then return nil end
    local pos = e + 1
    while true do
        local q = text:find('["\\]', pos)
        if not q then return nil end
        if text:sub(q, q) == '"' then return jsonUnescape(text:sub(e + 1, q - 1)) end
        pos = q + 2
    end
end

-- uuid -> { path, changed } for the file at `file` (folder `dir`), by pieces.
-- Aleph modification, 2026-11-25 (1.3.95): a book is the text from one
-- record's first key to the next record's. The old way took "what lies
-- between two uuids", but Calibre writes "uuid" BEFORE "lpath" in each record
-- (and "last_modified" before both), so every book got the file name of the
-- book before it: Update all put each book's file over its neighbour's
-- (about 1,000 books, 25 Nov). Records with no uuid (null) are skipped.
function CW.scanDeviceFile(file, dir, into)
    local fh = io.open(file, "rb")
    if not fh then return 0 end
    local carry, n, marker = "", 0, nil
    local function take(rec)
        local uid = rec:match('"uuid"%s*:%s*"([^"]*)"')
        local lpath = stringAfter(rec, "lpath")
        if uid and uid ~= "" and lpath then
            into[uid] = { path = dir .. "/" .. lpath, changed = CW.isoTime(stringAfter(rec, "last_modified")) }
            n = n + 1
        end
    end
    while true do
        local chunk = fh:read(524288)
        if not chunk then break end
        local text = carry .. chunk
        if not marker then
            local first = text:match('^%s*%[%s*{%s*"([^"]+)"')
            if not first then break end
            marker = '{%s*"' .. first:gsub("%p", "%%%0") .. '"%s*:'
        end
        -- Every record but the last one in the text is whole.
        local starts, pos = {}, 1
        while true do
            local a = text:find(marker, pos)
            if not a then break end
            starts[#starts + 1] = a
            pos = a + 1
        end
        for k = 1, #starts - 1 do take(text:sub(starts[k], starts[k + 1] - 1)) end
        carry = #starts > 0 and text:sub(starts[#starts]) or ""
    end
    if carry ~= "" then take(carry) end
    fh:close()
    return n
end

-- In the background process: uuid -> { path, changed } from the files.
local function readDeviceFiles(files)
    local uuid = {}
    for _i, it in ipairs(files) do
        pcall(function()
            -- By pieces first; the whole file decoded only when that finds
            -- nothing and the file is small.
            if CW.scanDeviceFile(it.file, it.dir, uuid) > 0 or (it.s or 0) > 8 * 1048576 then return end
            local list
            local ok_rj, rapidjson = pcall(require, "rapidjson")
            if ok_rj and rapidjson.load then list = rapidjson.load(it.file)
            else
                local f = io.open(it.file, "r")
                local text = f and f:read("*a")
                if f then f:close() end
                list = text and require("json").decode(text)
            end
            for _j, m in ipairs(type(list) == "table" and list or {}) do
                if type(m) == "table" and type(m.uuid) == "string" and type(m.lpath) == "string" then
                    uuid[m.uuid] = { path = it.dir .. "/" .. m.lpath, changed = CW.isoTime(m.last_modified) }
                end
            end
            list = nil
            collectgarbage()
        end)
    end
    return uuid
end
CW.readDeviceFiles = readDeviceFiles

-- 1.4.89: the device index points at `lb` in place of its earlier entry
-- (the same file), as a book's entry is made again when it closes.
function CW.indexReplace(lb)
    local idx = index_cache
    if not (idx and lb and lb.path) then return end
    local function swap(t)
        for k, v in pairs(t) do
            if type(v) == "table" then
                if v.path == lb.path and v ~= lb then t[k] = lb
                elseif v.path == nil then swap(v) end
            end
        end
    end
    for _k, part in pairs(idx) do
        if type(part) == "table" then swap(part) end
    end
end

function CW.localIndex(books, on_ready)
    local key = tostring(books) .. "|" .. #(books or {})
    if index_cache and index_cache.key == key then return index_cache end
    -- 1.3.39: how long the index takes, for the crash log.
    local t0 = os.clock()
    local function took(what)
        pcall(function() require("logger").info("Aleph: Calibre-Web: device books matched", what, "in",
            math.floor((os.clock() - t0) * 1000), "ms (processor time),", #(books or {}), "books") end)
    end
    local idx = { key = key, uuid = {}, title = {}, all = {}, by_path = {} }
    for _i, b in ipairs(books or {}) do
        if b.path then
            idx.by_path[b.path] = b
            local tk = norm(b.title)
            if tk ~= "" then
                -- 1.3.968: under every author's key, not only the first: a
                -- translator listed first ("Philip Gabriel", then "Hiro
                -- Arikawa") hid the book from the catalogue's author.
                local seen = {}
                local names = CW.authorList(b.authors, 6)
                if #names == 0 then names[1] = "" end
                for n = 1, #names do
                    local ak = authorKey(names[n])
                    if not seen[ak] then
                        seen[ak] = true
                        idx.title[tk .. "|" .. ak] = idx.title[tk .. "|" .. ak] or b
                        idx.all[tk .. "|" .. ak] = idx.all[tk .. "|" .. ak] or {}
                        table.insert(idx.all[tk .. "|" .. ak], b)
                    end
                end
                idx.title[tk] = idx.title[tk] or b
            end
        end
    end
    index_cache = idx
    local files = deviceFiles(books)
    if #files == 0 then return idx end
    local File = require("aleph_file")
    local kept = File.read(indexFile())
    if type(kept) == "table" and kept.v == 2 and sameFiles(kept.files, files) and type(kept.uuid) == "table" then
        idx.uuid = kept.uuid
        return idx
    end
    -- Too big to read safely even in the background (each MB of the file
    -- takes several of memory): matches by title only.
    local total = 0
    for _i, f in ipairs(files) do total = total + (f.s or 0) end
    if total > CW.MAX_DEVICE_FILE then
        pcall(function() require("logger").warn("Aleph: Calibre-Web: Calibre's device file too big to read,", math.floor(total / 1048576), "MB; matching by title") end)
        took("by title")
        return idx
    end
    -- Read in the background; matches by title until then.
    local Job = require("aleph_job")
    if index_busy or not Job.available() then return idx end
    index_busy = true
    local out = indexFile()
    local started = os.time()
    local pid = Job.start(function()
        File.write(out, { files = files, uuid = readDeviceFiles(files), v = 2 })
    end, { optional = true, name = "calibre-web index", heavy = true })
    if not pid then index_busy = false; return idx end
    Job.watch(pid, { every = 1, timeout = 180, on_done = function()
        index_busy = false
        local got = File.read(out)
        if type(got) == "table" and type(got.uuid) == "table" then
            idx.uuid = got.uuid
            local n = 0
            for _k in pairs(got.uuid) do n = n + 1 end
            pcall(function() require("logger").info("Aleph: Calibre-Web: Calibre's device file read,", n, "books, in", os.time() - started, "s") end)
            if on_ready then on_ready() end
        end
    end })
    return idx
end

function CW.forgetIndex() index_cache = nil end

-- The book on the device that is this entry, or nil: { path, update },
-- update true when Calibre changed the book after it was put on the device
-- (by Calibre's own record of it, else by the file's date), and the device
-- has it in a format the server has.
CW.SLACK = 300 -- seconds of clock difference forgiven

-- 1.3.83: Calibre's device file (metadata.calibre) can write a book's place
-- ("lpath") in other letters than the file really has ("2 a.m. in little
-- america - ken kalfus.epub" for "2 A.M. In Little America - Ken Kalfus.epub").
-- Update all wrote the new file at that place: a second copy, 977 of them
-- (crash.log 5e47af59, 25 Nov). The file that really is there, whatever the
-- letters, or nil when no file with that name exists in the folder.
local case_dirs = {}
function CW.realPath(path)
    if type(path) ~= "string" then return nil end
    if lfs.attributes(path, "mode") == "file" then return path end
    local dir, name = path:match("^(.*)/([^/]*)$")
    if not dir then return nil end
    local now = os.time()
    local c = case_dirs[dir]
    if not c or now - c.at > 60 then
        c = { at = now, names = {} }
        local ok = pcall(function()
            for f in lfs.dir(dir) do c.names[f:lower()] = c.names[f:lower()] or f end
        end)
        if not ok then return nil end
        case_dirs[dir] = c
    end
    local real = c.names[name:lower()]
    return real and (dir .. "/" .. real) or nil
end

function CW.match(e, idx)
    if not idx or not e or e.nav then return nil end
    local hit = e.uuid and idx.uuid[e.uuid]
    local path, since
    local weak = false
    if hit then
        path, since = hit.path, hit.changed
    else
        local tk = norm(e.title)
        local key = tk .. "|" .. authorKey(e.authors and e.authors[1] or "")
        local b
        if e.authors and e.authors[1] then
            -- 1.3.940: the key is one word of the name ("William"): the whole
            -- name is compared too.
            local Check = require("aleph_bookcheck")
            -- 1.3.968: each of the catalogue's authors in turn (up to 4), as
            -- the device's books are filed under each of theirs.
            local enames = CW.authorList(e.authors, 4)
            if #enames == 0 then enames[1] = e.authors[1] end
            for n = 1, #enames do
                local k = tk .. "|" .. authorKey(enames[n])
                for _i, x in ipairs(idx.all and idx.all[k] or { idx.title[k] }) do
                    -- (1.3.942: and the volume, which the key leaves out)
                    if Check.sameAuthor(x.authors, e.authors) and Check.sameVolume(x.title, e.title) then b = x; break end
                end
                if b then break end
            end
        else
            local Check = require("aleph_bookcheck")
            for _i, x in ipairs(idx.all and idx.all[key] or { idx.title[key] or idx.title[tk] }) do
                if Check.sameVolume(x.title, e.title) then b = x; break end
            end
        end
        if not b then return nil end
        path = b.path
        -- 1.3.970: found by title and a creator in common only: the book is
        -- shown as on the device, but no update is offered over it unless the
        -- people are the same.
        if e.authors and e.authors[1] then
            weak = not require("aleph_bookcheck").sameAuthorStrict(b.authors, e.authors)
        end
    end
    path = CW.realPath(path)
    if not path then return nil end
    -- The later of Calibre's record and the file's own date: a book updated
    -- here is new again.
    local mtime = lfs.attributes(path, "modification")
    since = math.max(since or 0, mtime or 0)
    if since == 0 then since = nil end
    local ext = path:lower():match("%.kepub%.epub$") and "kepub.epub" or path:lower():match("%.([%w]+)$")
    local same_format = false
    for _i, f in ipairs(e.files or {}) do if f.ext == ext then same_format = true end end
    -- (1.3.941: BookOrbit's date changes with any detail, not only the file:
    -- no update is offered for its books)
    local update = same_format and e.updated and since and e.updated > since + CW.SLACK
        and not weak and not CW.fromBookOrbit(e.uuid) or false
    return { path = path, update = update and true or false, ext = ext }
end

return CW
