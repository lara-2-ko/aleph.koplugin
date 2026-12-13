-- Aleph modification, 2026-12-12 (1.4.84): Connect WebDAV.
--[[--
Tools > Aleph sync > Connect WebDAV: the server's address, user name,
password and folder, checked in the background before anything is saved
(the folder is made when it is not there yet). Saved as KOReader saves a
WebDAV server: aleph_cloud_server = { type = "webdav", name, address,
username, password, url = folder }, so the rest of Aleph sync
(aleph_cloud_sync.lua, aleph_goal_sync.lua, aleph_stats_sync.lua) uses it
through aleph_webdav.lua. A server whose certificate cannot be checked
(a NAS with its own certificate) is used only after the reader says so
(no_verify, for that server alone).

A WebDAV server already in KOReader's Cloud storage can be chosen with
"Sync folder" instead, like a Dropbox folder.
]]

local _ = require("aleph_gettext")
local try = require("aleph_try").call
local logger = require("logger")

local Connect = {}

-- The fields as typed, made into a server entry; nil and why when they will
-- not do. The folder gets one leading slash and no trailing one.
function Connect.serverFrom(address, username, password, folder, no_verify)
    address = tostring(address or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if address ~= "" and not address:match("^%a+://") then address = "https://" .. address end
    if not address:match("^[Hh][Tt][Tt][Pp][Ss]?://[^/%s]+") then
        return nil, _("Type the server's address, such as https://cloud.example.com/remote.php/dav/files/you")
    end
    address = address:gsub("/+$", "")
    folder = tostring(folder or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("/+$", "")
    if folder ~= "" and folder:sub(1, 1) ~= "/" then folder = "/" .. folder end
    local host = address:match("^%a+://([^/:]+)") or address
    return { type = "webdav", name = "WebDAV (" .. host .. ")", address = address,
        username = tostring(username or ""), password = tostring(password or ""), url = folder,
        no_verify = no_verify == true or nil }
end

-- 1.4.86: whether an address is plain http (anyone on the
-- same Wi-Fi, or between it and the server, can read the password).
function Connect.plain(address)
    return tostring(address or ""):match("^[Hh][Tt][Tt][Pp]://") ~= nil
end

-- Whether an address goes unencrypted to a server outside the home network.
function Connect.plainOutside(address)
    address = tostring(address or "")
    if not address:match("^[Hh][Tt][Tt][Pp]://") then return false end
    local host = address:match("^%a+://([^/:]+)") or ""
    if host == "localhost" or host:match("%.local$") or host:match("%.lan$") or host:match("%.home$") then return false end
    if host:match("^10%.") or host:match("^192%.168%.") or host:match("^127%.") then return false end
    local b = tonumber(host:match("^172%.(%d+)%."))
    if b and b >= 16 and b <= 31 then return false end
    return true
end

local function notice(title, text)
    local ok = pcall(function() require("aleph_bo_dialog_ui").notice{ title = title, text = text } end)
    if not ok then
        require("ui/uimanager"):show(require("ui/widget/infomessage"):new{ text = title .. "\n\n" .. text })
    end
end

-- Saves the server and turns Aleph sync on.
function Connect.save(server)
    local gs = G_reader_settings
    gs:saveSetting("aleph_cloud_server", server)
    gs:delSetting("aleph_cloud_access")
    gs:saveSetting("aleph_cloud_enabled", true)
    gs:saveSetting("aleph_cloud_folder_made", false)
    try(function() gs:flush() end)
    logger.info("Aleph: WebDAV connected:", server.address, server.url)
end

-- Checks the server in the background; on_result(ok, why, made_folder).
-- create: a folder not there yet is made (Aleph sync's); else "not_found".
function Connect.check(server, on_result, create)
    local Job = require("aleph_job")
    local File = require("aleph_file")
    local dir = require("datastorage"):getDataDir() .. "/cache/aleph/cloud"
    try(function() require("util").makePath(dir) end)
    local result = dir .. "/webdav-check-" .. os.time() .. ".lua"
    os.remove(result)
    if create == nil then create = true end
    local pid = Job.start(function()
        local out = {}
        local okp, err = pcall(function()
            local W = require("aleph_webdav")
            local ok, why = W.check(server)
            if not ok and why == "not_found" and create then
                local made, merr = W.createFolder(server.url or "", W.credentials(server))
                if made then ok, why, out.made = true, nil, true else why = merr end
            end
            out.ok, out.why = ok, why
        end)
        if not okp then out.ok, out.why = false, tostring(err) end
        File.write(result, out)
    end, { name = "webdav check" })
    if not pid then return on_result(false, "not started") end
    Job.watch(pid, { every = 1, timeout = 45, on_done = function(late)
        local r = File.read(result) or {}
        os.remove(result)
        if late then return on_result(false, "the server did not answer in time") end
        on_result(r.ok == true, r.why, r.made == true)
    end })
end

-- What went wrong, for the reader.
function Connect.reason(why)
    why = tostring(why or "")
    if why == "login" then return _("The server did not accept the user name or password.") end
    if why == "not_found" then return _("That folder is not on the WebDAV server.") end
    if require("aleph_https").isCertificateError(why) then return _("The server's certificate could not be checked.") end
    if why:match("^list folder: 405") or why:match("^list folder: 501") then
        return _("This address does not answer as a WebDAV server. Check the address (for Nextcloud it ends in /remote.php/dav/files/your-user-name).")
    end
    return why
end

-- The form: address, user name, password, folder; checked, then
-- opts.on_ok(server, made_folder). opts: title, old (an entry to start
-- from), default_folder, folder_hint, create (make a missing folder).
function Connect.ask(opts)
    local UIManager = require("ui/uimanager")
    local online = false
    pcall(function() online = require("ui/network/manager"):isConnected() and true or false end)
    if not online then
        return notice(opts.title, _("Turn on Wi-Fi first, then try again."))
    end
    local old = type(opts.old) == "table" and opts.old or {}
    local dialog
    local function connect(fields, no_verify, plain_ok)
        local server, bad = Connect.serverFrom(fields[1], fields[2], fields[3], fields[4], no_verify)
        if not server then return notice(opts.title, bad) end
        -- 1.4.86: an http:// address is confirmed BEFORE
        -- anything is sent: the check itself sends the user name and password.
        if Connect.plain(server.address) and not plain_ok then
            require("aleph_confirm").show{
                title = _("Unencrypted connection"),
                text = (Connect.plainOutside(server.address)
                    and _("This address starts with http:// and is outside your home network: your user name, password and reading would travel unencrypted over the internet. Use https:// if the server offers it.")
                    or _("This address starts with http://: your user name, password and reading travel unencrypted, and anyone on the same Wi-Fi can read them. Use https:// if the server offers it."))
                    .. "\n\n" .. _("Send them anyway?"),
                ok_label = _("Send anyway"),
                on_ok = function() connect(fields, no_verify, true) end,
            }
            return
        end
        -- 1.4.87: the agreement is kept with the server (aleph_webdav.lua's W.plainOk).
        if Connect.plain(server.address) then server.plain_ok = true end
        try(function() require("aleph_toast").show(_("Checking the WebDAV server…")) end)
        Connect.check(server, function(ok, why, made)
            if ok then return opts.on_ok(server, made) end
            if not no_verify and require("aleph_https").isCertificateError(why) then
                require("aleph_confirm").show{
                    title = _("Certificate not checked"),
                    text = _("The server's certificate could not be checked (a home server often has its own). Connect anyway? Only do this for a server you know."),
                    ok_label = _("Connect anyway"),
                    on_ok = function() connect(fields, true, plain_ok) end,
                }
                return
            end
            notice(_("WebDAV not connected"), Connect.reason(why))
        end, opts.create)
    end
    dialog = require("ui/widget/multiinputdialog"):new{
        title = opts.title,
        fields = {
            { text = old.address or "", hint = _("Address, such as https://cloud.example.com/remote.php/dav/files/you") },
            { text = old.username or "", hint = _("User name") },
            { text = old.password or "", hint = _("Password (an app password if the server offers them)"), text_type = "password" },
            { text = old.url or opts.default_folder or "", hint = opts.folder_hint or _("Folder on the server, such as /Aleph sync") },
        },
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Connect"), is_enter_default = true, callback = function()
                local fields = dialog:getFields()
                UIManager:close(dialog)
                connect(fields, false)
            end },
        } },
    }
    UIManager:show(dialog)
    pcall(function() dialog:onShowKeyboard() end)
end

-- Tools > Aleph sync > Connect WebDAV.
function Connect.open(_ui, on_done)
    local T = require("ffi/util").template
    local old = G_reader_settings:readSetting("aleph_cloud_server")
    Connect.ask{
        title = _("Connect WebDAV"),
        old = type(old) == "table" and old.type == "webdav" and old or nil,
        default_folder = "/Aleph sync",
        create = true,
        on_ok = function(server, made)
            Connect.save(server)
            local text = made and T(_("Aleph made the folder %1 on the server and will sync through it."), server.url ~= "" and server.url or "/")
                or _("Aleph will sync through this folder.")
            text = text .. "\n\n" .. _("Do the same on your other e-reader, with the same folder.")
            notice(_("WebDAV connected"), text)
            if on_done then try(on_done, true) end
        end,
    }
end

-- 1.4.85: Settings > WebDAV library: the server and the books' folder
-- (aleph_webdav_library.lua). Starts from the library's server, else Aleph
-- sync's WebDAV server (then only the folder needs typing). The folder must
-- be there already.
function Connect.openLibrary(browser, on_done)
    local cur = browser and browser.settings and browser.settings.webdav_library
    local sync = G_reader_settings:readSetting("aleph_cloud_server")
    local old = type(cur) == "table" and cur or nil
    if not old and type(sync) == "table" and sync.type == "webdav" then
        old = { address = sync.address, username = sync.username, password = sync.password, url = "", no_verify = sync.no_verify }
    end
    Connect.ask{
        title = _("WebDAV library"),
        old = old,
        default_folder = "",
        folder_hint = _("Folder with your books, such as /Books"),
        create = false,
        on_ok = function(server)
            browser:persistSetting("webdav_library", server)
            pcall(function() require("aleph_webdav_library").forget() end)
            logger.info("Aleph: WebDAV library set:", server.address, server.url)
            notice(_("WebDAV library set"), _("Your books show in the Library: tap the source at the top and choose WebDAV. A tap on a book downloads it to this e-reader and opens it."))
            if on_done then try(on_done, true) end
        end,
    }
end

-- Disconnect: Aleph forgets the server here (nothing is sent anywhere).
function Connect.askDisconnect(on_done)
    require("aleph_confirm").show{
        title = _("Disconnect WebDAV?"),
        text = _("Aleph sync stops on this e-reader, and Aleph forgets the server's address and password here. Your files on the server stay where they are."),
        ok_label = _("Disconnect"),
        on_ok = function()
            local gs = G_reader_settings
            gs:delSetting("aleph_cloud_server")
            gs:delSetting("aleph_cloud_access")
            gs:saveSetting("aleph_cloud_enabled", false)
            try(function() gs:flush() end)
            logger.info("Aleph: WebDAV disconnected")
            if on_done then try(on_done) end
        end,
    }
end

return Connect
