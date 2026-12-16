-- Aleph modification, 2026-12-07 (1.4.6): Settings > Library > BookOrbit sync.
--[[--
BookOrbit sync (aleph_bo_controller.lua) has its own account: the KOReader
login made in BookOrbit under Settings > KOReader, not the OPDS account the
library uses. Signing in tests it (BookOrbit's /koreader/users/auth) and, when
it works, turns sync on. As BookOrbit's plugin does, only the password's MD5 is
kept.

  BoS.items(w, iw)     the section's rows and its note, for the settings page
  BoS.ACTIONS          what its rows do (kinds bo-account, bo-toggle, bo-wifi-only, bo-sync,
                       bo-signout), merged into the settings page's actions
]]

local UIManager = require("ui/uimanager")
local T = require("ffi/util").template
local _ = require("aleph_gettext")
local try = require("aleph_try").call

local BoardMetrics = require("aleph_board_metrics")
local BoardUI = require("aleph_board_ui")
local MenuUI = require("aleph_menu_ui")

local INK = BoardMetrics.INK
local px = BoardMetrics.px

local BoS = {}

local KEY = "aleph_bookorbit"

local function Controller() return require("aleph_bo_controller") end

local function settings() return Controller().readSettings() end
local Prefs = require("aleph_bo_prefs")

local function save(s)
    G_reader_settings:saveSetting(KEY, s)
    G_reader_settings:flush()
end

local function toast(str, o) try(function() require("aleph_toast").show(str, o) end) end
local function toastError(str) try(function() require("aleph_toast").error(str) end) end

-- The server's address for sync: BookOrbit's own address, without the OPDS
-- path the library uses (…/api/v1/opds).
function BoS.defaultAddress()
    local url
    try(function() url = require("aleph_cweb").config().url end)
    url = tostring(url or ""):gsub("%s+", "")
    url = url:gsub("/api/v1/opds.*$", ""):gsub("/opds.*$", ""):gsub("/+$", "")
    return url ~= "" and url or nil
end

-- The controller of the screen in front, attached when sync is turned on.
local function liveController()
    local C = Controller()
    local inst = C.current()
    if inst then return inst end
    local ui
    try(function() ui = require("apps/reader/readerui").instance end)
    if not ui then try(function() ui = require("apps/filemanager/filemanager").instance end) end
    if ui and not ui.aleph_bookorbit then inst = C.attach(ui) end
    return inst
end

-- When BookOrbit last synced, or its last problem.
local function statusLine(s)
    local e, ok = s.last_error, s.last_sync
    local when = function(at) return require("aleph_sync_status").when(at) end
    if e and (not ok or (e.at or 0) >= (ok.at or 0)) then
        return T(_("Last sync did not work (%1): %2"), when(e.at), tostring(e.message or e.code or "?"))
    end
    if ok then return T(_("Last sync: %1"), when(ok.at)) end
    return _("Not synced yet")
end

function BoS.items(w, iw)
    local s = Prefs.raw() or {}
    local signed = Prefs.signedIn(s)
    local who = signed and (s.username .. " · " .. tostring(s.server_url):gsub("^%a+://", ""):gsub("/api/v1$", "")) or nil
    local rows = {
        MenuUI.row(iw, { icon = "user-round", label = _("BookOrbit account"), h = 64,
            sub = who or _("Not signed in"), sub_data = who ~= nil, chevron = true, action = { kind = "bo-account" } }),
    }
    if signed then
        rows[#rows + 1] = MenuUI.row(iw, { icon = "refresh-cw", label = _("Sync with BookOrbit"), h = 64,
            sub = s.auto_sync and _("Place, status and stars of the books BookOrbit knows") or _("Off"),
            toggle = s.auto_sync == true, action = { kind = "bo-toggle" } })
        if s.auto_sync then
            -- 1.5.3: with Wi-Fi off, waking the e-reader or opening a book does
            -- not ask for Wi-Fi (no Wi-Fi page or prompt); Sync now still does.
            local wifi_only = settings().skip_sync_when_offline == true
            rows[#rows + 1] = MenuUI.row(iw, { icon = "wifi", label = _("Only sync when Wi-Fi is on"), h = 64,
                sub = wifi_only and _("With Wi-Fi off, nothing asks for it. Sync now still does.")
                    or _("Off: waking up or opening a book asks for Wi-Fi"),
                sublines = 2, toggle = wifi_only, action = { kind = "bo-wifi-only" } })
            rows[#rows + 1] = MenuUI.row(iw, { icon = "cloud", label = _("Sync now"), h = 64,
                sub = statusLine(s), sublines = 2, chevron = true, action = { kind = "bo-sync" } })
        end
        -- 1.4.102: as for Calibre-Web, the certificate check can be turned off
        -- for a home server with its own certificate.
        if tostring(s.server_url):lower():match("^https:") then
            rows[#rows + 1] = MenuUI.row(iw, { icon = "key-round", label = _("Check the server's certificate"), h = 64,
                sub = s.no_verify and _("Off: the server is not verified") or _("On"), toggle = not s.no_verify, action = { kind = "bo-verify" } })
        end
        rows[#rows + 1] = MenuUI.row(iw, { icon = "log-out", label = _("Sign out of BookOrbit"), h = 56, action = { kind = "bo-signout" } })
    end
    local items = {
        BoardUI.space(nil, px(16)),
        MenuUI.section(w, _("BookOrbit sync"), MenuUI.group(w, rows)),
        BoardUI.space(nil, px(6)),
        BoardUI.text(_("Your place in a book, its status and its stars go both ways with BookOrbit, for the books BookOrbit has (the same file). Sign in with the KOReader account made in BookOrbit under Settings → KOReader. While it is on, Aleph's Dropbox sync leaves books alone; reading goals and statistics still use Dropbox. Highlights, notes and reading time will follow in later updates."),
            { s = 13, col = INK.g4, w = w, lines = 8 }),
    }
    return items
end

-- Asks address, username and password in turn, then tries them.
local function signIn(page, browser)
    local s = settings()
    local Input = require("aleph_input")
    local address, user
    -- 1.4.102: the server's certificate is checked (no_verify: the user said
    -- to connect anyway, for a home server with its own certificate).
    local function try_it(password, no_verify)
        no_verify = no_verify or (s.no_verify == true and s.server_url ~= nil
            and s.server_url == require("aleph_bo_api").normalizeServerUrl(address))
        local Api = require("aleph_bo_api")
        local url = Api.normalizeServerUrl(address)
        if not url then
            toastError(_("That is not a server address. Example: https://books.example.com"))
            return
        end
        local key = require("ffi/sha2").md5(password)
        local NetworkMgr = require("ui/network/manager")
        NetworkMgr:runWhenOnline(function()
            toast(_("BookOrbit: checking the account…"), { icon = "hourglass", timeout = 10 })
            require("ui/trapper"):wrap(function()
                local client = Api.new{ server_url = url, username = user, userkey = key,
                    device_id = G_reader_settings:readSetting("device_id"),
                    device_model = require("device").model, plugin_version = Controller().PLUGIN_VERSION,
                    background_requests = true, no_verify = no_verify }
                local body, err = client:auth()
                UIManager:nextTick(function()
                    if not body then
                        if not no_verify and require("aleph_https").isCertificateError(err) then
                            require("aleph_confirm").show{
                                title = _("Certificate not checked"),
                                text = _("The server's certificate could not be checked (a home server often has its own). Connect anyway? Only do this for a server you know."),
                                ok_label = _("Connect anyway"),
                                on_ok = function() try_it(password, true) end,
                            }
                        elseif err == 401 or err == 403 then
                            toastError(_("BookOrbit did not accept that username or password. Use the KOReader account from BookOrbit's Settings → KOReader."))
                        else
                            toastError(T(_("BookOrbit could not be reached (%1). Check the address and that the server is on."), tostring(err)))
                        end
                        return
                    end
                    local fresh = settings()
                    local same = fresh.server_url == url and fresh.username == user
                    fresh.server_url, fresh.username, fresh.userkey = url, user, key
                    fresh.no_verify = no_verify and true or nil
                    if not same then fresh.last_sync, fresh.last_error = nil, nil end
                    fresh.auto_sync = true
                    save(fresh)
                    try(function() require("aleph_bo_state_manager").setAccount(fresh) end)
                    local inst = liveController()
                    if inst then inst.settings = fresh; inst:registerEvents() end
                    toast(T(_("Signed in to BookOrbit as %1. Sync is on."), user), { timeout = 4 })
                    if page and page.refresh then page:refresh() end
                    try(function() if browser then browser:updateItems() end end)
                end)
            end)
        end)
    end
    Input.prompt{
        title = _("BookOrbit's address"), text = s.server_url and s.server_url:gsub("/api/v1$", "") or BoS.defaultAddress() or "",
        hint = "https://books.example.com", ok_label = _("Next"),
        on_ok = function(value)
            address = tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", "")
            Input.prompt{
                title = _("KOReader username in BookOrbit"), text = s.username or "", hint = _("Username"), ok_label = _("Next"),
                on_ok = function(v2)
                    user = tostring(v2 or ""):gsub("^%s+", ""):gsub("%s+$", "")
                    if user == "" then return end
                    Input.prompt{
                        title = _("Password"), text = "", hint = _("Password"), text_type = "password", ok_label = _("Sign in"),
                        on_ok = function(v3)
                            v3 = tostring(v3 or "")
                            if v3 == "" then return end
                            try_it(v3)
                        end,
                    }
                end,
            }
        end,
    }
end

-- The Sync buttons (Home's Quick settings and Sync status widget, the reader
-- menu) while BookOrbit sync is on: this book when one is open, else every
-- book; with a Dropbox folder chosen, Dropbox's goals and statistics too
-- (its books pause, aleph_cloud_sync.lua). on_done(ok) when BookOrbit is done.
function BoS.syncNow(ui, on_done)
    local inst = liveController()
    if not inst then return false end
    local function after(err)
        if on_done then pcall(on_done, err == nil) end
    end
    if inst.in_reader and inst.ui and inst.ui.document then
        inst:syncThisBook({ on_done = after })
    else
        inst:startSweep({ on_done = after })
    end
    try(function()
        local Cloud = require("aleph_cloud_sync")
        if Cloud.enabled() then Cloud.syncAll(ui, nil, { auto = true, parts = { goals = true, stats = true } }) end
    end)
    return true
end

BoS.ACTIONS = {}

BoS.ACTIONS["bo-account"] = function(page, action, browser)
    signIn(page, browser)
end

BoS.ACTIONS["bo-toggle"] = function(page, action, browser)
    local s = settings()
    local on = not s.auto_sync
    local inst = liveController()
    if inst then
        inst:setAutoSync(on, true)
    else
        s.auto_sync = on
        save(s)
    end
    if on then
        local Device = require("device")
        if Device:hasSeamlessWifiToggle() and G_reader_settings:readSetting("wifi_enable_action") ~= "turn_on" then
            try(function() require("aleph_bo_dialog_ui").notice{
                title = _("BookOrbit sync waits for Wi-Fi"),
                text = _("KOReader does not turn Wi-Fi on by itself, so BookOrbit syncs only while Wi-Fi is on. To sync whenever needed, set KOReader's Network → Action when Wi-Fi is off to Turn on."),
            } end)
        end
    end
    if page and page.refresh then page:refresh() end
    try(function() if browser then browser:updateItems() end end)
end

BoS.ACTIONS["bo-wifi-only"] = function(page, action, browser)
    local s = settings()
    s.skip_sync_when_offline = s.skip_sync_when_offline ~= true
    save(s)
    local inst = Controller().current()
    if inst then inst.settings.skip_sync_when_offline = s.skip_sync_when_offline end
    if page and page.refresh then page:refresh() end
end

BoS.ACTIONS["bo-verify"] = function(page, action, browser)
    local function set(off)
        local s = settings()
        s.no_verify = off or nil
        save(s)
        local inst = Controller().current()
        if inst then inst.settings = s end
        if page and page.refresh then page:refresh() end
    end
    if settings().no_verify then return set(false) end
    require("aleph_confirm").show{
        title = _("Turn off the certificate check?"),
        text = _("Only for a server of your own with its own certificate. Without the check, someone on the same network could pose as your server and read your password."),
        ok_label = _("Turn off"),
        on_ok = function() set(true) end,
    }
end

BoS.ACTIONS["bo-sync"] = function(page, action, browser)
    local inst = liveController()
    if inst then inst:syncThisBook() end
end

BoS.ACTIONS["bo-signout"] = function(page, action, browser)
    require("aleph_confirm").show{
        title = _("Sign out of BookOrbit?"),
        text = _("Sync with BookOrbit stops on this e-reader. Your books and what was synced stay as they are."),
        ok_label = _("Sign out"),
        on_ok = function()
            local s = settings()
            local inst = Controller().current()
            if inst then inst:setAutoSync(false, true) end
            s.userkey, s.auto_sync = nil, false
            save(s)
            if inst then inst.settings = s; inst:registerEvents() end
            if page and page.refresh then page:refresh() end
            try(function() if browser then browser:updateItems() end end)
        end,
    }
end

return BoS
