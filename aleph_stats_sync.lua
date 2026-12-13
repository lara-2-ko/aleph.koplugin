-- Aleph modification, 2026-11-24 (1.3.43): KOReader's reading statistics
-- synced through Dropbox on their own, with each book counted once.
--[[--
KOReader's Reading statistics can keep statistics.sqlite3 in a cloud folder
(Reading statistics > Settings > Cloud sync), but only when "Sync now" is
tapped, and it takes two copies of a book for two books: its merge matches a
book by title, authors AND the file's partial MD5, and Calibre rewrites a
book's file each time it sends or polishes it, so the two Kindles' copies of
one book have different MD5s (Carrie, 23 Nov).

What this does, with the folder chosen there (Dropbox only):

  * runs the same sync on its own: a few seconds after a book is closed and
    when Wi-Fi comes on with no book open, at most every 15 minutes, and
    with Aleph sync's Sync. Everything online runs in a background process
    (aleph_job.lua), never on KOReader's own loop;
  * merges with KOReader's own merge (ReaderStatistics.onSync, unchanged)
    and nothing else: Aleph's putting together of one book's rows joined
    different books (1.3.43 to 1.3.49) and was taken out;
  * keeps the same files as KOReader's own Sync now (the remote
    statistics.sqlite3 in that folder, statistics.sqlite3.sync as the copy
    of the last sync), so the two can be used together;
  * keeps a copy of the database from before, once a day
    (statistics.sqlite3.aleph-backup in KOReader's settings folder).

    StatsSync.server()           the folder chosen in Reading statistics, or nil
    StatsSync.run(ui, opts)      opts.force (Sync: now), opts.silent
    StatsSync.auto(ui, stats)    when due (no book open; at most every 15 minutes)
    StatsSync.restore(on_done)   the statistics from before 1.3.43 put back
    StatsSync.putBack(...)       a merge that lost reading undone
]]

local try = require("aleph_try").call
local File = require("aleph_file")
local Job = require("aleph_job")
local logger = require("logger")
local _ = require("aleph_gettext")

local StatsSync = {}

StatsSync.MIN_GAP = 15 * 60
StatsSync.TIMEOUT = 400 -- 1.3.60: was 180, under the 300 s a request may take (3 tries)
local BACKUP_EVERY = 86400
local REMOTE_NAME = "statistics.sqlite3"

local function gs() return G_reader_settings end

function StatsSync.server()
    local st = gs() and gs():readSetting("statistics")
    local s = type(st) == "table" and st.sync_server or nil
    if type(s) == "table" and s.type == "dropbox" and type(s.password) == "string" and s.password ~= "" then
        return s, st
    end
    -- 1.4.7: Dropbox connected with Aleph's own app (Connect Dropbox): the
    -- statistics go to Aleph's folder too, with no Cloud sync to set in
    -- KOReader (its own Cloud storage cannot use Aleph's app).
    local c = gs() and gs():readSetting("aleph_cloud_server")
    if type(c) == "table" and c.aleph_app and type(c.password) == "string" and c.password ~= "" then
        return c, st
    end
    -- 1.4.84: WebDAV: the one chosen in Reading statistics (KOReader's own
    -- Cloud sync can use WebDAV too), else Aleph sync's own.
    -- (1.4.87: a plain http:// one only once the reader agreed, plain_ok.)
    local function webdav(x)
        return type(x) == "table" and x.type == "webdav" and type(x.address) == "string" and x.address:match("^[Hh][Tt][Tt][Pp][Ss]?://[^/]") ~= nil
            and (not x.address:match("^[Hh][Tt][Tt][Pp]://") or x.plain_ok == true)
    end
    if webdav(s) then return s, st end
    if webdav(c) then return c, st end
    return nil, st
end

-- KOReader's own merge, from the statistics plugin of the screen asking.
local function statisticsOf(ui)
    local cands = { ui }
    pcall(function() cands[#cands + 1] = require("apps/reader/readerui").instance end)
    pcall(function() cands[#cands + 1] = require("apps/filemanager/filemanager").instance end)
    for _i, u in ipairs(cands) do
        local s = type(u) == "table" and u.statistics
        if type(s) == "table" and type(s.onSync) == "function" then return s end
    end
end

local function dbPath() return require("datastorage"):getSettingsDir() .. "/statistics.sqlite3" end

local function baseOf(server)
    local u = tostring(server.url or ""):gsub("/+$", "")
    if u ~= "" and not u:match("^/") then u = "/" .. u end
    return u
end

-- ------------------------------------------------------------ SQL

local function rows(conn, sql)
    local st = conn:prepare(sql)
    local res = st:resultset("i")
    st:close()
    local out = {}
    if res then
        for i = 1, #(res[1] or {}) do
            local r = {}
            for c = 1, #res do r[c] = res[c][i] end
            out[i] = r
        end
    end
    return out
end
local function run(conn, sql, ...)
    local st = conn:prepare(sql)
    if select("#", ...) > 0 then st:bind(...) end
    st:step()
    st:close()
end

-- ------------------------------------------------------------ the sync

local running = false
local function lastRun() return tonumber(gs():readSetting("aleph_stats_sync_last")) or 0 end

-- Aleph modification, 2026-11-25 (1.3.81): whether an SQLite file opens and its
-- own check passes (PRAGMA quick_check says "ok"). A file that cannot be opened
-- or fails is not healthy. 1.3.931: nor is one whose check gives no answer.
local function healthy(SQ3, file)
    local ok, res = pcall(function()
        local c = SQ3.open(file)
        local okq, r = pcall(rows, c, "PRAGMA quick_check;")
        pcall(c.close, c)
        if okq and type(r) == "table" and type(r[1]) == "table" then return r[1][1] end
        return nil
    end)
    if not ok then return false end
    return res == "ok"
end
StatsSync.healthy = healthy

local function copyFile(from, to)
    local fi = io.open(from, "rb")
    if not fi then return false end
    local data = fi:read("*a")
    fi:close()
    local fo = io.open(to .. ".part", "wb")
    if not fo then return false end
    local wrote = fo:write(data)
    local closed = fo:close()
    if not wrote or not closed then os.remove(to .. ".part"); return false end
    return os.rename(to .. ".part", to)
end

-- Whether the statistics are due for an automatic sync (1.3.77: by the reader's gap).
function StatsSync.isDue()
    local gap = require("aleph_sync_options").gapSeconds("stats")
    return gap ~= nil and os.time() - lastRun() >= gap
end

-- 1.3.926: the statistics as in the copy `pre`, written back as one SQLite
-- transaction: no file is replaced, and reading recorded since the merge
-- began (`since`, a quarter of an hour allowed for the page then open) stays.
function StatsSync.restoreSQL(pre, since)
    return {
        "ATTACH DATABASE '" .. pre:gsub("'", "''") .. "' AS pre;",
        "BEGIN IMMEDIATE;",
        "CREATE TEMP TABLE newer AS SELECT * FROM page_stat_data WHERE start_time >= " .. math.floor(since - 900) .. ";",
        "DELETE FROM page_stat_data;",
        "INSERT OR REPLACE INTO book SELECT * FROM pre.book;",
        "INSERT OR IGNORE INTO page_stat_data SELECT * FROM pre.page_stat_data;",
        "INSERT OR IGNORE INTO page_stat_data SELECT * FROM newer;",
        "DROP TABLE newer;",
        "COMMIT;",
    }
end
-- (1.3.927: not called "restore", the name of the putting back further down,
-- which took its place.)
function StatsSync.putBack(conn, pre, since)
    local ok = pcall(function()
        pcall(conn.set_busy_timeout, conn, 5000)
        for _i, sql in ipairs(StatsSync.restoreSQL(pre, since)) do conn:exec(sql) end
    end)
    if not ok then pcall(function() conn:exec("ROLLBACK;") end) end
    pcall(function() conn:exec("DETACH DATABASE pre;") end)
    return ok
end

-- 1.4.88: what a statistics sync needs on the device, for a database of
-- db_size bytes: the most the server's copy may be (stats_max: four times
-- this database, at least 64 MB, at most 256 MB) and the free bytes needed:
-- the larger of (that copy + the safety copy + 30 MB) and (three times the
-- database + 60 MB: the daily copy, the safety copy and the merged one).
StatsSync.MB = 1024 * 1024
function StatsSync.roomNeeded(db_size)
    local MB = StatsSync.MB
    db_size = tonumber(db_size) or 0
    local stats_max = math.min(256 * MB, math.max(64 * MB, 4 * db_size))
    local need = math.max(stats_max + db_size + 30 * MB, 3 * db_size + 60 * MB)
    return stats_max, need
end
-- Whether `free` bytes are enough for `need`: true, or false and why.
-- Unknown free space is not enough.
function StatsSync.roomOk(free, need)
    if type(free) ~= "number" then return false, "the free space on this device could not be read: statistics not synced" end
    if free < need then
        return false, "not enough room for the statistics copy (" .. math.floor(free / StatsSync.MB) .. " MB free, "
            .. math.ceil(need / StatsSync.MB) .. " MB needed)"
    end
    return true
end

function StatsSync.run(ui, opts)
    opts = opts or {}
    local server, st = StatsSync.server()
    if not server or (type(st) == "table" and st.is_enabled == false) then return false, "not set" end
    if running then return false, "running" end
    -- 1.3.50: not until the statistics joined wrongly by 1.3.43-1.3.49 are
    -- put back on this device (or there was nothing to put back): a merge
    -- with the copy in Dropbox would bring the wrong books back.
    if StatsSync.needsRestore() then return false, "restore first" end
    if not opts.force and os.time() - lastRun() < (require("aleph_sync_options").gapSeconds("stats") or StatsSync.MIN_GAP) then return false, "not due" end
    -- On its own only with no book open: the reader writes to the database
    -- as pages turn, and the merge must not wait on it (Sync: any time).
    if not opts.force then
        local open = false
        pcall(function()
            local r = require("apps/reader/readerui").instance
            open = r and r.document and true or false
        end)
        if open then return false, "book open" end
    end
    -- 1.3.48: from Home (no book open) the file browser has no statistics
    -- plugin of its own: KOReader's merge is the one kept from the last book
    -- (StatsSync.noteMerge), or read from the plugin's file in the
    -- background process (the Paperwhite never synced from Home, 24 Nov).
    local stats = statisticsOf(ui) or opts.stats
    if not Job.available() then return false, "no background process" end
    local online = false
    pcall(function() online = require("ui/network/manager"):isConnected() and true or false end)
    if not online then return false, "offline" end
    -- What the reader has not written yet goes in first (a book open: Sync).
    -- 1.3.54: not synced if that did not work.
    if stats and stats.ui and stats.ui.document then
        local flushed = try(function() if stats.insertDB then stats:insertDB() end end)
        if not flushed then return false, "the open book's statistics could not be written" end
    end
    local merge = stats and stats.onSync or StatsSync._merge
    local union_backup = not gs():readSetting("aleph_stats_union_1351")
    local cloud
    pcall(function() cloud = require("aleph_cloud_sync").server() end)
    local db = dbPath()
    local dir = require("datastorage"):getDataDir() .. "/cache/aleph/stats"
    try(function() require("util").makePath(dir) end)
    local result = dir .. "/result-" .. os.time() .. ".lua"
    os.remove(result)
    running = true
    pcall(function() require("aleph_mem").mark("statistics sync") end)
    gs():saveSetting("aleph_stats_sync_last", os.time())
    local pid = Job.start(function()
        local out = { ok = false }
        local ok, err = pcall(function()
            local SQ3 = require("lua-ljsqlite3/init")
            -- 1.4.84: Aleph's WebDAV client for a WebDAV server.
            local api = require(server.type == "webdav" and "aleph_webdav" or "aleph_dropbox")
            if not merge then
                package.path = "plugins/statistics.koplugin/?.lua;" .. package.path
                local okp, RS = pcall(dofile, "plugins/statistics.koplugin/main.lua")
                merge = okp and type(RS) == "table" and type(RS.onSync) == "function" and RS.onSync or nil
            end
            if not merge then out.error = "KOReader's statistics plugin not found"; return end
            local token, why
            if server.type == "webdav" then
                token, why = api.credentials(server)
            elseif type(server.address) == "string" and server.address ~= "" then
                token, why = api.getAccessToken(server.password, server.address)
            else
                token = server.password
            end
            -- 1.3.46: the folder chosen in Reading statistics may hold an
            -- older sign-in (24 Nov: "token request: 400"); Aleph sync's
            -- own Dropbox sign-in is tried then, for the same folder.
            if not token and server.type ~= "webdav" and type(cloud) == "table" and cloud.type == "dropbox" and cloud.password ~= server.password then
                local t2, why2
                if type(cloud.address) == "string" and cloud.address ~= "" then
                    t2, why2 = api.getAccessToken(cloud.password, cloud.address)
                end
                if t2 then token, out.used_aleph_signin = t2, true
                else why = tostring(why) .. "; Aleph sync's: " .. tostring(why2) end
            end
            if not token then out.error = "no token: " .. tostring(why); return end
            local backup = db .. ".aleph-backup"
            -- 1.3.53: before the download, so a failed download does not keep
            -- it from being done (the Paperwhite's failed twice, 24 Nov).
            -- 1.3.51: the first copy is kept for good (aleph-before), and
            -- once its reading is added back (what the merges of 24 Nov took
            -- away), before the daily copy is made again.
            local lfs2 = require("libs/libkoreader-lfs")
            local before_copy = db .. ".aleph-before"
            if lfs2.attributes(before_copy, "mode") ~= "file" and lfs2.attributes(backup, "mode") == "file" then
                copyFile(backup, before_copy)
            end
            if union_backup and lfs2.attributes(before_copy, "mode") == "file" then
                out.union = StatsSync.addFrom(SQ3, db, before_copy)
            end
            -- A copy from before, once a day.
            -- 1.3.963: a copy set aside by an interrupted rotation comes back first.
            if lfs2.attributes(backup, "mode") ~= "file" and lfs2.attributes(backup .. ".old", "mode") == "file" then
                os.rename(backup .. ".old", backup)
            end
            local battr = require("libs/libkoreader-lfs").attributes(backup)
            if not battr or os.time() - (battr.modification or 0) > BACKUP_EVERY then
                os.remove(backup .. ".new")
                local c = SQ3.open(db)
                local bok = pcall(function() c:exec("VACUUM INTO '" .. (backup .. ".new"):gsub("'", "''") .. "';") end)
                c:close()
                -- 1.3.81: the old copy is replaced only by a healthy one with at
                -- least as much reading in it (a damaged or emptied database must
                -- not wipe out the good copy a day later).
                local function readingIn(file)
                    local okc, n = pcall(function()
                        local cc = SQ3.open(file)
                        local r = rows(cc, "SELECT COUNT(*) FROM page_stat_data;")
                        cc:close()
                        return tonumber((r[1] or {})[1])
                    end)
                    return okc and n or nil
                end
                local keep_old = false
                if bok and battr then
                    local n_new, n_old = readingIn(backup .. ".new"), readingIn(backup)
                    if n_new and n_old and n_new < n_old then keep_old = true end
                end
                if bok and not healthy(SQ3, backup .. ".new") then keep_old = true end
                if bok and not keep_old then
                    -- 1.3.959: the earlier copy goes aside first and comes back if
                    -- the new one cannot take its place.
                    local aside = backup .. ".old"
                    local had = lfs2.attributes(backup, "mode") == "file"
                    local moved = true
                    if had then
                        os.remove(aside)
                        moved = os.rename(backup, aside) and true or false
                    end
                    if moved and os.rename(backup .. ".new", backup) then
                        os.remove(aside)
                    else
                        if had and moved then os.rename(aside, backup) end
                        os.remove(backup .. ".new")
                        pcall(function() require("logger").warn("Aleph: statistics: today's copy could not be put in place; the earlier copy is kept") end)
                    end
                elseif bok then
                    os.remove(backup .. ".new")
                    pcall(function() require("logger").warn("Aleph: statistics: today's copy is smaller or damaged; the earlier copy is kept") end)
                end
            end
            local income = dir .. "/income.sqlite3"
            api.TOTAL_TIMEOUT = 300
            local first_before
            -- 1.3.54: download, merge, send only over the revision downloaded;
            -- when the other device sent one meanwhile ("conflict"), again
            -- (the merge only adds, so doing it again loses nothing).
            for attempt = 1, 3 do
                os.remove(income)
                -- 1.3.47: tried again after a moment (Paperwhite, 24 Nov).
                -- 1.4.87: the copy on the server is read up to
                -- four times this database (at least 64 MB, at most 256 MB), and
                -- only with room for it and the safety copy made before the merge.
                -- 1.4.88: refused when below EITHER
                -- need (it was both), and when the free space cannot be read.
                local db_size = tonumber(lfs2.attributes(db, "size")) or 0
                local stats_max, need = StatsSync.roomNeeded(db_size)
                local okd, usage = pcall(function() return require("util").diskUsage(dir) end)
                local free = okd and type(usage) == "table" and tonumber(usage.available) or nil
                local room_ok, room_why = StatsSync.roomOk(free, need)
                if not room_ok then out.error = room_why; return end
                local code, why_dl, rev = api.downloadFile(baseOf(server) .. "/" .. REMOTE_NAME, token, income, stats_max)
                local tries = 0
                while not code and why_dl ~= "too big" and tries < 2 do
                    tries = tries + 1
                    os.execute("sleep " .. (3 * tries))
                    code, why_dl, rev = api.downloadFile(baseOf(server) .. "/" .. REMOTE_NAME, token, income, stats_max)
                end
                -- 1.3.54: only Dropbox's "not found" means there is none yet.
                local none = code == 404 or api.isNotFound(code, why_dl)
                if code ~= 200 and not none then
                    out.error = "download: " .. tostring(code) .. (why_dl and (" " .. tostring(why_dl):sub(1, 120)) or ""); return
                end
                local has_income = code == 200
                -- 1.3.60: a copy came but Dropbox gave no revision with it: no
                -- sending over it blind (that would overwrite what the other
                -- device may have sent meanwhile). Next time.
                if has_income and not rev then
                    out.error = "Dropbox gave no revision with the database: not sent, next time"; return
                end
                -- 1.3.81: a copy from Dropbox that does not open or fails its own
                -- check (a download cut short) is not merged and not replaced.
                if has_income and not healthy(SQ3, income) then
                    os.remove(income)
                    out.error = "the copy in Dropbox is damaged or was cut short: nothing merged, nothing sent"; return
                end
                local conn = SQ3.open(db)
                pcall(conn.set_busy_timeout, conn, 5000)
                local before = tonumber((rows(conn, "SELECT COUNT(*) FROM page_stat_data;")[1] or {})[1]) or 0
                -- 1.3.60: also the time read and the distinct moments: a merge only
                -- adds, so neither may fall (a count alone hides 100 lost + 200 added).
                local function mass(c)
                    -- 1.3.962: and a sum of the starts and pages too, so two copies with the
                    -- same counts but other rows are not taken for equal.
                    local r = rows(c, "SELECT IFNULL(SUM(duration),0), COUNT(DISTINCT start_time), IFNULL(SUM(start_time),0) + IFNULL(SUM(page),0) FROM page_stat_data;")[1] or {}
                    return tonumber(r[1]) or 0, tonumber(r[2]) or 0, tonumber(r[3]) or 0
                end
                local dur_before, moments_before = mass(conn)
                -- 1.3.74: what the copy in Dropbox holds, to see after the merge
                -- whether this device added anything to it.
                local income_mass
                if has_income then
                    local _okc, iconn0 = pcall(SQ3.open, income)
                    if iconn0 then pcall(function()
                        local d0, m0, f0 = mass(iconn0)
                        income_mass = { rows = tonumber((rows(iconn0, "SELECT COUNT(*) FROM page_stat_data;")[1] or {})[1]) or -1,
                            dur = d0, moments = m0, fp = f0,
                            books = tonumber((rows(iconn0, "SELECT COUNT(*) FROM book;")[1] or {})[1]) or -1 }
                    end) end
                    if iconn0 then iconn0:close() end
                end
                first_before = first_before or before
                conn:close()
                -- 1.3.51: KOReader's merge without its copy of the last sync: only
                -- putting together, never taking away (with it, what the other
                -- device lacked counted as deleted: 24 Nov 16:23, 120 -> 116 books).
                os.remove(db .. ".sync")
                -- 1.3.54: a copy just before the merge, put back if the merge
                -- leaves fewer reading rows than it found.
                local pre = dir .. "/pre-merge.sqlite3"
                os.remove(pre)
                local cpre = SQ3.open(db)
                local pre_ok = pcall(function() cpre:exec("VACUUM INTO '" .. pre:gsub("'", "''") .. "';") end)
                cpre:close()
                -- 1.3.81: no copy to put back to, no merge.
                if not pre_ok then
                    os.remove(pre); os.remove(income)
                    out.error = "could not make the safety copy before the merge: nothing merged"; return
                end
                local merge_at = os.time()
                local merged_ok = merge(db, dir .. "/no-last-sync.sqlite3", has_income and income or (dir .. "/none.sqlite3"))
                os.remove(income)
                if not merged_ok then out.error = "KOReader's merge did not finish"; return end
                conn = SQ3.open(db)
                out.rows_before = first_before
                out.rows_after = tonumber((rows(conn, "SELECT COUNT(*) FROM page_stat_data;")[1] or {})[1]) or 0
                out.books = tonumber((rows(conn, "SELECT COUNT(*) FROM book;")[1] or {})[1]) or 0
                -- 1.3.54: a merge must never leave fewer reading rows than before it.
                local dur_after, moments_after, fp_after = mass(conn)
                if out.rows_after < before or dur_after < dur_before or moments_after < moments_before then
                    -- 1.3.926: put back inside the database (the file was
                    -- replaced and its journal removed, with a book maybe open).
                    local put_back = pre_ok and StatsSync.putBack(conn, pre, merge_at)
                    conn:close()
                    if put_back then os.remove(pre) end
                    out.error = "the merge left less reading (" .. before .. " -> " .. out.rows_after .. " rows, "
                        .. dur_before .. " -> " .. dur_after .. " s): "
                        .. (put_back and "put back as before, not sent" or "not sent")
                    return
                end
                os.remove(pre)
                -- 1.3.74: the merge only adds: when the merged statistics are as
                -- large as the copy in Dropbox in every count, that copy already
                -- holds everything, and nothing is copied or sent.
                if income_mass and income_mass.rows == out.rows_after and income_mass.dur == dur_after
                        and income_mass.moments == moments_after and income_mass.fp == fp_after and income_mass.books == out.books then
                    conn:close()
                    out.ok, out.attempts, out.nothing_to_send = true, attempt, true
                    break
                end
                -- A whole copy to send (not the file being written to).
                local snap = dir .. "/" .. REMOTE_NAME
                os.remove(snap)
                local vok = pcall(function() conn:exec("VACUUM INTO '" .. snap:gsub("'", "''") .. "';") end)
                conn:close()
                -- 1.3.959: no copy of the live file (it may be half written): no snapshot, nothing sent.
                if not vok then os.remove(snap); out.error = "could not make a copy of the statistics to send"; return end
                local cond = nil -- (no database there and none read: nothing to overwrite)
                if has_income and rev then cond = rev elseif none then cond = false end
                local up, up_text = api.uploadFile(baseOf(server), token, snap, cond)
                if not up then os.execute("sleep 3"); up, up_text = api.uploadFile(baseOf(server), token, snap, cond) end
                os.remove(snap)
                if up == 200 then
                    out.ok = true
                    out.attempts = attempt
                    break
                end
                if up == 409 and type(up_text) == "string" and up_text:find("conflict", 1, true) then
                    out.conflicts = (out.conflicts or 0) + 1 -- sent by the other device meanwhile: again
                else
                    out.error = "upload: " .. tostring(up) .. (up_text and (" " .. tostring(up_text):sub(1, 120)) or ""); return
                end
            end
            if not out.ok and not out.error then out.error = "the other device kept sending: sent next time" end
        end)
        if not ok then out.error = tostring(err) end
        File.write(result, out)
    end, { optional = true, name = "statistics sync" })
    if not pid then
        -- 1.3.72: put off for memory or because two other jobs were running:
        -- looked at again in a minute (the time stamped above made it 15).
        running = false
        gs():saveSetting("aleph_stats_sync_last", os.time() - StatsSync.MIN_GAP + 60)
        return false, "not started"
    end
    Job.watch(pid, { every = 2, timeout = StatsSync.TIMEOUT, on_done = function(late)
        running = false
        pcall(function() require("aleph_mem").markEnd("statistics sync") end)
        local r = File.read(result) or {}
        os.remove(result)
        if (r.ok or r.union) and union_backup then gs():saveSetting("aleph_stats_union_1351", os.time()) end
        if r.union then
            logger.info("Aleph: statistics: reading from the copy kept before added back:", r.union.added_rows or 0, "rows,", r.union.added_books or 0, "books")
        end
        try(function() require("aleph_sync_status").record("stats", r.ok, late and "took too long" or r.error) end) -- 1.3.951
        if r.ok then
            if r.nothing_to_send then logger.info("Aleph: statistics: Dropbox already holds all of it, nothing sent") end
            logger.info("Aleph: statistics synced", r.used_aleph_signin and "(with Aleph sync's Dropbox sign-in):" or ":", r.books or "?",
                "books - reading rows", r.rows_before or "?", "->", r.rows_after or "?")
            try(function() require("aleph_stats_reader").forget() end)
            -- 1.3.70: Home is made again only when the sync changed something
            -- (the same rows before and after, nothing added:
            -- nothing on Home differs; it was rebuilt twice for nothing).
            local u = type(r.union) == "table" and r.union or {}
            local changed = r.rows_before ~= r.rows_after or (u.added_rows or 0) > 0 or (u.added_books or 0) > 0
                or r.rows_before == nil or r.rows_after == nil
            if changed then
                try(function() require("aleph_board_data").invalidateHabits() end)
                try(function() require("aleph_local").othersChanged("statistics changed") end)
            else
                logger.info("Aleph: statistics unchanged: Home is not made again")
            end
            if not opts.silent then
                try(function() require("aleph_toast").show(_("Reading statistics synced.")) end)
            end
        else
            logger.warn("Aleph: statistics sync failed:", late and "took too long" or r.error or "no answer")
            gs():saveSetting("aleph_stats_sync_last", os.time() - StatsSync.MIN_GAP + 5 * 60) -- again in 5 min
        end
        if opts.on_done then pcall(opts.on_done, r.ok and true or false) end
    end })
    return true
end

-- ------------------------------------------------------------ putting back (1.3.50)
-- The statistics as they were before Aleph first synced them (the copy kept
-- then), plus the reading done here since that copy, then sent to Dropbox in
-- place of the copy there (no merge with it: it holds the joined books).
local RESTORED = "aleph_stats_restored_1350"
function StatsSync.backupPath()
    local first = dbPath() .. ".aleph-before"
    if require("libs/libkoreader-lfs").attributes(first, "mode") == "file" then return first end
    return dbPath() .. ".aleph-backup"
end
-- 1.3.969: the put-back is OFF. It replaced statistics.sqlite3 and deleted its
-- -wal/-shm files in a background process while a book could be opened (and
-- the copy was not a transaction): 1.3.968, R2. It was only
-- for the books joined by 1.3.43-1.3.49, which the released Aleph never had;
-- both of the author's e-readers did it in November. Turn it on again only
-- with the database closed to every user for the whole replacement and an
-- atomic swap (tests: set StatsSync.RESTORE_ENABLED = true).
StatsSync.RESTORE_ENABLED = false
function StatsSync.needsRestore()
    if not StatsSync.RESTORE_ENABLED then return false end
    if gs():readSetting(RESTORED) then return false end
    local lfs = require("libs/libkoreader-lfs")
    if lfs.attributes(StatsSync.backupPath(), "mode") ~= "file" then
        gs():saveSetting(RESTORED, "nothing") -- never synced by Aleph: nothing to put back
        return false
    end
    return true
end
function StatsSync.backupTime()
    return require("libs/libkoreader-lfs").attributes(StatsSync.backupPath(), "modification")
end

-- In the background process: the reading of `from` (a statistics file) not
-- in `db` added to it, each book found by its MD5 (else added). Counts.
function StatsSync.addFrom(SQ3, db, from)
    local conn = SQ3.open(db)
    pcall(conn.set_busy_timeout, conn, 5000)
    conn:exec("ATTACH '" .. from:gsub("'", "''") .. "' AS src;")
    local list = rows(conn, "SELECT b.title, b.authors, b.md5, b.pages, b.series, b.language, p.page, p.start_time, p.duration, p.total_pages"
        .. " FROM src.page_stat_data p JOIN src.book b ON b.id = p.id_book;")
    local ids, added_books, touched = {}, 0, {}
    local before = tonumber((rows(conn, "SELECT COUNT(*) FROM main.page_stat_data;")[1] or {})[1]) or 0
    conn:exec("BEGIN;")
    local ok, err = pcall(function()
        for _i, r in ipairs(list) do
            local md5 = r[3]
            local id = md5 and ids[md5]
            if not id and md5 then
                local hit = rows(conn, "SELECT id FROM main.book WHERE md5 = '" .. tostring(md5):gsub("'", "''") .. "' LIMIT 1;")
                id = hit[1] and tonumber(hit[1][1])
            end
            if not id then
                run(conn, "INSERT INTO main.book (title, authors, notes, last_open, highlights, pages, series, language, md5, total_read_time, total_read_pages)"
                    .. " VALUES (?, ?, 0, ?, 0, ?, ?, ?, ?, 0, 0);", r[1], r[2], tonumber(r[8]) or 0, tonumber(r[4]) or 0, r[5], r[6], md5)
                id = tonumber((rows(conn, "SELECT last_insert_rowid();")[1] or {})[1])
                added_books = added_books + 1
            end
            if md5 then ids[md5] = id end
            run(conn, "INSERT OR IGNORE INTO main.page_stat_data (id_book, page, start_time, duration, total_pages) VALUES (?, ?, ?, ?, ?);",
                id, tonumber(r[7]) or 0, tonumber(r[8]) or 0, tonumber(r[9]) or 0, tonumber(r[10]) or 0)
            touched[id] = math.max(touched[id] or 0, tonumber(r[8]) or 0)
        end
        for id, last in pairs(touched) do
            run(conn, "UPDATE main.book SET last_open = MAX(last_open, ?),"
                .. " total_read_time = (SELECT COALESCE(SUM(duration), 0) FROM main.page_stat_data WHERE id_book = ?),"
                .. " total_read_pages = (SELECT COUNT(DISTINCT page) FROM main.page_stat_data WHERE id_book = ?) WHERE id = ?;", last, id, id, id)
        end
    end)
    if ok then conn:exec("COMMIT;") else conn:exec("ROLLBACK;") end
    conn:exec("DETACH src;")
    local after = tonumber((rows(conn, "SELECT COUNT(*) FROM main.page_stat_data;")[1] or {})[1]) or 0
    conn:close()
    if not ok then error(err) end
    return { added_rows = after - before, added_books = added_books }
end

-- In the background process: restored file at `work`; returns counts.
function StatsSync.rebuild(SQ3, db, backup, work, since)
    if not copyFile(backup, work) then error("could not copy the kept statistics") end
    local conn = SQ3.open(work)
    conn:exec("ATTACH '" .. db:gsub("'", "''") .. "' AS cur;")
    local newer = rows(conn, "SELECT b.title, b.authors, b.md5, b.pages, b.series, b.language, p.page, p.start_time, p.duration, p.total_pages"
        .. " FROM cur.page_stat_data p JOIN cur.book b ON b.id = p.id_book WHERE p.start_time > " .. math.floor(tonumber(since) or 0) .. ";")
    local ids, added_books, added_rows, touched = {}, 0, 0, {}
    conn:exec("BEGIN;")
    local ok, err = pcall(function()
        for _i, r in ipairs(newer) do
            local md5 = r[3]
            local id = md5 and ids[md5]
            if not id and md5 then
                local hit = rows(conn, "SELECT id FROM main.book WHERE md5 = '" .. tostring(md5):gsub("'", "''") .. "' LIMIT 1;")
                id = hit[1] and tonumber(hit[1][1])
            end
            if not id then
                run(conn, "INSERT INTO main.book (title, authors, notes, last_open, highlights, pages, series, language, md5, total_read_time, total_read_pages)"
                    .. " VALUES (?, ?, 0, ?, 0, ?, ?, ?, ?, 0, 0);", r[1], r[2], tonumber(r[8]) or 0, tonumber(r[4]) or 0, r[5], r[6], md5)
                id = tonumber((rows(conn, "SELECT last_insert_rowid();")[1] or {})[1])
                added_books = added_books + 1
            end
            if md5 then ids[md5] = id end
            run(conn, "INSERT OR IGNORE INTO main.page_stat_data (id_book, page, start_time, duration, total_pages) VALUES (?, ?, ?, ?, ?);",
                id, tonumber(r[7]) or 0, tonumber(r[8]) or 0, tonumber(r[9]) or 0, tonumber(r[10]) or 0)
            added_rows = added_rows + 1
            touched[id] = math.max(touched[id] or 0, tonumber(r[8]) or 0)
        end
        for id, last in pairs(touched) do
            run(conn, "UPDATE main.book SET last_open = MAX(last_open, ?),"
                .. " total_read_time = (SELECT COALESCE(SUM(duration), 0) FROM main.page_stat_data WHERE id_book = ?),"
                .. " total_read_pages = (SELECT COUNT(DISTINCT page) FROM main.page_stat_data WHERE id_book = ?) WHERE id = ?;", last, id, id, id)
        end
    end)
    if ok then conn:exec("COMMIT;") else conn:exec("ROLLBACK;") end
    conn:exec("DETACH cur;")
    local books = tonumber((rows(conn, "SELECT COUNT(*) FROM main.book;")[1] or {})[1]) or 0
    conn:close()
    if not ok then error(err) end
    return { books = books, added_books = added_books, added_rows = added_rows }
end

function StatsSync.restore(on_done)
    if not StatsSync.RESTORE_ENABLED then return false, "off" end
    local server = StatsSync.server()
    local open = false
    pcall(function() local r = require("apps/reader/readerui").instance; open = r and r.document and true or false end)
    if open then return false, "book open" end
    if running then return false, "busy" end
    if not Job.available() then return false, "no background process" end
    local db, backup = dbPath(), StatsSync.backupPath()
    local since = StatsSync.backupTime() or 0
    local cloud
    pcall(function() cloud = require("aleph_cloud_sync").server() end)
    local dir = require("datastorage"):getDataDir() .. "/cache/aleph/stats"
    try(function() require("util").makePath(dir) end)
    local result = dir .. "/restore-" .. os.time() .. ".lua"
    os.remove(result)
    running = true
    local pid = Job.start(function()
        local out = { ok = false }
        local ok, err = pcall(function()
            local SQ3 = require("lua-ljsqlite3/init")
            local work = dir .. "/" .. REMOTE_NAME
            os.remove(work)
            out.counts = StatsSync.rebuild(SQ3, db, backup, work, since)
            -- The joined one kept beside it, then the rebuilt one in its place.
            -- 1.3.963: no kept copy of the joined statistics, no replacement.
            if not copyFile(db, db .. ".aleph-joined") then error("could not keep a copy of the joined statistics") end
            if not copyFile(work, db) then error("could not write the statistics") end
            os.remove(db .. "-wal"); os.remove(db .. "-shm")
            os.remove(db .. ".sync")
            out.restored = true
            -- In Dropbox in place of the joined copy (no merge).
            if server then
                -- 1.4.84: a WebDAV server with Aleph's WebDAV client.
                local api = require(server.type == "webdav" and "aleph_webdav" or "aleph_dropbox")
                local token, why
                if server.type == "webdav" then token, why = api.credentials(server)
                elseif type(server.address) == "string" and server.address ~= "" then token, why = api.getAccessToken(server.password, server.address) end
                if not token and server.type ~= "webdav" and type(cloud) == "table" and cloud.type == "dropbox" and type(cloud.address) == "string" and cloud.address ~= "" then
                    token, why = api.getAccessToken(cloud.password, cloud.address)
                end
                if token then
                    local up = api.uploadFile(baseOf(server), token, work)
                    out.sent = up == 200
                    -- (1.3.51: no .sync kept)
                else
                    out.send_error = tostring(why)
                end
            end
            os.remove(work)
            out.ok = true
        end)
        if not ok then out.error = tostring(err) end
        File.write(result, out)
    end, { name = "statistics restore" })
    if not pid then running = false; return false, "not started" end
    Job.watch(pid, { every = 1, timeout = 300, on_done = function(late)
        running = false
        local r = File.read(result) or {}
        os.remove(result)
        if r.restored then gs():saveSetting(RESTORED, os.time()) end
        local c = r.counts or {}
        logger.info("Aleph: statistics put back from the copy of", os.date("%d %b %H:%M", since), ":", r.ok and "done" or ("failed: " .. tostring(late and "took too long" or r.error)),
            "-", c.books or "?", "books,", c.added_rows or 0, "reading rows since then added (", c.added_books or 0, "books new ) - sent to Dropbox:", r.sent and "yes" or tostring(r.send_error or "no"))
        try(function() require("aleph_stats_reader").forget() end)
        try(function() require("aleph_board_data").invalidateHabits() end)
        try(function() require("aleph_local").othersChanged("statistics put back") end)
        if on_done then pcall(on_done, r.ok and r.restored and true or false, r) end
    end })
    return true
end

-- Asked once each time Home opens until done (1.3.50).
local asked_this_session = false
function StatsSync.offerRestore(asked)
    if not StatsSync.RESTORE_ENABLED then return end
    if (asked_this_session and not asked) or not StatsSync.needsRestore() then return end
    asked_this_session = true
    local since = StatsSync.backupTime() or 0
    local T = require("ffi/util").template
    require("aleph_confirm").show{
        title = _("Put your reading statistics back?"),
        text = T(_("Aleph 1.3.43 to 1.3.49 took some different books for one when syncing reading statistics, and joined their reading. Aleph kept a copy from before (%1). Put it back, with the reading done on this e-reader since then?\n\nUntil then, the statistics are not synced. Do it on both e-readers."), os.date("%d %b %H:%M", since)),
        ok_label = _("Put back"),
        on_ok = function()
            local started = StatsSync.restore(function(ok)
                require("aleph_toast").show(ok and _("Reading statistics put back.") or _("The statistics could not be put back. See crash.log."))
            end)
            if not started then require("aleph_toast").show(_("Close the book first, then try again.")) end
        end,
    }
end

-- KOReader's merge, kept from a book's statistics plugin (only the function:
-- the plugin itself holds the whole reader).
function StatsSync.noteMerge(stats)
    if type(stats) == "table" and type(stats.onSync) == "function" then StatsSync._merge = stats.onSync end
end

-- When due: Wi-Fi came on, a book was closed (`stats`: its statistics
-- plugin, for the merge, the book being closed by then).
-- 1.3.73: not while another background job runs (a cloud push or pull, the
-- goals): after a book closes or the Kindle wakes four to six jobs started
-- within seconds, and free memory fell by 90 MB (crash.log 25 Nov). Asked
-- again every AUTO_WAIT seconds, AUTO_WAITS times at most; Sync (run) and
-- the statistics that follow it do not wait.
StatsSync.AUTO_WAIT = 20
StatsSync.AUTO_WAITS = 6
local auto_waiting = false
function StatsSync.auto(ui, stats, tries)
    tries = tries or 0
    -- 1.3.75: switched off or "never by itself" in the sync options.
    local Opt = require("aleph_sync_options")
    if not Opt.partOn("stats") then return false, "switched off" end
    if not Opt.batteryOk() then return false, "battery low" end
    local others = Job.liveCount and Job.liveCount() or 0
    if others > 0 and tries < StatsSync.AUTO_WAITS then
        if not auto_waiting then
            auto_waiting = true
            pcall(function() require("logger").info("Aleph: statistics sync waits for", others, "other background job(s)") end)
            require("ui/uimanager"):scheduleIn(StatsSync.AUTO_WAIT, function()
                auto_waiting = false
                try(function() StatsSync.auto(ui, stats, tries + 1) end)
            end)
        end
        return false, "others running"
    end
    return StatsSync.run(ui, { silent = true, stats = stats })
end

return StatsSync
