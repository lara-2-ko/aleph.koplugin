-- Aleph modification, 2026-12-05: is there a newer release of Aleph?
-- Aleph modification, 2026-12-13 (1.5.1): and, when asked, install it.
--[[--
Settings > About > Check for updates (1.3.951). Only when tapped: the latest
release's number is read from Aleph's page on GitHub and compared with this
one. Nothing about the e-reader or its books is sent.

1.5.1: when the release is newer and carries aleph.koplugin.zip, Aleph offers
to install it. Only after a tap on Install: the zip is downloaded (from GitHub
only), checked (size and SHA-256 as GitHub gives them; every file inside
aleph.koplugin/; its _meta.lua names a newer version), unpacked next to this
folder as <folder>.new, and only then swapped in. The folder in use is kept
as <folder>.previous until the next update (KOReader loads only folders whose
name ends in .koplugin, so neither is loaded). Settings, library and sync data
live in KOReader's settings folder, not here: they stay. Anything that fails
leaves the installed Aleph as it was.

    Update.run()                    ask, then say what was found
    Update.newer(a, b)              pure (tests): is version a newer than b
    Update.read(status, body)       pure (tests): the answer as a result
    Update.said(result, installed)  pure (tests): the words shown
    Update.asset(body)              pure (tests): the zip's url, size, SHA-256
    Update.safeHop(url)             pure (tests): a download redirect allowed
    Update.checkNames(names)        pure (tests): the zip holds only Aleph
    Update.verify(path, zip)        the downloaded file is the one GitHub has
    Update.install(zip, dir, installed)  unpack, then swap the folder in
    Update.failed(why)              pure (tests): the words for a failure
]]

local _ = require("aleph_gettext")
local T = require("ffi/util").template
local try = require("aleph_try").call

local Update = {}

Update.LATEST = "https://api.github.com/repos/lara-2-ko/aleph.koplugin/releases/latest"
Update.PAGE = "github.com/lara-2-ko/aleph.koplugin/releases"
Update.TOP = "aleph.koplugin/" -- the zip's top folder, as the install guides say
-- This plugin's folder (where this file is).
Update.DIR = tostring(debug.getinfo(1, "S").source):match("^@(.*)/[^/]*$") or "."

-- What install needs from KOReader; tests put their own here.
Update.fs = {
    archiver = function() return require("ffi/archiver") end,
    makePath = function(p) return require("util").makePath(p) end,
    purge = function(p) return require("ffi/util").purgeDir(p) end,
    exists = function(p) local f = io.open(p .. "/_meta.lua", "rb"); if f then f:close(); return true end return false end,
    isDir = function(p)
        local ok, lfs = pcall(require, "libs/libkoreader-lfs")
        if not ok then ok, lfs = pcall(require, "lfs") end
        return ok and lfs and lfs.attributes(p, "mode") == "directory" or false
    end,
}

local function parts(v)
    local out = {}
    for n in tostring(v or ""):gsub("^%s*[vV]", ""):match("^[%d%.]*"):gmatch("%d+") do out[#out + 1] = tonumber(n) end
    return out
end

function Update.newer(a, b)
    local x, y = parts(a), parts(b)
    for i = 1, math.max(#x, #y) do
        local p, q = x[i] or 0, y[i] or 0
        if p ~= q then return p > q end
    end
    return false
end

-- A download may go to GitHub and to GitHub's file servers only.
function Update.safeHop(url)
    local host = tostring(url or ""):match("^https://([^/:?#]+)[/:]")
    if not host then return false end
    host = host:lower()
    local tail = ".githubusercontent.com"
    return host == "github.com" or (#host > #tail and host:sub(-#tail) == tail)
end

-- The release's aleph.koplugin.zip: { url, size, sha256 } or nil.
function Update.asset(body)
    body = tostring(body or "")
    local s = body:find('"name"%s*:%s*"aleph%.koplugin%.zip"')
    if not s then return nil end
    local e, _e, url = body:find('"browser_download_url"%s*:%s*"([^"\\]+)"', s)
    if not url or not url:match("^https://github%.com/lara%-2%-ko/aleph%.koplugin/releases/download/[^/]+/aleph%.koplugin%.zip$") then
        return nil
    end
    local seg = body:sub(s, e)
    local sha = seg:match('"digest"%s*:%s*"sha256:(%x+)"')
    return { url = url, size = tonumber(seg:match('"size"%s*:%s*(%d+)')), sha256 = sha and #sha == 64 and sha:lower() or nil }
end

-- The server's answer: { version, date, zip } or { error }.
function Update.read(status, body)
    if status == 404 then return { error = "none" } end
    if status == 403 or status == 429 then return { error = "busy" } end
    if status ~= 200 then return { error = "unreachable" } end
    -- A few fields are enough: no need to build the whole answer in memory.
    local tag = tostring(body or ""):match('"tag_name"%s*:%s*"([^"\\]+)"')
    if not tag or #parts(tag) == 0 then return { error = "unreadable" } end
    return { version = (tag:gsub("^[vV]", "")), date = tostring(body):match('"published_at"%s*:%s*"(%d%d%d%d%-%d%d%-%d%d)'),
        zip = Update.asset(body) }
end

function Update.said(result, installed)
    result = result or {}
    if result.error == "none" then return _("No release has been published yet.") end
    if result.error == "busy" then return _("GitHub is not answering just now. Try again in an hour.") end
    if result.error == "unreadable" then return _("GitHub's answer could not be read.") end
    if result.error or not result.version then return _("GitHub could not be reached. Check the Wi-Fi and try again.") end
    local latest = result.version
    if Update.newer(latest, installed) then
        local first = T(_("Aleph %1 is available. You have %2."), latest, installed) .. "\n\n"
        if result.zip then
            return first .. _("Install it now? Your settings, library and sync stay as they are. KOReader restarts at the end.")
        end
        return first .. T(_("Nothing was installed. Get it from %1"), Update.PAGE)
    end
    if Update.newer(installed, latest) then
        return T(_("You have %1, newer than the latest release (%2)."), installed, latest)
    end
    return T(_("Aleph %1 is the latest release."), installed)
end

function Update.failed(why)
    if why == "download" then return _("The download did not finish. Nothing was changed. Try again on a steadier Wi-Fi.") end
    if why == "damaged" then return _("The downloaded file is not a complete Aleph release. Nothing was changed.") end
    if why == "older" then return _("The downloaded file is not newer than this Aleph. Nothing was changed.") end
    return T(_("Aleph's folder could not be written. Nothing was changed. Install the update by hand from %1"), Update.PAGE)
end

-- Every entry under aleph.koplugin/, none leaving it, the two files KOReader
-- needs there.
function Update.checkNames(names)
    local has = {}
    if type(names) ~= "table" or #names == 0 then return false end
    for _i, n in ipairs(names) do
        n = tostring(n)
        if n:sub(1, #Update.TOP) ~= Update.TOP or n:find("\\", 1, true) or n:find("\0", 1, true)
            or ("/" .. n .. "/"):find("/%.%.?/") then
            return false
        end
        has[n] = true
    end
    return has[Update.TOP .. "_meta.lua"] and has[Update.TOP .. "main.lua"] or false
end

function Update.metaVersion(text)
    return tostring(text or ""):match('version%s*=%s*"([^"]+)"')
end

-- The file has the size and SHA-256 GitHub gave for it (each when given).
function Update.verify(path, zip)
    local fh = io.open(path, "rb")
    if not fh then return "download" end
    local okh, sha2 = pcall(require, "ffi/sha2")
    local append = zip.sha256 and okh and type(sha2) == "table" and type(sha2.sha256) == "function"
        and (function() local ok, a = pcall(sha2.sha256); return ok and type(a) == "function" and a or nil end)()
    local size = 0
    while true do
        local chunk = fh:read(65536)
        if not chunk then break end
        size = size + #chunk
        if append then append(chunk) end
    end
    fh:close()
    if size == 0 or (zip.size and size ~= zip.size) then return "damaged" end
    if append then
        local got = append()
        if type(got) == "string" and got:lower() ~= zip.sha256 then return "damaged" end
    elseif zip.sha256 then
        pcall(function() require("logger").warn("Aleph: update: SHA-256 not checked (no sha2 here)") end)
    end
    return nil
end

-- Unpacks the zip next to dir and swaps it in. nil, or why it failed.
function Update.install(zip_path, dir, installed)
    local fs = Update.fs
    local A = fs.archiver()
    local arc = A.Reader:new()
    if not arc:open(zip_path) then return "damaged" end
    local files, names = {}, {}
    for entry in arc:iterate() do
        local name = tostring(entry.path or "")
        if entry.mode == "file" then
            files[#files + 1] = name; names[#names + 1] = name
        elseif entry.mode == "directory" then
            names[#names + 1] = (name:gsub("/*$", "/"))
        else
            arc:close(); return "damaged" -- links and the like: not in a release
        end
    end
    local ZipRead = require("aleph_zip_read")
    local version = Update.metaVersion(ZipRead.extract(arc, Update.TOP .. "_meta.lua"))
    if not Update.checkNames(names) then arc:close(); return "damaged" end
    if not version or not Update.newer(version, installed) then arc:close(); return "older" end
    local new, previous = dir .. ".new", dir .. ".previous"
    if fs.isDir(new) then pcall(fs.purge, new) end
    for _i, name in ipairs(files) do
        local data = ZipRead.extract(arc, name)
        if type(data) ~= "string" then arc:close(); pcall(fs.purge, new); return "damaged" end
        local out = new .. "/" .. name:sub(#Update.TOP + 1)
        pcall(fs.makePath, out:match("^(.*)/[^/]*$"))
        local fh = io.open(out, "wb")
        local ok = fh and fh:write(data) and true
        if fh then ok = fh:close() and ok end
        if not ok then arc:close(); pcall(fs.purge, new); return "write" end
    end
    arc:close()
    if not fs.exists(new) then pcall(fs.purge, new); return "write" end
    if fs.isDir(previous) then pcall(fs.purge, previous) end
    if fs.isDir(previous) or not os.rename(dir, previous) then pcall(fs.purge, new); return "write" end
    if not os.rename(new, dir) then
        os.rename(previous, dir) -- back as it was
        pcall(fs.purge, new)
        return "write"
    end
    return nil, version
end

-- In the background process: one request.
local function ask()
    local ltn12, socketutil = require("ltn12"), require("socketutil")
    local body = {}
    socketutil:set_timeout(10, 20)
    local ok, code = pcall(function()
        local _r, status = require("aleph_https").request{
            url = Update.LATEST, method = "GET", sink = ltn12.sink.table(body),
            headers = { ["User-Agent"] = "Aleph-KOReader (update check)", ["Accept"] = "application/vnd.github+json" },
        }
        return status
    end)
    socketutil:reset_timeout()
    return Update.read(ok and code or nil, table.concat(body))
end

-- In the background process: download (redirects to GitHub's file servers
-- only), check, install. { version } or { error }.
local function fetch(zip, part)
    local ltn12, socketutil = require("ltn12"), require("socketutil")
    socketutil:set_timeout(20, 300)
    local url, code = zip.url, nil
    for _hop = 0, 5 do
        local fh = io.open(part, "wb")
        if not fh then code = "write"; break end
        local ok, st, h = pcall(function()
            local _r, s, hh = require("aleph_https").request{
                url = url, method = "GET", sink = ltn12.sink.file(fh), redirect = false,
                headers = { ["User-Agent"] = "Aleph-KOReader (update)", ["Accept"] = "application/octet-stream" },
            }
            return s, hh
        end)
        pcall(function() fh:close() end) -- (the sink closes it at the end of a body)
        if not ok then code = nil; break end
        code = st
        local loc = type(h) == "table" and (h.location or h.Location)
        if (st == 301 or st == 302 or st == 303 or st == 307 or st == 308) and loc then
            if not Update.safeHop(loc) then code = nil; break end
            url = loc
        else
            break
        end
    end
    socketutil:reset_timeout()
    if code == "write" then return { error = "write" } end
    if code ~= 200 then return { error = "download" } end
    local bad = Update.verify(part, zip)
    if bad then return { error = bad } end
    local why, version = Update.install(part, Update.DIR, require("aleph_prefs").VERSION)
    return why and { error = why } or { version = version }
end

local running = false
local function toast(msg)
    try(function() require("aleph_toast").show(msg, { timeout = 3 }) end)
end

local function cacheDir()
    local dir = require("datastorage"):getDataDir() .. "/cache/aleph"
    try(function() require("util").makePath(dir) end)
    return dir
end

local function restart(version)
    local UIManager = require("ui/uimanager")
    local text = T(_("Aleph %1 is installed. KOReader needs to restart to start it."), version)
    local can = false
    try(function() can = require("device"):canRestart() and UIManager.restartKOReader ~= nil end)
    if can then
        UIManager:show(require("ui/widget/confirmbox"):new{
            text = text, ok_text = _("Restart now"), cancel_text = _("Later"),
            ok_callback = function() UIManager:restartKOReader() end,
        })
    else
        UIManager:show(require("ui/widget/infomessage"):new{ text = text .. "\n\n" .. _("Please close KOReader and open it again.") })
    end
end

function Update.download(zip)
    if running then return end
    local Job, File = require("aleph_job"), require("aleph_file")
    if not Job.available() then return end
    local dir = cacheDir()
    local out, part = dir .. "/update-install.lua", dir .. "/aleph-update.zip"
    os.remove(out)
    local pid = Job.start(function()
        local ok, res = pcall(fetch, zip, part)
        os.remove(part)
        File.write(out, ok and res or { error = "write", why = tostring(res) })
    end, { name = "update install", deadline = 360 })
    if not pid then toast(_("The download could not start. Try again in a moment.")); return end
    running = true
    toast(_("Downloading Aleph…"))
    Job.watch(pid, { every = 1, timeout = 400, deadline = 360, on_done = function(late)
        running = false
        local result = File.read(out) or { error = late and "download" or "write" }
        os.remove(out); os.remove(part)
        require("logger").info("Aleph: update install:", result.error or result.version, result.why or "")
        if result.version then return restart(result.version) end
        require("ui/uimanager"):show(require("ui/widget/infomessage"):new{ text = Update.failed(result.error) })
    end })
end

function Update.run()
    if running then return end
    local online = false
    try(function() online = require("ui/network/manager"):isConnected() and true or false end)
    if not online then toast(_("Connect to Wi-Fi first.")); return end
    local Job, File = require("aleph_job"), require("aleph_file")
    if not Job.available() then return end
    local out = cacheDir() .. "/update-check.lua"
    os.remove(out)
    local pid = Job.start(function()
        local ok, res = pcall(ask)
        File.write(out, ok and res or { error = "unreachable" })
    end, { name = "update check", deadline = 45 })
    if not pid then toast(_("The check could not start. Try again in a moment.")); return end
    running = true
    toast(_("Checking for updates…"))
    Job.watch(pid, { every = 1, timeout = 60, deadline = 45, on_done = function(late)
        running = false
        local result = File.read(out) or { error = "unreachable" }
        os.remove(out)
        local installed = require("aleph_prefs").VERSION
        require("logger").info("Aleph: update check:", late and "took too long" or result.error or result.version, "installed", installed)
        local UIManager = require("ui/uimanager")
        if result.zip and Update.newer(result.version, installed) then
            UIManager:show(require("ui/widget/confirmbox"):new{
                text = Update.said(result, installed), ok_text = _("Install"), cancel_text = _("Not now"),
                ok_callback = function() Update.download(result.zip) end,
            })
            return
        end
        UIManager:show(require("ui/widget/infomessage"):new{ text = Update.said(result, installed) })
    end })
end

return Update
