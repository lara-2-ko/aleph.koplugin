-- Aleph modification, 2026-12-05: would each server pass a certificate check?
--[[--
Aleph checks the server's certificate on its secure connections
(aleph_https.lua, 1.3.932). This says which servers this e-reader accepts:
a connection to each, with the certificate and its name checked, and closed
at once. Nothing is asked of the server and no password or sign-in is sent.
Nothing else changes.

    TLS.run()                      Settings > About > Check secure connections
    TLS.nameMatches(host, names)   pure (tests)

The results are shown and written to crash.log ("Aleph: secure check").
Calibre-Web's and a custom AI server's addresses are not written.
]]

local _ = require("aleph_gettext")
local try = require("aleph_try").call

local TLS = {}

-- Where a list of certificate authorities may be (the e-reader's, or
-- KOReader's).
TLS.BUNDLES = {
    "data/ca-bundle.crt",
    "/etc/ssl/certs/ca-certificates.crt",
    "/etc/pki/tls/certs/ca-bundle.crt",
    "/etc/ssl/cert.pem",
    "/etc/ssl/ca-bundle.pem",
    "/etc/pki/tls/cert.pem",
}
TLS.DIRS = { "/etc/ssl/certs", "/etc/pki/tls/certs" }
TLS.TIMEOUT = 8

-- Whether one of the certificate's names is this host: the same, or
-- "*.domain" for one label before the domain.
function TLS.nameMatches(host, names)
    host = tostring(host or ""):lower():gsub("%.$", "")
    for _i, name in ipairs(names or {}) do
        local n = tostring(name):lower():gsub("%.$", "")
        if n == host then return true end
        local rest = n:match("^%*(%..+%..+)$")
        if rest and host:sub(-#rest) == rest then
            local first = host:sub(1, #host - #rest)
            if first ~= "" and not first:find(".", 1, true) then return true end
        end
    end
    return false
end

local function hostPort(url)
    local host = tostring(url or ""):match("^[Hh][Tt][Tt][Pp][Ss]://([^/?#]+)")
    if not host then return nil end
    host = host:gsub("^.*@", "")
    local h, p = host:match("^(.-):(%d+)$")
    return (h or host):lower(), tonumber(p) or 443
end
TLS.hostPort = hostPort

-- The servers to try: { label, host, port, private (host not written) }.
function TLS.targets()
    local out = {}
    local function add(label, url, private)
        local host, port = hostPort(url)
        if host then out[#out + 1] = { label = label, host = host, port = port, private = private } end
    end
    try(function() add("Calibre-Web", require("aleph_cweb").rootURL(), true) end)
    add("Dropbox (api)", "https://api.dropboxapi.com")
    add("Dropbox (files)", "https://content.dropboxapi.com")
    add("Dropbox (sign-in)", "https://api.dropbox.com")
    add("Goodreads", "https://www.goodreads.com")
    try(function()
        local c = require("aleph_xr_ai").config()
        if c.provider == "custom" then add("AI (custom)", c.url, true)
        elseif c.key ~= "" then
            local url = ({ anthropic = "https://api.anthropic.com", gemini = "https://generativelanguage.googleapis.com",
                openai = "https://api.openai.com" })[c.provider]
            if url then add("AI (" .. c.provider .. ")", url) end
        end
    end)
    add("Weather", "https://api.open-meteo.com")
    add("Weather (places)", "https://geocoding-api.open-meteo.com")
    add("Open Library", "https://openlibrary.org")
    add("Open Library (pictures)", "https://covers.openlibrary.org")
    add("Wikipedia", "https://en.wikipedia.org")
    return out
end

-- One connection. verify "peer" or "none". Returns the connection after the
-- handshake, or nil, stage ("connect" | "handshake"), error.
local function connect(t, verify, where)
    local socket, ssl = require("socket"), require("ssl")
    local sock = socket.tcp()
    sock:settimeout(TLS.TIMEOUT)
    local ok, err = sock:connect(t.host, t.port)
    if not ok then sock:close(); return nil, "connect", err end
    local params = { mode = "client", protocol = "any", options = "all", verify = verify }
    if where then params[where.key] = where.path end
    local conn, werr = ssl.wrap(sock, params)
    if not conn then sock:close(); return nil, "handshake", werr end
    conn:settimeout(TLS.TIMEOUT)
    pcall(function() conn:sni(t.host) end)
    local done, herr = conn:dohandshake()
    if not done then conn:close(); return nil, "handshake", herr end
    return conn
end

-- The names the certificate is for.
local function certNames(conn)
    local names = {}
    try(function()
        local san = conn:getpeercertificate():extensions()["2.5.29.17"]
        for _i, kind in ipairs({ "dNSName", "iPAddress" }) do
            for _j, n in ipairs(san and san[kind] or {}) do names[#names + 1] = n end
        end
    end)
    return names
end

TLS.certNames = certNames

-- One server with one list of authorities: "pass", "name", "refused" or
-- "unreachable", and a word on why.
function TLS.try(t, where)
    local conn, stage, err = connect(t, "peer", where)
    if conn then
        local names = certNames(conn)
        conn:close()
        if TLS.nameMatches(t.host, names) then return "pass" end
        return "name", #names == 0 and "no names read from the certificate" or "the certificate is for another name"
    end
    if stage == "connect" then return "unreachable", tostring(err) end
    -- Refused, or something else wrong with the connection: seen without
    -- the check.
    local plain, _s, perr = connect(t, "none", where)
    if not plain then return "unreachable", tostring(perr or err) end
    local why = tostring(err)
    try(function()
        local ok, errors = plain:getpeerverification()
        if not ok and type(errors) == "table" then
            local said, seen = {}, {}
            for _k, list in pairs(errors) do
                for _i, e in ipairs(type(list) == "table" and list or { list }) do
                    if not seen[e] then seen[e] = true; said[#said + 1] = tostring(e) end
                end
            end
            if #said > 0 then why = table.concat(said, "; ") end
        end
    end)
    plain:close()
    return "refused", why
end

-- The lists of authorities this e-reader has.
function TLS.authorities()
    local lfs = require("libs/libkoreader-lfs")
    local out = {}
    for _i, p in ipairs(TLS.BUNDLES) do
        if lfs.attributes(p, "mode") == "file" then out[#out + 1] = { key = "cafile", path = p } end
    end
    for _i, p in ipairs(TLS.DIRS) do
        if lfs.attributes(p, "mode") == "directory" then out[#out + 1] = { key = "capath", path = p } end
    end
    return out
end

-- Every server with the lists in turn, until one passes. In the background
-- process. attempt(t, where) is TLS.try (tests pass their own).
function TLS.checkAll(targets, lists, attempt)
    local results = {}
    for i, t in ipairs(targets) do
        local best = { label = t.label, host = (not t.private) and t.host or nil, state = "refused", why = "no list of authorities on this e-reader" }
        for _i, where in ipairs(lists) do
            local state, why = attempt(t, where)
            best.state, best.why = state, why
            if state == "pass" then best.with = where.path end
            if state == "pass" or state == "unreachable" or state == "name" then break end
        end
        results[i] = best
    end
    return results
end

local SAID = {
    pass = function() return _("passes") end,
    name = function() return _("certificate for another name") end,
    refused = function() return _("certificate not accepted") end,
    unreachable = function() return _("could not connect") end,
}

local running = false
local function toast(msg)
    try(function() require("aleph_toast").show(msg, { timeout = 3 }) end)
end

function TLS.run()
    if running then return end
    local online = false
    try(function() online = require("ui/network/manager"):isConnected() and true or false end)
    if not online then toast(_("Connect to Wi-Fi first.")); return end
    local Job, File = require("aleph_job"), require("aleph_file")
    if not Job.available() then return end
    local logger = require("logger")
    local targets, lists = TLS.targets(), TLS.authorities()
    local dir = require("datastorage"):getDataDir() .. "/cache/aleph"
    try(function() require("util").makePath(dir) end)
    local result = dir .. "/tls-check.lua"
    os.remove(result)
    local pid = Job.start(function()
        local ok, res = pcall(TLS.checkAll, targets, lists, function(t, where)
            local ok_t, state, why = pcall(TLS.try, t, where)
            if ok_t then return state, why end
            return "refused", "the check itself failed: " .. tostring(state)
        end)
        File.write(result, ok and { results = res } or { error = tostring(res) })
    end, { name = "secure connection check" })
    if not pid then toast(_("The check could not start. Try again in a moment.")); return end
    running = true
    toast(_("Checking secure connections. This can take a few minutes."))
    Job.watch(pid, { every = 1, timeout = 600, on_done = function(late)
        running = false
        local r = File.read(result) or {}
        os.remove(result)
        local names = {}
        for _i, w in ipairs(lists) do names[#names + 1] = w.path end
        logger.warn("Aleph: secure check:", os.date("%Y-%m-%d %H:%M"), "lists of authorities:",
            #names > 0 and table.concat(names, ", ") or "none")
        if late or type(r.results) ~= "table" then
            logger.warn("Aleph: secure check did not finish:", late and "took too long" or r.error or "no answer")
            toast(_("The check did not finish. Try again."))
            return
        end
        local lines = {}
        for _i, x in ipairs(r.results) do
            logger.warn("Aleph: secure check:", x.label, x.host or "", "-", x.state, x.with or "", x.why or "")
            lines[#lines + 1] = x.label .. ": " .. (SAID[x.state] or SAID.refused)()
        end
        local UIManager = require("ui/uimanager")
        UIManager:show(require("ui/widget/infomessage"):new{
            text = _("Secure connections") .. "\n\n" .. table.concat(lines, "\n") .. "\n\n" .. _("The details are in crash.log. Nothing was changed."),
        })
    end })
end

return TLS
