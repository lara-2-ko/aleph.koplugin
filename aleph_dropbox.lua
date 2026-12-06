--[[--
Aleph's own small Dropbox client (1.3.22).

KOReader's Dropbox code is no longer reachable from a plugin: current builds
keep it in a private table inside the Cloud storage plugin's provider file,
which the plugin loads with dofile(), not require(). Its shape also changed
between builds. So Aleph talks to Dropbox's HTTP API itself, using only the
libraries every KOReader has (ssl.https, ltn12, json, mime). It is meant to
run in the background process (aleph_job.lua), never on KOReader's own loop.

All functions use DOT syntax. Each returns nil / false (plus a reason) on
failure and never raises on a bad connection.

    D.getAccessToken(refresh_token, key_colon_secret)  -> token | nil, why
    D.createFolder(path, token)                        -> true | false, why  (true if it exists)
    D.listFolder(path, token)                          -> entries | nil, why (nil, "not_found" if none)
    D.uploadFile(folder, token, local_file)            -> http code, why
    D.downloadFile(remote_path, token, local_file)     -> http code, why
]]

local ltn12 = require("ltn12")
local JSON = require("json")

local D = {}

local TIMEOUT = 20

local function https()
    return require("aleph_https")
end

local function setTimeout()
    local ok, socketutil = pcall(require, "socketutil")
    if ok and socketutil and socketutil.set_timeout then
        -- 1.3.53: D.TOTAL_TIMEOUT longer for the statistics file (a few MB:
        -- the Paperwhite's downloads of it ended "closed" at 60 s, 24 Nov).
        socketutil:set_timeout(TIMEOUT, D.TOTAL_TIMEOUT or 60)
        return function() socketutil:reset_timeout() end
    end
    return function() end
end

-- Dropbox wants the Dropbox-API-Arg header as ASCII: non-ASCII characters
-- must be sent as \uXXXX. (KOReader runs LuaJIT: Lua 5.1 syntax, no utf8 library.)
local function asciiJson(t)
    local s = JSON.encode(t)
    return (s:gsub("[\194-\244][\128-\191]+", function(seq)
        local b = { seq:byte(1, -1) }
        local cp
        if #b == 2 then
            cp = (b[1] % 32) * 64 + (b[2] % 64)
        elseif #b == 3 then
            cp = (b[1] % 16) * 4096 + (b[2] % 64) * 64 + (b[3] % 64)
        elseif #b == 4 then
            cp = (b[1] % 8) * 262144 + (b[2] % 64) * 4096 + (b[3] % 64) * 64 + (b[4] % 64)
        else
            return seq
        end
        if cp >= 0x10000 then
            cp = cp - 0x10000
            return string.format("\\u%04x\\u%04x", 0xD800 + math.floor(cp / 1024), 0xDC00 + cp % 1024)
        end
        return string.format("\\u%04x", cp)
    end))
end

local function clean(path)
    path = tostring(path or "")
    if path == "/" then return "" end
    path = path:gsub("/+$", "")
    if path ~= "" and path:sub(1, 1) ~= "/" then path = "/" .. path end
    return path
end

-- One request. Returns code, body (string, or nil when sunk to a file).
local function request(opts)
    local reset = setTimeout()
    local chunks = {}
    local sink = opts.sink or ltn12.sink.table(chunks)
    local ok, res, code, headers = pcall(function()
        return https().request{
            url = opts.url,
            method = "POST",
            headers = opts.headers,
            source = opts.source,
            sink = sink,
        }
    end)
    reset()
    if not ok then return nil, tostring(res) end
    if not res then return nil, tostring(code) end
    return tonumber(code), (not opts.sink) and table.concat(chunks) or nil, headers
end

local function rpc(endpoint, token, args)
    local body = JSON.encode(args)
    local code, text = request{
        url = "https://api.dropboxapi.com/2/" .. endpoint,
        headers = {
            ["Authorization"] = "Bearer " .. token,
            ["Content-Type"] = "application/json",
            ["Content-Length"] = tostring(#body),
        },
        source = ltn12.source.string(body),
    }
    if not code then return nil, text end
    local ok, decoded = pcall(JSON.decode, text or "")
    return code, ok and decoded or nil, text
end

function D.getAccessToken(refresh_token, key_colon_secret)
    if type(refresh_token) ~= "string" or refresh_token == "" then return nil, "no refresh token" end
    if type(key_colon_secret) ~= "string" or key_colon_secret == "" then return nil, "no app key" end
    local body = "grant_type=refresh_token&refresh_token=" .. refresh_token
    local code, text = request{
        url = "https://api.dropbox.com/oauth2/token",
        headers = {
            ["Authorization"] = "Basic " .. require("mime").b64(key_colon_secret),
            ["Content-Type"] = "application/x-www-form-urlencoded",
            ["Content-Length"] = tostring(#body),
        },
        source = ltn12.source.string(body),
    }
    if code ~= 200 then
        -- 1.3.46: Dropbox's reason too (invalid_grant: the sign-in was withdrawn or replaced).
        local reason = type(text) == "string" and (text:match('"error_description"%s*:%s*"([^"]+)"') or text:match('"error"%s*:%s*"([^"]+)"')) or nil
        return nil, "token request: " .. tostring(code or text) .. (reason and (" " .. reason) or "")
    end
    local ok, res = pcall(JSON.decode, text or "")
    -- Aleph modification, 2026-11-23 (1.3.30): also how long it lasts (seconds).
    if ok and type(res) == "table" and type(res.access_token) == "string" then
        return res.access_token, tonumber(res.expires_in)
    end
    return nil, "token request: bad answer"
end

-- Only "the folder is there already" (409 with path/conflict/folder) counts as
-- success besides 200; any other 409 is a real error.
function D.createFolder(path, token)
    local code, res, text = rpc("files/create_folder_v2", token, { path = clean(path), autorename = false })
    if code == 200 then return true end
    if code == 409 and type(text) == "string" and text:find("path/conflict/folder", 1, true) then return true end
    return false, "create folder: " .. tostring(code or res) .. " " .. tostring(text or "")
end

-- All entries of a folder (follows has_more). nil, "not_found" when it is not there.
-- stop() (1.3.948): asked between pages; true ends the listing.
function D.listFolder(path, token, stop)
    local code, res, text = rpc("files/list_folder", token, { path = clean(path), recursive = false })
    if code == 409 and type(text) == "string" and text:find("not_found", 1, true) then return nil, "not_found" end
    if code ~= 200 or type(res) ~= "table" then return nil, "list folder: " .. tostring(code or res) end
    local entries = res.entries or {}
    local guard = 0
    while res.has_more and res.cursor do
        if guard >= 500 then return nil, "list folder: listing too long, incomplete" end
        guard = guard + 1
        if stop and stop() then return nil, "list folder: memory running out" end
        code, res = rpc("files/list_folder/continue", token, { cursor = res.cursor })
        if code ~= 200 or type(res) ~= "table" then return nil, "list folder (more): " .. tostring(code) end
        for _i, e in ipairs(res.entries or {}) do entries[#entries + 1] = e end
    end
    return entries
end

-- Files here are small (a book's notes and position), so one request is enough.
-- 1.3.54: rev (the revision downloaded) uploads only over that revision
-- (409 "conflict" when another device sent one since); rev false: only if
-- there is no file yet. Without it: overwrite, as before.
function D.uploadFile(folder, token, local_file, rev)
    local fh = io.open(local_file, "rb")
    if not fh then return nil, "cannot read " .. tostring(local_file) end
    local data = fh:read("*a")
    fh:close()
    local name = local_file:match("([^/]+)$")
    local mode = "overwrite"
    if type(rev) == "string" and rev ~= "" then mode = { [".tag"] = "update", update = rev }
    elseif rev == false then mode = "add" end
    local arg = asciiJson{ path = clean(folder) .. "/" .. name, mode = mode, autorename = false, mute = true }
    local code, text = request{
        url = "https://content.dropboxapi.com/2/files/upload",
        headers = {
            ["Authorization"] = "Bearer " .. token,
            ["Dropbox-API-Arg"] = arg,
            ["Content-Type"] = "application/octet-stream",
            ["Content-Length"] = tostring(#data),
        },
        source = ltn12.source.string(data),
    }
    return code, (code ~= 200) and text or nil
end

-- Returns code, error text (Dropbox's answer when not 200), rev (the file's
-- revision, from Dropbox-API-Result, when 200).
function D.downloadFile(remote_path, token, local_file)
    local fh = io.open(local_file, "wb")
    if not fh then return nil, "cannot write " .. tostring(local_file) end
    local code, text, headers = request{
        url = "https://content.dropboxapi.com/2/files/download",
        headers = {
            ["Authorization"] = "Bearer " .. token,
            ["Dropbox-API-Arg"] = asciiJson{ path = remote_path },
            ["Content-Length"] = "0",
        },
        sink = ltn12.sink.file(fh),
    }
    -- ltn12.sink.file closes the handle at the end of the body
    if code ~= 200 then
        -- 1.3.54: Dropbox's error answer was written into the file: kept as the text.
        if code then
            local f = io.open(local_file, "rb")
            if f then text = f:read(2048); f:close() end
        end
        os.remove(local_file)
        return code, text
    end
    local rev
    if type(headers) == "table" then
        local meta = headers["dropbox-api-result"] or headers["Dropbox-API-Result"]
        rev = type(meta) == "string" and meta:match('"rev"%s*:%s*"([^"]+)"') or nil
    end
    return code, text, rev
end

-- 1.3.54: a 409 that says the file is not there (path/not_found), not any 409.
function D.isNotFound(code, text)
    return code == 409 and type(text) == "string" and text:find("not_found", 1, true) ~= nil
end

return D
