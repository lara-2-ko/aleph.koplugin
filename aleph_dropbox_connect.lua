-- Aleph modification, 2026-12-07 (1.4.7): Connect Dropbox, the easy way.
--[[--
Aleph has its own Dropbox app ("Aleph", app folder access, registered by
Aleph's author; its key is below, it has no secret in Aleph). Connecting a
reader's Dropbox to it takes a phone (or computer) on the same Wi-Fi:

  1. Tools > Aleph sync (Dropbox) > Connect Dropbox shows a QR code and an
     address: a small page this e-reader serves on the local network, at a
     random path (aleph_goodreads.lua's listener, for 10 minutes).
  2. On that page, "Connect to Dropbox" opens Dropbox's own Allow page
     (OAuth 2 with PKCE: the code challenge is in the link; the verifier
     never leaves this e-reader).
  3. Dropbox shows a code; pasted into the page (or typed here), this
     e-reader trades it with the verifier for a refresh token.
  4. That becomes Aleph sync's Dropbox (aleph_cloud_sync.lua), with the
     folder Aleph uses inside Apps/Aleph, and the reading statistics use it
     too (aleph_stats_sync.lua) when KOReader's own Cloud sync is not set.

The code alone is of no use to anyone on the network without the verifier.
The listener answers only at its random path, and stops after 10 minutes,
5 wrong paths or the screen closing.

  Connect.APP_KEY
  Connect.challenge(verifier)   PKCE S256 code challenge (base64url)
  Connect.authorizeUrl(challenge)
  Connect.answer(state, method, path, body)   what the page answers (pure)
  Connect.save(refresh_token)   Aleph sync's Dropbox, turned on
  Connect.open(ui)              the screen (Wi-Fi first)
]]

local _ = require("aleph_gettext")
local logger = require("logger")
local try = require("aleph_try").call

local Connect = {}

Connect.APP_KEY = "1s8uga60wcz8b24"
Connect.MINUTES = 10
Connect.MAX_WRONG = 5

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local function base64url(bin)
    local out = {}
    for i = 1, #bin, 3 do
        local a, b, c = bin:byte(i, i + 2)
        local n = a * 65536 + (b or 0) * 256 + (c or 0)
        local chars = 2 + (b and 1 or 0) + (c and 1 or 0)
        for k = 1, chars do
            local shift = 18 - 6 * (k - 1)
            local idx = math.floor(n / 2 ^ shift) % 64
            out[#out + 1] = B64:sub(idx + 1, idx + 1)
        end
    end
    return table.concat(out)
end
Connect.base64url = base64url

local function hexToBin(hex)
    return (hex:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end))
end

-- SHA-256 (hex) through KOReader's ffi/sha2; Connect.sha256hex can be
-- replaced (tests).
function Connect.sha256hex(s)
    return require("ffi/sha2").sha256(s)
end

function Connect.challenge(verifier)
    return base64url(hexToBin(Connect.sha256hex(verifier)))
end

-- Random bytes from the system's secure source, or nil. 1.4.8: no
-- fallback (a review found that Lua's own random numbers, seeded from the clock, could be
-- guessed): without a secure source Connect Dropbox does not start.
-- Connect.RANDOM can be replaced (tests).
Connect.RANDOM = "/dev/urandom"
function Connect.randomBytes(n)
    local f = io.open(Connect.RANDOM, "rb")
    if not f then return nil end
    local s = f:read(n)
    f:close()
    if s and #s == n then return s end
    return nil
end

function Connect.newVerifier()
    local bytes = Connect.randomBytes(48)
    return bytes and base64url(bytes) or nil -- 64 characters, PKCE allows 43-128
end

function Connect.newPath()
    local bytes = Connect.randomBytes(9)
    if not bytes then return nil end
    local id = base64url(bytes):gsub("[%-_]", "x") -- 12 letters and digits
    return "/" .. id
end

function Connect.authorizeUrl(challenge)
    return "https://www.dropbox.com/oauth2/authorize?client_id=" .. Connect.APP_KEY
        .. "&response_type=code&token_access_type=offline"
        .. "&code_challenge=" .. challenge .. "&code_challenge_method=S256"
end

-- ------------------------------------------------------------- the page
local function html(s)
    return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

local function page(title, body)
    return table.concat({
        '<!doctype html><html><head><meta charset="utf-8">',
        '<meta name="viewport" content="width=device-width, initial-scale=1">',
        "<title>", html(title), "</title><style>",
        "body{font-family:system-ui,sans-serif;max-width:32rem;margin:1.5rem auto;padding:0 1rem;color:#111;line-height:1.45}",
        "h1{font-size:1.4rem}.step{border:1px solid #ccc;border-radius:12px;padding:1rem;margin:1rem 0}",
        "a.btn,button{display:block;width:100%;box-sizing:border-box;text-align:center;background:#111;color:#fff;border:0;",
        "border-radius:999px;padding:.85rem;font-size:1.05rem;text-decoration:none;margin-top:.6rem}",
        "input{width:100%;box-sizing:border-box;font-size:1.05rem;padding:.7rem;border:1px solid #999;border-radius:8px}",
        ".muted{color:#555;font-size:.9rem}",
        "</style></head><body>", body, "</body></html>",
    })
end

function Connect.formPage(state)
    return page(_("Connect Aleph to Dropbox"), table.concat({
        "<h1>", html(_("Connect Aleph to Dropbox")), "</h1>",
        '<div class="step"><b>1.</b> ', html(_("Sign in to Dropbox and tap Allow.")),
        '<a class="btn" target="_blank" rel="noopener" href="', html(state.authorize_url), '">',
        html(_("Connect to Dropbox")), "</a></div>",
        '<div class="step"><b>2.</b> ', html(_("Dropbox then shows a code. Copy it, come back to this page and paste it here:")),
        '<form method="post" action="', html(state.path), '/code">',
        '<input name="code" autocomplete="off" autocapitalize="off" spellcheck="false" placeholder="', html(_("Code from Dropbox")), '">',
        "<button type=\"submit\">", html(_("Send to my e-reader")), "</button></form></div>",
        '<p class="muted">', html(_("Aleph only gets its own folder in your Dropbox (Apps/Aleph), not your other files.")), " ",
        html(_("Use this only on your own Wi-Fi (at home), not on a public or shared one.")), "</p>",
    }))
end

local function resultPage(title, text)
    return page(title, "<h1>" .. html(title) .. "</h1><p>" .. html(text) .. "</p>")
end

local function formValue(body, name)
    for pair in tostring(body or ""):gmatch("[^&]+") do
        local k, v = pair:match("^([^=]*)=(.*)$")
        if k == name then
            v = v:gsub("+", " "):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
            return v
        end
    end
end
Connect.formValue = formValue

-- What the e-reader answers: status, body (HTML text). state: path,
-- authorize_url, wrong (count), on_code(code) (called with what was sent).
function Connect.answer(state, method, path, body)
    path = (path or ""):match("^[^?]*")
    if path ~= state.path and path ~= state.path .. "/code" then
        state.wrong = (state.wrong or 0) + 1
        return 404, resultPage(_("Not here"), _("Open the address shown on your e-reader."))
    end
    if method == "GET" and path == state.path then return 200, Connect.formPage(state) end
    if method == "POST" and path == state.path .. "/code" then
        local code = tostring(formValue(body, "code") or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if code == "" or #code > 512 or code:find("[%c%s]") then
            return 400, resultPage(_("No code"), _("Paste the code Dropbox showed after Allow, then send it again."))
        end
        if state.on_code then state.on_code(code) end
        return 200, resultPage(_("Code sent"), _("Look at your e-reader: it finishes connecting there. You can close this page."))
    end
    return 404, resultPage(_("Not here"), _("Open the address shown on your e-reader."))
end

-- ------------------------------------------------------------- saving
-- Aleph sync's Dropbox: Aleph's app (key with no secret), its app folder.
function Connect.server(refresh_token)
    return { type = "dropbox", name = "Dropbox (Aleph)", password = refresh_token,
        address = Connect.APP_KEY .. ":", url = "", aleph_app = true }
end

function Connect.save(refresh_token)
    local gs = G_reader_settings
    gs:saveSetting("aleph_cloud_server", Connect.server(refresh_token))
    gs:saveSetting("aleph_cloud_enabled", true)
    gs:saveSetting("aleph_cloud_folder_made", false)
    try(function() gs:flush() end)
    logger.info("Aleph: Dropbox connected with Aleph's own app")
end

-- 1.4.9 (security review): Disconnect Dropbox. Aleph's sign-in is withdrawn
-- at Dropbox when it can be (Wi-Fi on; the token is asked for and then
-- revoked), and Aleph forgets it: the refresh token, the access token it keeps
-- and the switch. Returns whether Dropbox confirmed the withdrawal.
function Connect.forget()
    local gs = G_reader_settings
    gs:delSetting("aleph_cloud_server")
    gs:delSetting("aleph_cloud_access")
    gs:saveSetting("aleph_cloud_enabled", false)
    try(function() gs:flush() end)
    logger.info("Aleph: Dropbox disconnected: Aleph's tokens removed")
end

function Connect.disconnect(on_done)
    local gs = G_reader_settings
    local server = gs:readSetting("aleph_cloud_server")
    local revoked = false
    -- (1.4.84: only a Dropbox sign-in is withdrawn at Dropbox; a WebDAV
    -- password is never sent there.)
    if type(server) == "table" and server.type == "dropbox" and type(server.password) == "string" and server.password ~= "" then
        local online = false
        pcall(function() online = require("ui/network/manager"):isConnected() and true or false end)
        if online then
            pcall(function()
                local D = require("aleph_dropbox")
                local access = D.getAccessToken(server.password, server.address)
                if access then revoked = D.revoke(access) end
            end)
        end
    end
    Connect.forget()
    if on_done then try(on_done, revoked, type(server) == "table" and server.aleph_app == true) end
    return revoked
end

function Connect.askDisconnect(on_done)
    local T = require("ffi/util").template
    require("aleph_confirm").show{
        title = _("Disconnect Dropbox?"),
        text = _("Aleph sync stops on this e-reader, and Aleph forgets its Dropbox sign-in here. Your files in Dropbox stay where they are."),
        ok_label = _("Disconnect"),
        on_ok = function()
            Connect.disconnect(function(revoked, aleph_app)
                local text
                if revoked then
                    text = _("Disconnected. Dropbox withdrew this sign-in too.")
                else
                    text = _("Disconnected here. Dropbox could not be told (no Wi-Fi?).")
                end
                if aleph_app then
                    text = text .. "\n\n" .. _("To remove Aleph's access to your Dropbox completely (also for your other e-reader): dropbox.com → Settings → Connected apps → Aleph → Disconnect.")
                else
                    text = text .. "\n\n" .. T(_("This Dropbox was set up by hand in KOReader's Cloud storage, which still keeps its sign-in: remove it there too (long-press it → %1)."), _("Remove server"))
                end
                require("aleph_bo_dialog_ui").notice{ title = _("Dropbox disconnected"), text = text }
                if on_done then try(on_done) end
            end)
        end,
    }
end

-- ------------------------------------------------------------- the screen
local function localIp()
    local ip
    try(function() ip = require("aleph_goodreads").localIp() end)
    return ip
end

local function stop(r)
    local UIManager = require("ui/uimanager")
    if r.timer then UIManager:unschedule(r.timer); r.timer = nil end
    if r.server then UIManager:removeZMQ(r.server); r.server:stop(); r.server = nil end
end

local function refresh(r) if r.panel and not r.panel.closed then r.panel:refresh() end end

-- What the confirmation shows of an account: name and email.
function Connect.accountText(account)
    local lines = {}
    if account and account.name then lines[#lines + 1] = account.name end
    if account and account.email then lines[#lines + 1] = account.email end
    return table.concat(lines, "\n")
end

-- Trades the code for the refresh token (a second or two, on this screen).
-- 1.4.9 (security review): before anything is saved, Dropbox is asked whose
-- account it is, and the reader confirms it here; someone else on the
-- network who reached the page could otherwise have sent the code of their
-- own account. No confirmation (Cancel, or the account cannot be read): the
-- sign-in is withdrawn at Dropbox and nothing is kept.
local function finish(r, code)
    if r.busy or r.status == "done" then return end
    r.busy = true
    r.status, r.note = "wait", _("Connecting to Dropbox…")
    refresh(r)
    local UIManager = require("ui/uimanager")
    UIManager:scheduleIn(0.3, function()
        local D = require("aleph_dropbox")
        local token, access, why
        local ok, err = pcall(function() token, access = D.exchangeCode(code, r.verifier, Connect.APP_KEY) end)
        if ok and not token then why = access end
        local account
        if ok and token then
            local okA, a, whyA = pcall(D.currentAccount, access)
            account = okA and a or nil
            if not account then why = okA and whyA or a end
        end
        r.busy = false
        if ok and token and account then
            r.note = _("Confirm the account on this e-reader.")
            refresh(r)
            local answered = false
            UIManager:show(require("ui/widget/confirmbox"):new{
                text = _("Connect this Dropbox account?") .. "\n\n" .. Connect.accountText(account)
                    .. "\n\n" .. _("If this is not your account, tap Cancel."),
                ok_text = _("Connect"),
                ok_callback = function()
                    if answered then return end
                    answered = true
                    Connect.save(token)
                    r.status = "done"
                    stop(r)
                    if r.on_done then try(r.on_done) end
                    refresh(r)
                end,
                cancel_callback = function()
                    if answered then return end
                    answered = true
                    pcall(D.revoke, access)
                    logger.info("Aleph: Dropbox connect: account not confirmed, sign-in withdrawn")
                    r.note = _("Not connected: that sign-in was withdrawn. Tap Connect to Dropbox on the page to try again.")
                    refresh(r)
                end,
            })
        elseif ok and token then
            pcall(D.revoke, access)
            logger.warn("Aleph: Dropbox connect: the account could not be read:", tostring(why))
            r.note = require("ffi/util").template(_("Could not finish connecting (%1). Check Wi-Fi and try again."), tostring(why))
            refresh(r)
        else
            why = ok and why or err
            logger.warn("Aleph: Dropbox connect: code not accepted:", tostring(why))
            r.note = tostring(why or ""):find("invalid_grant", 1, true)
                and _("Dropbox did not accept that code (it works once, for a few minutes). Tap Connect to Dropbox again for a new one.")
                or require("ffi/util").template(_("Could not finish connecting (%1). Check Wi-Fi and try again."), tostring(why))
        end
        refresh(r)
    end)
end

local function statusText(r)
    local T = require("ffi/util").template
    if r.status == "done" then return _("Dropbox is connected. Aleph sync is on: do the same on your other e-reader.") end
    if r.status == "timeout" then return T(_("Stopped listening after %1 minutes. Open Connect Dropbox again."), Connect.MINUTES) end
    if r.status == "error" then return T(_("Could not listen on the network: %1"), r.note) end
    return r.note or T(_("Waiting… (listens for %1 minutes)"), Connect.MINUTES)
end

local function qrWidget(url, size)
    local ok, w = pcall(function()
        return require("ui/widget/qrwidget"):new{ text = url, width = size, height = size }
    end)
    return ok and w or nil
end

local function build(r, p, sw, sh)
    local Geom = require("ui/geometry")
    local BoardMetrics = require("aleph_board_metrics")
    local BoardUI = require("aleph_board_ui")
    local MenuUI = require("aleph_menu_ui")
    local INK, px, floor = BoardMetrics.INK, BoardMetrics.px, math.floor
    local w = math.min(px(520), sw - 2 * px(16))
    local pad = px(18)
    local iw = w - 2 * pad
    local listening = r.server ~= nil and r.status ~= "done"
    local items = { BoardUI.text(_("Connect Dropbox"), { s = 19, b = true, w = iw }), BoardUI.space(nil, px(10)) }
    if listening then
        items[#items + 1] = BoardUI.text(_("On your phone or computer, on the same Wi-Fi as this e-reader, scan this code or open the address below. Then follow the page: connect to Dropbox, tap Allow, and paste the code Dropbox shows."),
            { s = 15, col = INK.g2, w = iw, lines = 6 })
        items[#items + 1] = BoardUI.space(nil, px(12))
        local qsize = math.min(iw, px(220), floor(sh * 0.3))
        local qr = r.url and qrWidget(r.url, qsize)
        if qr then
            items[#items + 1] = BoardUI.hstack({ w = iw }, { BoardUI.flex(0), qr, BoardUI.flex(0) })
            items[#items + 1] = BoardUI.space(nil, px(10))
        end
        items[#items + 1] = BoardUI.text(r.url or _("The address could not be found: check that Wi-Fi is connected."),
            { s = 17, b = true, w = iw, lines = 2, data = r.url ~= nil, align = "center" })
        items[#items + 1] = BoardUI.space(nil, px(12))
    end
    items[#items + 1] = BoardUI.text(statusText(r), { s = 15, b = r.status == "done", w = iw, lines = 4 })
    items[#items + 1] = BoardUI.space(nil, px(16))
    if listening then
        items[#items + 1] = BoardUI.text(_("Use this only on your own Wi-Fi (at home), not on a public or shared one."), { s = 13, col = INK.g4, w = iw, lines = 3 })
        items[#items + 1] = BoardUI.space(nil, px(12))
        items[#items + 1] = MenuUI.pill(_("Type the code here"), { kind = "outline", w = iw, h = 44, s = 15, action = { kind = "type" } })
        items[#items + 1] = BoardUI.space(nil, px(8))
    end
    items[#items + 1] = MenuUI.pill(listening and _("Stop") or _("Close"),
        { kind = listening and "outline" or "dark", w = iw, h = 48, s = 16, action = { kind = "close" } })
    local content = BoardUI.vstack({ w = w, pad = pad }, items)
    local border = math.max(1, px(1.5))
    local ph = content:getSize().h + 2 * border
    local widget = BoardUI.box({ w = w, h = ph, radius = px(16), bg = INK.white, border = border, border_col = INK.g6 }, content)
    local x, y = floor((sw - w) / 2), math.max(px(8), floor((sh - ph) / 2))
    p.panel_rect = Geom:new{ x = x, y = y, w = w, h = ph }
    return BoardUI.overlay(sw, sh, { { widget = widget, x = x, y = y } })
end

function Connect.show(ui, on_done)
    local UIManager = require("ui/uimanager")
    local Panel = require("aleph_panel")
    local GR = require("aleph_goodreads")
    local r = { ui = ui, status = "wait", on_done = on_done }
    r.verifier = Connect.newVerifier()
    -- 1.4.9: its path is the page's secret, so it is not written to the log;
    -- the listener answers on this e-reader's Wi-Fi address only.
    local state = { path = Connect.newPath(), wrong = 0, hide_path = true, bind_ip = localIp() }
    if not r.verifier or not state.path then
        -- 1.4.8: no secure random source: not started (the manual way still works).
        logger.warn("Aleph: Dropbox connect: no secure random source (" .. Connect.RANDOM .. "), not started")
        require("aleph_bo_dialog_ui").notice{
            title = _("Connect Dropbox cannot start here"),
            text = _("This device gives Aleph no secure random numbers, which the connection needs to be safe. Set up Dropbox the manual way instead (see Aleph's wiki: Connect Dropbox to KOReader)."),
        }
        return nil
    end
    state.authorize_url = Connect.authorizeUrl(Connect.challenge(r.verifier))
    state.answer = function(st, method, path, body) return Connect.answer(st, method, path, body) end
    state.on_code = function(code) finish(r, code) end
    state.after = function()
        if state.wrong >= Connect.MAX_WRONG and r.status ~= "done" then
            r.status, r.note = "error", _("too many wrong addresses")
            stop(r)
        end
        refresh(r)
    end
    local err
    r.server, err = GR.listen(state)
    local ip = state.bind_ip
    if r.server then
        r.url = ip and ("http://" .. ip .. ":" .. r.server.port .. state.path) or nil
        UIManager:insertZMQ(r.server)
        r.timer = function()
            r.timer = nil
            if r.status == "wait" then r.status = "timeout"; stop(r); refresh(r) end
        end
        UIManager:scheduleIn(Connect.MINUTES * 60, r.timer)
    else
        r.status, r.note = "error", tostring(err or "")
    end
    r.panel = Panel:new{
        dismiss = false,
        build = function(p, sw, sh) return build(r, p, sw, sh) end,
        on_action = function(p, action)
            if action.kind == "close" then p:close()
            elseif action.kind == "type" then
                -- Opened on a computer that cannot reach this e-reader: the
                -- page's link can be opened there by hand, and the code typed here.
                require("aleph_input").prompt{
                    title = _("Code from Dropbox"), text = "", hint = _("Code from Dropbox"), ok_label = _("Connect"),
                    on_ok = function(value)
                        value = tostring(value or ""):gsub("%s+", "")
                        if value ~= "" then finish(r, value) end
                    end,
                }
            end
        end,
    }
    local base_close = r.panel.onCloseWidget
    r.panel.onCloseWidget = function(self, ...)
        stop(r)
        return base_close(self, ...)
    end
    r.panel:show()
    return r.panel, r, state
end

function Connect.open(ui, on_done)
    local NetworkMgr = require("ui/network/manager")
    if NetworkMgr:isConnected() then return Connect.show(ui, on_done) end
    NetworkMgr:runWhenConnected(function() Connect.show(ui, on_done) end)
end

return Connect
