-- Aleph modification, 2026-12-05: is there a newer release of Aleph?
--[[--
Settings > About > Check for updates (1.3.951). Only when tapped: the latest
release's number is read from Aleph's page on GitHub and compared with this
one. Nothing is downloaded or installed, and nothing about the e-reader or
its books is sent.

    Update.run()                    ask, then say what was found
    Update.newer(a, b)              pure (tests): is version a newer than b
    Update.read(status, body)       pure (tests): the answer as a result
    Update.said(result, installed)  pure (tests): the words shown
]]

local _ = require("aleph_gettext")
local T = require("ffi/util").template
local try = require("aleph_try").call

local Update = {}

Update.LATEST = "https://api.github.com/repos/lara-2-ko/aleph.koplugin/releases/latest"
Update.PAGE = "github.com/lara-2-ko/aleph.koplugin/releases"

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

-- The server's answer: { version, date } or { error }.
function Update.read(status, body)
    if status == 404 then return { error = "none" } end
    if status == 403 or status == 429 then return { error = "busy" } end
    if status ~= 200 then return { error = "unreachable" } end
    -- Two fields are enough: no need to build the whole answer in memory.
    local tag = tostring(body or ""):match('"tag_name"%s*:%s*"([^"\\]+)"')
    if not tag or #parts(tag) == 0 then return { error = "unreadable" } end
    return { version = (tag:gsub("^[vV]", "")), date = tostring(body):match('"published_at"%s*:%s*"(%d%d%d%d%-%d%d%-%d%d)') }
end

function Update.said(result, installed)
    result = result or {}
    if result.error == "none" then return _("No release has been published yet.") end
    if result.error == "busy" then return _("GitHub is not answering just now. Try again in an hour.") end
    if result.error == "unreadable" then return _("GitHub's answer could not be read.") end
    if result.error or not result.version then return _("GitHub could not be reached. Check the Wi-Fi and try again.") end
    local latest = result.version
    if Update.newer(latest, installed) then
        return T(_("Aleph %1 is available. You have %2."), latest, installed) .. "\n\n"
            .. T(_("Nothing was installed. Get it from %1"), Update.PAGE)
    end
    if Update.newer(installed, latest) then
        return T(_("You have %1, newer than the latest release (%2)."), installed, latest)
    end
    return T(_("Aleph %1 is the latest release."), installed)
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

local running = false
local function toast(msg)
    try(function() require("aleph_toast").show(msg, { timeout = 3 }) end)
end

function Update.run()
    if running then return end
    local online = false
    try(function() online = require("ui/network/manager"):isConnected() and true or false end)
    if not online then toast(_("Connect to Wi-Fi first.")); return end
    local Job, File = require("aleph_job"), require("aleph_file")
    if not Job.available() then return end
    local dir = require("datastorage"):getDataDir() .. "/cache/aleph"
    try(function() require("util").makePath(dir) end)
    local out = dir .. "/update-check.lua"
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
        require("ui/uimanager"):show(require("ui/widget/infomessage"):new{ text = Update.said(result, installed) })
    end })
end

return Update
