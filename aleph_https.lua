-- Aleph modification, 2026-12-05 (1.3.932): secure connections check the server.
--[[--
ssl.https checks neither the certificate nor its name. This is its request
with both: the same connection (socket.http over ssl.wrap), the certificate
checked against a list of authorities (the one both of the user's Kindles
passed with, data/ca-bundle.crt, comes first) and then its name against the
host asked for, on every connection, a redirect included. A server that
fails gets nothing: no request and no password.

    HTTPS.request(params)           like ssl.https.request{ ... }
    HTTPS.request(params, "off")    no check (the user's own choice, for
                                    their Calibre-Web server only)
]]

local TLS = require("aleph_tls_check")

local HTTPS = {}

local function refuse(socket, why)
    pcall(function() require("logger").warn("Aleph: secure connection refused:", why) end)
    socket.try(nil, "certificate: " .. why)
end

-- Where the authorities are: { key = "cafile" | "capath", path }.
function HTTPS.authorities()
    return TLS.authorities()[1]
end

-- socket.http's "create": a connection that is only handed on once checked.
local function creator(where)
    local socket, ssl = require("socket"), require("ssl")
    local timeout = require("ssl.https").TIMEOUT
    return function()
        local conn = { sock = socket.try(socket.tcp()) }
        -- 1.3.934: the method of whatever self.sock is now. The TCP socket's
        -- own, kept from here, was refused by the secured connection that
        -- takes its place: every secure connection failed.
        function conn:settimeout() return self.sock:settimeout(require("ssl.https").TIMEOUT or timeout) end
        -- (until connected: socket.http may close a connection that failed)
        function conn:close() return self.sock:close() end
        function conn:connect(host, port)
            socket.try(self.sock:connect(host, port))
            local params = { mode = "client", protocol = "any",
                options = { "all", "no_sslv2", "no_sslv3", "no_tlsv1" }, verify = "peer" }
            params[where.key] = where.path
            self.sock = socket.try(ssl.wrap(self.sock, params))
            self.sock:sni(host)
            self:settimeout()
            local done, err = self.sock:dohandshake()
            if not done then
                self.sock:close()
                -- (a timeout or a dropped line is not a bad certificate)
                if tostring(err):lower():find("certificate", 1, true) then refuse(socket, tostring(err)) end
                socket.try(nil, err)
            end
            if not TLS.nameMatches(host, TLS.certNames(self.sock)) then
                self.sock:close()
                refuse(socket, "it is for another name")
            end
            -- the connection's own methods from here on
            for name, method in pairs(getmetatable(self.sock).__index) do
                if type(method) == "function" then
                    conn[name] = function(c, ...) return method(c.sock, ...) end
                end
            end
            return 1
        end
        return conn
    end
end

function HTTPS.request(params, check)
    local url = tostring(params.url or "")
    if not url:match("^[Hh][Tt][Tt][Pp][Ss]:") then return require("socket.http").request(params) end
    if check == "off" then return require("ssl.https").request(params) end
    local http = require("socket.http")
    if http.PROXY or params.proxy then return nil, "proxy not supported" end
    local where = HTTPS.authorities()
    if not where then return nil, "certificate: no list of authorities on this e-reader" end
    local socket_url = require("socket.url")
    local t = {}
    for k, v in pairs(params) do t[k] = v end
    t.url = socket_url.build(socket_url.parse(url, { port = 443 }))
    t.create = creator(where)
    return http.request(t)
end

-- Whether an error says the server was not accepted.
function HTTPS.isCertificateError(e)
    return type(e) == "string" and e:lower():find("certificate", 1, true) ~= nil
end

return HTTPS
