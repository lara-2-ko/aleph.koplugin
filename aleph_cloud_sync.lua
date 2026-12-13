-- Aleph modification, 2026-11-23 (1.3.20; transport and error handling 1.3.22;
-- book identity 1.3.26): Aleph's own Dropbox sync, in place
-- of Syncery, for two e-readers.
--[[--
What it keeps the same on every e-reader: the reading position, highlights
and notes, page bookmarks, and a book's status and rating (finished, the
stars).

Each device writes ONE small JSON file per book to Dropbox and never touches
another device's file, so two devices cannot overwrite each other:

    <folder chosen>/Aleph/<book's keys>.<device id>.json

and reads the files of the other devices.

Which book it is (1.3.26). Until 1.3.25 a book was the same book on both
devices only when KOReader's partial MD5 of the FILE was the same. Calibre
rewrites the EPUB each time it embeds metadata (Polish, Send to device): the
OPF changes size and the zip is written again, so the MD5 changes even though
the text does not, and two copies of one book never met. Now:

  * the book's keys come from its OPF: Calibre's UUID ("u_<hex>") and the
    Goodreads id ("gr_<id>"), joined with "+" in the file name; the MD5 only
    for a book with neither. A file matches a book here when any key is
    shared (old "<md5>.<device>.json" files still match by MD5);
  * status, stars: synced for the same book;
  * positions, highlights, notes, page bookmarks hold XPointers
    (/body/DocFragment[N]/...), which are the same in two copies when their
    text is the same. Each copy's spine is kept as the size of every content
    document in order ("spine"); a place is taken from the other copy only
    when its DocFragment has the same size in both (or the MD5 is the same).
    Otherwise the position is offered as an approximate percentage when the
    book opens, and those highlights stay on their device.
  * what the OPF says is kept per file (size and time of the file) in
    <settings>/aleph_cloud_ids.lua; a library pull reads at most 300 books'
    OPFs at a time, in the background process.

    Cloud.server()        the Dropbox folder chosen (KOReader's own Cloud
                          storage / sync picker), or nil
    Cloud.enabled()       a folder is chosen and sync is not turned off
    Cloud.pushMany(ui, paths, on_done)   upload these books' state
    Cloud.pull(books, on_done, handler)  download the other devices' files
    Cloud.syncAll(ui, on_done)           pending uploads, then pull every book
    Cloud.uploadAll(ui, on_done)         every book with progress or highlights
    Cloud.onClose(ui) / Cloud.onOpen(ui) hooks from main.lua
    Cloud.pick(on_done)                  the folder picker

Rules this file keeps (each from a Kindle freeze or from Syncery's own
history):
  * Nothing goes online on KOReader's own loop. Every request runs in a
    background process (aleph_job.lua) with a time limit, started only while
    memory is not low. A dead connection costs a few seconds in that process
    and nothing on screen. (crash.log 2026-11-22: a blocked Dropbox call held
    the screen for five and a half minutes.)
  * A book that is OPEN is never changed from outside. KOReader's list of its
    annotations is its own (Syncery found that every way of editing it
    mid-session lost or brought back highlights). What another device sent is
    written into the book's sidecar once the book is closed; for an open book
    only the position is offered ("Go to 62%, read on ...?").
  * A highlight deleted here is remembered ("tombstone", 90 days) so that the
    other device's copy does not bring it back.
  * Rolling documents only (EPUB, MOBI, AZW3, FB2, TXT, HTML...). PDF, DjVu
    and comics keep positions as screen coordinates that do not match
    between devices; they are left alone.
]]

local try = require("aleph_try").call
local _ = require("aleph_gettext")
-- %1, %2 in a translated text (KOReader's template, without loading it here).
local function T(str, ...)
    local args = { ... }
    return (str:gsub("%%(%d)", function(i) return tostring(args[tonumber(i)]) end))
end
local File = require("aleph_file")
local Job = require("aleph_job")
local logger = require("logger")

local Cloud = {}

local FOLDER = "Aleph"
-- 1.4.87: a book's state file is read up to this.
local SNAPSHOT_MAX = 16 * 1024 * 1024
local TOMBSTONE_DAYS = 90
local POSITION_EPSILON = 0.002   -- below this a position is the same one
local OFFER_MARGIN = 0.003       -- an open book is offered a jump from this far (1.3.54: was 0.01, a few pages in a long book)
local JOB_TIMEOUT = 90          -- a look at Dropbox; an upload adds a few seconds per book
local OTHERS_PER_PULL = 40      -- the other devices' files not matched to a book here, per library pull (1.3.43; 1.3.48: 200; 1.3.56: 40)
local FILES_PER_PULL = 80       -- files of books here downloaded per pull, newest first; the rest next pull (1.3.56)
local PULL_BUDGET = 60          -- seconds of downloading in one pull before stopping and handing back what came (1.3.56)
local OTHERS_MATCH_PER_PULL = 60 -- of those, books here found by title and authors and checked by their OPF (1.3.48)
local OPEN_LOOK_DELAY = 1.5     -- after a book opens, before its look at Dropbox (1.3.30; was 8)

local function gs() return G_reader_settings end
-- 1.3.927: what was seen, what waits and who sends each file, in a file of
-- their own (aleph_cloud_state.lua).
local State = require("aleph_cloud_state")

local function stamp(t) return os.date("%Y-%m-%d %H:%M:%S", t) end

local function copy(t)
    local out = {}
    for k, v in pairs(t) do
        if type(v) == "table" then out[k] = copy(v) else out[k] = v end
    end
    return out
end

-- 1.3.61: two tables hold the same.
local function sameValue(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a) do if not sameValue(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

-- ------------------------------------------------------------ settings

-- The Dropbox entry chosen in the picker: { type = "dropbox", url = folder,
-- password = refresh token, address = "APP_KEY:APP_SECRET", name }.
-- 1.4.84: or a WebDAV server, as KOReader saves one: { type = "webdav",
-- address = server URL, username, password, url = folder } (aleph_webdav.lua).
function Cloud.isWebDav(s)
    return type(s) == "table" and s.type == "webdav" and type(s.address) == "string"
        and s.address:match("^[Hh][Tt][Tt][Pp][Ss]?://[^/]") ~= nil
end
-- 1.4.87: a plain http:// WebDAV server only once the reader
-- agreed to send the password unencrypted (plain_ok).
function Cloud.plainOk(s)
    return not tostring(type(s) == "table" and s.address or ""):match("^[Hh][Tt][Tt][Pp]://") or (type(s) == "table" and s.plain_ok == true)
end
function Cloud.server()
    local s = gs():readSetting("aleph_cloud_server")
    if type(s) == "table" and s.type == "dropbox" and type(s.password) == "string" and s.password ~= "" then
        return s
    end
    if Cloud.isWebDav(s) and Cloud.plainOk(s) then return s end
    return nil
end

-- 1.4.84: the client for a server: Aleph's WebDAV one or its Dropbox one
-- (both with the same calls).
function Cloud.apiFor(server)
    local name = Cloud.isWebDav(server) and "aleph_webdav" or "aleph_dropbox"
    local ok, api = pcall(require, name)
    if ok and type(api) == "table" then return api end
    return nil
end

function Cloud.enabled()
    return Cloud.server() ~= nil and gs():readSetting("aleph_cloud_enabled") ~= false
end

-- 1.4.6: while BookOrbit sync is on (aleph_bo_prefs.lua), BookOrbit carries
-- the books (place, status, stars…): Dropbox leaves them alone, so the two
-- never pull a book's place or a highlight back and forth. Reading goals and
-- statistics still go through Dropbox.
function Cloud.booksPaused()
    local ok, on = pcall(function() return require("aleph_bo_prefs").syncOn() end)
    return ok and on == true
end

function Cloud.setEnabled(on)
    gs():saveSetting("aleph_cloud_enabled", on and true or false)
end

-- This device's id in the file names: KOReader's own, else one made here.
function Cloud.deviceId()
    local id = gs():readSetting("device_id")
    if type(id) ~= "string" or id == "" then
        id = gs():readSetting("aleph_device_id")
        if type(id) ~= "string" or id == "" then
            id = require("ffi/sha2").md5(tostring(os.time()) .. tostring(os.clock()) .. tostring({}))
            gs():saveSetting("aleph_device_id", id)
        end
    end
    return (id:gsub("[^%w%-_]", ""))
end

local function deviceLabel()
    local label
    try(function() label = require("device").model end)
    return type(label) == "string" and label ~= "" and label or "e-reader"
end

-- The picker KOReader uses for Dropbox: the Cloud storage plugin's own list
-- when it is there (ui.cloudstorage:onShowCloudStorageList(callback), as
-- Syncery uses it), else the older sync-service picker.
function Cloud.pick(on_done, ui)
    local UIManager = require("ui/uimanager")
    local function chosen(server)
        -- 1.4.87: a plain http:// WebDAV folder is asked about
        -- first; nothing is saved (and no sync starts) unless the reader agrees.
        if Cloud.isWebDav(server) and not Cloud.plainOk(server) then
            require("aleph_confirm").show{
                title = _("Unencrypted connection"),
                text = _("This address starts with http://: your user name, password and reading travel unencrypted, and anyone on the same Wi-Fi can read them. Use https:// if the server offers it.") .. "\n\n" .. _("Send them anyway?"),
                ok_label = _("Send anyway"),
                on_ok = function()
                    local agreed = copy(server)
                    agreed.plain_ok = true
                    chosen(agreed)
                end,
                on_cancel = function() if on_done then pcall(on_done, false) end end,
            }
            return
        end
        -- 1.4.84: a WebDAV server from KOReader's Cloud storage too.
        if type(server) == "table" and (server.type == "dropbox" or Cloud.isWebDav(server)) then
            gs():saveSetting("aleph_cloud_server", copy(server))
            gs():delSetting("aleph_cloud_access")
            gs():saveSetting("aleph_cloud_enabled", true)
            gs():saveSetting("aleph_cloud_folder_made", false)
            try(function() require("aleph_toast").show(server.type == "dropbox" and _("Aleph sync: Dropbox folder chosen.")
                or _("Aleph sync: WebDAV folder chosen.")) end)
            if on_done then pcall(on_done, true) end
        else
            try(function() require("aleph_toast").show(_("Aleph sync works with Dropbox or WebDAV. Choose a Dropbox or WebDAV folder.")) end)
            if on_done then pcall(on_done, false) end
        end
    end
    local cs = ui and ui.cloudstorage
    local callable = type(cs) == "table" and (type(cs.onShowCloudStorageList) == "function"
        or (getmetatable(cs.onShowCloudStorageList) or {}).__call ~= nil)
    if callable then
        local ok, err = pcall(function() cs:onShowCloudStorageList(chosen) end)
        if ok then return end
        logger.warn("Aleph: cloud storage list failed:", err)
    end
    local ok, SyncService = pcall(require, "apps/cloudstorage/syncservice")
    if ok and type(SyncService) == "table" then
        local picker = SyncService:new{}
        picker.onConfirm = chosen
        UIManager:show(picker)
        return
    end
    try(function() require("aleph_toast").show(_("This KOReader has no Cloud storage list to choose a folder from. Use Connect Dropbox or Connect WebDAV.")) end)
end

function Cloud.describe()
    local s = Cloud.server()
    if not s then return _("no folder chosen") end
    if s.aleph_app then return _("connected (Aleph's folder in Apps)") end -- 1.4.7
    if Cloud.isWebDav(s) then
        local host = s.address:match("^%a+://([^/]+)") or s.address
        return "WebDAV " .. host .. ((s.url and s.url ~= "") and s.url or "/")
    end
    return "Dropbox " .. ((s.url and s.url ~= "") and s.url or "/")
end

-- ------------------------------------------------------------ small helpers

local function tmpdir(sub)
    local dir = require("datastorage"):getDataDir() .. "/cache/aleph/cloud" .. (sub and ("/" .. sub) or "")
    try(function() require("util").makePath(dir) end)
    return dir
end

-- 1.3.69: why a background pull/push ended without leaving a result, for
-- crash.log: the memory left and whether Wi-Fi answers (the Paperwhite's pulls
-- ended "no answer" with about 150 MB free; the Colorsoft's pushes failed
-- "Network is unreachable" just after waking).
local RETRY_AFTER = 20
local function silentNote(pid)
    local mem, net = "?", "?"
    pcall(function() mem = require("aleph_mem").describe() end)
    pcall(function() net = require("ui/network/manager"):isConnected() and "online" or "offline" end)
    -- 1.3.73: and how the process ended (aleph_job.lua: died / never started).
    local how = pid and Job.exitNote(pid)
    return mem .. " left, Wi-Fi " .. net .. (how and (", job " .. how) or "")
end
-- One more try is worth it when the job died without a word, or the network
-- was not answering yet (a Kindle just woken up).
local function worthRetry(r, late)
    if late then return false end
    if not r then return true end
    return tostring(r.error or ""):find("unreachable", 1, true) ~= nil
end

local PAGING = { pdf = true, djvu = true, djv = true, cbz = true, cbr = true, cb7 = true, tif = true, tiff = true }
function Cloud.rolling(path)
    local ext = type(path) == "string" and path:match("%.([^%./]+)$")
    return ext ~= nil and not PAGING[ext:lower()]
end

-- ------------------------------------------------------------ which book it is

local UUID = "%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x"
-- 1.3.947: was 300. With the collector held back (setpause below) their
-- garbage piled up: one pull took some 250 MB, the Kindle came down to 25 MB
-- and stood still for minutes, once for 33 (crash.log 5 Dec 17:15, 18:34).
-- The time limit could not stop it: it runs on KOReader's loop, which stood too.
local MAX_IDENTITIES_PER_PULL = 60
-- 1.4.37: book checksums checked against their files in one pull (each is
-- kept per version of the file, so this is only the first syncs' work).
local MD5_CHECKS_PER_PULL = 400
local KEEP_FREE_KB = 120 * 1024      -- no more books read below this much free memory
local KEEP_FREE_SMALL_KB = 110 * 1024
local MAX_TAKEN_KB = 80 * 1024       -- nor once free memory has fallen this far since the pull began
-- 1.3.948: one book's reading bounded too (a check between books cannot
-- stop one that is huge): past these it is matched by its file alone.
local MAX_ZIP_ENTRIES = 5000
local MAX_CONTAINER_BYTES = 64 * 1024
local MAX_OPF_BYTES = 2 * 1024 * 1024
-- 1.3.956: nor the zip's list of files (a few entries with long comments
-- made one of 6 MB), and a file whose size is not known is not unpacked.
local MAX_ZIP_DIR_BYTES = 2 * 1024 * 1024
-- 1.3.957: the other device's file of a book is read whole and decoded: not
-- when it is bigger than this (many highlights: a few hundred KB).
local MAX_SNAPSHOT_BYTES = 4 * 1024 * 1024
-- 1.3.960: and all the files read in one pull together (files over this wait for the next).
local MAX_BATCH_BYTES = 16 * 1024 * 1024
-- 1.3.966: work done for the pull's results at a time before the screen gets a turn.
Cloud.APPLY_MS = 20
function Cloud.nowMs()
    local ok, t = pcall(function() local time = require("ui/time"); return time.to_ms(time.now()) end)
    return ok and tonumber(t) or math.floor(os.clock() * 1000)
end
-- The text of a snapshot file, or nil (and why) when it is too big.
local function snapshotText(file)
    local fh = io.open(file, "r")
    if not fh then return nil, "cannot open" end
    local size = fh:seek("end")
    if size and size > MAX_SNAPSHOT_BYTES then fh:close(); return nil, "too big" end
    fh:seek("set", 0)
    local text = fh:read("*a")
    fh:close()
    return text
end
-- 1.3.956: a read that fails is tried again this many times (the file's
-- update waits) before the book is matched by its file alone for good.
local READ_TRIES = 3
local PULL_WAITS, PULL_WAIT = 6, 30 -- 1.3.957
local STOP_FREE_KB = 60 * 1024       -- below this the pull stops downloading, and is stopped from outside

-- An attribute of an XML tag, with or without a prefix (opf:scheme).
local function attrOf(tag, name)
    return tag:match("[%s:]" .. name .. "%s*=%s*\"([^\"]*)\"")
        or tag:match("[%s:]" .. name .. "%s*=%s*'([^']*)'")
end

-- Calibre's UUID (else the package's uuid) and the Goodreads id in an OPF.
-- Calibre writes them as opf:scheme="calibre"/"uuid"/"goodreads" (EPUB 2) or
-- as "calibre:<uuid>", "urn:uuid:<uuid>", "goodreads:<id>" (EPUB 3).
function Cloud.parseOpfIds(opf)
    local cal, uid, gr
    for open, inner in tostring(opf or ""):gmatch("<dc:identifier([^>]*)>(.-)</dc:identifier>") do
        local v = (inner:gsub("<[^>]+>", "")):match("^%s*(.-)%s*$"):lower()
        local scheme = (attrOf(open, "scheme") or ""):lower()
        local id = (attrOf(open, "id") or ""):lower()
        local u = v:match("^(" .. UUID .. ")$") or v:match("^urn:uuid:(" .. UUID .. ")$")
        local cu = v:match("^calibre:(" .. UUID .. ")$")
        if cu or (u and scheme == "calibre") then
            cal = cal or cu or u
        elseif u and (scheme == "uuid" or id == "uuid_id" or v:match("^urn:uuid:")) then
            uid = uid or u
        end
        local g = v:match("^goodreads:(%d+)$") or (scheme == "goodreads" and v:match("^(%d+)$"))
        if g then gr = gr or g end
    end
    -- 1.3.50: Calibre's own id only. The package's uuid (the fallback before)
    -- is the same in many books made from one template: books downloaded
    -- from Calibre-Web, never polished, shared one and were taken for one
    -- book (their states crossed, their statistics joined: 24 Nov).
    return cal, gr, uid
end

-- 1.3.924: the title and the authors (newline-joined) written in an OPF.
function Cloud.parseOpfNames(opf)
    local function plain(s)
        s = s:gsub("<!%[CDATA%[(.-)%]%]>", "%1"):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"')
            :gsub("&apos;", "'"):gsub("&#39;", "'"):gsub("&amp;", "&")
        return (s:match("^%s*(.-)%s*$"))
    end
    opf = tostring(opf or "")
    local title = opf:match("<dc:title[^>]*>(.-)</dc:title>")
    local authors = {}
    for a in opf:gmatch("<dc:creator[^>]*>(.-)</dc:creator>") do authors[#authors + 1] = plain(a) end
    return title and plain(title) or nil, table.concat(authors, "\n")
end

local function decodeHref(h)
    h = h:gsub("#.*$", "")
    h = h:gsub("%%(%x%x)", function(x) return string.char(tonumber(x, 16)) end)
    return (h:gsub("&amp;", "&"))
end

local function joinPath(dir, href)
    local parts = {}
    for seg in (dir .. href):gmatch("[^/]+") do
        if seg == ".." then parts[#parts] = nil elseif seg ~= "." then parts[#parts + 1] = seg end
    end
    return table.concat(parts, "/")
end

-- "size,size,...": the uncompressed size of each spine document, in order
-- (-1 when missing). What DocFragment[N] of the XPointers points into.
function Cloud.spineOf(opf, opf_path, sizes)
    local dir = tostring(opf_path or ""):match("^(.*/)") or ""
    local hrefs = {}
    for tag in opf:gmatch("<%a*:?item%s[^>]*>") do
        local id, href = attrOf(tag, "id"), attrOf(tag, "href")
        if id and href then hrefs[id] = joinPath(dir, decodeHref(href)) end
    end
    local out = {}
    for tag in opf:gmatch("<%a*:?itemref%s[^>]*>") do
        local idref = attrOf(tag, "idref")
        local p = idref and hrefs[idref]
        local s = p and (sizes[p] or sizes[p:lower()])
        out[#out + 1] = tostring(s or -1)
    end
    return table.concat(out, ",")
end

-- Opens the EPUB: { uuid, gr, spine } (any may be nil). Not on KOReader's
-- loop for many books at once (a pull does it in its background process).
function Cloud.readIdentity(path)
    local id = {}
    if type(path) ~= "string" or not path:lower():match("%.epub$") then return id end
    id.failed = true -- 1.3.956: until the book's details have been read
    local arc
    local ok, err = pcall(function()
        arc = require("ffi/archiver").Reader:new()
        -- 1.4.58: why a read failed, for crash.log (Paperwhite, 8 Dec: 283
        -- books' updates held back with no reason given).
        if not arc:open(path) then arc = nil; id.why = "the file could not be opened as a zip"; return end
        local sizes, raw, there, count = {}, {}, {}, 0
        local function tooBig() id.nv, id.v, id.failed, id.too_big = 2, 2, nil, true end -- not read again until the file changes
        -- 1.3.926: each file's checksum with its size (equal sizes were taken
        -- for equal text).
        local entries, why = (function(BC) return (BC.entriesFor or BC.zipEntries)(path, MAX_ZIP_DIR_BYTES) end)(require("aleph_bookcheck"))
        if why == "directory too big" then return tooBig() end
        local function note(name, size)
            local p = name:gsub("\\", "/")
            local n = tonumber(size)
            there[p], there[p:lower()] = true, true
            raw[p] = n
            raw[p:lower()] = raw[p:lower()] or n
            sizes[p] = n
            if sizes[p:lower()] == nil then sizes[p:lower()] = n end
        end
        if entries then
            -- 1.3.957: the zip's own list is used (read once, not once more
            -- through the archive library).
            for name, e in pairs(entries) do
                count = count + 1
                if count > MAX_ZIP_ENTRIES then return tooBig() end
                if name:sub(-1) ~= "/" then note(name, e.size) end
            end
        else
            for e in arc:iterate() do
                count = count + 1
                if count > MAX_ZIP_ENTRIES then return tooBig() end
                if e.mode == "file" and type(e.path) == "string" then note(e.path, e.size) end
            end
        end
        for name, e in pairs(entries or {}) do
            raw[name] = raw[name] or e.size
            local token = string.format("%d:%08x", e.size, e.crc)
            sizes[name] = token
            sizes[name:lower()] = token
        end
        -- (A file that is not there is not unpacked anyway.)
        local function over(p, limit)
            local n = raw[p] or raw[p:lower()]
            return (there[p] or there[p:lower()] or false) and not (n and n >= 0 and n <= limit)
        end
        if over("META-INF/container.xml", MAX_CONTAINER_BYTES) then return tooBig() end
        local container = require("aleph_zip_read").extract(arc, "META-INF/container.xml")
        if type(container) ~= "string" then id.why = "no META-INF/container.xml could be unpacked"; return end
        local opf_path = container:match("full%-path%s*=%s*[\"']([^\"']+)[\"']")
        if not opf_path then id.why = "container.xml names no OPF"; return end
        if over(opf_path, MAX_OPF_BYTES) then return tooBig() end
        local opf = require("aleph_zip_read").extract(arc, opf_path)
        if type(opf) ~= "string" then id.why = "the OPF (" .. tostring(opf_path) .. ") could not be unpacked"; return end
        id.uuid, id.gr = Cloud.parseOpfIds(opf)
        -- 1.3.924: a file that holds another book than its name says.
        local title, authors = Cloud.parseOpfNames(opf)
        -- 1.4.29: kept (short), so that two books carrying one id are told
        -- apart by what they are, not only by their files' names.
        if type(title) == "string" and title ~= "" then id.title = title:sub(1, 200) end
        if type(authors) == "string" and authors ~= "" then id.authors = authors:sub(1, 200) end
        local ok_w, wrong = pcall(function()
            return require("aleph_repair").holdsOther(path, title, authors, require("aleph_cweb"))
        end)
        if ok_w and wrong then
            id.wrong = true
            -- 1.4.25: what the file holds, for crash.log.
            id.inside = tostring(title or "?") .. " / " .. tostring(authors or "?")
        end
        id.nv = 2
        id.v = 2 -- 1.3.50: Calibre's id only
        id.spine = Cloud.spineOf(opf, opf_path, sizes)
        id.failed = nil
    end)
    if arc then pcall(function() arc:close() end) end
    if not ok then id.why = tostring(err); logger.warn("Aleph: cloud sync could not read the OPF of", path, err) end
    return id
end

local ids_cache, ids_save_planned
local function idsPath() return require("datastorage"):getSettingsDir() .. "/aleph_cloud_ids.lua" end
-- 1.3.50: identities from before (v ~= 2) may hold a template's uuid: they
-- are read again; how many books shared one is told once in crash.log.
local function reportShared(cache)
    local by, shared = {}, {}
    for path, c in pairs(cache) do
        if type(c) == "table" and c.v ~= 2 and type(c.uuid) == "string" then
            by[c.uuid] = by[c.uuid] or {}
            table.insert(by[c.uuid], (tostring(path):match("([^/]+)$")))
        end
    end
    for _u, list in pairs(by) do
        if #list > 1 then for _i, n in ipairs(list) do shared[#shared + 1] = n end end
    end
    if #shared > 0 then
        table.sort(shared)
        logger.warn("Aleph: cloud: " .. #shared .. " books shared an id with other books before 1.3.50 (their status, stars or place may have crossed):",
            table.concat(shared, "; ", 1, math.min(#shared, 80)))
    end
end
local function idsCache()
    if not ids_cache then
        ids_cache = File.read(idsPath()) or {}
        pcall(reportShared, ids_cache)
    end
    return ids_cache
end
Cloud._ids_for_test = function() return idsCache() end -- (for tests)
local function saveIdsSoon()
    if ids_save_planned then return end
    ids_save_planned = true
    require("ui/uimanager"):nextTick(function()
        ids_save_planned = false
        File.write(idsPath(), idsCache())
    end)
end

-- "size:time" of a book file: a kept identity is good while this is the same.
function Cloud.fileStamp(path)
    local a
    try(function() a = require("libs/libkoreader-lfs").attributes(path) end)
    return type(a) == "table" and (tostring(a.size) .. ":" .. tostring(a.modification)) or nil
end

-- 1.4.33: a stricter stamp for the session's checksum checks: also the
-- status-change time and the inode, which a file copied or moved over the
-- book changes even when it keeps the size and change time (where the file
-- system keeps them: on FAT storage they may follow the change time).
-- 1.4.103: where the Dropbox folder's list is kept between pulls (only the
-- changes are asked for then: aleph_dropbox.lua D.listFolder). Not for WebDAV.
function Cloud.listingFile(server)
    if type(server) ~= "table" or server.type ~= "dropbox" then return nil end
    local ok, dir = pcall(function() return require("datastorage"):getSettingsDir() end)
    if not ok or type(dir) ~= "string" then return nil end
    return dir .. "/aleph_cloud_listing.lua"
end
function Cloud.checkStamp(path)
    local a
    try(function() a = require("libs/libkoreader-lfs").attributes(path) end)
    if type(a) ~= "table" then return nil end
    return table.concat({ tostring(a.size), tostring(a.modification), tostring(a.change), tostring(a.ino) }, ":")
end

-- 1.4.37: a book's checksum is used for matching,
-- sending and applying only once it has been checked against its file.
-- What was checked is kept for each version of the file (Cloud.checkStamp)
-- in settings/aleph_cloud_md5ok.lua, so a file is read once, not at every
-- sync. md5_checked is this session's copy (1.4.32).
local md5_checked = {} -- path -> { stamp, md5 }
local md5ok_cache, md5ok_save_planned
local function md5okPath() return require("datastorage"):getSettingsDir() .. "/aleph_cloud_md5ok.lua" end
local function md5okCache()
    if not md5ok_cache then
        local t = File.read(md5okPath())
        md5ok_cache = type(t) == "table" and t or {}
    end
    return md5ok_cache
end
local function saveMd5okSoon()
    if md5ok_save_planned then return end
    md5ok_save_planned = true
    require("ui/uimanager"):nextTick(function()
        md5ok_save_planned = false
        File.write(md5okPath(), md5okCache())
    end)
end
-- Kept from a check done elsewhere (the background process of a pull).
function Cloud.keepCheckedMD5(path, stamp, md5)
    if type(path) ~= "string" or type(stamp) ~= "string" or type(md5) ~= "string" or md5 == "" then return end
    md5_checked[path] = { stamp = stamp, md5 = md5 }
    local c = md5okCache()
    local e = c[path]
    if not (type(e) == "table" and e.s == stamp and e.m == md5) then
        c[path] = { s = stamp, m = md5 }
        saveMd5okSoon()
    end
end
-- The file's own checksum when it was checked for this version of the file;
-- nil when not (nothing read).
function Cloud.checkedMD5(path)
    local st = Cloud.checkStamp(path)
    if not st then return nil end
    local seen = md5_checked[path]
    if seen and seen.stamp == st then return seen.md5, st end
    local e = md5okCache()[path]
    if type(e) == "table" and e.s == st and type(e.m) == "string" and e.m ~= "" then
        md5_checked[path] = { stamp = st, md5 = e.m }
        return e.m, st
    end
    return nil, st
end
-- The file's own checksum: kept, else worked out now (and kept); nil when
-- the file cannot be read. `sink` (a table): in a background process, what
-- was worked out is put there, path -> { s, m }, for the main one to keep.
function Cloud.fileMD5(path, sink)
    local known, st = Cloud.checkedMD5(path)
    if known then return known end
    local ok_m, m = pcall(function() return require("util").partialMD5(path) end)
    if not (ok_m and type(m) == "string" and m ~= "") then return nil, ok_m and "no checksum" or tostring(m) end
    if st then
        if sink then
            md5_checked[path] = { stamp = st, md5 = m }
            sink[path] = { s = st, m = m }
        else
            Cloud.keepCheckedMD5(path, st, m)
        end
    end
    return m
end

-- The kept identity of a book file, or nil, its stamp.
-- 1.4.46: whether Cloud.readIdentity really read
-- the book (not failed, not skipped as too big): only such a read may take the
-- place of a kept identity.
function Cloud.readOk(c)
    return type(c) == "table" and not c.failed and c.v == 2 and not c.too_big
end

-- 1.4.47: a book's identity read between two
-- readings of its strict stamp (Cloud.checkStamp); a file replaced while it
-- was read (the stamps differ, or the file is not there) gives a failed read
-- marked `changing`, which is kept nowhere and counts no failure: the book is
-- read again later. Returns the identity and the stamp it is good for.
function Cloud.readIdentityStable(path)
    local before = Cloud.checkStamp(path)
    local c = Cloud.readIdentity(path)
    local after = Cloud.checkStamp(path)
    if before == nil or before ~= after then
        pcall(function() logger.info("Aleph: cloud: this book's file changed while it was read; read again later:", tostring(path)) end)
        return { failed = true, changing = true }, nil
    end
    return c, after
end

-- 1.4.44: whether a kept identity is still its
-- file's. Size and date (c.stamp, Cloud.fileStamp) as before; an identity
-- read since 1.4.44 also carries the stricter stamp (c.cstamp,
-- Cloud.checkStamp: also the status-change time and inode), so a file
-- replaced with the same size and date is not taken for the old one. Kept
-- identities from before have only c.stamp and are judged by it until read
-- again.
function Cloud.identityCurrent(path, c, st)
    if type(c) ~= "table" or c.stamp == nil then return false end
    st = st or Cloud.fileStamp(path)
    if not st or c.stamp ~= st then return false end
    if c.cstamp ~= nil and c.cstamp ~= Cloud.checkStamp(path) then return false end
    return true
end
local function keptIdentity(path)
    local st = Cloud.fileStamp(path)
    local c = idsCache()[path]
    -- (1.3.924 and 1.3.926: read again once, for the checks on the file.)
    if st and type(c) == "table" and Cloud.identityCurrent(path, c, st) and c.v == 2
            and (c.nv == 2 or not path:lower():match("%.epub$")) then
        -- 1.4.32: a book whose details could not be read three times (memory
        -- short, mostly) was named by its checksum for good: read again once
        -- a day (Colorsoft, 8 Dec: seven such books, all named by one
        -- checksum, so sync sent only one of them).
        if (tonumber(c.fails) or 0) >= READ_TRIES and not (c.uuid or c.gr)
                and os.time() - (tonumber(c.gave_up) or 0) > 24 * 3600 then
            return nil, st
        end
        return c, st -- (1.4.45: and the stamp, for the refresh of old identities)
    end
    return nil, st
end

-- 1.4.58: the books whose kept identity (from before 1.4.44) could not be
-- read again when an update for them came in: read first by the next
-- pulls, with room of their own (REFRESH_MIN), so that their updates are not
-- held back until every other book's details are read (Paperwhite, 8 Dec:
-- 2,100 books never read took every pull's room, so no kept identity was
-- ever read again, and 283 books' updates were held back pull after pull).
local REFRESH_MIN = 20
local FIRST_FREE_KB = 70 * 1024 -- free memory a held-back book's read still goes ahead with
Cloud.REFRESH_MIN = REFRESH_MIN
function Cloud.markRefreshFirst(path)
    if type(path) ~= "string" then return end
    pcall(function()
        local t = State.readSetting("aleph_cloud_refresh_first")
        if type(t) ~= "table" then t = {} end
        if t[path] then return end
        t[path] = os.time()
        State.saveSetting("aleph_cloud_refresh_first", t)
    end)
end
function Cloud.refreshFirst()
    local t = State.readSetting("aleph_cloud_refresh_first")
    return type(t) == "table" and t or {}
end
-- The kept identities to read again this pull: those marked first, then the
-- others; as many as the room left, and at least REFRESH_MIN. Marks of books
-- read again since (or gone) are dropped. Pure but for the marks (tests).
function Cloud.planRefresh(legacy, todo_n, room)
    local first = Cloud.refreshFirst()
    local wanted, a, b = {}, {}, {}
    for _i, t in ipairs(legacy) do
        wanted[t.path] = true
        if first[t.path] then t.first = true; a[#a + 1] = t else b[#b + 1] = t end
    end
    local dropped = false
    for path in pairs(first) do if not wanted[path] then first[path] = nil; dropped = true end end
    if dropped then pcall(function() State.saveSetting("aleph_cloud_refresh_first", first) end) end
    for _i, t in ipairs(b) do a[#a + 1] = t end
    local n = math.min(#a, math.max(REFRESH_MIN, (room or 0) - (todo_n or 0)))
    local out = {}
    for i = 1, n do out[i] = a[i] end
    return out
end

local ids_rev = 0
local function keepIdentity(path, c)
    if type(c) == "table" and c.stamp then idsCache()[path] = c; ids_rev = ids_rev + 1; saveIdsSoon() end
end

-- 1.4.28: an id that different books carry here (Colorsoft, 7 Dec: seven
-- books with one id, so sync sent only the one read last). Pure over the kept
-- identities (and `extra`, those read in a pull and not kept yet, which come
-- first): a map "u:<uuid>" / "g:<goodreads id>" -> the files that carry it.
-- 1.4.29: each file is what its own OPF says (title and
-- authors, kept from 1.4.29), or else its "Title - Author" name; two files
-- that are not the same book by title AND author make the id untrusted, and
-- so does a file that can be judged neither way, when another carries the id.
function Cloud.sharedIds(cache, extra)
    local Repair = require("aleph_repair")
    local Check = require("aleph_bookcheck")
    local by = {}
    local function take(path, c)
        -- (1.4.31: a wrong file's id is evidence too, though the file
        -- itself is never matched: it carries what its OPF says)
        if type(path) ~= "string" or type(c) ~= "table" then return end
        local title, author = c.title, c.authors
        if not (type(title) == "string" and title ~= "") then title, author = Repair.nameParts(path) end
        for _i, k in ipairs({ type(c.uuid) == "string" and c.uuid ~= "" and ("u:" .. c.uuid) or false,
                type(c.gr) == "string" and c.gr ~= "" and ("g:" .. c.gr) or false }) do
            if k then
                by[k] = by[k] or {}
                table.insert(by[k], { path = path, title = title, author = author })
            end
        end
    end
    for path, c in pairs(extra or {}) do take(path, c) end
    -- 1.4.43 (Paperwhite crash.log 8 Dec: 164 pairs of alphabetical
    -- neighbours "in books by different authors", Truthwitch with The Truth):
    -- a kept identity counts only while it is still that file's (same size
    -- and date, Cloud.fileStamp). Identities read before a file was replaced
    -- (the 25 Nov repair put the right book over files that held their
    -- neighbour's) are not evidence: the book is read again in a later pull
    -- and counted then.
    for path, c in pairs(cache or {}) do
        if not (extra and extra[path]) and Cloud.identityCurrent(path, c) then
            take(path, c)
        end
    end
    local out = {}
    for k, list in pairs(by) do
        if #list > 1 then
            local bad = false
            for i = 1, #list do
                local a = list[i]
                if not (a.title and a.author) then bad = true; break end
                if i > 1 and not Check.sameBook(list[1].title, list[1].author, a.title, a.author) then bad = true; break end
            end
            if bad then out[k] = list end
        end
    end
    return out
end
local shared, shared_rev, shared_told
local function sharedNow()
    if shared and shared_rev == ids_rev then return shared end
    local ok, s = pcall(Cloud.sharedIds, idsCache())
    shared, shared_rev = ok and s or {}, ids_rev
    if not shared_told and next(shared) then
        shared_told = true
        pcall(function()
            for k, list in pairs(shared) do
                local names = {}
                for _i, e in ipairs(list) do names[#names + 1] = (e.path:match("([^/]+)$")) end
                logger.warn("Aleph: cloud: one id (" .. k .. ") in books by different authors, not used for them:", table.concat(names, "; "))
            end
        end)
    end
    return shared
end
-- The identity with an id that different books share here left out (then the
-- other id, or the file's MD5, names the book).
function Cloud.trusted(ident, s)
    if type(ident) ~= "table" or not (ident.uuid or ident.gr) then return ident end
    s = s or sharedNow()
    local bad_u = ident.uuid and s["u:" .. tostring(ident.uuid)]
    local bad_g = ident.gr and s["g:" .. tostring(ident.gr)]
    if not (bad_u or bad_g) then return ident end
    local out = {}
    for k, v in pairs(ident) do out[k] = v end
    if bad_u then out.uuid = nil end
    if bad_g then out.gr = nil end
    return out
end

-- { uuid, gr, spine, md5 } of a book here (its OPF read once per file).
-- opts.strict (1.4.46: before an update is applied):
-- a kept identity from before 1.4.44 (no strict stamp) is read again first;
-- nil, "not checked" when that read fails; a third result true when the
-- book's ids read differently now (the update is then looked at again).
function Cloud.identity(path, md5, opts)
    local c, st = keptIdentity(path)
    local ids_changed = false
    if c and opts and opts.strict and c.cstamp == nil and type(path) == "string" and path:lower():match("%.epub$") then
        local fresh, cs = Cloud.readIdentityStable(path)
        if not Cloud.readOk(fresh) then
            -- 1.4.58: read again first by the next pulls' background process
            -- (Cloud.refreshFirst), whatever else they have to read.
            Cloud.markRefreshFirst(path)
            return nil, "not checked", nil, fresh and (fresh.why or (fresh.changing and "the file changed while it was read")
                or (fresh.too_big and "the file is too big to check")) or nil
        end
        fresh.stamp, fresh.cstamp = st, cs
        if fresh.uuid ~= c.uuid or fresh.gr ~= c.gr or (fresh.wrong and true or false) ~= (c.wrong and true or false) then ids_changed = true end
        keepIdentity(path, fresh)
        c = fresh
    end
    if not c then
        local cs
        c, cs = Cloud.readIdentityStable(path)
        c.stamp, c.cstamp = st, cs -- (1.4.44: and the stricter stamp, 1.4.47: the one it was read under)
        if c.failed and not c.changing then -- 1.4.32: counted as in a pull's reads
            local before = idsCache()[path]
            c.fails = (type(before) == "table" and before.stamp == st and tonumber(before.fails) or 0) + 1
            if c.fails >= READ_TRIES then c.v, c.nv, c.failed, c.gave_up = 2, 2, nil, os.time() end
        end
        if not c.changing then keepIdentity(path, c) end
    end
    return Cloud.trusted({ uuid = c.uuid, gr = c.gr, spine = c.spine, wrong = c.wrong,
        md5 = (type(md5) == "string" and md5 ~= "") and md5 or nil }), nil, ids_changed
end

-- 1.4.26: the book files sync found holding another book than their name
-- says (read from the file's own OPF), for Fix wrongly updated books: the
-- library may still show the title KOReader kept from before the file changed.
function Cloud.wrongPaths()
    local out = {}
    pcall(function()
        for path, c in pairs(idsCache()) do
            if type(c) == "table" and c.wrong and type(path) == "string" then out[path] = true end
        end
    end)
    return out
end

-- 1.4.27: the key sync names this book by (its Calibre or Goodreads id), from
-- the identity kept for this file as it is now; nil when none is kept (the
-- file is not read here). For Find duplicate books.
function Cloud.keptKey(path)
    local ok, key = pcall(function()
        local c = keptIdentity(path)
        if not c or c.wrong then return nil end
        return Cloud.bookKeys(Cloud.trusted({ uuid = c.uuid, gr = c.gr }))[1]
    end)
    return ok and key or nil
end

-- The identity another device sent (files from 1.3.25 and before: MD5 only).
function Cloud.snapIdentity(snap)
    local ids = type(snap) == "table" and type(snap.ids) == "table" and snap.ids or {}
    -- 1.3.50: a uuid sent before 1.3.50 may be a template's: not used.
    return { uuid = (type(snap) == "table" and snap.idv == 2) and ids.uuid or nil, gr = ids.gr, md5 = ids.md5 or (type(snap) == "table" and snap.md5) or nil,
        spine = type(snap) == "table" and snap.spine or nil }
end

-- The keys in this book's file name: the stable ones; the MD5 only without.
function Cloud.bookKeys(ident)
    local keys = {}
    if type(ident.uuid) == "string" and ident.uuid ~= "" then
        keys[#keys + 1] = "u_" .. (ident.uuid:gsub("%-", ""))
    end
    if type(ident.gr) == "string" and ident.gr ~= "" then keys[#keys + 1] = "gr_" .. ident.gr end
    if #keys == 0 and type(ident.md5) == "string" and ident.md5 ~= "" then keys[1] = ident.md5 end
    return keys
end

-- Every key another device's file for this book may carry (the MD5 too).
local function matchKeys(ident)
    local keys = Cloud.bookKeys(ident)
    if #keys > 0 and keys[1] ~= ident.md5 and type(ident.md5) == "string" and ident.md5 ~= "" then
        keys[#keys + 1] = ident.md5
    end
    return keys
end

function Cloud.fileName(snap)
    local keys = Cloud.bookKeys(Cloud.snapIdentity(snap))
    if #keys == 0 then return nil end
    return table.concat(keys, "+") .. "." .. snap.device .. ".json"
end

function Cloud.sameBook(a, b)
    -- The same file (MD5) is the same book in any case.
    -- 1.3.54: two different Goodreads ids say different books, whatever else
    -- is shared (the user adds the Goodreads id in Calibre, then polishes).
    -- 1.3.55: two different Calibre ids do NOT say different books: one
    -- book can carry two (a file never polished in this library keeps the
    -- id of the library it came from; a book added twice gets two). They
    -- only fail to say it is the same.
    if a.md5 ~= nil and a.md5 == b.md5 then return true end
    if a.gr and b.gr then return a.gr == b.gr end
    if a.uuid and b.uuid and a.uuid == b.uuid then return true end
    return false
end

-- The kept identities of the books here: path -> { uuid, gr, stamp, ... } (tests).
function Cloud.keptIds() return idsCache() end


-- ------------------------------------------------------------ the other devices' books
-- Aleph modification, 2026-11-24 (1.3.43): what the other e-readers are
-- reading, from their files in Dropbox, kept in <settings>/aleph_cloud_others.lua:
-- one entry per book and device { device, label, md5, uuid, gr, title,
-- authors, percent, pos_ts (when its place last moved), status, ts }. For
-- Home's Continue reading (a book read last on the other e-reader comes
-- first) and for the statistics sync (the other copy's MD5 is the same book).

local OTHERS_MAX = 2000
local others, others_version = nil, 0
local function othersPath() return require("datastorage"):getSettingsDir() .. "/aleph_cloud_others.lua" end
function Cloud.others()
    if not others then
        others = File.read(othersPath()) or {}
        -- 1.3.50: entries from before may carry a template's uuid.
        for _k, e in pairs(others) do
            if type(e) == "table" and e.v ~= 2 then e.uuid = nil end
        end
    end
    return others
end
function Cloud.othersVersion() Cloud.others(); return others_version end

local function othersKey(snap)
    local ids = Cloud.snapIdentity(snap)
    local keys = Cloud.bookKeys(ids)
    return tostring(snap.device) .. "|" .. (keys[1] or tostring(ids.md5))
end

-- The files just read: true when something changed.
function Cloud.rememberOthers(snaps)
    local list = Cloud.others()
    local changed = false
    for _i, snap in ipairs(snaps or {}) do
        if type(snap) == "table" and snap.device and snap.device ~= Cloud.deviceId() then
            local ids = Cloud.snapIdentity(snap)
            local pos = type(snap.pos) == "table" and snap.pos or {}
            local summary = type(snap.summary) == "table" and snap.summary or {}
            local k = othersKey(snap)
            local old = list[k]
            -- (1.3.58: also an entry that lacks the day the book was finished.)
            -- (1.4.23: and one that lacks the title, sent by 1.4.23 or newer.)
            if not old or (tonumber(snap.ts) or 0) > (tonumber(old.ts) or 0)
                    or (old.done == nil and type(summary.modified) == "string" and tonumber(snap.ts) == tonumber(old.ts))
                    or (old.title == nil and type(snap.title) == "string" and snap.title ~= "") then
                list[k] = { v = 2, device = snap.device, label = snap.label, md5 = ids.md5, uuid = ids.uuid, gr = ids.gr,
                    title = snap.title, authors = snap.authors, percent = tonumber(pos.percent),
                    pos_ts = math.max(tonumber(pos.ts) or 0, tonumber(snap.read_ts) or 0), status = summary.status, ts = tonumber(snap.ts),
                    done = type(summary.modified) == "string" and summary.modified or nil }
                changed = true
            end
        end
    end
    if not changed then return false end
    local all = {}
    for k, e in pairs(list) do all[#all + 1] = { k = k, t = tonumber(e.pos_ts) or tonumber(e.ts) or 0 } end
    if #all > OTHERS_MAX then
        table.sort(all, function(a, b) return a.t > b.t end)
        for i = OTHERS_MAX + 1, #all do list[all[i].k] = nil end
    end
    others_version = others_version + 1
    File.write(othersPath(), list)
    return true
end

-- A book's title and authors as one key, for books whose identity is not
-- read yet (1.3.46): lower case, letters and digits, the authors' words sorted.
local function normText(s)
    s = tostring(s or ""):lower():gsub("[%c%p%s]+", " ")
    return (s:gsub("^ +", ""):gsub(" +$", ""))
end
function Cloud.titleKey(title, authors)
    if type(authors) == "table" then authors = table.concat(authors, " ") end
    local t = normText(title)
    local words = {}
    for w in normText(authors):gmatch("%S+") do words[#words + 1] = w end
    table.sort(words)
    if #t < 2 then return nil end
    return t .. "|" .. table.concat(words, " ")
end
-- The title keys of the other devices' books (and of their titles alone,
-- for files from before 1.3.43, which have no authors).
function Cloud.othersTitles()
    local out = {}
    for _k, e in pairs(Cloud.others()) do
        if type(e) == "table" and e.title then
            local k = Cloud.titleKey(e.title, e.authors)
            if k then out[k] = true end
        end
    end
    return out
end

-- A book here that is the book of another device's file, found by title and
-- authors and checked by its OPF (Calibre's UUID, the Goodreads id); when
-- neither copy has those ids, the same title and authors are enough. Path or nil.
-- identity(path, md5) (Cloud.identity unless given) may answer nil, "not now":
-- then nil, "pending".
function Cloud.findByTitle(snap, titles, identity)
    identity = identity or Cloud.identity
    local tk = Cloud.titleKey(snap.title, snap.authors)
    local list = tk and titles[tk]
    if not list then return nil end
    local theirs = Cloud.snapIdentity(snap)
    for _i, b in ipairs(list) do
        local mine = identity(b.path, b.md5)
        if not mine then return nil, "pending" end
        if not mine.wrong then
        if Cloud.sameBook(mine, theirs) then return b.path end
        -- 1.3.51: same title and authors, and no id saying otherwise (a copy
        -- downloaded from Calibre-Web has no Calibre id; the other may).
        -- (1.3.55: only a different Goodreads id says otherwise; Calibre ids
        -- can differ for one book.)
        local differ = mine.gr and theirs.gr and mine.gr ~= theirs.gr
        if not differ then return b.path end
        end
    end
    return nil
end

-- The other devices' entry for a book here (the newest place), or nil.
-- book: the library's entry ({ md5, path, title, authors }).
local others_index
function Cloud.otherFor(book)
    if type(book) ~= "table" then return nil end
    if not others_index or others_index.v ~= others_version then
        local by = {}
        local function put(key, e)
            if key and (not by[key] or (tonumber(e.pos_ts) or 0) > (tonumber(by[key].pos_ts) or 0)) then by[key] = e end
        end
        for _k, e in pairs(Cloud.others()) do
            if type(e) == "table" then
                put(e.uuid and ("u:" .. e.uuid), e); put(e.gr and ("g:" .. e.gr), e); put(e.md5 and ("m:" .. e.md5), e)
                -- 1.3.46: by title and authors too, for a book here whose
                -- identity is not read yet (never opened, OPF not looked at).
                local tk = e.title and Cloud.titleKey(e.title, e.authors)
                put(tk and ("t:" .. tk), e)
            end
        end
        others_index = { v = others_version, by = by }
    end
    local by = others_index.by
    local c = type(book.path) == "string" and Cloud.trusted(idsCache()[book.path]) or nil
    local best
    local tk = (not (c and (c.uuid or c.gr))) and book.title and Cloud.titleKey(book.title, book.authors) or nil
    for _i, key in ipairs({ c and c.uuid and ("u:" .. c.uuid) or false, c and c.gr and ("g:" .. c.gr) or false,
            book.md5 and ("m:" .. book.md5) or false, tk and ("t:" .. tk) or false }) do
        local e = key and by[key]
        if e and (not best or (tonumber(e.pos_ts) or 0) > (tonumber(best.pos_ts) or 0)) then best = e end
    end
    return best
end

-- 1.3.945: every key a book here, or another device's entry, can be known by.
-- A book's entry in a list of keys already here is that book again.
function Cloud.knownKeys(b)
    local c = type(b.path) == "string" and Cloud.trusted(idsCache()[b.path]) or nil
    local keys = {}
    local uuid, gr = (c and c.uuid) or b.uuid, (c and c.gr) or b.gr
    if uuid then keys[#keys + 1] = "u:" .. uuid end
    if gr then keys[#keys + 1] = "g:" .. gr end
    if b.md5 then keys[#keys + 1] = "m:" .. b.md5 end
    local tk = b.title and Cloud.titleKey(b.title, b.authors)
    if tk then keys[#keys + 1] = "t:" .. tk end
    return keys
end

local function splitSpine(s)
    local out = {}
    for n in tostring(s):gmatch("[^,]+") do out[#out + 1] = n end
    return out
end

-- Whether an XPointer of the other copy points to the same text here.
function Cloud.placeOk(xp, mine, theirs)
    local a, b = mine.spine, theirs.spine
    if mine.md5 ~= nil and mine.md5 == theirs.md5 then return true end
    -- 1.3.926: only fingerprints with checksums ("size:crc") say two copies
    -- have the same text.
    if type(a) == "string" and a:find(":", 1, true) and type(b) == "string" and b:find(":", 1, true) then
        if a == b then return true end
        local n = tonumber(tostring(xp or ""):match("^/body/DocFragment%[(%d+)%]"))
        if not n then return false end
        local as, bs = splitSpine(a), splitSpine(b)
        return #as == #bs and as[n] ~= nil and as[n] ~= "-1" and as[n] == bs[n]
    end
    -- No fingerprint on one side (not an EPUB, a file from an older Aleph):
    -- the same file only.
    return false
end

-- 1.3.926: both ends of a highlight (only its start was checked).
function Cloud.keyOk(k, mine, theirs)
    k = tostring(k)
    local mark = k:match("^BOOKMARK|(.*)$")
    if mark then return Cloud.placeOk(mark, mine, theirs) end
    local a, b = k:match("^(.-)||(.*)$")
    return a ~= nil and Cloud.placeOk(a, mine, theirs) and Cloud.placeOk(b, mine, theirs)
end

-- 1.3.926: stamps are local times; the sender's clock offset is sent with them.
function Cloud.tzOffset(now)
    now = now or os.time()
    local utc = os.date("!*t", now)
    utc.isdst = os.date("*t", now).isdst
    return os.difftime(now, os.time(utc))
end
function Cloud.shiftStamp(t, delta)
    if delta == 0 then return t end
    local y, m, d, H, M, S = tostring(t):match("^(%d+)%-(%d+)%-(%d+) (%d+):(%d+):(%d+)")
    if not y then return t end
    return stamp(os.time{ year = y, month = m, day = d, hour = H, min = M, sec = S } + delta)
end

-- How much the sender's clock times differ from this e-reader's.
function Cloud.delta(snap)
    return tonumber(snap.tz) and (Cloud.tzOffset() - tonumber(snap.tz)) or 0
end
-- 1.3.944: another e-reader's highlight with its times in this one's clock
-- (they were compared so, but kept as sent, and a later deletion here or
-- there was then taken for an older one).
function Cloud.localTimes(a, delta)
    if delta == 0 then return a end
    local c = {}
    for k, v in pairs(a) do c[k] = v end
    for _i, f in ipairs({ "datetime", "datetime_updated" }) do
        if type(c[f]) == "string" then c[f] = Cloud.shiftStamp(c[f], delta) end
    end
    return c
end

-- 1.3.926: two versions of one note, both kept: the same result whichever
-- e-reader puts them together.
local NOTE_SEP = "\n— — —\n"
function Cloud.joinNotes(a, b)
    local parts = {}
    for _i, note in ipairs({ a or "", b or "" }) do
        local at = 1
        while true do
            local i, j = note:find(NOTE_SEP, at, true)
            local part = note:sub(at, (i or 0) - 1)
            if part ~= "" then parts[#parts + 1] = part end
            if not i then break end
            at = j + 1
        end
    end
    -- 1.3.944: only the same text twice is one: a text inside a longer one
    -- ("hero", "not a hero") is another version, and stays.
    local out, had = {}, {}
    for _i, p in ipairs(parts) do
        if not had[p] then had[p] = true; out[#out + 1] = p end
    end
    table.sort(out)
    return table.concat(out, NOTE_SEP)
end

-- 1.3.927: the last few texts this e-reader has had for a highlight's note,
-- each with the time it carried (in the book's own record).
local NOTE_HIST = 5
function Cloud.rememberNote(meta, k, a)
    local note = type(a) == "table" and a.note or nil
    if type(note) ~= "string" or note == "" then return end
    meta.note_hist = type(meta.note_hist) == "table" and meta.note_hist or {}
    local list = meta.note_hist[k] or {}
    meta.note_hist[k] = list
    local t = tostring(a.datetime_updated or a.datetime or "")
    for _i, h in ipairs(list) do
        if h.n == note then
            if t > h.t then h.t = t end
            return
        end
    end
    list[#list + 1] = { n = note, t = t }
    while #list > NOTE_HIST do table.remove(list, 1) end
end

-- The other e-reader's note is only an older text this e-reader had, not
-- written again since: not an edit of its own. Without this, a note edited on
-- one e-reader was joined with the copy the other still had.
function Cloud.staleNote(meta, k, ra, rt)
    local rn, own = ra.note or "", ra.datetime_updated or ra.datetime or ""
    if rn == "" then return false end
    for _i, h in ipairs(type(meta.note_hist) == "table" and meta.note_hist[k] or {}) do
        if h.n == rn and (rt <= h.t or own <= h.t) then return true end
    end
    return false
end

-- The notes of the book just opened, remembered before any of them is edited
-- (notes made before 1.3.927 have no history yet).
function Cloud.rememberNotes(ui)
    local ds = ui and ui.doc_settings
    local list = ui and ui.annotation and ui.annotation.annotations
    if not ds or type(list) ~= "table" then return end
    local meta = ds:readSetting("aleph_cloud")
    meta = type(meta) == "table" and meta or {}
    for _i, a in ipairs(list) do
        local k = Cloud.keyOf(a)
        if k and type(a.note) == "string" and a.note ~= "" then
            Cloud.rememberNote(meta, k, a)
            ds:saveSetting("aleph_cloud", meta)
        end
    end
end

-- The key an annotation is known by on every device: where it is in the book.
-- (Rolling documents: xpointers; a page bookmark has a page and no end.)
function Cloud.keyOf(a)
    if type(a) ~= "table" then return nil end
    if a.pos0 == nil and a.pos1 == nil then
        if (type(a.page) == "string" and a.page ~= "") or type(a.page) == "number" then
            return "BOOKMARK|" .. tostring(a.page)
        end
        return nil
    end
    if type(a.pos0) == "string" and type(a.pos1) == "string" and a.pos0 ~= "" and a.pos1 ~= "" then
        return a.pos0 .. "||" .. a.pos1
    end
    return nil
end

local function timeOf(a)
    return type(a) == "table" and (a.datetime_updated or a.datetime) or ""
end

-- "status|stars" of a book's summary: what a change of either shows in.
local function sigOf(summary)
    if type(summary) ~= "table" then return "" end
    -- (1.3.951: Rereading and Skimmed too)
    return tostring(summary.status or "") .. "|" .. tostring(summary.rating or 0)
        .. (summary.aleph_status and ("|" .. summary.aleph_status) or "")
end

-- 1.4.18: the day a finished book was finished (or, being read again, first
-- finished), "" otherwise. Not part of sigOf: a day changed by hand on the
-- Reading goal page is a change of its own (meta.done_day), so that it goes
-- to the other e-reader without every book's sync stamp changing at once.
local function doneDay(summary)
    if type(summary) ~= "table" then return "" end
    if summary.status == "complete" then return tostring(summary.modified or "") end
    return tostring(summary.aleph_finished or "")
end
Cloud._doneDay = doneDay

-- A "YYYY-MM-DD" day as a time (noon), or 0.
local function dayEpoch(day)
    local y, m, d = tostring(day or ""):match("^(%d+)-(%d+)-(%d+)")
    if not y then return 0 end
    return os.time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 }) or 0
end

local function isOpen(path)
    local ok, ReaderUI = pcall(require, "apps/reader/readerui")
    local ui = ok and ReaderUI.instance
    return ui and ui.document and ui.document.file == path and true or false
end

-- Books whose state still has to go up (a push put off or that failed).
local function markDirty(path, yes)
    local dirty = State.readSetting("aleph_cloud_dirty")
    if type(dirty) ~= "table" then dirty = {} end
    if (dirty[path] and true or false) == (yes and true or false) then return end
    dirty[path] = yes and true or nil
    State.saveSetting("aleph_cloud_dirty", dirty)
end

local function baseOf(server)
    local u = server.url or ""
    u = (u:gsub("/+$", ""))
    if u ~= "" and not u:match("^/") then u = "/" .. u end
    return u
end

-- Aleph's own Dropbox client (aleph_dropbox.lua). KOReader's is private to its
-- Cloud storage plugin in current builds and its calls changed between builds.
-- 1.4.84: or Aleph's WebDAV client, for a WebDAV server (Cloud.apiFor).
local function dropboxApi(server)
    return Cloud.apiFor(server)
end

-- In the background process: a Dropbox access token (they last four hours;
-- the saved one is a refresh token, as in KOReader's Cloud storage).
local function tokenFor(api, server)
    -- 1.4.84: WebDAV: the address, user name and password (no token).
    if Cloud.isWebDav(server) then
        if type(api.credentials) ~= "function" then return nil, "Aleph's WebDAV client did not load" end
        return api.credentials(server)
    end
    if type(server.address) == "string" and server.address ~= "" then
        local token, life = api.getAccessToken(server.password, server.address)
        return token, life
    end
    if type(server.password) == "string" and server.password ~= "" then return server.password end
    return nil, "no Dropbox token saved"
end

-- Aleph modification, 2026-11-23 (1.3.30): the last access token is kept
-- (they last four hours), so a look at Dropbox when a book opens does not
-- first ask for a new one: a round trip less before the jump offer. Kept for
-- the refresh token it came from; used until five minutes before it ends.
local function tokenOwner(server) return require("ffi/sha2").md5(tostring(server.password)) end
local function keptToken(server)
    if Cloud.isWebDav(server) then return nil end -- (1.4.84: nothing to keep)
    local t = gs():readSetting("aleph_cloud_access")
    if type(t) == "table" and type(t.token) == "string" and t.owner == tokenOwner(server)
            and (tonumber(t.until_ts) or 0) > os.time() + 300 then
        return t.token
    end
    return nil
end
local function keepToken(server, token, life)
    if type(token) ~= "string" or token == "" then return end
    gs():saveSetting("aleph_cloud_access", { token = token, owner = tokenOwner(server),
        until_ts = os.time() + math.min(tonumber(life) or 14400, 14400) })
end

-- ------------------------------------------------------------ what this device has

-- When KOReader's history last had this book open (a time), or nil.
function Cloud.historyTime(path)
    local ok, t = pcall(function()
        for _i, h in ipairs(require("readhistory").hist or {}) do
            if h.file == path then return tonumber(h.time) end
        end
    end)
    return ok and t or nil
end

-- A book's state as a table, or nil, reason. With `ui` for the book open now
-- its live annotations are used; otherwise its sidecar is read.
-- Also keeps the book's own record ("aleph_cloud" in its sidecar): which
-- annotations were there at the last look (to tell a deletion from one never
-- seen), the tombstones, and when the position last moved.
function Cloud.snapshot(path, ui)
    if not Cloud.rolling(path) then return nil, "not a rolling document" end
    local live = (ui and ui.document and ui.document.file == path and ui.doc_settings) or nil
    local ds = live or require("docsettings"):open(path)
    local md5 = ds:readSetting("partial_md5_checksum")
    -- 1.3.52: a book never opened here but with a state (marked finished or
    -- rated in the file browser or on Home, or given its status by the other
    -- device): its checksum worked out now, as KOReader does when it opens a
    -- book, so its state can go too ("88 of 453 sent", the rest skipped, 24 Nov).
    -- 1.4.32: the checksum in the book's notes is KOReader's of the file as
    -- it was when first opened; it is not worked out again when the file is
    -- replaced (Colorsoft, 8 Dec: seven books' notes held one checksum). It is
    -- checked against the file (Cloud.fileMD5: once for each version of the
    -- file) and put right. 1.4.34: a checksum that cannot be checked is not
    -- used: the book waits ("checksum not checked", a failure for
    -- Cloud.pushMany, so it stays pending and is tried again).
    local md5_written = false
    local stored = (type(md5) == "string" and md5 ~= "") and md5 or nil
    if stored or not live then
        local real, why = Cloud.fileMD5(path)
        if not real then
            if stored then
                logger.warn("Aleph: cloud: not sent for now, this book's checksum could not be checked against its file:", path, why or "")
                return nil, "checksum not checked"
            end
        elseif real ~= stored then
            if stored then
                logger.warn("Aleph: cloud: the checksum in this book's notes was not its file's, put right:", path, stored, "->", real)
            end
            md5 = real
            md5_written = true
            ds:saveSetting("partial_md5_checksum", md5)
        end
    end
    if type(md5) ~= "string" or md5 == "" then return nil, "no checksum yet" end
    local ident = Cloud.identity(path, md5)
    if ident.wrong then return nil, "wrong file", ident.inside end

    local meta = ds:readSetting("aleph_cloud")
    local meta_before = type(meta) == "table" and copy(meta) or nil
    if type(meta) ~= "table" then meta = {} end
    meta.last_keys = type(meta.last_keys) == "table" and meta.last_keys or {}
    meta.tombstones = type(meta.tombstones) == "table" and meta.tombstones or {}

    local list
    if live and ui.annotation and type(ui.annotation.annotations) == "table" then
        list = ui.annotation.annotations
    else
        list = ds:readSetting("annotations")
    end
    if type(list) ~= "table" then list = {} end

    local alive, keys = {}, {}
    for _i, a in ipairs(list) do
        local k = Cloud.keyOf(a)
        if k then alive[k] = copy(a); keys[k] = true end
    end
    local now = stamp()
    -- Seen at the last look, gone now: deleted here.
    for k in pairs(meta.last_keys) do
        if not keys[k] and not meta.tombstones[k] then meta.tombstones[k] = now end
    end
    -- Made again after being deleted: no tombstone any more.
    for k in pairs(keys) do
        local t = meta.tombstones[k]
        if t and t <= timeOf(alive[k]) then meta.tombstones[k] = nil end
    end
    local cutoff = stamp(os.time() - TOMBSTONE_DAYS * 86400)
    for k, t in pairs(meta.tombstones) do
        if t < cutoff then meta.tombstones[k] = nil end
    end
    meta.last_keys = keys
    for k, a in pairs(alive) do Cloud.rememberNote(meta, k, a) end
    for k in pairs(meta.note_hist or {}) do
        if not alive[k] then meta.note_hist[k] = nil end
    end

    local percent, xpointer
    if live and ui.rolling then
        try(function() percent = ui.rolling:getLastPercent() end)
        try(function() xpointer = ui.rolling:getLastProgress() end)
    end
    percent = tonumber(percent) or tonumber(ds:readSetting("percent_finished"))
        or tonumber(ds:readSetting("last_percent")) or 0
    if type(xpointer) ~= "string" or xpointer == "" then xpointer = ds:readSetting("last_xpointer") end
    local moved = math.abs(percent - (tonumber(meta.pos_percent) or -1)) > 0.0005 or xpointer ~= meta.pos_xpointer
    if moved then
        if live or meta.pos_ts ~= nil then
            meta.pos_ts, meta.pos_percent, meta.pos_xpointer = os.time(), percent, xpointer
        else
            -- 1.3.58: the first look at a book that is not open (Send every
            -- book's state now, a sync of the books here): the place was not
            -- moved NOW, so it is not stamped now. Its time is when KOReader's
            -- history last had it open, or none. (Every book looked at that way
            -- on 24 Nov was "read now" on the other e-reader: The Shining, 0%,
            -- at the top of Continue reading.)
            meta.pos_ts, meta.pos_percent, meta.pos_xpointer = Cloud.historyTime(path), percent, xpointer
        end
    end
    -- A place stamped by that mistake (1.3.52 to 1.3.57) is looked at again
    -- once: a book that is not open takes its time from the history.
    if not live and meta.pos_fixed ~= 1 then
        meta.pos_fixed = 1
        local h = Cloud.historyTime(path)
        if meta.pos_ts ~= nil and (h == nil or meta.pos_ts > h) then meta.pos_ts = h end
    end
    -- 1.3.51: when the book was last open here (the book open now: now),
    -- for Continue reading on the other device; the place alone did not say
    -- it (East of Eden opened on the Paperwhite at 14:03 and read where the
    -- Colorsoft had left it: its place's time stayed the Colorsoft's).
    if live then meta.read_ts = os.time() end

    local summary = ds:readSetting("summary")
    local props = ds:readSetting("doc_props")
    -- 1.4.23: a book never opened in KOReader has no doc_props (marked
    -- finished from Aleph's library, from Goodreads, from Calibre): its title
    -- and authors from Aleph's library, else the file's name. The other
    -- e-reader showed such a book as "?" on its Reading goal page.
    if not (type(props) == "table" and type(props.title) == "string" and props.title ~= "") then
        local title, authors
        try(function()
            local lib = require("aleph_local").shared()
            for _i, b in ipairs(lib and lib.books or {}) do
                if b.path == path then
                    title = b.title
                    if type(b.authors) == "table" and #b.authors > 0 then authors = table.concat(b.authors, "\n") end
                    break
                end
            end
        end)
        title = title or (tostring(path or ""):match("([^/]+)$") or ""):gsub("%.[^.]+$", "")
        if title ~= "" then
            local merged = {}
            for k, v in pairs(type(props) == "table" and props or {}) do merged[k] = v end
            merged.title = title
            if authors and not (type(merged.authors) == "string" and merged.authors ~= "") then merged.authors = authors end
            props = merged
        end
    end
    -- When status or stars last changed: seen as a change from the last look
    -- (the first look takes the day KOReader wrote, or nothing).
    local sig = sigOf(summary)
    if meta.summary_sig == nil then
        meta.summary_ts = dayEpoch(type(summary) == "table" and summary.modified)
    elseif sig ~= meta.summary_sig then
        meta.summary_ts = os.time()
    -- 1.4.18: only the finished day changed (the Reading goal page).
    elseif meta.done_day ~= nil and doneDay(summary) ~= meta.done_day then
        meta.summary_ts = os.time()
    end
    meta.summary_sig = sig
    meta.done_day = doneDay(summary)
    -- 1.3.61: the sidecar is written only when the stamps changed. It was
    -- written at every look, so every sync made KOReader's sidecar newer for
    -- every book and Home's library scan read all of them again (about 360
    -- books, 20 s of a busy screen, crash.log 24 Nov 19:54).
    local meta_changed = meta_before == nil or not sameValue(meta_before, meta)
    if meta_changed then ds:saveSetting("aleph_cloud", meta) end
    if not live and (meta_changed or md5_written) then ds:flush() end

    return {
        v = 1, tz = Cloud.tzOffset(), md5 = md5, device = Cloud.deviceId(), label = deviceLabel(), ts = os.time(),
        ids = { uuid = ident.uuid, gr = ident.gr, md5 = md5 }, idv = 2, spine = ident.spine,
        title = type(props) == "table" and props.title or nil,
        authors = type(props) == "table" and type(props.authors) == "string" and props.authors or nil,
        pos = { percent = percent, xpointer = xpointer, ts = meta.pos_ts },
        read_ts = meta.read_ts,
        summary = type(summary) == "table" and copy(summary) or nil,
        summary_ts = meta.summary_ts,
        annotations = alive,
        tombstones = copy(meta.tombstones),
    }
end

-- ------------------------------------------------------------ upload

-- Uploads go one at a time (a queue), each from a folder of its own, and a
-- book's "still to send" mark is cleared only by the upload of its newest
-- state: a book that moved on while an earlier upload ran stays marked.
local gens = {}          -- path -> number of the newest state taken
-- 1.3.74: what each book last sent successfully (this session): a state
-- that is the same again (without its time stamps) is not sent. Sleeping with
-- a book open, a Sync while reading and closing a book that was not moved
-- each uploaded the same state and started a background process for it.
local last_sent = {}     -- path -> { sig = , at = }
Cloud.SAME_FOR = 30 * 60 -- the time stamps (read_ts) are kept fresh at least this often
local function signature(snap)
    local c = {}
    for k, v in pairs(snap) do c[k] = v end
    c.ts, c.read_ts, c.tz = nil, nil, nil
    local ok, text = pcall(require("json").encode, c)
    if not ok or type(text) ~= "string" then return nil end
    local sok, sha2 = pcall(require, "ffi/sha2")
    return (sok and type(sha2) == "table" and sha2.md5) and sha2.md5(text) or text
end
local push_queue = {}
local push_active = false
local push_serial = 0
local pull_serial = 0

local function drainPushes()
    if push_active then return end
    local job = table.remove(push_queue, 1)
    if not job then return end
    -- 1.3.926: a batch tried again leaves out the books sent anew since (the
    -- old state went up over the newer one).
    if job.retried then
        for i = #job.files, 1, -1 do
            local name = job.files[i]:match("([^/]+)$")
            if gens[job.names[name]] ~= job.gens[name] then
                os.remove(job.files[i])
                table.remove(job.files, i)
            end
        end
    end
    push_active = true
    local function over(ok, sent)
        push_active = false
        for _i, file in ipairs(job.files) do os.remove(file) end
        os.remove(job.result)
        os.remove(job.dir)
        if job.on_done then pcall(job.on_done, ok, sent) end
        require("ui/uimanager"):nextTick(drainPushes)
    end
    if #job.files == 0 then over(job.failed == 0, 0); return end
    local pid = Job.start(function()
        local out = { ok = false, done = {}, codes = {} }
        local ok2, err = pcall(function()
            local api = dropboxApi(job.server)
            if not api then out.error = "Aleph's sync client did not load"; return end
            local token, why = tokenFor(api, job.server)
            if not token then out.error = "no token: " .. tostring(why); return end
            out.token, out.token_life = token, why
            local base = baseOf(job.server)
            if job.make_folder then
                local made, merr = api.createFolder(base .. "/" .. FOLDER, token) -- already there: fine
                if not made then out.error = tostring(merr); return end
            end
            local all = true
            for _i, file in ipairs(job.files) do
                local name = file:match("([^/]+)$")
                local code, err = api.uploadFile(base .. "/" .. FOLDER, token, file)
                -- 1.3.50: Dropbox's "too many writes" (429, Send every book's
                -- state now, 24 Nov 15:47): a pause and again, three times.
                local tries = 0
                while (code == 429 or code == 503) and tries < 3 do
                    tries = tries + 1
                    os.execute("sleep " .. (2 * tries))
                    code, err = api.uploadFile(base .. "/" .. FOLDER, token, file)
                end
                out.codes[name] = code or tostring(err)
                if code == 200 then out.done[name] = true else all = false end
            end
            out.ok = all
            if not all then out.error = "some books were not sent" end
        end)
        if not ok2 then out.error = tostring(err) end
        File.write(job.result, out)
    end, { optional = true, name = "cloud push", nogc = true })
    if not pid then over(false, 0); return end
    Job.watch(pid, { every = 2, timeout = 60 + 4 * #job.files, on_done = function(late)
        local r = File.read(job.result)
        if r and r.token then keepToken(job.server, r.token, r.token_life) end
        local sent = 0
        for name, path in pairs(job.names) do
            if r and type(r.done) == "table" and r.done[name] then
                sent = sent + 1
                if gens[path] == job.gens[name] then markDirty(path, false) end
                if job.sigs and job.sigs[name] then last_sent[path] = { sig = job.sigs[name], at = os.time() } end
            elseif r and r.codes and r.codes[name] then
                logger.warn("Aleph: cloud push of", name, "failed:", tostring(r.codes[name]))
            end
        end
        if sent > 0 then gs():saveSetting("aleph_cloud_folder_made", true) end
        if not (r and r.ok) then
            logger.warn("Aleph: cloud push failed:", late and "took too long" or (r and r.error) or ("no answer (" .. silentNote(pid) .. ")"))
            -- 1.3.69: nothing went up and the job died or the network was not
            -- there yet: the same batch once more in 20 s.
            if sent == 0 and not job.retried and worthRetry(r, late) then
                job.retried = true
                os.remove(job.result)
                push_active = false
                logger.info("Aleph: cloud push will be tried once more in", RETRY_AFTER, "s")
                require("ui/uimanager"):scheduleIn(RETRY_AFTER, function()
                    table.insert(push_queue, 1, job)
                    drainPushes()
                end)
                require("ui/uimanager"):nextTick(drainPushes)
                return
            end
        end
        try(function() require("aleph_sync_status").record("send", (r and r.ok and job.failed == 0),
            late and "took too long" or (r and r.error)) end) -- 1.3.951
        -- ok only if every book that was asked for was sent: none left out
        -- for a failed snapshot, none refused by Dropbox.
        over((r and r.ok and job.failed == 0) and true or false, sent)
    end })
end

-- 1.3.926: two copies of one book here share one file in Dropbox: only the one
-- read last sends it (they overwrote each other). Pure but for the sync records.
function Cloud.claim(name, path, snap)
    local owners = State.readSetting("aleph_cloud_owner")
    if type(owners) ~= "table" then owners = {} end
    local at = math.max(tonumber(snap.read_ts) or 0, tonumber(snap.pos and snap.pos.ts) or 0)
    local o = owners[name]
    -- 1.4.25: and which copy (for crash.log).
    if o and o.path ~= path and Cloud.fileStamp(o.path) and at <= (tonumber(o.at) or 0) then return false, o.path end
    owners[name] = { path = path, at = at }
    State.saveSetting("aleph_cloud_owner", owners)
    return true
end

-- Sends the state of these books (a list of paths). The states are taken now;
-- the upload runs in a background process when the ones before it are done.
-- on_done(ok, n) when it ends. Returns false, reason when nothing was queued:
-- "nothing" (these books have no state to send yet), "snapshot_failed" (their
-- state could not be taken: a failure) or "unavailable" (sync is off, or no
-- background process now, e.g. low memory: a failure). on_done's ok is true
-- only when every requested book with a state was snapshotted AND sent. A book
-- that could not be sent stays on the list of pending ones.
function Cloud.pushMany(ui, paths, on_done, force)
    if Cloud.booksPaused() then return false, "paused" end -- 1.4.6
    local server = Cloud.server()
    if #paths == 0 then return false, "nothing" end
    if not (server and Cloud.enabled()) or not Job.available() then return false, "unavailable" end
    local JSON = require("json")
    push_serial = push_serial + 1
    local dir = tmpdir("out/" .. os.time() .. "-" .. push_serial)
    local job = { files = {}, names = {}, gens = {}, dir = dir, server = server, on_done = on_done,
        result = dir .. "/result.lua", make_folder = gs():readSetting("aleph_cloud_folder_made") ~= true }
    -- A book with no state to send yet (not a rolling document, no checksum:
    -- snapshot returns nil, reason) is skipped. A state that could not be
    -- taken, encoded or written is a failure: the batch is then never "ok".
    job.failed = 0
    job.sigs = {}
    local unchanged = 0
    for _i, path in ipairs(paths) do
        local ok_s, snap, why_not, inside = pcall(Cloud.snapshot, path, ui)
        if ok_s and why_not == "wrong file" then
            markDirty(path, false)
            -- 1.4.25: and the book it holds.
            logger.warn("Aleph: cloud: not synced, the file holds another book than its name says:", path,
                inside and ("- it holds: " .. inside) or "")
        end
        local sig = ok_s and type(snap) == "table" and not force and signature(snap) or nil
        local prev = last_sent[path]
        if sig and prev and prev.sig == sig and os.time() - prev.at < Cloud.SAME_FOR then
            -- Dropbox already has this state: nothing to send, nothing waiting.
            unchanged = unchanged + 1
            markDirty(path, false)
        elseif ok_s and type(snap) == "table" then
            local written = false
            local ok_j, text = pcall(JSON.encode, snap)
            if ok_j and type(text) == "string" then
                local name = Cloud.fileName(snap)
                local other_copy, other_key
                if name then
                    local claimed, other = Cloud.claim(name, path, snap)
                    if not claimed then
                        written = true -- left out on purpose, not a failure
                        markDirty(path, false)
                        name, other_copy = nil, other
                        other_key = Cloud.fileName(snap)
                    end
                end
                local f = name and io.open(dir .. "/" .. name, "w")
                if f then
                    local w = f:write(text)
                    local c = f:close()
                    if w and c then
                        written = true
                        gens[path] = (gens[path] or 0) + 1
                        if not job.names[name] then job.files[#job.files + 1] = dir .. "/" .. name end
                        job.names[name] = path
                        job.gens[name] = gens[path]
                        job.sigs[name] = signature(snap)
                        markDirty(path, true)
                    end
                elseif not name and written then
                    -- 1.4.25: the other copy named. It is the same book for sync
                    -- (the same Calibre or Goodreads id inside), whatever its
                    -- name, title or format; Find duplicate books goes by title.
                    logger.warn("Aleph: cloud: not sent, another copy of this book here was read later:", path,
                        other_copy and ("- the copy read later (same sync key " .. tostring(other_key) .. "): " .. other_copy) or "")
                end
            end
            if not written then
                job.failed = job.failed + 1
                logger.warn("Aleph: cloud state of", path, "could not be written")
            end
        elseif not ok_s then
            job.failed = job.failed + 1
            logger.warn("Aleph: cloud state of", path, "not taken:", snap)
        elseif why_not == "checksum not checked" then
            -- 1.4.33: left on the pending list, the batch is not "ok".
            job.failed = job.failed + 1
        end
    end
    if unchanged > 0 then
        logger.info("Aleph: cloud push:", unchanged, "book(s) unchanged since the last send, not sent again")
    end
    if #job.files == 0 then
        os.remove(dir)
        return false, job.failed > 0 and "snapshot_failed" or "nothing"
    end
    push_queue[#push_queue + 1] = job
    drainPushes()
    return true
end

-- ------------------------------------------------------------ what another device sent

-- Puts another device's state of a book into this one's sidecar. The book
-- must be closed. Returns true when something changed, false, why otherwise.
-- opts (1.3.42): closed = the caller has just closed the book (the reader's
-- reload); position = "keep" (left as it is here), "exact" (the other copy's
-- place, same text) or "approx" (its percentage); nil: the usual rules.
function Cloud.apply(path, snap, opts)
    opts = opts or {}
    if not opts.closed and isOpen(path) then return false, "open" end
    if type(snap) ~= "table" or snap.v ~= 1 then return false, "unknown file" end
    local ds = require("docsettings"):open(path)
    -- 1.3.960: what this merge may change in the loaded settings, put back
    -- when it is refused or the save fails (nothing half-merged stays in memory).
    local before = {}
    for _i, key in ipairs({ "annotations", "annotations_externally_modified", "last_xpointer",
            "percent_finished", "last_percent", "summary", "aleph_cloud" }) do
        local v = ds:readSetting(key)
        before[#before + 1] = { key, type(v) == "table" and key ~= "annotations" and copy(v) or v }
    end
    local function rollBack()
        for _i, e in ipairs(before) do
            if e[2] == nil then ds:delSetting(e[1]) else ds:saveSetting(e[1], e[2]) end
        end
    end
    -- 1.4.37: the book's identity from its file's
    -- own checksum, never from one in its notes that was not checked (it may
    -- be stale and another book's). Cannot be checked: looked at again later.
    local stored = ds:readSetting("partial_md5_checksum")
    local real = Cloud.fileMD5(path)
    if not real then
        logger.warn("Aleph: cloud: not taken in for now, this book's checksum could not be checked against its file:", path)
        return false, "checksum not checked"
    end
    local md5_fixed = false
    if real ~= stored then
        logger.warn("Aleph: cloud: the checksum in this book's notes was not its file's, put right:", path, tostring(stored), "->", real)
        ds:saveSetting("partial_md5_checksum", real)
        before[#before + 1] = { "partial_md5_checksum", real } -- (kept if the merge is refused: it is the file's own)
        md5_fixed = true
    end
    -- 1.4.41 (crash.log 8 Dec: 15 books put right at 11:40 while their
    -- updates came in, and again at 11:52 when they were sent): a checksum
    -- put right is saved at once, also when nothing else is taken in (the
    -- update is for another book, brings nothing new, or is refused), with
    -- the same safety copy of the book's notes first.
    local function keepFix()
        if not md5_fixed then return end
        md5_fixed = false
        local ok_b, made = pcall(function() return require("aleph_safety").backupSidecar(path) end)
        if not ok_b or made == false then
            logger.warn("Aleph: cloud: no safety copy of the book's data, its checksum is put right later:", path)
            return
        end
        local ok_f, flushed = pcall(function() return ds:flush() end)
        if not ok_f or not flushed then
            logger.warn("Aleph: cloud: the book's corrected checksum could not be saved:", path)
        end
    end
    local mine, _not_checked, ids_changed, read_why = Cloud.identity(path, real, { strict = true })
    -- 1.4.46: a kept identity from before 1.4.44 is read again before an
    -- update goes in; not readable now, or reading differently: the update
    -- waits and is looked at again (matched anew by what the file holds).
    if not mine then
        keepFix()
        logger.warn("Aleph: cloud: not taken in for now, this book's details could not be read again:", path,
            "(" .. tostring(read_why or "no reason given") .. ")")
        return false, "identity not checked"
    end
    if ids_changed then
        keepFix()
        logger.warn("Aleph: cloud: not taken in, this book's ids changed since they were read; looked at again:", path)
        return false, "identity changed"
    end
    local theirs = Cloud.snapIdentity(snap)
    if mine.wrong then keepFix(); return false, "wrong file" end
    if not Cloud.sameBook(mine, theirs) then keepFix(); return false, "another book" end
    -- Places (highlights, bookmarks, the position) only where the text of the
    -- two copies is the same; status and stars in any case.
    local function placeHere(k) return Cloud.keyOk(k, mine, theirs) end
    local delta = Cloud.delta(snap)
    local function theirTime(t) return Cloud.shiftStamp(t, delta) end

    local meta = ds:readSetting("aleph_cloud")
    local meta_before = type(meta) == "table" and copy(meta) or nil
    if type(meta) ~= "table" then meta = {} end
    meta.last_keys = type(meta.last_keys) == "table" and meta.last_keys or {}
    meta.tombstones = type(meta.tombstones) == "table" and meta.tombstones or {}

    local list = ds:readSetting("annotations")
    if type(list) ~= "table" then list = {} end
    local had_data = #list > 0 or ds:readSetting("percent_finished") ~= nil
    meta.notes = type(meta.notes) == "table" and meta.notes or {} -- the note both e-readers last had
    local by_key, others = {}, {}
    for _i, a in ipairs(list) do
        local k = Cloud.keyOf(a)
        if k then by_key[k] = a else others[#others + 1] = a end
    end

    local changed = false
    -- First, what was deleted HERE since this device last looked: it gets its
    -- tombstone now, so that the other device's older copy cannot bring it back.
    local made_tombstone = false
    local now = stamp()
    for k in pairs(meta.last_keys) do
        if not by_key[k] and not meta.tombstones[k] then meta.tombstones[k] = now; made_tombstone = true end
    end
    -- Deleted on the other device.
    for k, t in pairs(type(snap.tombstones) == "table" and snap.tombstones or {}) do
        if type(t) == "string" and placeHere(k) then
            t = theirTime(t)
            if not meta.tombstones[k] or meta.tombstones[k] < t then meta.tombstones[k] = t end
            if by_key[k] and timeOf(by_key[k]) <= t then
                by_key[k] = nil; meta.last_keys[k] = nil; changed = true
            end
        end
    end
    -- Added or edited on the other device.
    for k, sent in pairs(type(snap.annotations) == "table" and snap.annotations or {}) do
        if type(sent) == "table" and Cloud.keyOf(sent) == k and placeHere(k) then
            local ra = Cloud.localTimes(sent, delta)
            local t = meta.tombstones[k]
            local mine_a, rt = by_key[k], timeOf(ra)
            if t and t >= rt then
                -- deleted since: stays deleted
            elseif not mine_a then
                by_key[k] = copy(ra); meta.last_keys[k] = true; changed = true
                if ra.note then meta.notes[k] = ra.note end
            else
                local mn, rn, base = mine_a.note or "", ra.note or "", meta.notes[k]
                local newer = rt > timeOf(mine_a)
                Cloud.rememberNote(meta, k, mine_a)
                local stale = mn ~= rn and Cloud.staleNote(meta, k, sent, rt)
                local conflict = false
                if mn ~= rn and rt ~= "" and not stale then -- (an undated one never changes a dated one)
                    if base == nil then conflict = mn ~= "" and rn ~= ""
                    else conflict = mn ~= base and rn ~= base end
                end
                if conflict then
                    -- 1.3.926: both edited: both texts kept.
                    local joined = Cloud.joinNotes(mn, rn)
                    if joined ~= mn or newer then
                        local one = copy(newer and ra or mine_a)
                        one.note = joined
                        if joined ~= mn then one.datetime_updated = now end
                        by_key[k] = one; meta.last_keys[k] = true; changed = true
                    end
                elseif newer and not stale then
                    local one = copy(ra)
                    -- (their note is the old one: the note written here stays)
                    if mn ~= rn and base ~= nil and rn == base then one.note = mine_a.note end
                    by_key[k] = one; meta.last_keys[k] = true; changed = true
                    if mn ~= rn and rn ~= base then meta.notes[k] = rn end
                end
                if mn == rn and (mn ~= "" or base ~= nil) then meta.notes[k] = mn end
            end
        end
    end
    if changed then
        local keys = {}
        for k in pairs(by_key) do keys[#keys + 1] = k end
        table.sort(keys)
        local out = {}
        for _i, a in ipairs(others) do out[#out + 1] = a end
        for _i, k in ipairs(keys) do out[#out + 1] = by_key[k] end
        ds:saveSetting("annotations", out)
        -- KOReader sorts them again and finds their pages when it opens the book.
        ds:saveSetting("annotations_externally_modified", true)
    end
    -- (meta.last_keys follows what came from the other device above, so that
    -- a remote deletion is not taken for one made here; a deletion made here
    -- and not yet looked at stays one.)

    -- Position: the newest wins, unless this device moved on since it last looked.
    local pos = snap.pos
    if opts.position == "exact" or opts.position == "approx" then
        if type(pos) == "table" and tonumber(pos.percent) then
            if opts.position == "exact" and type(pos.xpointer) == "string" and pos.xpointer ~= "" then
                ds:saveSetting("last_xpointer", pos.xpointer)
            else
                -- KOReader goes to last_percent when there is no xpointer.
                ds:delSetting("last_xpointer")
            end
            ds:saveSetting("percent_finished", pos.percent)
            ds:saveSetting("last_percent", pos.percent)
            meta.pos_ts, meta.pos_percent = tonumber(pos.ts) or os.time(), pos.percent
            meta.pos_xpointer = opts.position == "exact" and pos.xpointer or nil
            changed = true
        end
    elseif opts.position ~= "keep" and type(pos) == "table" and tonumber(pos.percent) and type(pos.xpointer) == "string" and pos.xpointer ~= ""
            and Cloud.placeOk(pos.xpointer, mine, theirs) then
        local here = tonumber(ds:readSetting("percent_finished")) or tonumber(ds:readSetting("last_percent")) or 0
        local adopt
        if meta.pos_ts == nil then
            adopt = pos.percent > here + POSITION_EPSILON
        else
            local moved = math.abs(here - (tonumber(meta.pos_percent) or here)) > 0.0005
            adopt = not moved and (tonumber(pos.ts) or 0) > meta.pos_ts
                and math.abs(pos.percent - here) > POSITION_EPSILON
        end
        if adopt then
            ds:saveSetting("last_xpointer", pos.xpointer)
            ds:saveSetting("percent_finished", pos.percent)
            ds:saveSetting("last_percent", pos.percent)
            meta.pos_ts, meta.pos_percent, meta.pos_xpointer = tonumber(pos.ts) or os.time(), pos.percent, pos.xpointer
            changed = true
        end
    end

    -- Status and stars: the later change wins (a change made here since the
    -- last look counts as now).
    local rs = snap.summary
    if type(rs) == "table" then
        local mine_summary = ds:readSetting("summary")
        local local_ts
        if meta.summary_sig == nil then
            local_ts = dayEpoch(type(mine_summary) == "table" and mine_summary.modified)
        elseif sigOf(mine_summary) ~= meta.summary_sig
                or (meta.done_day ~= nil and doneDay(mine_summary) ~= meta.done_day) then
            local_ts = os.time()
        else
            local_ts = tonumber(meta.summary_ts) or 0
        end
        local remote_ts = tonumber(snap.summary_ts) or dayEpoch(rs.modified)
        -- 1.4.18: a finished day changed on the other e-reader is taken too
        -- (the same status, another day), when that change is the later one.
        local other_day = rs.status == "complete" and type(mine_summary) == "table" and mine_summary.status == "complete"
            and doneDay(rs) ~= "" and doneDay(rs) ~= doneDay(mine_summary)
        if remote_ts > local_ts and (sigOf(rs) ~= sigOf(mine_summary) or other_day) then
            ds:saveSetting("summary", copy(rs))
            meta.summary_sig, meta.summary_ts, meta.done_day = sigOf(rs), remote_ts, doneDay(rs)
            changed = true
        end
    end

    -- 1.3.81: a copy of the book's sidecar goes aside before this merge
    -- rewrites it (aleph_safety.lua): a bad file from the other e-reader can
    -- then be undone.
    -- 1.3.926: and without that copy, nothing is rewritten.
    if changed then
        local ok_b, made = pcall(function() return require("aleph_safety").backupSidecar(path) end)
        if not ok_b or made == false or (made == nil and had_data) then
            logger.warn("Aleph: cloud: no safety copy of the book's data, nothing changed:", path)
            pcall(rollBack)
            return false, "no backup"
        end
    end
    -- 1.3.61: written only when something changed (see Cloud.snapshot).
    if changed or meta_before == nil or not sameValue(meta_before, meta) then
        md5_fixed = false -- (saved with the rest)
        ds:saveSetting("aleph_cloud", meta)
        -- 1.3.944: KOReader answers nothing when it could not write: not
        -- taken, so it is looked at again.
        local ok_f, flushed = pcall(function() return ds:flush() end)
        if not ok_f or not flushed then
            logger.warn("Aleph: cloud: the book's data could not be saved:", path)
            pcall(rollBack)
            return false, "save failed"
        end
    end
    keepFix() -- 1.4.41: nothing else to save: the corrected checksum alone
    -- Merged or newly tombstoned: the other device should hear of the result.
    if changed or made_tombstone then markDirty(path, true) end
    return changed
end

-- What another device's file would change in this book's highlights, notes
-- and page bookmarks (1.3.42): `n` added, edited or deleted there and
-- placeable here; `stuck` its highlights in a part of the book whose text
-- differs between the two copies (they stay on that device).
function Cloud.incoming(list, meta, snap, mine, theirs)
    local by_key = {}
    for _i, a in ipairs(type(list) == "table" and list or {}) do
        local k = Cloud.keyOf(a)
        if k then by_key[k] = a end
    end
    local tombs = type(meta) == "table" and type(meta.tombstones) == "table" and meta.tombstones or {}
    local n, stuck = 0, 0
    local delta = Cloud.delta(snap)
    for k, ra in pairs(type(snap.annotations) == "table" and snap.annotations or {}) do
        if type(ra) == "table" and Cloud.keyOf(ra) == k then
            if not Cloud.keyOk(k, mine, theirs) then
                if not by_key[k] then stuck = stuck + 1 end
            else
                local t, rt = tombs[k], Cloud.shiftStamp(timeOf(ra), delta)
                if not (t and t >= rt) and (not by_key[k] or rt > timeOf(by_key[k])) then
                    n = n + 1
                end
            end
        end
    end
    -- 1.3.47: deletions counted apart (they were called "not here yet").
    local removed = 0
    for k, t in pairs(type(snap.tombstones) == "table" and snap.tombstones or {}) do
        if type(t) == "string" and by_key[k] and timeOf(by_key[k]) <= Cloud.shiftStamp(t, delta) and Cloud.keyOk(k, mine, theirs) then
            removed = removed + 1
        end
    end
    return n, stuck, removed
end

-- ------------------------------------------------------------ download

-- The default handler: into the sidecar of a closed book. A book that is
-- open is left for later (not marked as dealt with).
function Cloud.applyHandler(path, snap)
    local _changed, why = Cloud.apply(path, snap)
    if why == "open" or why == "no backup" or why == "save failed" or why == "checksum not checked"
            or why == "identity not checked" or why == "identity changed" then return false, why end -- looked at again
    return true
end


-- Looks at what the other devices have put in Dropbox for these books
-- ({ path, md5 } each) and hands each file that is new to `handler(path,
-- snap)` (default: Cloud.apply). The handler returns true for a file that is
-- dealt with (not looked at again until it changes). on_done(ok, n): n files
-- handled.
function Cloud.pull(books, on_done, handler, opts)
    if Cloud.booksPaused() then return false end -- 1.4.6
    opts = opts or {}
    local server = Cloud.server()
    if not (server and Cloud.enabled()) then
        if on_done then pcall(on_done, false, 0) end
        return false
    end
    handler = handler or Cloud.applyHandler
    -- key -> { paths } for the books whose identity is kept; the others'
    -- OPFs are read in the background process (at most a few hundred a time;
    -- the rest match by MD5 until a later pull).
    local by_key, todo = {}, {}
    local function add(key, path)
        by_key[key] = by_key[key] or {}
        table.insert(by_key[key], path)
    end
    -- 1.4.29: the books matched by their ids only once every
    -- identity of this pull is known (kept and newly read), so that an id two
    -- of them carry is seen before either is put in the index.
    local queued = {}
    local function addBook(path, ident)
        if ident.wrong then return end -- 1.3.924
        queued[#queued + 1] = { path = path, ident = ident }
    end
    local pull_idents -- (the background process's out.idents)
    local pull_shared, pull_shared_n
    local function sharedForPull()
        local n = 0
        for _k in pairs(pull_idents or {}) do n = n + 1 end
        if not pull_shared or pull_shared_n ~= n then
            local ok, s = pcall(Cloud.sharedIds, idsCache(), pull_idents)
            pull_shared, pull_shared_n = ok and s or {}, n
        end
        return pull_shared
    end
    -- 1.4.31: when not every book's identity is known (more than a
    -- pull reads, memory short, a read failed), an id may look unique only
    -- because the other book carrying it is not read yet: the books are then
    -- matched by their exact file (MD5) only, until a pull has read them all.
    local function indexQueued(complete)
        local s = sharedForPull()
        for _i, q in ipairs(queued) do
            if complete then
                for _j, k in ipairs(matchKeys(Cloud.trusted(q.ident, s))) do add(k, q.path) end
            elseif type(q.ident.md5) == "string" and q.ident.md5 ~= "" then
                add(q.ident.md5, q.path)
            end
        end
        queued = {}
    end
    local pull_complete = true
    -- 1.3.46: the books the other devices read lately are looked at first
    -- (their OPF read in this pull), not after the first few hundred: a book
    -- never opened here (no MD5 yet) is found only by its OPF.
    if opts.others then
        local wanted = Cloud.othersTitles()
        if next(wanted) then
            local first, rest = {}, {}
            for _i, b in ipairs(books) do
                if wanted[Cloud.titleKey(b.title, b.authors)] then first[#first + 1] = b else rest[#rest + 1] = b end
            end
            for _i, b in ipairs(rest) do first[#first + 1] = b end
            books = first
        end
    end
    local again_later = {} -- 1.3.947: read before without success: after the others
    -- 1.4.32: a checksum that several books' notes hold is not their files'
    -- (Colorsoft, 8 Dec: seven books, one checksum). 1.4.37:
    -- no checksum from a book's notes is used to match it until it
    -- has been checked against the file (Cloud.checkedMD5: kept for each
    -- version of the file). The ones not checked yet are checked in the
    -- background process below (at most MD5_CHECKS_PER_PULL a pull); until
    -- then such a book is matched by its ids only. A stale checksum is
    -- replaced by the file's own.
    local verified_md5, to_check, md5_only = {}, {}, {}
    -- 1.4.45: kept identities from before 1.4.44
    -- (no strict stamp, c.cstamp) are read again little by little, in the
    -- room a pull has left under MAX_IDENTITIES_PER_PULL; meanwhile they are
    -- used as before (judged by size and date: leaving them out of the shared
    -- id census would hide real collisions, and out of matching would stop
    -- sync by id for most books until all are read again).
    local legacy = {}
    for _i, b in ipairs(books) do
        if type(b.path) == "string" and Cloud.rolling(b.path) then
            local stored = (type(b.md5) == "string" and b.md5 ~= "") and b.md5 or nil
            local md5 = stored and Cloud.checkedMD5(b.path) or nil
            if md5 then verified_md5[b.path] = md5 elseif stored then to_check[#to_check + 1] = b.path end
            local kept, st = keptIdentity(b.path)
            if kept then
                addBook(b.path, { uuid = kept.uuid, gr = kept.gr, md5 = md5, wrong = kept.wrong })
                if kept.cstamp == nil and st and b.path:lower():match("%.epub$") then legacy[#legacy + 1] = { path = b.path, stamp = st } end
            elseif st and b.path:lower():match("%.epub$") then
                local before = idsCache()[b.path]
                local list = (type(before) == "table" and before.stamp == st and before.v ~= 2) and again_later or todo
                list[#list + 1] = { path = b.path, stamp = st, md5 = md5 }
            elseif stored then
                md5_only[#md5_only + 1] = b.path
            end
        end
    end
    for _i, t in ipairs(again_later) do todo[#todo + 1] = t end
    -- the ones past this pull's share match by MD5 until a later one
    local past_share = math.max(0, #todo - MAX_IDENTITIES_PER_PULL)
    for i = #todo, MAX_IDENTITIES_PER_PULL + 1, -1 do
        md5_only[#md5_only + 1] = todo[i].path -- (1.4.37: by its checked checksum, below)
        todo[i] = nil
    end
    -- 1.4.45: the room left this pull, for kept identities to read again.
    -- 1.4.58: at least REFRESH_MIN, the ones whose updates were held back first.
    local refresh = Cloud.planRefresh(legacy, #todo, MAX_IDENTITIES_PER_PULL)
    local seen = State.readSetting("aleph_cloud_seen")
    if type(seen) ~= "table" then
        seen = {}
        State.saveSetting("aleph_cloud_seen", seen) -- one table for pulls that overlap
    end
    local me = Cloud.deviceId()
    -- 1.3.43: a library pull also reads the other devices' newest files for
    -- books that are not here (what they are reading: Cloud.others), the
    -- last 60 days' and at most OTHERS_PER_PULL a time.
    -- 1.3.48: of any age (a book finished months ago on the other device is
    -- marked finished here too once it is found); others_seen keeps each
    -- file from being read again until it changes.
    local others_since = opts.others and "" or nil
    -- 1.3.46: files read only for Cloud.others (no book here took them) are
    -- remembered apart: in `seen` they hid the file from the book's own look
    -- once the book was on the device (no jump offered, Milk Fed, 24 Nov).
    local others_seen = State.readSetting("aleph_cloud_others_seen")
    if type(others_seen) ~= "table" then others_seen = {} end
    -- 1.3.58: once, the other device's files are read again for the day a
    -- book was finished there (Home's goal counts the books it finished that
    -- are not on this device).
    if State.readSetting("aleph_cloud_others_v") ~= 3 then
        others_seen = {}
        State.saveSetting("aleph_cloud_others_seen", others_seen)
        State.saveSetting("aleph_cloud_others_v", 3)
    end
    local kept_token = keptToken(server)
    -- 1.3.959: a folder of its own for each pull: two pulls never share a file.
    pull_serial = pull_serial + 1
    local dir = tmpdir("in/" .. os.time() .. "-" .. pull_serial)
    local result = dir .. "/result-" .. os.time() .. "-" .. math.random(100000, 999999) .. ".lua"
    os.remove(result)

    local limit = JOB_TIMEOUT + PULL_BUDGET + math.ceil(#todo / 5)
    local busy_now = Job.heavyBusy and Job.heavyBusy()
    local pid = (not busy_now) and Job.start(function()
        local out = { ok = false, files = {}, idents = {} }
        pull_idents = out.idents
        -- 1.3.69: the process is a copy of KOReader: its collector walking the
        -- whole heap copies pages (about 85 MB each, 1.3.59), and the Paperwhite
        -- lost pulls started with 150 MB free. Rarely while the books' OPFs are
        -- read, not at all after.
        collectgarbage("setpause", 400)
        local ok2, err = pcall(function()
            -- 1.3.947: the free memory watched; the books not read now wait.
            local Mem = require("aleph_mem")
            local function freeKB() return Mem.availableKB and Mem.availableKB() or nil end
            local began, keep
            local read_n, short = 0, false
            -- (1.3.948: the first reading that comes is the starting point;
            -- none at the start left nothing to compare with.)
            local function tight()
                if short then return true end
                local kb = freeKB()
                if not kb then return false end
                if not began then began, keep = kb, Mem.need(KEEP_FREE_KB, KEEP_FREE_SMALL_KB) end
                short = kb < keep or began - kb > MAX_TAKEN_KB
                -- 1.4.89: another KOReader copy appeared (the Cover browser):
                -- this one stops reading books well before memory runs out.
                if not short and Mem.siblingForks and kb < Mem.need(150 * 1024, 200 * 1024) and Mem.siblingForks() > 0 then short = true end
                return short
            end
            local skipped, read_since = 0, 0
            -- 1.3.956: reads a book's identity, counting the reads that failed.
            local function readBook(path, stamp)
                local c, cs = Cloud.readIdentityStable(path)
                c.stamp, c.cstamp = stamp, cs -- (1.4.44; 1.4.47: the stamp it was read under)
                if c.changing then
                    -- 1.4.47: the file changed while it was read: kept nowhere,
                    -- no failure counted; the pull goes by exact files this time.
                    pull_complete = false
                    return c
                end
                if c.failed then
                    local before = idsCache()[path]
                    c.fails = (type(before) == "table" and before.stamp == stamp and before.fails or 0) + 1
                    if c.fails >= READ_TRIES then c.v, c.nv, c.failed, c.gave_up = 2, 2, nil, os.time() end
                end
                if c.failed then pull_complete = false end
                out.idents[path] = c
                -- 1.3.957: what was read is kept on the way, so a pull that is
                -- stopped (time, memory) does not lose it.
                read_since = read_since + 1
                if read_since >= 10 then
                    read_since = 0
                    pcall(File.write, result .. ".ids", out.idents)
                end
                return c
            end
            tight()
            -- 1.4.37: the checksums of books here not yet checked against
            -- their files (kept by the main process from out.md5ok).
            out.md5ok = {}
            local checked_n, unchecked_left = 0, 0
            for _i, p in ipairs(to_check) do
                if checked_n >= MD5_CHECKS_PER_PULL or tight() then
                    unchecked_left = unchecked_left + 1
                else
                    checked_n = checked_n + 1
                    local m = Cloud.fileMD5(p, out.md5ok)
                    if m then verified_md5[p] = m else unchecked_left = unchecked_left + 1 end
                end
            end
            if unchecked_left > 0 then
                pcall(function() logger.info("Aleph: cloud: " .. unchecked_left .. " book(s) whose checksum is not checked against the file yet: matched by their ids only this time") end)
            end
            for _i, q in ipairs(queued) do
                if q.ident.md5 == nil then q.ident.md5 = verified_md5[q.path] end
            end
            for _i, t in ipairs(todo) do
                if t.md5 == nil then t.md5 = verified_md5[t.path] end
            end
            for _i, p in ipairs(md5_only) do
                if verified_md5[p] then add(verified_md5[p], p) end
            end
            for _i, t in ipairs(todo) do
                if tight() then
                    skipped = skipped + 1
                    if t.md5 then add(t.md5, t.path) end
                else
                    local c = readBook(t.path, t.stamp)
                    addBook(t.path, { uuid = c.uuid, gr = c.gr, md5 = t.md5, wrong = c.wrong })
                    read_n = read_n + 1
                end
            end
            -- 1.4.45: kept identities from before 1.4.44 read again (with the
            -- strict stamp now); one that reads differently replaces what was
            -- queued for that book.
            -- (1.4.46: its own read, not readBook: a
            -- read that fails, or is skipped as too big, leaves the kept
            -- identity as it is, in the checkpoint and the result alike, and
            -- counts no failure.)
            local refreshed, done_ok, changed_ids, why_told = 0, 0, 0, 0
            for _i, t in ipairs(refresh) do
                -- 1.4.58: a book whose update was held back is read with less
                -- free memory than the rest need (an OPF is a few KB).
                if tight() and not (t.first and (freeKB() or 0) > FIRST_FREE_KB) then break end
                local c, cs = Cloud.readIdentityStable(t.path)
                refreshed = refreshed + 1
                if not Cloud.readOk(c) and why_told < 5 then
                    why_told = why_told + 1
                    pcall(function() logger.warn("Aleph: cloud: kept book details could not be read again:", t.path,
                        "(" .. tostring(c and (c.why or (c.changing and "changing") or (c.too_big and "too big")) or "?") .. ")") end)
                end
                if Cloud.readOk(c) then
                    done_ok = done_ok + 1
                    c.stamp, c.cstamp = t.stamp, cs
                    out.idents[t.path] = c
                    for _j, q in ipairs(queued) do
                        if q.path == t.path then
                            if q.ident.uuid ~= c.uuid or q.ident.gr ~= c.gr or (q.ident.wrong and true or false) ~= (c.wrong and true or false) then
                                changed_ids = changed_ids + 1
                                q.ident = { uuid = c.uuid, gr = c.gr, md5 = q.ident.md5, wrong = c.wrong }
                            end
                            break
                        end
                    end
                end
            end
            -- (1.4.48: counted by the reads that took,
            -- so a read that failed or met a changing file is still "left".)
            if refreshed > 0 then
                local left = #legacy - done_ok
                pcall(function() logger.info("Aleph: cloud: " .. done_ok .. " of " .. refreshed .. " kept book detail(s) from before 1.4.44 read again"
                    .. (changed_ids > 0 and (", " .. changed_ids .. " had changed") or "")
                    .. (left > 0 and ("; " .. left .. " left for later pulls") or "")) end)
            end
            if short then out.short = { read = read_n, of = #todo } end
            if past_share > 0 or skipped > 0 then pull_complete = false end
            if not pull_complete then
                pcall(function() logger.info("Aleph: cloud: not every book's details read yet (" .. (past_share + skipped) .. " left): books matched by their exact file this time") end)
            end
            indexQueued(pull_complete)
            -- 1.3.948: a book is handed back to KOReader only with its
            -- identity known, so that nothing is read on the screen's own
            -- loop (title matching and putting a file in did). Not known and
            -- not to be read now: nil, and its file waits.
            local extra_reads = 0
            -- 1.4.37: the checksum given is not used; only the file's own,
            -- checked one (verified_md5), as the books were indexed.
            local function known(path, _given)
                local md5 = verified_md5[path]
                local c = out.idents[path] or keptIdentity(path)
                if not c and not path:lower():match("%.epub$") then c = {} end
                if not c then
                    if tight() or extra_reads >= OTHERS_MATCH_PER_PULL then return nil end
                    extra_reads = extra_reads + 1
                    c = readBook(path, Cloud.fileStamp(path))
                end
                -- 1.3.956: a read that failed is not handed back: KOReader
                -- would read the book again on the screen's own loop.
                if c.failed then return nil end
                return Cloud.trusted({ uuid = c.uuid, gr = c.gr, spine = c.spine, wrong = c.wrong,
                    md5 = (type(md5) == "string" and md5 ~= "") and md5 or nil }, sharedForPull())
            end
            local titles = nil
            local function titlesHere()
                if titles then return titles end
                titles = {}
                for _i, b in ipairs(books) do
                    if type(b.path) == "string" and Cloud.rolling(b.path) then
                        local tk = Cloud.titleKey(b.title, b.authors)
                        if tk then
                            titles[tk] = titles[tk] or {}
                            table.insert(titles[tk], b)
                        end
                    end
                end
                return titles
            end
            local waiting, unresolved = 0, false
            local function lowNow()
                if Mem.low(STOP_FREE_KB) then short = true; return true end
                -- 1.4.89: likewise with another KOReader copy running.
                if Mem.siblingForks and Mem.low(Mem.need(120 * 1024, 160 * 1024)) and Mem.siblingForks() > 0 then short = true; return true end
                return false
            end
            collectgarbage("stop")
            local api = dropboxApi(server)
            if not api then out.error = "Aleph's sync client did not load"; return end
            local token = kept_token
            local entries, lerr
            if token then
                entries, lerr = api.listFolder(baseOf(server) .. "/" .. FOLDER, token, lowNow, Cloud.listingFile(server))
                -- A kept token that no longer works (revoked, the clock off):
                -- a new one, once.
                -- 1.3.956: stopped for low memory: no new token, no second try.
                if not entries and tostring(lerr):find("memory", 1, true) then
                    out.error, out.unfinished = tostring(lerr), true
                    return
                end
                if not entries and lerr ~= "not_found" then token = nil end
            end
            if not token then
                local why
                token, why = tokenFor(api, server)
                if not token then out.error = "no token: " .. tostring(why); return end
                out.token, out.token_life = token, why
                entries, lerr = api.listFolder(baseOf(server) .. "/" .. FOLDER, token, lowNow, Cloud.listingFile(server))
            end
            if not entries then
                if lerr == "not_found" then out.empty = true; out.ok = true end -- nothing uploaded yet
                if not out.ok then out.error = tostring(lerr) end
                if short then out.unfinished = true end
                return
            end
            -- 1.3.56: the books here first collected, then downloaded newest
            -- first, at most FILES_PER_PULL and PULL_BUDGET seconds a pull,
            -- what came handed back even when more is left (out.more). After
            -- the other device sent all its 453 books, one pull had them all
            -- to fetch, ran past its time limit, was stopped and handed back
            -- nothing, and so did every pull after it ("Aleph sync did not
            -- finish", 24 Nov 17:50).
            local started_dl = os.time()
            local wanted = {}
            local unmatched = {}
            for _i, e in ipairs(entries) do
                local name = tostring(e.name)
                local keys, dev = name:match("^([%w_%+]+)%.([%w%-_]+)%.json$")
                local paths, got = {}, {}
                if keys and dev ~= me and e[".tag"] == "file" and seen[name] ~= e.server_modified then
                    for k in keys:gmatch("[^%+]+") do
                        for _j, p in ipairs(by_key[k] or {}) do
                            if not got[p] then got[p] = true; paths[#paths + 1] = p end
                        end
                    end
                end
                if #paths == 0 and others_since and keys and dev ~= me and e[".tag"] == "file"
                        and seen[name] ~= e.server_modified then
                    unresolved = true -- may be a book here not read yet
                end
                -- (1.3.50: and not a file already put in by title, read again
                -- at every pull before: 15 of them, 24 Nov 15:48-15:54.)
                if #paths == 0 and others_since and keys and dev ~= me and e[".tag"] == "file"
                        and others_seen[name] ~= e.server_modified and seen[name] ~= e.server_modified
                        and tostring(e.server_modified) >= others_since then
                    unmatched[#unmatched + 1] = e
                end
                if #paths > 0 then wanted[#wanted + 1] = { e = e, paths = paths } end
            end
            table.sort(wanted, function(a, b) return tostring(a.e.server_modified) > tostring(b.e.server_modified) end)
            for i, w in ipairs(wanted) do
                if i > FILES_PER_PULL or os.time() - started_dl > PULL_BUDGET then out.more = true; break end
                if lowNow() then break end
                local name = tostring(w.e.name)
                local local_path = dir .. "/" .. name
                local ready = true
                -- 1.4.29: each path chosen is looked at again
                -- with what is known now: one whose identity no longer carries
                -- any of this file's keys (an id found shared since) is dropped.
                local file_keys = {}
                for k in (name:match("^([%w_%+]+)%.") or ""):gmatch("[^%+]+") do file_keys[k] = true end
                local still = {}
                for _j, p in ipairs(w.paths) do
                    local id = known(p)
                    if not id then ready = false; break end
                    for _k, key in ipairs(matchKeys(id)) do
                        if file_keys[key] then still[#still + 1] = p; break end
                    end
                end
                if ready then w.paths = still end
                if ready and #still == 0 then
                    pcall(function() logger.info("Aleph: cloud: not taken, its id is carried by other books here too:", name) end)
                elseif not ready then
                    waiting = waiting + 1
                else
                    -- 1.4.87: a book's state is read up to SNAPSHOT_MAX.
                    local code = api.downloadFile(w.e.path_display, token, local_path, SNAPSHOT_MAX)
                    if code == 200 then
                        out.files[#out.files + 1] = { name = name, modified = w.e.server_modified, paths = w.paths }
                    else
                        out.failed = (out.failed or 0) + 1
                        os.remove(local_path)
                    end
                end
            end
            table.sort(unmatched, function(a, b) return tostring(a.server_modified) > tostring(b.server_modified) end)
            for i = 1, #unmatched do
                if i > OTHERS_PER_PULL or os.time() - started_dl > PULL_BUDGET then out.more = true; break end
                if lowNow() then break end
                local e = unmatched[i]
                local name = tostring(e.name)
                if api.downloadFile(e.path_display, token, dir .. "/" .. name, SNAPSHOT_MAX) == 200 then
                    local f = { name = name, modified = e.server_modified, paths = {} }
                    out.files[#out.files + 1] = f
                    -- 1.3.48: matched by title and authors, checked by the
                    -- OPF (1.3.948: here, not on KOReader's loop).
                    local ok_m, found, why = pcall(function()
                        local text = snapshotText(dir .. "/" .. name)
                        if not text then return nil end
                        local snap = require("json").decode(text)
                        if type(snap) ~= "table" then return nil end
                        return Cloud.findByTitle(snap, titlesHere(), known)
                    end)
                    if ok_m and found then
                        f.paths = { found }
                        out.by_title = (out.by_title or 0) + 1
                    elseif ok_m and why == "pending" then
                        f.pending = true
                        waiting = waiting + 1
                    end
                else
                    os.remove(dir .. "/" .. name)
                end
            end
            -- 1.3.948: what is left unchecked is said apart from what is left
            -- to download: books not read yet while the other device has
            -- files no book here took, and files that waited. Sync tapped
            -- goes on for them (opts.catch_up); memory short: not now.
            local to_check = (past_share + skipped > 0 and unresolved) or waiting > 0
            out.unfinished = to_check or short or nil
            if to_check and opts.catch_up and (past_share > 0 or waiting > 0) then out.more = true end
            if short then out.more = nil end
            out.left = math.max(0, #wanted - FILES_PER_PULL) + math.max(0, #unmatched - OTHERS_PER_PULL)
            out.ok = (out.failed or 0) == 0
            if not out.ok then out.error = out.failed .. " file(s) did not download" end
        end)
        if not ok2 then out.error = tostring(err) end
        File.write(result, out)
    end, { optional = true, name = "cloud pull", deadline = limit + 30 })
    if not pid then
        -- 1.3.957: another heavy job running, or memory short: not a failed
        -- sync. Tried again in 30 s, six times at most.
        local waits = opts.waits or 0
        if waits < PULL_WAITS and not Job.quitting then
            local again = {}
            for k, v in pairs(opts) do again[k] = v end
            again.waits = waits + 1
            -- 1.3.959: the retry reports once, whatever way it ends.
            local told = false
            local once = on_done and function(...)
                if told then return end
                told = true
                return on_done(...)
            end
            logger.info("Aleph: cloud pull waits for other background work, try", waits + 1, "of", PULL_WAITS)
            require("ui/uimanager"):scheduleIn(PULL_WAIT, function()
                local ok_r, started = pcall(Cloud.pull, books, once, handler, again)
                if not (ok_r and started) and once then pcall(once, false, 0) end
            end)
            return true
        end
        if on_done then pcall(on_done, false, 0) end
        return false
    end

    Job.watch(pid, { every = opts.every or 2, timeout = limit, deadline = limit + 30,
        keep_free = STOP_FREE_KB, on_done = function(late, short_of_memory)
        local r = File.read(result)
        os.remove(result)
        if r and r.token then keepToken(server, r.token, r.token_life) end
        -- 1.3.957: what was read before a pull was stopped counts too.
        local part = File.read(result .. ".ids")
        os.remove(result .. ".ids")
        for path, c in pairs(type(part) == "table" and part or {}) do keepIdentity(path, c) end
        for path, c in pairs(r and type(r.idents) == "table" and r.idents or {}) do keepIdentity(path, c) end
        -- 1.4.37: checksums the background process checked against the files.
        for path, e in pairs(r and type(r.md5ok) == "table" and r.md5ok or {}) do
            if type(e) == "table" then Cloud.keepCheckedMD5(path, e.s, e.m) end
        end
        if r and r.short then
            logger.info("Aleph: cloud pull: memory getting short, details read of", r.short.read, "of", r.short.of,
                "books, the rest another time")
        end
        local JSON = require("json")
        -- The newest file of each other device for each book here (one device
        -- may have left an older file under other keys: an MD5 name from 1.3.25).
        local best, read, snaps = {}, {}, {}
        local batch, over_batch, bad_payloads = 0, false, 0
        local function takeFile(f)
            local file = dir .. "/" .. f.name
            local snap
            local text, big = snapshotText(file)
            if big then logger.warn("Aleph: cloud: the file", f.name, "could not be read here (" .. tostring(big) .. "), left alone") end
            -- 1.3.969: a file that cannot be read, is too big or is not valid is
            -- counted: the pull then says it was unfinished (the file is not
            -- marked as seen, so the next pull reads it again).
            if not text and not over_batch then bad_payloads = bad_payloads + 1 end
            if text and batch + #text > MAX_BATCH_BYTES then
                over_batch, text = true, nil
                logger.info("Aleph: cloud: enough read for one pull, the file", f.name, "waits for the next")
            elseif text then
                batch = batch + #text
            end
            if text then
                local ok_j, v = pcall(JSON.decode, text)
                snap = ok_j and type(v) == "table" and v or nil
                if not snap then
                    bad_payloads = bad_payloads + 1
                    logger.warn("Aleph: cloud: the file", f.name, "holds no readable data, left alone")
                end
            end
            os.remove(file)
            if snap then
                snaps[#snaps + 1] = snap
                read[#read + 1] = f
                for _j, path in ipairs(f.paths or {}) do
                    local k = path .. "\0" .. tostring(snap.device or f.name)
                    if not best[k] or (tonumber(snap.ts) or 0) > (tonumber(best[k].snap.ts) or 0) then
                        best[k] = { f = f, snap = snap, path = path }
                    end
                end
            end
        end
        local handled, left, failed_apply, skipped = 0, {}, 0, 0
        local function applyOne(b)
            -- 1.3.956: a book changed since the background process read it
            -- waits for the next pull, rather than being read here.
            local c, st = idsCache()[b.path], Cloud.fileStamp(b.path)
            local ok_h, done, why = true, false, nil
            if not (type(c) == "table" and (c.failed or (st and c.stamp ~= st))) then
                ok_h, done, why = pcall(handler, b.path, b.snap)
                -- 1.3.963: a book that was not updated is not a success: one
                -- left for later (open, or no answer) is unfinished, one that
                -- could not be saved is a failure.
                if ok_h and not done then
                    if why == "no backup" or why == "save failed" then failed_apply = failed_apply + 1
                    else skipped = skipped + 1 end
                end
            else
                skipped = skipped + 1
            end
            if not ok_h then
                failed_apply = failed_apply + 1
                logger.warn("Aleph: cloud sync of", b.path, "failed:", done)
            end
            if ok_h and done then handled = handled + 1 else left[b.f.name] = true end
        end
        local function rest()
        -- A file is dealt with when every book it was for took it (or took a
        -- newer one from the same device).
        local others_changed = false
        for _i, f in ipairs(read) do
            if f.pending then -- looked at again
            elseif #(f.paths or {}) == 0 then
                others_seen[f.name] = f.modified; others_changed = true
            elseif not left[f.name] then
                seen[f.name] = f.modified
            end
        end
        -- 1.3.959: the folder of this pull goes (what is left in it, too).
        pcall(function()
            local lfs = require("libs/libkoreader-lfs")
            for name in lfs.dir(dir) do
                if name ~= "." and name ~= ".." then os.remove(dir .. "/" .. name) end
            end
            os.remove(dir)
        end)
        State.saveSetting("aleph_cloud_seen", seen)
        if others_changed then State.saveSetting("aleph_cloud_others_seen", others_seen) end
        if opts.log then
            logger.info("Aleph: cloud look:", opts.log, "-", #read, "file(s) of other devices read,", handled, "taken")
        elseif opts.others then
            logger.info("Aleph: cloud pull:", #read, "file(s) of other devices read,", handled, "taken;", r and r.by_title or 0,
                "found here by title")
        end
        local ok_o, more = pcall(Cloud.rememberOthers, snaps)
        if ok_o and more then try(function() require("aleph_local").othersChanged("the other e-reader's books changed") end) end
        if not (r and r.ok) then
            logger.warn("Aleph: cloud pull failed:", short_of_memory and "stopped, the memory was running out"
                or late and "took too long" or (r and r.error) or ("no answer (" .. silentNote(pid) .. ")"))
            -- 1.3.69: the job died without a word, or the network was not there
            -- yet: one more pull in 20 s, and on_done only after it.
            if handled == 0 and not opts.retried and worthRetry(r, late) then
                logger.info("Aleph: cloud pull will be tried once more in", RETRY_AFTER, "s")
                local again = {}
                for k, v in pairs(opts) do again[k] = v end
                again.retried = true
                require("ui/uimanager"):scheduleIn(RETRY_AFTER, function()
                    local ok_r, started = pcall(Cloud.pull, books, on_done, handler, again)
                    if not (ok_r and started) and not ok_r and on_done then pcall(on_done, false, 0) end
                end)
                return
            end
        end
        if on_done then
            -- (memory short: said as unfinished even when the pull was stopped)
            -- 1.3.959: a book that could not be applied is not a success, and
            -- one left for the next pull is unfinished.
            local pulled_ok = (r and r.ok and failed_apply == 0) and true or false
            if failed_apply > 0 then logger.warn("Aleph: cloud pull:", failed_apply, "book(s) could not be updated") end
            if bad_payloads > 0 then logger.warn("Aleph: cloud pull:", bad_payloads, "file(s) could not be read, left for the next pull") end
            pcall(on_done, pulled_ok, handled, r and r.more and true or false,
                ((r and r.unfinished) or short_of_memory or failed_apply > 0 or skipped > 0 or over_batch or bad_payloads > 0) and true or false)
        end
        end
        -- 1.3.966: the files are read and the books updated a few at a time
        -- (about APPLY_MS of work, then the screen gets its turn), not in one
        -- long stretch: a pull with many books no longer holds the screen.
        local files, order = r and r.files or {}, nil
        local fi, bi = 1, 1
        local function step()
            local t0 = Cloud.nowMs()
            while true do
                if fi <= #files then
                    takeFile(files[fi]); fi = fi + 1
                else
                    if not order then
                        order = {}
                        for _k, b in pairs(best) do order[#order + 1] = b end
                        best = nil
                    end
                    if bi > #order then break end
                    local b = order[bi]
                    order[bi] = false   -- let go of the decoded file as soon as it is used
                    bi = bi + 1
                    applyOne(b)
                end
                if Cloud.nowMs() - t0 >= Cloud.APPLY_MS then
                    require("ui/uimanager"):scheduleIn(0.05, step)
                    return
                end
            end
            rest()
        end
        step()
    end })
    return true
end

-- ------------------------------------------------------------ whole library

local function libraryBooks(filter)
    local out = {}
    local lib
    try(function() lib = require("aleph_local").shared() end)
    for _i, b in ipairs(lib and lib.books or {}) do
        if type(b.path) == "string" and Cloud.rolling(b.path) and (not filter or filter(b)) then
            out[#out + 1] = b
        end
    end
    return out
end

local running = false

local function toast(msg)
    try(function() require("aleph_toast").show(msg, { timeout = 4 }) end)
end

local function pendingPaths()
    local out = {}
    for path in pairs(State.readSetting("aleph_cloud_dirty") or {}) do
        if not isOpen(path) then out[#out + 1] = path end
    end
    return out
end

-- Pending uploads (and the book open now, 1.3.31), then the other devices'
-- news for every book, then what that put in (merged states, deletions) goes
-- up.
-- opts (1.3.43): auto = an automatic sync (no messages; the reading
-- statistics only when due).
local last_auto = 0
local last_part = {} -- when each part last went by itself (1.3.77)
function Cloud.syncAll(ui, on_done, opts)
    opts = opts or {}
    if not Cloud.enabled() then
        if not opts.auto then toast(_("Aleph sync: connect Dropbox or WebDAV first (Tools > Aleph sync).")) end
        return false
    end
    if running then
        -- 1.3.56: said, not silently ignored.
        if not opts.auto then toast(_("Aleph sync is already running. It says when it is done.")) end
        return false
    end
    running = true
    if not opts.auto then last_auto = os.time() end
    -- 1.4.6: books go through BookOrbit: only goals and statistics here.
    local paused = Cloud.booksPaused()
    local unfinished = false -- 1.3.948
    local finished = false
    local function finish(ok, n)
        if finished then return end   -- 1.3.963: told once, whatever path ends the sync
        finished = true
        running = false
        local later = Cloud.pending_auto
        Cloud.pending_auto = nil
        if later and ok then
            try(function()
                require("ui/uimanager"):scheduleIn(5, function()
                    last_part.books = nil; last_part.goals = nil
                    last_auto = 0 -- the one-minute rule is for triggers that overlap, not for this
                    Cloud.autoSync(ui, later)
                end)
            end)
        end
        try(function() require("aleph_sync_status").record("books", ok,
            (not ok) and "no connection, or short of memory" or nil) end) -- 1.3.951
        if not opts.auto and not paused then
            toast(ok and unfinished and T(_("Aleph sync: %1 book(s) updated. Some books are still to be checked: sync again later."), n)
                or ok and (n > 0 and T(_("Aleph sync: %1 book(s) updated."), n) or _("Aleph sync: up to date."))
                or _("Aleph sync did not finish (no connection, or the device is short of memory)."))
        end
        -- KOReader's reading statistics go too (aleph_stats_sync.lua), after
        -- this sync: the book identities it brought keep a book from counting twice.
        -- 1.3.57: the reading goals first (aleph_goal_sync.lua: a few bytes,
        -- one background process after the other), then the statistics.
        local function runStats()
            if opts.auto and not (opts.parts or {}).stats then return end
            try(function() require("aleph_stats_sync").run(ui, { force = not opts.auto, silent = opts.auto }) end)
        end
        local goals_started = false
        if not (opts.auto and not (opts.parts or {}).goals) then
        try(function() goals_started = require("aleph_goal_sync").run({ silent = opts.auto, on_done = runStats }) end)
        end
        if not goals_started then runStats() end
        -- 1.3.47: Sync tapped while reading: what the other device changed in
        -- this book is offered now (the pull above leaves an open book alone;
        -- a highlight deleted there stayed here, 24 Nov).
        local open_now = ui and ui.document and ui.document.file
        if ok and not paused and type(open_now) == "string" and Cloud.rolling(open_now) then
            try(function() Cloud.lookOpen(ui, open_now) end)
        end
        if on_done then pcall(on_done, ok, n, unfinished) end
    end
    local function lastStep(ok, n)
        local again = ok and pendingPaths() or {}
        if #again == 0 then finish(ok, n); return end
        -- What the pull put in (merged states, deletions) goes up; the sync is
        -- reported done only if that upload worked too.
        local queued, why = Cloud.pushMany(ui, again, function(up_ok) finish(up_ok and true or false, n) end)
        if queued then return end
        finish(why == "nothing", n) -- "nothing": no state to send; otherwise it could not be sent
    end
    -- 1.3.56: pulls in turn while files are left (FILES_PER_PULL a pull),
    -- at most 12 rounds; what came is counted together.
    local rounds, total = 0, 0
    local pullStep
    local function pulled(ok, n, more, left_over)
        -- 1.3.956: stopped at the last round with more to come: unfinished too.
        unfinished = (left_over or (more and rounds >= 11)) and true or false
        total = total + (n or 0)
        rounds = rounds + 1
        if ok and more and rounds < 12 then
            if not opts.auto then toast(T(_("Aleph sync: %1 book(s) updated so far, still going…"), total)) end
            pullStep()
            return
        end
        lastStep(ok, total)
    end
    pullStep = function()
        -- 1.3.75: an automatic sync without "Books" sends but does not look.
        if opts.auto and not (opts.parts or {}).books then finish(true, total); return end
        if not Cloud.pull(libraryBooks(), pulled, Cloud.applyHandler, { others = true, catch_up = not opts.auto }) then finish(false, total) end
    end
    if paused then finish(true, 0); return true end
    local dirty = pendingPaths()
    -- 1.3.31: the book open now goes up too, with where you are in it this
    -- moment (it used to go up only when closed, so a Sync made while reading
    -- did not take your place to the other e-reader).
    local open = ui and ui.document and ui.document.file
    if type(open) == "string" and Cloud.rolling(open) then
        local listed = false
        for _i, p in ipairs(dirty) do if p == open then listed = true end end
        if not listed then table.insert(dirty, 1, open) end
    end
    -- 1.3.924: Sync tapped outside a book: the book last read here goes up
    -- again, even if it was already sent (another file had overwritten it in
    -- Dropbox and Home's Sync did not send it anew, 3 Dec).
    if not opts.auto and type(open) ~= "string" then
        local last
        try(function() last = require("readhistory").hist[1].file end)
        if type(last) == "string" and Cloud.rolling(last) and Cloud.fileStamp(last) then
            last_sent[last] = nil
            local listed = false
            for _i, p in ipairs(dirty) do if p == last then listed = true end end
            if not listed then dirty[#dirty + 1] = last end
        end
    end
    if #dirty == 0 then pullStep(); return true end
    if not opts.auto then toast(T(_("Aleph sync: sending %1 book(s)..."), #dirty)) end
    -- Pull only after the pending states are safely up. When nothing could be
    -- queued (no state to take) there is nothing to protect: go on to the pull.
    local queued, why = Cloud.pushMany(ui, dirty, function(up_ok)
        if up_ok then pullStep() else finish(false, 0) end
    end)
    if not queued then
        if why == "nothing" then pullStep() else finish(false, 0) end -- could not send: do not pull
    end
    return true
end

-- 1.3.48: a book's status or stars changed outside the reader (Home, the
-- Library, a book's page): it goes up now when Wi-Fi is on, else with the
-- next sync.
-- 1.4.89 (crash.log 12 Dec 13:30: a push after every star tapped, five in
-- three minutes): changes made close together go up together, STATUS_GAP
-- seconds after the last one.
Cloud.STATUS_GAP = 8
local status_paths, status_task = {}, nil
function Cloud.statusChanged(path)
    if not Cloud.enabled() or type(path) ~= "string" or not Cloud.rolling(path) or isOpen(path) then return end
    markDirty(path, true)
    status_paths[path] = true
    local UIManager = require("ui/uimanager")
    if status_task then UIManager:unschedule(status_task) end
    status_task = function()
        status_task = nil
        local list = {}
        for p in pairs(status_paths) do list[#list + 1] = p end
        status_paths = {}
        if #list == 0 then return end
        local online = false
        pcall(function() online = require("ui/network/manager"):isConnected() and true or false end)
        -- (offline: they stay marked, and go up when Wi-Fi comes on)
        if online then Cloud.pushMany(nil, list) end
    end
    UIManager:scheduleIn(Cloud.STATUS_GAP, status_task)
end

-- Aleph modification, 2026-11-24 (1.3.43): the whole sync on its own, at
-- most every 15 minutes: when Wi-Fi comes on and after a book is closed.
-- What the other e-reader read lately reaches Home and the statistics
-- without tapping Sync. Returns true when it started.
function Cloud.autoSync(ui, moment)
    if not Cloud.enabled() then return false end
    if running then
        -- 1.3.966: a trigger that comes while a sync runs (a book closed, Wi-Fi
        -- on) is kept, and runs once when this one ends: not lost, not doubled.
        if require("aleph_sync_options").allows(moment) then Cloud.pending_auto = moment end
        return false
    end
    -- 1.3.75: the reader's choices (aleph_sync_options.lua).
    local Opt = require("aleph_sync_options")
    if not Opt.allows(moment) then return false end
    local now = os.time()
    -- Each part has its own gap: only the parts that are due go.
    local parts = {}
    for _i, part in ipairs({ "books", "goals" }) do
        local gap = Opt.gapSeconds(part)
        parts[part] = gap ~= nil and now - (last_part[part] or 0) >= gap
    end
    parts.stats = false
    pcall(function() parts.stats = require("aleph_stats_sync").isDue() end)
    if not (parts.books or parts.goals or parts.stats) then return false end
    -- Not again within a minute (the moments overlap: Home, Wi-Fi, a book closing).
    if now - last_auto < 60 then return false end
    local online = false
    pcall(function() online = require("ui/network/manager"):isConnected() and true or false end)
    if not online then return false end
    last_auto = now
    for part, due in pairs(parts) do if due then last_part[part] = now end end
    return Cloud.syncAll(ui, nil, { auto = true, parts = parts })
end

-- Every book with some progress or highlights goes up (the first time, on
-- each device), twenty at a time so that no step holds the screen.
function Cloud.uploadAll(ui, on_done)
    if not Cloud.enabled() then
        toast(_("Aleph sync: connect Dropbox or WebDAV first (Tools > Aleph sync)."))
        return false
    end
    if Cloud.booksPaused() then -- 1.4.6
        toast(_("Books sync with BookOrbit while BookOrbit sync is on (Settings > Library)."))
        return false
    end
    local paths = {}
    for _i, b in ipairs(libraryBooks(function(b)
        -- 1.3.48: and books marked finished or rated without being read here.
        return (tonumber(b.progressPercentage) or 0) > 0 or #(b.highlights or {}) > 0
            or b.readStatus == "read" or b.readStatus == "on_hold" or (tonumber(b.rating) or 0) > 0
    end)) do
        if not isOpen(b.path) then paths[#paths + 1] = b.path end
    end
    if #paths == 0 then toast(_("Aleph sync: nothing to send.")); return false end
    toast(T(_("Aleph sync: sending %1 book(s)..."), #paths))
    local UIManager = require("ui/uimanager")
    local at, sent_total = 0, 0
    local function nextChunk()
        if at >= #paths then
            toast(T(_("Aleph sync: %1 of %2 book(s) sent."), sent_total, #paths))
            -- 1.3.56: in crash.log too.
            logger.info("Aleph: cloud: Send every book's state now:", sent_total, "of", #paths, "sent")
            if on_done then pcall(on_done, true, sent_total) end
            return
        end
        local chunk = {}
        for i = at + 1, math.min(at + 20, #paths) do chunk[#chunk + 1] = paths[i] end
        at = at + #chunk
        local queued, why = Cloud.pushMany(ui, chunk, function(ok, n)
            sent_total = sent_total + (n or 0)
            if ok then
                UIManager:nextTick(nextChunk)
            else
                logger.warn("Aleph: cloud: Send every book's state now stopped after", sent_total, "of", #paths)
                toast(T(_("Aleph sync: sending stopped after %1 book(s). Sync again later."), sent_total))
                if on_done then pcall(on_done, false, sent_total) end
            end
        end, true) -- 1.3.74: forced: this one sends every book, changed or not
        if not queued then
            if why == "nothing" then
                nextChunk() -- none of these books has a state to send
            else
                toast(T(_("Aleph sync: sending stopped after %1 book(s). Sync again later."), sent_total))
                if on_done then pcall(on_done, false, sent_total) end
            end
        end
    end
    nextChunk()
    return true
end

-- ------------------------------------------------------------ hooks

-- The book closes (Board:onCloseDocument): its state goes up in the
-- background.
-- 1.3.42: after the book goes up, one look at Dropbox for it, so that what
-- the other device sent while it was open (highlights, notes: an open book
-- takes only the position) is in its sidecar for the next time (it used to
-- wait for Sync on Home or the next look at the whole library).
function Cloud.onClose(ui)
    if not (ui and ui.document and Cloud.enabled()) then return end
    local path = ui.document.file
    if type(path) ~= "string" or not Cloud.rolling(path) then return end
    local md5 = ui.doc_settings and ui.doc_settings:readSetting("partial_md5_checksum")
    local function look()
        if isOpen(path) then return end
        md5 = (type(md5) == "string" and md5 ~= "") and Cloud.fileMD5(path) or nil -- 1.4.37
        -- 1.3.43: the whole sync when it is due (it looks at this book too).
        if Cloud.autoSync(nil, "close") then return end
        if type(md5) == "string" and md5 ~= "" and require("aleph_sync_options").partOn("books") then
            Cloud.pull({ { path = path, md5 = md5 } })
        end
    end
    local queued, why = Cloud.pushMany(ui, { path }, function() look() end)
    -- 1.3.49: KOReader quitting (no background process then): sent at the next start.
    if not queued and why == "unavailable" then markDirty(path, true); return end
    -- (Nothing to send: a moment later, once the book is really closed.)
    if not queued then require("ui/uimanager"):scheduleIn(2, look) end
end

local looked = {}   -- path -> true once the open book's look reached Dropbox
local brought = {}  -- path -> the newest other-device state put in by a reload (1.3.42)
local lookFor

-- The book is open: what the other devices have for it, a little later (not
-- while the page is being drawn). Its position is offered, and (1.3.42) its
-- new highlights and notes: the book is closed and opened again with them
-- (KOReader's list of an open book's annotations is never edited from
-- outside).
function Cloud.onOpen(ui)
    if Cloud.booksPaused() then return end -- 1.4.6
    if not (ui and ui.document and Cloud.enabled()) then return end
    local path = ui.document.file
    if type(path) ~= "string" or not Cloud.rolling(path) then return end
    local UIManager = require("ui/uimanager")
    -- 1.3.30: 1.5 s after the book is ready (was 8 s: the crash logs of
    -- 23 Nov showed the offer 14 s after opening, 8 of them this wait). The
    -- look itself runs in a background process, so the page is not held up.
    looked[path] = nil
    try(function() Cloud.rememberNotes(ui) end)
    UIManager:scheduleIn(OPEN_LOOK_DELAY, function() lookFor(ui, path) end)
end

-- The open book closed and opened again, with the other device's highlights
-- and notes put in its sidecar while it was closed (and its place, when
-- `position` is "exact" or "approx").
function Cloud.bringIn(ui, path, snap, position)
    brought[path] = tonumber(snap.ts) or os.time()
    local reloaded = false
    if ui and type(ui.reloadDocument) == "function" then
        reloaded = try(function()
            ui:reloadDocument(function(file)
                local ok, err, why = pcall(Cloud.apply, file or path, snap, { closed = true, position = position or "keep" })
                if not ok then logger.warn("Aleph: cloud: bringing in failed:", err) end
                -- 1.3.944: said, and offered again.
                if not ok or why == "save failed" or why == "no backup" then
                    brought[path] = nil
                    try(function()
                        require("ui/uimanager"):show(require("ui/widget/infomessage"):new{
                            text = _("The changes from the other e-reader could not be saved. They will be tried again."), timeout = 5 })
                    end)
                end
            end, true)
        end)
    end
    if not reloaded then
        -- (A KOReader without reloadDocument: put in when the book is closed.)
        brought[path] = nil
        try(function()
            require("ui/uimanager"):show(require("ui/widget/infomessage"):new{
                text = _("Close the book and open it again to see them."), timeout = 4 })
        end)
    end
end

-- The look itself (1.3.37: also made again when Wi-Fi comes on, for a book
-- opened while it was off; looked[path] once a look has reached Dropbox).
lookFor = function(ui, path)
        local UIManager = require("ui/uimanager")
        if not (ui.document and ui.document.file == path) then return end
        local md5 = ui.doc_settings and ui.doc_settings:readSetting("partial_md5_checksum")
        if type(md5) ~= "string" or md5 == "" then return end
        -- 1.4.37: the file's own checksum (checked once per version of the file).
        md5 = Cloud.fileMD5(path)
        if not md5 then logger.warn("Aleph: cloud look: this book's checksum could not be checked against its file, no look now:", path); return end
        Cloud.identity(path, md5) -- the OPF read now (once per file), not in the pull
        Cloud.pull({ { path = path, md5 = md5 } }, function(ok)
            if ok then looked[path] = true end
        end, function(p, snap)
            if not (ui.document and ui.document.file == p) then return false end
            -- Just put in by a reload: nothing to offer again.
            if brought[p] and (tonumber(snap.ts) or 0) <= brought[p] then return false end
            local pos = snap.pos
            local meta = ui.doc_settings:readSetting("aleph_cloud") or {}
            local here = 0
            try(function() here = ui.rolling:getLastPercent() end)
            here = tonumber(here) or 0
            local mine, theirs = Cloud.identity(p, md5), Cloud.snapIdentity(snap)
            local offer_pos = type(pos) == "table" and type(pos.xpointer) == "string" and tonumber(pos.percent)
                    and (tonumber(pos.ts) or 0) > (tonumber(meta.pos_ts) or 0)
                    and math.abs(pos.percent - here) > OFFER_MARGIN
            -- The other copy's place points to the same text here only when
            -- that part of the two copies is the same; otherwise the
            -- percentage, said to be approximate.
            local exact = offer_pos and Cloud.placeOk(pos.xpointer, mine, theirs)
            local list = ui.annotation and ui.annotation.annotations
            local added, stuck, removed = Cloud.incoming(list, meta, snap, mine, theirs)
            local n = added + removed
            logger.info("Aleph: cloud look:", snap.label or snap.device or "?",
                type(pos) == "table" and tonumber(pos.percent) and math.floor(pos.percent * 100 + 0.5) .. "%" or "no place",
                offer_pos and (exact and "(same text)" or "(copies differ: approximate)") or "(no jump offered)",
                "- highlights/notes to bring in:", added, "- deleted there:", removed, "- in parts that differ:", stuck)
            local who = snap.label or _("Another device")
            local extra = ""
            if added > 0 then
                extra = "\n\n" .. T(_.ngettext("It also has %1 highlight or note that is not here yet.",
                    "It also has %1 highlights or notes that are not here yet.", added), added)
            end
            local removed_text = removed > 0 and T(_.ngettext("%1 highlight was deleted there.",
                "%1 highlights were deleted there.", removed), removed) or nil
            if removed_text then extra = extra .. "\n\n" .. removed_text end
            if stuck > 0 then
                extra = extra .. "\n\n" .. T(_.ngettext("%1 highlight is in a part of the book that differs between the two copies, so it stays there.",
                    "%1 highlights are in a part of the book that differs between the two copies, so they stay there.", stuck), stuck)
            end
            if offer_pos then
                local text = T(exact and _("%1 is at %2%.\nYou are at %3%.\n\nGo there?")
                        or _("%1 is at about %2%.\nYou are at %3%.\n\nThe two copies of this book are laid out differently, so the place is approximate. Go there?"),
                    who, math.floor(pos.percent * 100 + 0.5), math.floor(here * 100 + 0.5)) .. extra
                local function go()
                    if n > 0 then
                        Cloud.bringIn(ui, p, snap, exact and "exact" or "approx")
                    elseif exact then
                        try(function() ui.rolling:onGotoXPointer(pos.xpointer) end)
                    else
                        try(function()
                            ui:handleEvent(require("ui/event"):new("GotoPercent", pos.percent * 100))
                        end)
                    end
                end
                if n > 0 then
                    UIManager:show(require("ui/widget/multiconfirmbox"):new{
                        text = text,
                        choice1_text = _("Highlights only"),
                        choice1_callback = function() Cloud.bringIn(ui, p, snap, "keep") end,
                        choice2_text = _("Go"),
                        choice2_callback = go,
                    })
                else
                    UIManager:show(require("ui/widget/confirmbox"):new{ text = text, ok_text = _("Go"), ok_callback = go })
                end
            elseif n > 0 then
                local what
                if added > 0 then
                    what = T(_.ngettext("%1 has %2 highlight or note for this book that is not here yet.",
                        "%1 has %2 highlights or notes for this book that are not here yet.", added), who, added)
                    if removed_text then what = what .. "\n\n" .. removed_text end
                else
                    what = T(_.ngettext("%1 deleted %2 highlight in this book.", "%1 deleted %2 highlights in this book.", removed), who, removed)
                end
                UIManager:show(require("ui/widget/confirmbox"):new{
                    text = what .. "\n\n" .. (added > 0 and _("Bring them in? The book closes and opens again for a moment.")
                        or _("Do the same here? The book closes and opens again for a moment.")),
                    ok_text = _("Bring in"),
                    ok_callback = function() Cloud.bringIn(ui, p, snap, "keep") end,
                })
            end
            return false -- otherwise the rest of the file is put in when the book is closed
        end, { every = 0.5, log = path:match("([^/]+)$") })
end

-- 1.3.47: the open book's look, for Sync (syncAll) tapped while reading.
function Cloud.lookOpen(ui, path)
    if Cloud.booksPaused() then return end -- 1.4.6
    return lookFor(ui, path)
end

-- Aleph modification, 2026-11-24 (1.3.37): a book left open when the
-- Kindle went to sleep was never sent (Dark Rise at 40% on the Colorsoft,
-- not offered on the Paperwhite the next morning).
--
-- Going to sleep with a book open: its place goes up now when Wi-Fi is on;
-- otherwise it waits for Wi-Fi (below).
function Cloud.onSuspend(ui)
    if not (ui and ui.document and Cloud.enabled()) then return end
    local path = ui.document.file
    if type(path) ~= "string" or not Cloud.rolling(path) then return end
    local online = false
    pcall(function() online = require("ui/network/manager"):isConnected() and true or false end)
    if online then
        Cloud.pushMany(ui, { path })
    else
        markDirty(path, true)
    end
end

-- Wi-Fi came on: books waiting to go up (and the open one, if it waits or
-- moved) are sent, and a book opened while offline gets its look at Dropbox
-- now, with the jump offer. At most once every 20 s (the reader and the file
-- browser both hear it).
local last_connected = 0
function Cloud.onNetworkConnected(ui)
    if not Cloud.enabled() then return end
    local now = os.time()
    if now - last_connected < 20 then return end
    last_connected = now
    local UIManager = require("ui/uimanager")
    -- A few seconds for the connection to settle.
    UIManager:scheduleIn(3, function()
        local paths = pendingPaths()
        local open = ui and ui.document and ui.document.file
        if type(open) == "string" and Cloud.rolling(open) then
            local dirty = State.readSetting("aleph_cloud_dirty")
            if type(dirty) == "table" and dirty[open] then table.insert(paths, 1, open) end
        end
        if type(open) == "string" and Cloud.rolling(open) and not looked[open] and not Cloud.booksPaused() then
            lookFor(ui, open)
        end
        -- 1.3.43: the whole sync, when due (it sends what waits first).
        if Cloud.autoSync(ui, "wifi") then return end
        if #paths > 0 then Cloud.pushMany(ui, paths) end
    end)
end

-- 1.3.966: work folders left behind by a sync that was cut off (the e-reader
-- slept or restarted): the ones over a day old go. A folder of a sync running
-- now is named with the time it began, so it is never that old.
function Cloud.cleanOldWork()
    try(function()
        local lfs = require("libs/libkoreader-lfs")
        local util = require("util")
        local now = os.time()
        for _i, sub in ipairs({ "in", "out" }) do
            local base = tmpdir() .. "/" .. sub
            if lfs.attributes(base, "mode") == "directory" then
                for name in lfs.dir(base) do
                    local t = tonumber(name:match("^(%d+)%-"))
                    if t and now - t > 86400 then pcall(util.purgeDir, base .. "/" .. name) end
                end
            end
        end
    end)
end

-- 1.3.57: what a small Dropbox job of another part of Aleph needs (the goals,
-- aleph_goal_sync.lua): the kept access token, a new one, the folder.
Cloud.access = {
    kept = keptToken, keep = keepToken, tokenFor = tokenFor, base = baseOf,
    folder = FOLDER, dir = tmpdir,
    -- 1.4.84: the client for a server (Dropbox or WebDAV).
    api = function(server) return Cloud.apiFor(server) end,
}

return Cloud
