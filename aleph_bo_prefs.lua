-- Aleph modification, 2026-12-07 (1.4.6): BookOrbit sync's settings, read
-- without loading the sync itself (aleph_bo_controller.lua and BookOrbit's
-- aleph_bo_* files are loaded only while it is on).
--
-- G_reader_settings "aleph_bookorbit": server_url, username, userkey (the
-- password's MD5, as BookOrbit's plugin keeps it), auto_sync (Sync with
-- BookOrbit on), and what the sync records (last_sync, last_error…).
local Prefs = {}

Prefs.KEY = "aleph_bookorbit"

function Prefs.raw()
    local ok, s = pcall(function() return G_reader_settings:readSetting(Prefs.KEY) end)
    return ok and type(s) == "table" and s or nil
end

function Prefs.signedIn(s)
    s = s or Prefs.raw()
    return s ~= nil and s.server_url ~= nil and s.username ~= nil and s.userkey ~= nil
end

-- Signed in and turned on: the sync runs, Dropbox's book sync pauses and the
-- Sync buttons run this one.
function Prefs.syncOn(s)
    s = s or Prefs.raw()
    return Prefs.signedIn(s) and s.auto_sync == true
end

return Prefs
