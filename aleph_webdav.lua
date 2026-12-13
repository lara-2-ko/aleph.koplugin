-- Aleph modification, 2026-12-12 (1.4.84): Aleph sync over WebDAV.
--[[--
A small WebDAV client with the same calls as Aleph's Dropbox client
(aleph_dropbox.lua), so Aleph sync (books, reading goals, statistics) can
use a WebDAV folder instead: Nextcloud, ownCloud, Koofr, a NAS (Synology,
QNAP), Apache or nginx with WebDAV, and so on.

The server is KOReader's own Cloud storage entry, as KOReader saves it:
{ type = "webdav", address = "https://host/dav", username, password,
url = "/folder" } (or one made with Aleph's Connect WebDAV, same shape).

All functions use DOT syntax and are meant for the background process
(aleph_job.lua). None raises on a bad connection; each returns nil / false
plus a reason. The "token" is the credentials table from W.credentials.

    W.credentials(server)                     -> token | nil, why
    W.createFolder(path, token)               -> true | false, why  (true if it exists)
    W.listFolder(path, token, stop)           -> entries | nil, why (nil, "not_found" if none)
    W.uploadFile(folder, token, local_file, rev) -> 200 | 409 "conflict" | code, why
    W.downloadFile(remote_path, token, local_file) -> 200, nil, rev | code, why
    W.isNotFound(code, text)

Entries look like Dropbox's, as Aleph's sync reads them: name, [".tag"]
"file"/"folder", path_display, size, server_modified ("2026-12-12T10:20:30Z",
from getlastmodified) and rev (the ETag).

Revisions: rev is the file's ETag (W.revisionOf). An upload over a
revision sends If-Match, one that must find no file sends If-None-Match: *;
the server's 412 (another device sent one since) is answered as Dropbox's
409 "conflict", which the callers already handle. 1.4.86: with no strong
ETag the file's date is the revision (If-Unmodified-Since); with neither,
there is none, and goals and statistics are not written over the file.

Sign-in: Basic (over https; http only for a server at home). Paths are
under the server's address, percent-encoded as KOReader does.
]]

local ltn12 = require("ltn12")

local W = {}

local TIMEOUT = 20
-- 1.4.86: a folder's listing is read up to this (about 20,000 entries).
W.MAX_LISTING = 8 * 1024 * 1024
-- 1.4.87: what Aleph sync reads at most, per kind of file
-- (a book's state, the goals, the statistics database).
W.MAX_SNAPSHOT = 16 * 1024 * 1024
W.MAX_GOALS = 1024 * 1024
W.MAX_STATS = 256 * 1024 * 1024

local function setTimeout()
    local ok, socketutil = pcall(require, "socketutil")
    if ok and socketutil and socketutil.set_timeout then
        socketutil:set_timeout(TIMEOUT, W.TOTAL_TIMEOUT or 60)
        return function() socketutil:reset_timeout() end
    end
    return function() end
end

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

-- Percent-encodes a path, keeping the slashes.
function W.encodePath(path)
    return (tostring(path or ""):gsub("[^%w%-%._~/]", function(c) return string.format("%%%02X", c:byte()) end))
end

-- An href as the server wrote it: XML text holding a URI, so its entities
-- first, then its %XX escapes (1.4.86: the other way round decoded "%26amp;"
-- twice).
-- 1.4.87: a character reference above ASCII as UTF-8 (it
-- was dropped); one that is not a character becomes \1, which W.safeName
-- refuses, so such an entry is left out rather than misnamed.
function W.utf8(n)
    n = tonumber(n)
    if not n or n < 1 or n > 0x10FFFF or (n >= 0xD800 and n <= 0xDFFF) then return "\1" end
    if n < 0x80 then return string.char(n) end
    if n < 0x800 then return string.char(0xC0 + math.floor(n / 64), 0x80 + n % 64) end
    if n < 0x10000 then return string.char(0xE0 + math.floor(n / 4096), 0x80 + math.floor(n / 64) % 64, 0x80 + n % 64) end
    return string.char(0xF0 + math.floor(n / 262144), 0x80 + math.floor(n / 4096) % 64, 0x80 + math.floor(n / 64) % 64, 0x80 + n % 64)
end
function W.xmlText(s)
    s = tostring(s or ""):gsub("&#(%d+);", function(n) return W.utf8(n) end)
    s = s:gsub("&#[xX](%x+);", function(h) return W.utf8(tonumber(h, 16)) end)
    return (s:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'"):gsub("&amp;", "&"))
end
function W.uriDecode(s)
    return (tostring(s or ""):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end
function W.decode(s) return W.uriDecode(W.xmlText(s)) end

-- 1.4.86: a name from a listing that could lead out of the
-- folder, or is not a name, is refused: ".", "..", one with a slash or a
-- backslash, or control characters.
function W.safeName(name)
    name = tostring(name or "")
    if name == "" or name == "." or name == ".." then return false end
    if name:find("[/\\%z\1-\31]") then return false end
    return true
end

local function trim(p) return (tostring(p or ""):gsub("^/+", ""):gsub("/+$", "")) end

-- The full address of `path` (under the server's address).
function W.url(token, path)
    local base = tostring(token.address or ""):gsub("/+$", "")
    local p = trim(path)
    if p == "" then return base .. "/" end
    return base .. "/" .. W.encodePath(p)
end

-- 1.4.87: a server at a plain http:// address is used only
-- once the reader agreed to send the password unencrypted (plain_ok, set by
-- Connect WebDAV, Settings > WebDAV library, or Sync folder's question).
function W.plainOk(server)
    if type(server) ~= "table" then return false end
    local address = tostring(server.address or "")
    return not address:match("^[Hh][Tt][Tt][Pp]://") or server.plain_ok == true
end

-- The credentials Aleph's calls use, from a server entry.
function W.credentials(server)
    if type(server) ~= "table" or server.type ~= "webdav" then return nil, "not a WebDAV server" end
    local address = tostring(server.address or "")
    if not address:match("^[Hh][Tt][Tt][Pp][Ss]?://[^/]") then return nil, "no WebDAV address" end
    if not W.plainOk(server) then return nil, "http not agreed" end
    return { webdav = true, address = address, user = tostring(server.username or ""),
        pass = tostring(server.password or ""), no_verify = server.no_verify == true }
end

-- 1.4.86: a sink that stops after `max` bytes, so a server
-- cannot fill the memory (a listing) or the storage (a file).
function W.limited(sink, max, state)
    local seen = 0
    return function(chunk, err)
        if chunk then
            seen = seen + #chunk
            if max and seen > max then state.over = true; return nil, "too big" end
        end
        return sink(chunk, err)
    end
end

-- One request. Returns code, body (nil when sunk to a file), headers.
-- opts.max_bytes: the answer is cut there (nil, "too big").
function W.request(token, opts)
    local reset = setTimeout()
    local chunks = {}
    local sink = opts.sink or ltn12.sink.table(chunks)
    local cut = {}
    if opts.max_bytes then sink = W.limited(sink, opts.max_bytes, cut) end
    local headers = {}
    for k, v in pairs(opts.headers or {}) do headers[k] = v end
    if token.user ~= "" or token.pass ~= "" then
        headers["Authorization"] = "Basic " .. b64(token.user .. ":" .. token.pass)
    end
    local ok, res, code, h = pcall(function()
        local check = token.no_verify and "off" or nil
        return require("aleph_https").request({ url = opts.url, method = opts.method or "GET", headers = headers,
            source = opts.source, sink = sink, redirect = false }, check)
    end)
    reset()
    if cut.over then return nil, "too big" end
    if not ok then return nil, tostring(res) end
    if res == nil then return nil, tostring(code) end
    local hh = {}
    for k, v in pairs(type(h) == "table" and h or {}) do hh[tostring(k):lower()] = v end
    return code, (not opts.sink) and table.concat(chunks) or nil, hh
end

local function okCode(code) return type(code) == "number" and code >= 200 and code <= 299 end

-- ------------------------------------------------------------ folders
-- Makes `path` and every folder above it that is missing.
function W.createFolder(path, token)
    local parts = {}
    for seg in trim(path):gmatch("[^/]+") do parts[#parts + 1] = seg end
    if #parts == 0 then return true end
    local function mk(n)
        local code, body = W.request(token, { url = W.url(token, table.concat(parts, "/", 1, n)) .. "/", method = "MKCOL" })
        return code, body
    end
    local code, body = mk(#parts)
    -- 405: there already; 201: made.
    if okCode(code) or code == 405 then return true end
    if code == 409 then
        -- A folder above it is missing: made from the top down.
        for n = 1, #parts do
            local c, b = mk(n)
            if not (okCode(c) or c == 405) then return false, "create folder: " .. tostring(c) .. " " .. tostring(b or ""):sub(1, 120) end
        end
        return true
    end
    return false, "create folder: " .. tostring(code) .. " " .. tostring(body or ""):sub(1, 120)
end

-- "Sat, 12 Dec 2026 10:20:30 GMT" -> "2026-12-12T10:20:30Z" (what Dropbox
-- gives, and what the sync sorts and compares as text).
local MONTHS = { jan = 1, feb = 2, mar = 3, apr = 4, may = 5, jun = 6, jul = 7, aug = 8, sep = 9, oct = 10, nov = 11, dec = 12 }
function W.isoTime(rfc)
    rfc = tostring(rfc or "")
    local d, mon, y, hh, mm, ss = rfc:match("(%d+)[%s%-]+(%a+)[%s%-]+(%d+)%s+(%d+):(%d+):(%d+)")
    local m = mon and MONTHS[mon:sub(1, 3):lower()]
    if m then
        y = tonumber(y); if y < 100 then y = y + 2000 end
        return string.format("%04d-%02d-%02dT%02d:%02d:%02dZ", y, m, tonumber(d), tonumber(hh), tonumber(mm), tonumber(ss))
    end
    -- Already ISO (some servers): as it is, made UTC-looking.
    local iso = rfc:match("(%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%d)")
    return iso and (iso .. "Z") or nil
end

local PROPFIND = [[<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/><d:getcontentlength/><d:getlastmodified/><d:getetag/></d:prop></d:propfind>]]

-- The entries of a PROPFIND answer for `folder` (its own entry left out).
-- base_path: the path part of the server's address ("/remote.php/dav/files/u"),
-- so the folder's own entry is known also when it is the server's root.
function W.parseListing(xml, folder, base_path)
    local entries = {}
    local want = trim(folder)
    local full = trim(trim(W.decode(base_path or "")) .. "/" .. want)
    for item in tostring(xml or ""):gmatch("<[%w]*:?response[^>]*>(.-)</[%w]*:?response>") do
        local href = item:match("<[%w]*:?href[^>]*>(.-)</[%w]*:?href>")
        if href then
            -- 1.4.86: split at the real slashes first, then each
            -- part decoded; a part that is "." or ".." or holds a slash once
            -- decoded ("a%2Fb") makes the entry refused.
            local raw = W.xmlText(href):gsub("^%a+://[^/]+", "")
            local segs, bad = {}, false
            for seg in raw:gmatch("[^/]+") do
                local d = W.uriDecode(seg)
                if not W.safeName(d) then bad = true end
                segs[#segs + 1] = d
            end
            local tpath = table.concat(segs, "/")
            local name = (not bad) and segs[#segs] or ""
            -- 1.4.92 (Koofr, 12 Dec: its subfolders were read as nothing): a
            -- folder's mark with attributes (<D:collection xmlns:D="DAV:"/>),
            -- as KOReader's own reader takes it.
            local is_folder = item:find("<[%w]*:?collection[%s/>]") ~= nil
            -- The folder asked for: its href is the address's path and the
            -- folder (or, from a server that answers with relative paths,
            -- just the folder).
            local is_self = is_folder and (tpath == full or tpath == want)
            if name ~= "" and not is_self then
                local size = tonumber(item:match("<[%w]*:?getcontentlength[^>]*>%s*(%d+)%s*<"))
                local modified = item:match("<[%w]*:?getlastmodified[^>]*>(.-)</")
                local etag = item:match("<[%w]*:?getetag[^>]*>(.-)</")
                if etag then etag = W.xmlText(etag):gsub("^%s+", ""):gsub("%s+$", "") end
                entries[#entries + 1] = {
                    name = name,
                    [".tag"] = is_folder and "folder" or "file",
                    path_display = (want == "" and "" or ("/" .. want)) .. "/" .. name,
                    size = size,
                    server_modified = W.isoTime(modified),
                    rev = etag ~= "" and etag or nil,
                }
            end
        end
    end
    return entries
end

-- All entries of a folder. nil, "not_found" when it is not there. stop()
-- is asked once before the listing is read (memory low: nil).
function W.listFolder(path, token, stop)
    if stop and stop() then return nil, "list folder: memory running out" end
    local code, body = W.request(token, {
        url = W.url(token, path) .. (trim(path) ~= "" and "/" or ""),
        method = "PROPFIND",
        headers = { ["Depth"] = "1", ["Content-Type"] = "application/xml; charset=utf-8", ["Content-Length"] = tostring(#PROPFIND) },
        source = ltn12.source.string(PROPFIND),
        max_bytes = W.MAX_LISTING,
    })
    if code == 404 then return nil, "not_found" end
    if code ~= 207 and code ~= 200 then return nil, "list folder: " .. tostring(code) .. " " .. tostring(body or ""):sub(1, 120) end
    -- 1.4.92: the first two entries as the server wrote them, for crash.log
    -- (how a server marks folders; no password is in a listing).
    W.last_sample = tostring(body or ""):match("<[%w]*:?response[^>]*>.-</[%w]*:?response>%s*(<[%w]*:?response[^>]*>.-</[%w]*:?response>)")
        or tostring(body or ""):match("<[%w]*:?response[^>]*>.-</[%w]*:?response>")
    if W.last_sample then W.last_sample = W.last_sample:gsub("%s+", " "):sub(1, 400) end
    return W.parseListing(body, path, tostring(token.address):match("^%a+://[^/]+(.*)$") or "")
end

-- ------------------------------------------------------------ files
-- A weak ETag (W/"…") never matches If-Match: its prefix goes (as KOReader does).
local function strong(etag)
    if type(etag) ~= "string" then return etag end
    return (etag:gsub("^%s*[Ww]/", ""))
end

-- 1.4.87: the file is sent as it is read (a statistics
-- database is several MB), not first read whole into memory.
function W.uploadFile(folder, token, local_file, rev)
    local fh = io.open(local_file, "rb")
    if not fh then return nil, "cannot read " .. tostring(local_file) end
    local size = fh:seek("end")
    fh:seek("set", 0)
    local name = local_file:match("([^/]+)$")
    local headers = { ["Content-Type"] = "application/octet-stream", ["Content-Length"] = tostring(size) }
    -- 1.4.86: a revision from the file's date (no strong ETag) asks for
    -- If-Unmodified-Since; there is no "*" any more (no revision: the callers
    -- do not write over the file).
    if type(rev) == "string" and rev:sub(1, 3) == "lm:" then headers["If-Unmodified-Since"] = rev:sub(4)
    elseif type(rev) == "string" and rev ~= "" then headers["If-Match"] = strong(rev)
    elseif rev == false then headers["If-None-Match"] = "*" end
    local code, text = W.request(token, {
        url = W.url(token, trim(folder) .. "/" .. name), method = "PUT", headers = headers,
        source = ltn12.source.file(fh),
    })
    pcall(function() fh:close() end)
    if okCode(code) then return 200 end
    -- Another device sent one since: as Dropbox says it.
    if code == 412 then return 409, "conflict" end
    return code, tostring(text or ""):sub(1, 200)
end

-- The revision of a file from its answer's headers: its ETag when strong;
-- else its date ("lm:<Last-Modified>", sent back as If-Unmodified-Since);
-- else a weak ETag without its W/ (as KOReader); else nil (1.4.86: was "*",
-- which let goals and statistics be written over blind).
function W.revisionOf(headers)
    local etag = type(headers) == "table" and headers.etag or nil
    local lm = type(headers) == "table" and headers["last-modified"] or nil
    if type(etag) == "string" and etag ~= "" and not etag:match("^%s*[Ww]/") then return etag end
    if type(lm) == "string" and lm ~= "" then return "lm:" .. lm end
    if type(etag) == "string" and etag ~= "" then return strong(etag) end
    return nil
end

-- max_bytes (1.4.86): the file is cut there and not kept (nil, "too big").
function W.downloadFile(remote_path, token, local_file, max_bytes)
    local fh = io.open(local_file, "wb")
    if not fh then return nil, "cannot write " .. tostring(local_file) end
    local code, text, headers = W.request(token, { url = W.url(token, remote_path), method = "GET", sink = ltn12.sink.file(fh), max_bytes = max_bytes })
    if text == "too big" then pcall(function() fh:close() end); os.remove(local_file); return nil, "too big" end
    if code ~= 200 then
        if code then
            local f = io.open(local_file, "rb")
            if f then text = f:read(2048); f:close() end
        end
        os.remove(local_file)
        return code, text
    end
    return code, nil, W.revisionOf(headers)
end

-- 1.4.92: bytes `from`..`to` of a file (HTTP Range), or nil and why. A
-- server that answers with the whole file (200) is cut off at once and
-- refused ("no ranges"), so a book is never downloaded whole by this.
function W.getRange(token, remote_path, from, to)
    local want = to - from + 1
    local code, body = W.request(token, { url = W.url(token, remote_path), method = "GET",
        headers = { ["Range"] = "bytes=" .. from .. "-" .. to }, max_bytes = want + 64 })
    if body == "too big" or code == 200 then return nil, "no ranges" end
    if code ~= 206 then return nil, tostring(code) end
    return body
end

function W.isNotFound(code, _text)
    return code == 404
end

-- A look at the folder, for Connect WebDAV's check: true, or false and why
-- ("login", "not_found", or the server's answer).
function W.check(server)
    local token, why = W.credentials(server)
    if not token then return false, why end
    local entries, err = W.listFolder(server.url or "", token)
    if entries then return true end
    if err == "not_found" then return false, "not_found" end
    if tostring(err):match("^list folder: 401") or tostring(err):match("^list folder: 403") then return false, "login" end
    return false, tostring(err)
end

return W
