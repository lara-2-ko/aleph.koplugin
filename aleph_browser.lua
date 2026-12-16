local InputContainer = require("ui/widget/container/inputcontainer")
local FrameContainer = require("ui/widget/container/framecontainer")
local GestureRange = require("ui/gesturerange")
local Geom = require("ui/geometry")
local Device = require("device")
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local UI = require("aleph_board_ui")
local Metrics = require("aleph_board_metrics")
local Layout = require("aleph_board_layout")
local Store = require("aleph_board_store")
local Data = require("aleph_board_data")
local Local = require("aleph_local")
local LV = require("aleph_library_view")
local ListData = require("aleph_list_data")
local datetime = require("datetime")
local try = require("aleph_try").call
local CoverJob = require("aleph_cover_job")
local KeyNav = require("aleph_keynav")
local T = require("ffi/util").template
local _ = require("aleph_gettext")
local px = Metrics.px
local function stack(o, items)
    if o.gap then
        local spaced = {}
        for _i, item in ipairs(items) do
            if item then
                if #spaced > 0 then spaced[#spaced + 1] = UI.space(nil, o.gap) end
                spaced[#spaced + 1] = item
            end
        end
        items = spaced
    end
    return UI.vstack(o, items)
end
local Browser = InputContainer:extend{ covers_fullscreen = true }
-- The direction keys, on devices that have them (aleph_keynav.lua): a mark
-- moved between everything that can be tapped, Press to tap it.
KeyNav.install(Browser)
function Browser:paintTo(bb, x, y)
    InputContainer.paintTo(self, bb, x, y)
    KeyNav.paint(self, bb)
    if self._clock_stopped then
        self._clock_stopped = nil
        self:armClock()
    end
    if self._beat_stopped then
        self._beat_stopped = nil
        self:armBeat()
    end
    -- 1.3.34: Home asked to be built again while covered: built now that it
    -- shows (right after this paint, so the screen does not wait).
    if self._rebuild_pending and not self._rebuild_planned then
        self._rebuild_planned = true
        UIManager:nextTick(function()
            self._rebuild_planned = nil
            if self._rebuild_pending and not self.closed then self:updateItems() end
        end)
    end
end
-- Aleph modification, 2026-11-23 (1.3.34): whether a full-screen window of
-- another plugin (Silverfish's, KOReader's own settings) is open above this
-- one. crash.log 23 Nov 20:08: Home was built twice behind Silverfish's
-- window (Lua 93 -> 123 MB) on a Kindle already short of memory, which then
-- froze. While covered, Home is built once, when it shows again.
function Browser:coveredByWindow()
    local stack = UIManager._window_stack
    if type(stack) ~= "table" then return false end
    local mine
    for i = #stack, 1, -1 do
        if stack[i].widget == self then mine = i; break end
    end
    if not mine then return false end
    for i = mine + 1, #stack do
        local w = stack[i].widget
        if type(w) == "table" and w.covers_fullscreen and not w.invisible then return true end
    end
    return false
end
-- Nothing further left or right of the mark: the page is turned.
function Browser:navEdge(dx)
    if dx ~= 0 then self:boardFlip(dx) end
end
require("aleph_board_host").install(Browser)

function Browser:init()
    self.local_library = Local.new(self.settings, self.plugin.ui)
    self.current_context = { board_page = 1, dashboard = self.local_library:dashboard() }
    self.mode, self.page, self.params = "home", 1, {}
    self.cover_queue, self.cover_pending, self.cover_prefetch = {}, {}, {}
    -- The page-turn keys (a Kobo Libra's or a Kindle Oasis's buttons, or a
    -- keyboard's): KOReader names them in its key groups (RPgFwd, LPgFwd...);
    -- "PageForward" was no key's name, so the buttons did nothing here.
    local keys = Device.input and Device.input.group or {}
    self.key_events = { Back = { { "Back" } },
        Next = { { keys.PgFwd or { "RPgFwd", "LPgFwd" } } }, Prev = { { keys.PgBack or { "RPgBack", "LPgBack" } } } }
    self.ges_events = { Swipe = { GestureRange:new{ ges = "swipe", range = function() return self.dimen end } } }
    KeyNav.keys(self)
    self.show_dashboard_menu = function() self:showMenu() end
    self:updateItems()
    -- 1.3.83 (diagnostic), lightened in 1.3.97: while Aleph is open, once a
    -- minute (was every 10 s: it woke KOReader six times as often, and 115
    -- lines of one log were this) a look at the memory and at how late the look
    -- came. Written to crash.log only when the screen was blocked, when the
    -- device is short of memory, or as a pulse every 10 minutes. Stops when
    -- Aleph closes.
    -- 1.4.103: it stops while the device sleeps (onSuspend) and while a book
    -- or another full-screen window covers Home (it woke KOReader each minute
    -- during reading and cut a Kobo's standby short); it starts again when
    -- Home is drawn (paintTo) or on waking. With the Troubleshooting log on it
    -- keeps going under a book, so a blocked screen is still written down.
    pcall(function()
        local BEAT = Browser.BEAT
        local expect = os.time() + BEAT
        local beats = 0
        local function beat()
            self._beat_armed = false
            if self.closed then return end
            beats = beats + 1
            local late = os.time() - expect
            local Mem = require("aleph_mem")
            local trouble = false
            pcall(function()
                local logger = require("logger")
                if late > 10 then
                    -- 1.3.86: a sleep of the e-reader is not a blocked screen (crash.log f68db871:
                    -- "blocked 103 s" on the first beat after waking, with 411 MB free and no job).
                    -- 1.4.25: also a sleep while a book was open over Home (main.lua).
                    local slept_at = math.max(self.slept_at or 0, tonumber(Mem.slept_at) or 0)
                    local slept = slept_at >= expect - BEAT - 5
                    if slept then logger.info("Aleph: the e-reader slept", late + BEAT, "s")
                    else trouble = true; logger.warn("Aleph: the screen was blocked for", late + BEAT, "s;", Mem.summary()) end
                end
                if Mem.low(Mem.need(Mem.RELIEVE_KB, Mem.RELIEVE_SMALL_KB)) then trouble = true end
                if trouble or beats % 10 == 0 then
                    local ok_j, Job = pcall(require, "aleph_job")
                    logger.info("Aleph: open:", Mem.summary(), "- jobs running:", ok_j and Job.liveCount and Job.liveCount() or "?")
                end
            end)
            pcall(function() Mem.relieve("while open") end)
            if self:coveredByWindow() and not Browser.beatUnderBooks() then
                self._beat_stopped = true
                return
            end
            self:armBeat()
        end
        self.beat_task = beat
        self.beat_restart = function() expect = os.time() + BEAT end
        self:armBeat()
    end)
    -- Redraws the header (clock, battery) when the board is the screen on top:
    -- only the status corner, unless the page shows the time elsewhere.
    self.status_refresh = function()
        if self.closed or not self:statusVisible() then return end
        if not self:refreshStatusOnly() then self:updateItems() end
    end
    -- Each minute: the clock in the header and the clock widgets are drawn
    -- again in place and only their rectangles refreshed; the whole page is
    -- built again on the hour (greeting, date, reading buddy) or when that
    -- cannot be done.
    self.clock_task = function()
        self._clock_armed = false
        if self.closed then return end
        if self:statusVisible() then
            if self:needsFullTick() or not self:refreshStatusOnly() or not self:refreshMinuteTiles() then self:updateItems() end
        end
        -- 1.3.38: under a book or another full-screen window the tick stops
        -- (it woke KOReader each minute to draw nothing); paintTo starts it
        -- again when Home shows.
        if self:coveredByWindow() then
            self._clock_stopped = true
            return
        end
        self:armClock()
    end
    self:armClock()
    -- Covers made in the background (aleph_cover_job.lua) are heard of here,
    -- also those a Home closed earlier had asked for.
    self.cover_listener = function(event, items) self:coversArrived(event, items) end
    CoverJob.listen(self.cover_listener)
end
-- The minute tick, set for the next minute unless it is already. It stops
-- while the device sleeps (onSuspend) and starts again on waking; any
-- redraw of the page sets it again too, should a wake-up go unheard.
function Browser:armClock()
    if self.closed or self._clock_armed or not self.clock_task then return end
    -- 1.3.97: Settings > Home > Clock updates: every minute, every 5 minutes,
    -- or not by itself (the wake-up and any redraw still bring the time right).
    local minutes = require("aleph_prefs").clockMinutes()
    if minutes == 0 then return end
    local span = minutes * 60
    self._clock_armed = true
    UIManager:scheduleIn(span - os.time() % span + 1, self.clock_task)
end
-- 1.4.103: the once-a-minute look at memory (see init), set unless it is.
Browser.BEAT = 60
function Browser.beatUnderBooks()
    local ok, on = pcall(function() return require("aleph_debug").on() end)
    return ok and on == true
end
function Browser:armBeat()
    if self.closed or self._beat_armed or not self.beat_task then return end
    self._beat_armed = true
    if self.beat_restart then self.beat_restart() end
    UIManager:scheduleIn(Browser.BEAT, self.beat_task)
end
-- The setting changed: the tick is set again at the new pace.
function Browser:rearmClock()
    if self.closed or not self.clock_task then return end
    require("ui/uimanager"):unschedule(self.clock_task)
    self._clock_armed = false
    self:armClock()
end
function Browser:onSuspend()
    self.slept_at = os.time()
    if self.clock_task then UIManager:unschedule(self.clock_task) end
    self._clock_armed = false
    if self.beat_task then UIManager:unschedule(self.beat_task) end
    self._beat_armed = false
end
function Browser:onResume()
    self.woke_at = os.time()
    if not self.closed and not self:coveredByWindow() or Browser.beatUnderBooks() then self:armBeat() end
    if self.closed or not self.clock_task then return end
    -- Soon after waking (the clock on screen is the one from before the
    -- sleep), then each minute again.
    UIManager:unschedule(self.clock_task)
    self._clock_armed = true
    UIManager:scheduleIn(2, self.clock_task)
end
-- Whether the board's own header is what is on screen.
function Browser:statusVisible()
    local top = UIManager.getTopmostVisibleWidget and UIManager:getTopmostVisibleWidget()
    return (self.mode == "home" and not self.board_edit or self.mode == "library" and not self.library_sheet) and (not top or top == self)
end
-- A new hour (the greeting, the reading buddy, the date at midnight): the
-- whole page is built again.
function Browser:needsFullTick()
    return os.date("%Y%m%d%H") ~= self._built_hour
end
-- The clock widgets on Home drawn again in place (aleph_board_host.lua);
-- false when the page must be rebuilt instead.
function Browser:refreshMinuteTiles()
    if self.mode ~= "home" then return true end
    local ok, rects = pcall(self.boardRefreshMinuteTiles, self)
    if not ok then require("logger").warn("Aleph: clock widgets not redrawn in place:", rects) return false end
    if not rects then return false end
    for _i, rect in ipairs(rects) do UIManager:setDirty(self, "ui", rect, true) end
    return true
end
-- The clock and battery redrawn in place; false when the page must be rebuilt.
function Browser:refreshStatusOnly()
    local clock = datetime.secondsToHour(os.time(), G_reader_settings:isTrue("twelve_hour_clock"))
    local ok, rect = pcall(UI.refreshStatus, clock)
    if not ok or not rect then return false end
    UIManager:setDirty(self, function() return "ui", rect end)
    return true
end
function Browser:persistSetting(key, value)
    local was = self.settings[key]
    self.settings[key] = value
    -- 1.3.57: a reading goal changed here is stamped (the newest change wins
    -- when Aleph sync brings the goals of the other e-reader) and sent soon.
    local is_goal = require("aleph_goal_sync").isGoal(key)
    if is_goal then require("aleph_goal_sync").noteChange(self.settings, key) end
    G_reader_settings:saveSetting("aleph", self.settings)
    if is_goal then pcall(function() require("aleph_goal_sync").changedSoon() end) end
    -- Written out now, so a restart or a power-off cannot lose it.
    -- 1.3.74: only when it changed (the file is all of KOReader's settings).
    if key == "open_home" and was ~= value then G_reader_settings:flush() end
end
function Browser:dashboardMode() return self.mode == "home" end
function Browser:menuChromeHeight() return 0, 0 end
function Browser:isOnDevice(book) return book and book.path ~= nil end
-- Aleph modification, 2026-11-21 (1.3.17): the Library shows the books on
-- this device or Calibre-Web's (aleph_cweb_library.lua).
function Browser:library()
    -- 1.4.64: the Kindle's own books (aleph_kindle_library.lua).
    if self.library_source == "kindle" then return require("aleph_kindle_library").library(self) end
    -- 1.4.85: a WebDAV folder (aleph_webdav_library.lua); nil while its
    -- first list is being read (the Library is drawn again then).
    if self.library_source == "webdav" then return require("aleph_webdav_library").library(self) end
    if self.library_source == "cweb" then
        -- 1.3.41: the library is drawn at once, "Loading…" where the books
        -- go (the source can be switched to this device's meanwhile); the
        -- catalogue is read just after, then the books are drawn.
        local CL = require("aleph_cweb_library")
        if CL.needsLoad and CL.needsLoad() then
            CL.loadSoon(function()
                if not self.closed and self.mode == "library" and self.library_source == "cweb" then self:updateItems() end
            end)
            return nil
        end
        return CL.library(self)
    end
    return self.local_library
end
function Browser:bookById(id)
    local b = self.by_id and self.by_id[id]
    if b then return b end
    if type(id) == "string" and id:sub(1, 3) == "cw:" then return require("aleph_cweb_library").book(id, self) end
    if type(id) == "string" and id:sub(1, 3) == "kd:" then return require("aleph_kindle_library").book(id, self) end
    if type(id) == "string" and id:sub(1, 3) == "wd:" then return require("aleph_webdav_library").book(id, self) end
    return nil
end
-- 1.4.64: the Library's sources offered here, in the switch's order.
function Browser:librarySources()
    local list = { { id = "local", label = _("This device") } }
    if require("aleph_cweb").configured() then list[#list + 1] = { id = "cweb", label = require("aleph_cweb").label(_("Calibre-Web")) } end
    local ok, kindle = pcall(function() return require("aleph_kindle_library").offered() end)
    if ok and kindle then list[#list + 1] = { id = "kindle", label = _("Kindle") } end
    -- 1.4.85: a WebDAV folder, once set in Settings > WebDAV library.
    local okw, webdav = pcall(function() return require("aleph_webdav_library").offered(self.settings) end)
    if okw and webdav then list[#list + 1] = { id = "webdav", label = _("WebDAV") } end
    return list
end
function Browser:sourceOffered(src)
    for _i, s in ipairs(self:librarySources()) do if s.id == src then return true end end
    return false
end
-- A Calibre-Web book's cover: the device's copy's when it is here, else the
-- one fetched from Calibre-Web into the cache (asked for after the page is
-- drawn, the next page's after this one's).
function Browser:prepareCwebCover(book, prefetch)
    local lb = book.local_book
    if lb then
        self:prepareCover(lb, prefetch)
        if lb.cover_path then book.cover_path = lb.cover_path; return book end
    end
    local CW = require("aleph_cweb")
    local f = CW.coverFile(book.cw)
    if f then book.cover_path = f; return book end
    book.cover_path = nil
    -- The device's copy's cover is still being made: no need to fetch one.
    if lb and not lb.cover_checked then return book end
    if not book.cw.thumb or (CW.coverTried(book.cw) and not CW.coversBusy()) then
        book.cover_checked = true
        return book
    end
    local list = prefetch and self.cweb_cover_next or self.cweb_cover_want
    if list then list[#list + 1] = book.cw end
    return book
end
function Browser:fetchCwebCovers()
    local want, nxt = self.cweb_cover_want, self.cweb_cover_next
    if not want or (#want == 0 and #(nxt or {}) == 0) then return end
    -- 1.3.25: not while the catalogue is being read (two background
    -- processes at once cost the memory twice); the page is drawn again
    -- when it is done, and asks then.
    if require("aleph_cweb_library").state().syncing then return end
    for _i, e in ipairs(nxt or {}) do want[#want + 1] = e end
    require("aleph_cweb").covers(want, function()
        if not self.closed and (self.mode == "library" or self.mode == "detail") then self:updateItems() end
    end)
end
local function confirm(title, body, ok_text, ok)
    local built = pcall(function()
        require("aleph_confirm").show{ title = title, text = body, ok_label = ok_text, on_ok = ok }
    end)
    if not built then
        UIManager:show(require("ui/widget/confirmbox"):new{ text = title .. "\n\n" .. body, ok_text = ok_text, ok_callback = ok })
    end
end
local function toast(str, glyph)
    try(function() require("aleph_toast").show(str, { icon = glyph or "info", timeout = 3 }) end)
end
-- Reads Calibre-Web's catalogue again in the background (at most every
-- few minutes unless forced); the page is redrawn as it comes.
function Browser:cwebSync(force)
    local CL = require("aleph_cweb_library")
    local started = CL.sync(force, function(ok)
        if self.closed then return end
        if force and not ok then
            local st = CL.state()
            toast(require("aleph_cweb_page").whyText(st.err, st.err_code))
        end
        if self.mode == "library" or self.mode == "detail" then self:updateItems() end
    end, function()
        if not self.closed and self.mode == "library" and self.library_source == "cweb" and not CL.state().has then self:updateItems() end
    end)
    if force and not started and not CL.state().syncing then
        local st = CL.state()
        toast(require("aleph_cweb_page").whyText(st.err or (st.busy and "working")
            or (not require("aleph_cweb").online() and "offline") or "network"))
    end
    return started
end
function Browser:setLibrarySource(src)
    src = (src ~= "local" and self:sourceOffered(src)) and src or "local"
    if src == self.library_source then return end
    self.library_source = src
    self.select = nil; self.page = 1
    if not self.library_scoped then self:persistSetting("library_source", src) end
    self:updateItems()
end
-- A book of Calibre-Web's to the device, or its newer file over the one here.
function Browser:cwebDownload(b, mode)
    local CW = require("aleph_cweb")
    local file
    if mode == "update" then
        file = CW.bestFile(b.cw, b.local_ext)
        if not file or file.ext ~= b.local_ext then return end
    else
        file = require("aleph_detail").cwebFile(self, b)
    end
    if not file then return end
    self.cweb_busy = { id = b.id, mode = mode }
    self:updateItems()
    require("aleph_cweb_library").download(self, b, file, mode, function(ok, why, code)
        self.cweb_busy = nil
        if ok and why == "already" then toast(_("Already on this device: not downloaded again."), "check")
        elseif ok and why == "unchecked" then require("aleph_cweb_page").sayUnchecked()
        elseif ok then toast(mode == "update" and _("Updated.") or _("Downloaded."), "check")
        else toast(require("aleph_cweb_page").whyText(why, code)) end
        if not self.closed then self:updateItems() end
    end)
end
-- Aleph modification, 2026-11-24 (1.3.44): every book with a newer file in
-- Calibre-Web updated, one after another (the e-reader's memory does not bear
-- two at once). The library's header says how far it is.
function Browser:cwebUpdateAll()
    local lib = self.library_source == "cweb" and self:library() or nil
    local list = lib and lib.updatable and lib:updatable() or {}
    if #list == 0 then toast(_("No books to update.")); return end
    if self.cweb_bulk then return end
    require("aleph_confirm").show{
        title = T(_.ngettext("Update %1 book?", "Update %1 books?", #list), #list),
        text = require("aleph_cweb").label(_("Each file on this device is replaced with Calibre-Web's, one after another. Reading positions, highlights and notes stay, though a highlight can move if the text changed. You can keep using Aleph meanwhile.")),
        ok_label = _("Update all"),
        on_ok = function() self:cwebUpdateRun(list) end,
    }
end
-- 1.3.951: mode "download" gets a list of books not on this device instead.
function Browser:cwebUpdateRun(list, mode)
    local CW, CL = require("aleph_cweb"), require("aleph_cweb_library")
    local down = mode == "download"
    local bulk = { total = #list, done = 0, failed = 0, already = 0, at = 0, down = down }
    self.cweb_bulk = bulk
    local function refresh() if not self.closed then self:updateItems() end end
    local function finish(why)
        self.cweb_bulk = nil
        local msg = down and T(_.ngettext("%1 book downloaded.", "%1 books downloaded.", bulk.done), bulk.done)
            or T(_.ngettext("%1 book updated.", "%1 books updated.", bulk.done), bulk.done)
        if bulk.already > 0 then msg = msg .. " " .. T(_("%1 already on this device."), bulk.already) end
        if bulk.failed > 0 then msg = msg .. " " .. (down and T(_("%1 could not be downloaded."), bulk.failed)
            or T(_.ngettext("%1 could not be updated.", "%1 could not be updated.", bulk.failed), bulk.failed)) end
        if why == "memory" then
            msg = msg .. " " .. (down and _("Stopped: the device is short of memory. Wait a moment and select the rest again.")
                or _("Stopped: the device is short of memory. Wait a moment and tap Update all again."))
        elseif why == "stopped" then msg = msg .. " " .. _("Stopped.")
        elseif why then msg = msg .. " " .. require("aleph_cweb_page").whyText(why) end
        toast(msg, bulk.failed == 0 and not why and "check" or nil)
        pcall(function() require("logger").info("Aleph: Calibre-Web:", down and "download several:" or "update all:", bulk.done, down and "downloaded," or "updated,", bulk.failed, "failed of", bulk.total, why or "") end)
        refresh()
    end
    local step
    step = function()
        bulk.at = bulk.at + 1
        local b = list[bulk.at]
        if not b then return finish() end
        if bulk.stop then bulk.at = bulk.at - 1; return finish("stopped") end
        if not CW.online() then return finish("offline") end
        local file
        if down then file = require("aleph_detail").cwebFile(self, b)
        else
            file = CW.bestFile(b.cw, b.local_ext)
            if not (file and file.ext == b.local_ext and b.path) then file = nil end
        end
        if not file then
            bulk.failed = bulk.failed + 1
            return step()
        end
        refresh()
        -- 1.3.59: the next book waits while the device is short of memory
        -- (a download's process, and a library scan, took the Paperwhite's
        -- last: killed in the middle of Update all, 24 Nov): memory freed
        -- first, then a look every few seconds for up to a minute; after that
        -- the update stops here and says so.
        local function go()
            CL.download(self, b, file, down and "download" or "update", function(ok, why)
                if ok and why == "already" then bulk.already = bulk.already + 1
                elseif ok then b.update = false; bulk.done = bulk.done + 1
                else
                    bulk.failed = bulk.failed + 1
                    -- Nowhere to put them: the rest would fail the same way.
                    if why == "offline" or (down and why == "folder") then return finish(why) end
                end
                -- Not from within the last one's answer: a list of books already
                -- here would nest a call for each.
                require("ui/uimanager"):nextTick(function() if self.cweb_bulk == bulk then step() end end)
            end)
        end
        local Mem = require("aleph_mem")
        local need = Mem.need(130 * 1024, 170 * 1024)
        if Mem.low(need) then
            pcall(Mem.relieve, down and "download several" or "update all")
            local waited = 0
            local function look()
                if self.closed or not self.cweb_bulk then return end
                if not Mem.low(need) then return go() end
                waited = waited + 4
                if waited >= 60 then
                    bulk.at = bulk.at - 1 -- this book was not updated
                    return finish("memory")
                end
                collectgarbage("collect")
                require("ui/uimanager"):scheduleIn(4, look)
            end
            require("ui/uimanager"):scheduleIn(4, look)
            return
        end
        go()
    end
    step()
end
-- 1.3.951: the selected books of Calibre-Web that are not on this device.
Browser.CWEB_DOWNLOAD_MAX = 50
function Browser:cwebToDownload()
    local sel, out = self.select, {}
    if not sel then return out end
    for _i, b in ipairs(self.results or {}) do
        if sel.ids[b.id] and not b.on_device and b.cw then out[#out + 1] = b end
    end
    return out
end
function Browser:cwebDownloadSelected()
    local list = self:cwebToDownload()
    if #list == 0 then toast(_("The books you selected are already on this device.")); return end
    if self.cweb_bulk then toast(_("Wait for the books being downloaded to finish.")); return end
    if not require("aleph_cweb").online() then toast(_("Turn on Wi-Fi first.")); return end
    local max = self.CWEB_DOWNLOAD_MAX
    local first = {}
    for i = 1, math.min(max, #list) do first[i] = list[i] end
    local size = 0
    for _i, b in ipairs(first) do size = size + (tonumber(b.size) or 0) end
    local body = _("They are downloaded one after another. You can keep using Aleph meanwhile; to stop, open Sort and filter.")
    if #list > max then body = T(_("Only the first %1 are downloaded at a time."), max) .. " " .. body end
    if size > 0 then body = body .. "\n\n" .. T(_("About %1 MB."), string.format("%.0f", math.max(1, size / 1048576))) end
    require("aleph_confirm").show{
        title = T(_.ngettext("Download %1 book?", "Download %1 books?", #first), #first),
        text = body, ok_label = _("Download"),
        on_ok = function()
            self.select = nil
            self:cwebUpdateRun(first, "download")
        end,
    }
end
function Browser:onDeviceCount() return #self.local_library.books end
function Browser:boardBookMd5(book) return book and book.md5 end
function Browser:getCurrentDownloadDir() return self.settings.library_roots[1] end
function Browser:thumbnailDisplay(book)
    if not book then return nil, "missing" end
    local canonical = self.by_id and self.by_id[book.id] or book
    if canonical.cover_path then return canonical.cover_path, "ready" end
    -- Decode covers only when drawn, not for every book in every dashboard shelf.
    return nil, "missing"
end
-- Covers on screen are extracted first. `prefetch` marks covers that are not
-- drawn yet (the library's next page), extracted only when nothing visible waits.
function Browser:prepareCover(book, prefetch)
    if book.cw then return self:prepareCwebCover(book, prefetch) end
    -- 1.4.85: a WebDAV book's: the picture beside it on the server.
    if book.webdav then return require("aleph_webdav_library").prepareCover(self, book, prefetch) end
    -- 1.4.64: the Kindle's own cover, found when its list was read.
    -- 1.4.66: else (personal documents) the cover of kindle.koplugin's EPUB
    -- once the book was opened, made as this device's covers are.
    if book.kindle then
        local lb = book.local_book
        if not book.kindle.thumb_checked then book.kindle.thumb, book.kindle.thumb_checked = book.cover_path, true end
        if not book.kindle.thumb and lb then
            self:prepareCover(lb, prefetch)
            local made = (self.by_id[lb.id] or lb).cover_path
            book.cover_path = made
            book.cover_checked = made ~= nil or (self.by_id[lb.id] or lb).cover_checked
        end
        return book
    end
    local b = self.by_id[book.id] or book
    -- A cover whose file could not be read when it was last drawn: if the
    -- file is gone (the cache was cleared), the cover is made again.
    if b.cover_path and UI.coverFailed(b.cover_path)
            and not require("libs/libkoreader-lfs").attributes(b.cover_path, "mode") then
        b.cover_path, b.cover_checked = nil, nil
        self._cover_epoch = (self._cover_epoch or 0) + 1
    end
    book.cover_path = b.cover_path
    if not b.cover_path and not b.cover_checked then
        local state = self.cover_pending[b.id]
        if not state or (state == "prefetch" and not prefetch) then
            self.cover_pending[b.id] = prefetch and "prefetch" or "visible"
            local queue = prefetch and self.cover_prefetch or self.cover_queue
            queue[#queue + 1] = b
        end
    end
    return book
end
-- What Home's lists of books were made from: it changes when a cover
-- arrives or the library's entries change (aleph_board_data.lua keeps the
-- lists while it stays the same).
function Browser:boardEpoch()
    return (self._cover_epoch or 0) .. ":" .. (self.local_library.revision or 0)
end
-- Show covers as they arrive (at most every other second) instead of
-- waiting for the whole queue; prefetched covers never trigger a redraw.
function Browser:showNewCovers(last)
    local now = os.time()
    -- 1.3.63: new covers show at most every 5 s while a batch goes on (was
    -- 2 s): each time the whole page is built again (Lua 50 -> 118 MB at its
    -- peak) and 11 covers made 7 builds in 13 s (crash.log 24 Nov 20:13). The
    -- last one of a batch still shows at once.
    if self.cover_dirty and (last or now - (self.cover_painted or 0) >= 5) then
        self.cover_dirty = false; self.cover_painted = now
        self:updateItems()
    end
end
-- Covers from the background process: "progress" as they arrive, "done"
-- when the batch is over (the books still without one have none).
function Browser:coversArrived(event, items)
    if self.closed then return end
    self._cover_epoch = (self._cover_epoch or 0) + 1
    for _i, it in ipairs(items or {}) do
        if it.done or event == "done" then
            if it.visible ~= false and not it.shown then it.shown = true; self.cover_dirty = true end
            if event == "done" and it.book then self.cover_pending[it.book.id] = nil end
        end
        -- 1.4.38: a batch that ended without some covers: those books are
        -- made again one at a time (aleph_cover_job.lua).
        if event == "done" and it.retry and it.book and not it.book.cover_path then
            it.retry = nil
            self:prepareCover(it.book, it.visible == false)
        end
    end
    self:showNewCovers(event == "done" and #self.cover_queue == 0)
    if event == "done" then self:queueCovers() end
end
-- How many books are handed to the background process at a time.
local COVER_BATCH = 6
-- delay: seconds before the next look (0.02 unless said).
function Browser:queueCovers(delay)
    if self.cover_task or self.closed or (#self.cover_queue == 0 and (#self.cover_prefetch == 0 or self.mode == "detail")) then return end
    self._cover_delay = delay
    self.cover_task = function()
        self.cover_task = nil
        if self.closed then return end
        local lib = self.local_library
        local visible = #self.cover_queue > 0
        local queue = visible and self.cover_queue or self.cover_prefetch
        -- While a batch is being made, books that need one wait for it to
        -- end (coversArrived comes back here then).
        local busy = CoverJob.busy()
        -- Covers that take no work (a saved thumbnail, a custom cover) are
        -- taken now; books that must be opened for theirs go to the batch.
        -- Covers not on screen yet go a few at a time, so one that comes on
        -- screen meanwhile does not wait long behind them.
        local batch, waiting = {}, {}
        local limit = visible and COVER_BATCH or 2
        local reader = self.plugin and self.plugin.ui
        local open_file = reader and reader.document and reader.document.file
        -- 1.4.82: covers taken from the Cover browser's cache are quick but
        -- not free (a picture written): a quarter of a second at a time, the
        -- rest at the next look.
        local t_start = os.clock()
        while #queue > 0 and #batch < limit do
            if os.clock() - t_start > 0.25 then break end
            local b = table.remove(queue, 1)
            -- 1.4.38: a book left over from a batch that failed goes alone.
            if b.cover_alone and #batch > 0 then table.insert(queue, 1, b); break end
            local waits = false
            if not b.cover_path and not b.cover_checked then
                local ok, path, target, th = pcall(lib.coverQuick, lib, b)
                if ok and not path and target and b.path == open_file then
                    -- The book open in the reader: its cover is taken from
                    -- the document as it is open here, not by another process.
                    ok, path = pcall(lib.cover, lib, b)
                    target = nil
                end
                if ok and not path and target then
                    if busy then waiting[#waiting + 1] = b
                    else batch[#batch + 1] = { book = b, path = b.path, target = target, th = th, visible = visible } end
                    waits = true
                    if b.cover_alone and not busy then b.cover_alone = nil; limit = #batch end
                else
                    if not (ok and path) then b.cover_checked = true end
                    self._cover_epoch = (self._cover_epoch or 0) + 1
                    if visible then self.cover_dirty = true end
                end
            end
            if not waits then self.cover_pending[b.id] = nil end
        end
        if busy then
            for i = #waiting, 1, -1 do table.insert(queue, 1, waiting[i]) end
            self:showNewCovers(false)
            return
        end
        local started, why = true, nil
        if #batch > 0 then started, why = CoverJob.start(batch, self.cover_listener) end
        local wait
        if not started and (why == "failed" or why == "low memory") then
            -- Aleph modification, 2026-11-18: the background process could
            -- not start this time: the books wait, and it is tried again in
            -- half a minute (never made here, the screen waiting, meanwhile).
            for i = #batch, 1, -1 do table.insert(queue, 1, batch[i].book) end
            -- 1.4.104: right after Home's quiet moment when that was all
            -- that held it back (aleph_cover_job.lua).
            wait = why == "failed" and CoverJob.retryIn() or 30
        elseif not started then
            -- No background processes on this device: one cover is made here
            -- (the screen waits for it), the others go back in the queue, and
            -- the next waits half a second so the screen still answers.
            for i = #batch, 2, -1 do table.insert(queue, 1, batch[i].book) end
            local it = batch[1]
            it.book.cover_checked = true
            local t0 = os.time()
            local ok, made = pcall(Local.extractCover, it.path, it.target, it.th)
            if ok and made then it.book.cover_path = it.target end
            if os.time() - t0 >= 2 then
                require("logger").warn("Aleph: covers: made in KOReader's process in", os.time() - t0, "s:", tostring(it.path))
            end
            self._cover_epoch = (self._cover_epoch or 0) + 1
            self.cover_pending[it.book.id] = nil
            if visible then self.cover_dirty = true end
            wait = 0.5
        end
        self:showNewCovers(#self.cover_queue == 0 and not CoverJob.busy())
        self:queueCovers(wait)
    end
    UIManager:scheduleIn(self._cover_delay or 0.02, self.cover_task)
    self._cover_delay = nil
end
function Browser:cover(book, w, h)
    self:prepareCover(book)
    return UI.cover(book, w, h, { path = book.cover_path })
end
-- Aleph modification, 2026-11-24 (1.3.38): Home's rebuilds combined. Home
-- was built again in full for every event (a download, a scan, covers
-- arriving, a setting), several times within seconds (crash.log 23 Nov: Lua
-- 56 -> 128 MB over a few). Now a build answers at once, and further asks in
-- the next REBUILD_GAP seconds are made as one build at its end. The Library
-- and a book's page are still built at once every time.
local REBUILD_GAP = 0.5
local now_s = function()
    local ok, t = pcall(function() local time = require("ui/time"); return time.to_s(time.now()) end)
    return ok and tonumber(t) or os.time()
end
function Browser:updateItems()
    if self.closed then return end
    -- 1.3.34: Home behind another full-screen window waits (see coveredByWindow).
    if self.mode == "home" and self:coveredByWindow() then
        self._rebuild_pending = true
        return
    end
    if self.mode == "home" and self._built_at then
        local since = now_s() - self._built_at
        if since < REBUILD_GAP then
            if not self._rebuild_task then
                self._rebuild_task = function()
                    self._rebuild_task = nil
                    if not self.closed then self:updateItems() end
                end
                UIManager:scheduleIn(REBUILD_GAP - since, self._rebuild_task)
            end
            return
        end
    end
    if self._rebuild_task then
        UIManager:unschedule(self._rebuild_task)
        self._rebuild_task = nil
    end
    self._built_at = now_s()
    self._rebuild_pending = nil
    self._built_hour = os.date("%Y%m%d%H")
    Metrics.setUserScale(self.settings.ui_scale or 1)
    local m = Metrics.refresh()
    self.dimen = Geom:new{ x = 0, y = 0, w = m.w, h = m.h }; self.inner_dimen = self.dimen
    -- The lookup of every book by its id, made again only when the library's
    -- entries changed (it was made on every redraw: every tap).
    local lib = self.local_library
    if not self.by_id or self._by_id_books ~= lib.books or self._by_id_rev ~= lib.revision or self._by_id_count ~= #lib.books then
        self.by_id = {}; self.on_device = {}
        for _i, b in ipairs(lib.books) do self.by_id[b.id] = b; self.on_device[b.id] = b.path end
        self._by_id_books, self._by_id_rev, self._by_id_count = lib.books, lib.revision, #lib.books
    end
    self:armClock()
    self.cweb_cover_want, self.cweb_cover_next = {}, {}
    local screen
    if self.mode == "home" then
        if self._dashboard_stale then self:remakeDashboard() end
        local g = Layout.geometry(px, m.w, m.h, m.LW)
        self._board_geometry = g
        local d = Data.build(self, self.current_context)
        local state = Store.read(self.settings)
        local ctx = { d = d, tiles = state.tiles, colour = state.colour, menu = self, tap_resumes = true }
        self._board_ctx = ctx
        -- Dashboard shelves draw at most a few covers each; schedule those only.
        for i = 1, math.min(4, #d.continue_reading) do self:prepareCover(d.continue_reading[i]) end
        for _i, shelf in pairs(d.shelves) do
            for i = 1, math.min(4, #shelf) do self:prepareCover(shelf[i]) end
        end
        screen = self:boardBuildScreen(ctx, g, self:boardPage(), m.w, m.h)
        if self.board_edit and self.board_edit.sheet then
            local sheet = self:boardRegion(function() return self:boardSheet(ctx, g, m.w, m.h) end, { kind = "noop" })
            local sh = sheet:getSize().h
            screen = UI.overlay(m.w, m.h, { { widget = screen },
                { widget = self:boardRegion(function() return UI.space(m.w, m.h - sh) end, { kind = "sheet-close" }) },
                { widget = sheet, x = 0, y = m.h - sh } })
        end
    elseif self.mode == "detail" then screen = self:buildDetail(m)
    else screen = self:buildLibrary(m) end
    local old = self[1]
    self[1] = FrameContainer:new{ margin = 0, padding = 0, bordersize = 0, background = Metrics.INK.white, screen }
    if old then old:free() end
    UIManager:setDirty(self, "ui", nil, true)
    self:queueCovers()
    self:fetchCwebCovers()
end

function Browser:button(label, action, w, dark)
    return self:boardRegion(function()
        return UI.box({ w = w, h = px(38), radius = px(18), bg = dark and Metrics.INK.black or Metrics.INK.white,
            border = px(1), border_col = Metrics.INK.g8 },
            UI.hstack({ w = w, h = px(38) }, { UI.flex(0), UI.text(label, { s = 14, b = true, col = dark and Metrics.INK.white or Metrics.INK.black }), UI.flex(0) }))
    end, action)
end
function Browser:header(title, subtitle, w)
    return stack({ w = w, gap = px(8) }, {
        UI.hstack({ w = w, gap = px(10) }, {
            self:button("‹", { kind = "back" }, px(40)),
            stack({ w = w - px(150) }, { UI.text(title, { s = 22, b = true, w = w - px(150), data = true }),
                UI.text(subtitle or "", { s = 12, col = Metrics.INK.g5, w = w - px(150), data = true }) }),
            self:button("☰", { kind = "menu" }, px(60)),
        }),
    })
end
-- ------------------------------------------------------------- the library
-- BookOrbit's list page, drawn from local books: header with the device
-- status, a Sort / Filter / Collection toolbar with the List / Grid switch, the
-- books, an A-Z thumb index and a pager that opens Jump.
local SORTS = { "title", "author", "series", "recently_added", "last_read", "published" }
local SORT_LABELS = { _("Title"), _("Author"), _("Series"), _("Added"), _.pgettext("Sort by", "Read"), _.pgettext("Sort by", "Year") }
local TIME_SORTS = { recently_added = true, last_read = true, published = true }
-- Aleph modification, 2026-11-18: with Reading shown, Progress is a sort
-- too (furthest along first, or the other way).
local DESC_FIRST = { recently_added = true, last_read = true, progress = true, published = true }
local function sortsFor(read_status)
    if read_status ~= "reading" then return SORTS, SORT_LABELS end
    local ids, labels = {}, {}
    for i, id in ipairs(SORTS) do ids[i], labels[i] = id, SORT_LABELS[i] end
    ids[#ids + 1], labels[#labels + 1] = "progress", _("Progress")
    return ids, labels
end
local STATUSES = { "all", "unread", "reading", "read", "on_hold" }
local STATUS_LABELS = { _("All"), _("Unread"), _("Reading"), _("Finished"), _("On hold") }
local STATUS_SHORT = { unread = _("Unread"), reading = _("Reading"), read = _("Finished"), on_hold = _("On hold") }
-- Settings that carry the library's sort and filters from one visit to the next.
local SAVED = { sort = "library_sort", order = "library_order", read_status = "library_status",
    collection = "library_collection", genre = "library_genre", format = "library_format", where = "library_where",
    language = "library_language", pages = "library_pages", released = "library_released" }
-- The filters besides reading status, in the order the sheet shows them.
local FILTER_KEYS = { "collection", "genre", "format", "language", "pages", "released", "where" }
-- 1.3.44: Calibre-Web's books by where they are (aleph_cweb_library.lua CL.WHERE).
local WHERE_IDS = { "device", "elsewhere", "update" }
local WHERE_LABELS = { device = _("On this device"), elsewhere = _("Not on this device"), update = _("Update available") }

-- A list of one author, series, search or shelf is its own list: it neither
-- takes the saved filters nor saves the ones set on it.
local function isScoped(params)
    return params.search or params.author or params.series or params.ids or params.genre or params.hidden or params.comics
end
-- Language, Pages and Released are offered only once the extra filters are
-- turned on (Settings > Library): they need each book's details read.
local EXTRA_FILTERS = { language = true, pages = true, released = true }
function Browser:extraFilters() return self.settings.extra_filters == true end
function Browser:savedLibraryParams()
    local p = {}
    for key, setting in pairs(SAVED) do
        if not EXTRA_FILTERS[key] or self:extraFilters() then p[key] = self.settings[setting] or nil end
    end
    return p
end
-- The extra filters turned off: none of them stays set.
function Browser:dropExtraFilters()
    for key in pairs(EXTRA_FILTERS) do
        self.params[key] = nil
        self.settings[SAVED[key]] = false
    end
    G_reader_settings:saveSetting("aleph", self.settings)
end
function Browser:saveLibraryParams(params)
    for key, setting in pairs(SAVED) do self.settings[setting] = params[key] or false end
    G_reader_settings:saveSetting("aleph", self.settings)
end
function Browser:sortLabel(params)
    local sort, order = params.sort or "title", params.order
    if sort == "title" then return order == "desc" and _("Title Z–A") or _("Title A–Z") end
    if sort == "author" then return order == "desc" and _("Author Z–A") or _("Author A–Z") end
    if sort == "author_last" then return order == "desc" and _("Last name Z–A") or _("Last name A–Z") end
    if sort == "series" then return order == "desc" and _("Series, last first") or _("Series order") end
    if sort == "recently_added" then return order == "asc" and _("Added (oldest)") or _("Recently added") end
    if sort == "last_read" or sort == "recently_read" then return order == "asc" and _("Read (oldest)") or _("Last read") end
    if sort == "published" then return order == "asc" and _("Published (oldest)") or _("Published (newest)") end
    return order == "asc" and _("Least read first") or _("Most read first")
end
function Browser:libraryGroupOf(params)
    local sort = params.sort or "title"
    if sort == "author" then return function(b) return ListData.letterOf(b.authors and b.authors[1] or "") end, true, true end
    if sort == "author_last" then
        return function(b) return ListData.letterOf(Local.surnameOf(b.authors and b.authors[1] or "")) end, true, true
    end
    if sort == "series" then
        -- 1.4.19: under the letter after the series' article.
        local strip = Local.seriesArticlesIgnored(self.settings)
        return function(b) return ListData.letterOf(b.series and strip and ListData.withoutArticle(b.series) or b.series or b.title) end, true, false
    end
    if sort == "recently_added" then
        return function(b) return require("aleph_dates").shortMonth(b.added or 0) end, false, false, 52
    elseif sort == "last_read" or sort == "recently_read" then
        local now = os.time()
        return function(b)
            if not b.last_open or b.last_open <= 0 then return "" end
            local days = math.floor((os.time{ year = os.date("%Y", now), month = os.date("%m", now), day = os.date("%d", now), hour = 12 }
                - os.time{ year = os.date("%Y", b.last_open), month = os.date("%m", b.last_open), day = os.date("%d", b.last_open), hour = 12 }) / 86400 + 0.5)
            if days < 1 then return _("Today") end
            if days < 7 then return require("aleph_dates").shortWeekday(b.last_open) end
            return require("aleph_dates").shortMonth(b.last_open)
        end, false, false, 52, true
    elseif sort == "progress" then return function() return "" end, false, false, 0
    elseif sort == "published" then return function(b) return b.year and tostring(b.year) or "—" end, false, false, 52 end
    return function(b) return ListData.letterOf(b.title) end, true, true
end
function Browser:collectionLabel(params)
    return params.collection and self.local_library:collectionTitle(params.collection) or _("Whole library")
end
function Browser:libraryEmpty(total_books)
    local p = self.params
    -- 1.4.85: the WebDAV folder's list being read, or why it could not be.
    if self.library_source == "webdav" and total_books == 0 then
        local WL = require("aleph_webdav_library")
        local st = WL.state()
        if st.busy then return { icon = "cloud", title = _("Reading your WebDAV folder…"), body = _("Its books show here when it is done; next time they show at once.") } end
        if st.err then
            return { icon = "cloud", title = _("The WebDAV folder could not be read"), body = WL.whyText(st.err),
                action = { label = _("Try again"), action = { kind = "webdav-refresh" } } }
        end
        return { icon = "cloud", title = _("No books in the WebDAV folder"), body = _("EPUB, PDF, MOBI, FB2, CBZ and other books in the folder and its subfolders show here."),
            action = { label = _("Read the folder again"), action = { kind = "webdav-refresh" } } }
    end
    if self.library_source == "cweb" and total_books == 0 then
        return { icon = "cloud", title = require("aleph_cweb").label(_("No books in Calibre-Web")), body = require("aleph_cweb").label(_("Books added to Calibre-Web show here.")) }
    end
    if self.scanning and total_books == 0 then
        return { icon = "book", title = _("Scanning your library…"), body = _("Books appear here as they are found.") }
    end
    if total_books == 0 then
        return { icon = "book", title = _("No books yet"), body = _("Choose the folders that hold your books."),
            action = { label = _("Library folders"), action = { kind = "folders" } } }
    end
    if p.search then return { icon = "search", title = T(_("Nothing matches “%1”"), p.search), body = _("Check the spelling, or try fewer or different words.") } end
    return { icon = "list-filter", title = _("Nothing matches these filters"), body = _("Clear a filter to see more."),
        action = { label = _("Clear filters"), action = { kind = "clear-filters" } } }
end

-- 1.5.13: comics kept apart: "only" in Comics, "exclude" in the plain
-- Library list of this device (not in a list of one author, series, genre,
-- collection or search), nil elsewhere.
-- 1.5.14: the plain Library shows Books or Comics, as the switch under its
-- title was last left (settings.library_kind); the switch shows when there
-- are comics.
function Browser:showsComicsSwitch(params)
    params = params or self.params or {}
    local lib = self.local_library
    return self.library_source == "local" and not self.library_scoped and not params.collection
        and lib and lib.comicsApart and lib:comicsApart() and lib:comicCount() > 0 or false
end
function Browser:comicsScope(params)
    params = params or {}
    if params.comics then return params.comics end
    if self:showsComicsSwitch(params) then
        return self.settings.library_kind == "comics" and "only" or "exclude"
    end
    local lib = self.local_library
    if self.library_source == "local" and not self.library_scoped and not params.collection
        and lib and lib.comicsApart and lib:comicsApart() then return "exclude" end
    return nil
end
function Browser:buildLibrary(m)
    if self.index_kind then return self:buildIndexPage(m) end
    local params = self.params
    local scope = self:comicsScope(params)
    if scope ~= params.comics then
        local copy = {}
        for k, v in pairs(params) do copy[k] = v end
        copy.comics = scope
        params = copy
    end
    local cweb = self.library_source == "cweb"
    local kindle = self.library_source == "kindle"
    local webdav = self.library_source == "webdav"
    local lib = self:library()
    local online = cweb and require("aleph_cweb").online()
    if cweb then self:cwebSync(false) end
    local books = lib and lib:query(params) or {}
    self.results = books
    -- 1.5.14: in Comics, a series of comics is one entry (its page on a tap).
    if scope == "only" and not params.series and not params.search then books = Local.groupComics(books) end
    local function coverOf(b) return b.group_first or b end
    local view = self.settings.library_view == "list" and "list" or "grid"
    -- One series has its own page (BookOrbit's series page): the stack of its
    -- covers, how far through it you are, Up next, then the books in order.
    if params.series and not params.search then return self:buildSeriesPage(m, books, view) end
    local groupOf, alpha, rail, gutter, carried = self:libraryGroupOf(params)
    local present = alpha and ListData.bucketsOf(books, groupOf) or nil
    -- 1.3.951: covers alone in the grid, with titles under covers off.
    local titles = self.settings.library_titles ~= false
    local per = LV.capacity(m.w, m.h, { rail = rail and alpha, view = view, titles = titles })
    self.library_per, self.library_present = per, present
    self.page_count = math.max(1, math.ceil(#books / per)); self.page = math.max(1, math.min(self.page, self.page_count))
    local first = (self.page - 1) * per
    local entries = {}
    for i = first + 1, math.min(#books, first + per) do entries[#entries + 1] = books[i] end
    -- Warm the next page's covers while the reader looks at this one.
    for _i, queued in ipairs(self.cover_prefetch) do
        if self.cover_pending[queued.id] == "prefetch" then self.cover_pending[queued.id] = nil end
    end
    self.cover_prefetch = {}
    for i = self.page * per + 1, math.min(#books, (self.page + 1) * per) do self:prepareCover(coverOf(books[i]), true) end

    local letters = ListData.lettersOf(entries, groupOf)
    local sheet = self.library_sheet
    local status = params.read_status
    local filtered = (status and status ~= "all") or params.genre or params.format or params.language or params.pages or params.released
        or (cweb and params.where)
    local title = self.library_title or _("Library")
    if cweb then
        if title == _("Library") then title = require("aleph_cweb").label(_("Calibre-Web")) end
    elseif kindle then
        if title == _("Library") then title = _("Kindle") end
    elseif title == _("Library") and params.collection and not isScoped(params) then title = self.local_library:collectionTitle(params.collection) end
    self.library_title_shown = title
    local sub
    if params.search then sub = T(_("%1 results for “%2”"), #books, params.search)
    else sub = ListData.bookCount(#books) .. " · " .. self:sortLabel(params) end
    local empty
    if cweb then
        local st = require("aleph_cweb_library").state()
        if self.cweb_bulk then
            sub = sub .. " · " .. T(self.cweb_bulk.down and _("Downloading %1 of %2…") or _("Updating %1 of %2…"),
                math.min(self.cweb_bulk.at, self.cweb_bulk.total), self.cweb_bulk.total)
        elseif st.syncing then sub = sub .. " · " .. ((st.count or 0) > 0 and T(require("aleph_cweb").label(_("Reading Calibre-Web… %1 books")), st.count) or require("aleph_cweb").label(_("Checking Calibre-Web…")))
        elseif not online then sub = sub .. " · " .. _("Offline")
        elseif st.partial then sub = sub .. " · " .. _("Not all read: memory was low") end
        if not lib then
            sub = require("aleph_cweb").label(_("Calibre-Web"))
            local CLm = require("aleph_cweb_library")
            if CLm.loading and CLm.loading() then
                empty = { icon = "cloud", title = require("aleph_cweb").label(_("Loading Calibre-Web's books…")), body = _("They show here in a moment."),
                    action = { label = _("This device's books"), action = { kind = "library-source", source = "local" } } }
            elseif st.syncing then
                empty = { icon = "cloud", title = require("aleph_cweb").label(_("Reading Calibre-Web…")),
                    body = st.count > 0 and T(_("%1 books so far. The first time takes a moment; after that the books show at once."), st.count)
                        or _("The first time takes a moment; after that the books show at once.") }
            elseif not online then
                empty = { icon = "wifi-off", title = require("aleph_cweb").label(_("Turn on Wi-Fi to see Calibre-Web")), body = _("Its books show here once they have been read the first time."),
                    action = { label = _("This device's books"), action = { kind = "library-source", source = "local" } } }
            else
                empty = { icon = "cloud-off", title = require("aleph_cweb").label(_("Calibre-Web could not be read")), body = require("aleph_cweb_page").whyText(st.err or "network", st.err_code),
                    action = { label = _("Try again"), action = { kind = "cweb-refresh" } } }
            end
        end
    end
    if kindle and not lib then
        empty = { icon = "book", title = _("The Kindle's list of books could not be read"), body = _("Look for lines starting “Aleph: Kindle library” in crash.log."),
            action = { label = _("This device's books"), action = { kind = "library-source", source = "local" } } }
    elseif kindle and lib and #lib.books == 0 then
        empty = { icon = "book", title = _("No Kindle books"), body = _("Books bought from Amazon or sent to this Kindle show here.") }
    end
    local pager = { page = self.page, pages = self.page_count,
        range = alpha and ListData.letterRange(letters) or nil,
        jump = self.page_count > 1 or (alpha and #books > 0) or false }
    local sel = self.select
    if sel then
        title = T(_("%1 selected"), sel.count)
        sub = view == "grid" and _("Tap covers to add or remove") or _("Tap books to add or remove")
    end
    local ctx = {
        screen_w = m.w, screen_h = m.h, marks = false,
        run = function(a, _i, hold)
            if hold and a and a.kind == "comics-series" then self:boardRun(a) return end
            if hold then
                -- 1.3.951: Calibre-Web's books are selected too, to download.
                if cweb then self:selectHold(a) return end
                -- 1.4.71: Kindle books are selected, to add to a collection or remove.
                if kindle then self:selectHold(a) return end
                -- 1.4.85: WebDAV books too, to download.
                if webdav then self:selectHold(a) return end
                if self:collectionHold(a) then return end
                if not self:selectHold(a) then self:boardHoldBook(a) end
            else self:boardRun(a) end
        end,
        env = { thumb = function(book)
                local cb = coverOf(book)
                self:prepareCover(cb)
                cb = self.by_id[cb.id] or cb
                if book.group then book.cover_checked = cb.cover_checked end
                return cb.cover_path
            end,
            on_device = (cweb or webdav) and function(b) return b.on_device end or nil, offline = cweb and not online or nil,
            -- 1.4.64: Kindle books that cannot be opened here are dimmed.
            dim = kindle and function(b) return b.kindle and b.kindle.mode == "blocked" end or nil },
        header = { title = title, title_data = not sel, sub = sub, select = sel and true or nil,
            clock = datetime.secondsToHour(os.time(), G_reader_settings:isTrue("twelve_hour_clock")) },
        toolbar = { view = view, buttons = {
            { icon = "arrow-up-down", label = self:sortLabel(params), action = { kind = "sort-sheet" }, key = "tb-sort" },
            { icon = "list-filter", label = (status and STATUS_SHORT[status]) or (cweb and WHERE_LABELS[params.where]) or (params.genre or params.format or params.language
                or self.local_library.pageBandLabel(params.pages) or self.local_library.decadeLabel(params.released))
                or (scope == "only" and _("Comics")) or _("All books"),
                on = (filtered or scope == "only") and true or false, action = { kind = "sort-sheet" }, key = "tb-show" },
            cweb and { icon = "cloud", label = require("aleph_cweb").label(_("Calibre-Web")), on = true, action = { kind = "sort-sheet" }, key = "tb-collection" }
                or kindle and { icon = "tablet", label = _("Kindle"), on = true, action = { kind = "sort-sheet" }, key = "tb-collection" }
                or { icon = "library", label = self:collectionLabel(params), on = params.collection ~= nil,
                action = { kind = "sort-sheet", pick = "collection" }, key = "tb-collection" },
        } },
        body = function(f)
            return LV.booksBody({ view = view, entries = entries, rail = rail and alpha, letters = letters, present = present or {}, titles = titles,
                series_titles = self.settings.library_series_titles == true,
                groupOf = groupOf, gutter = gutter, first_only = carried, screen_w = m.w, screen_h = m.h,
                select = sel ~= nil, selected = sel and function(b) return sel.ids[b.id] and true or false end,
                action = function(b)
                    if b.group then return sel and { kind = "noop" } or { kind = "comics-series", series = b.series_of } end
                    if sel then return { kind = "select-toggle", book_id = b.id } end
                    return { kind = "detail", book_id = b.id }
                end,
                empty = empty or (#books == 0 and self:libraryEmpty(lib and #lib.books or 0)) or nil }, f)
        end,
        pager = pager,
    }
    -- 1.3.88: a search's results have a button that clears it (the library's
    -- own "collection" button is not needed in a list of one search).
    if params.search and not sel then
        ctx.toolbar.buttons[#ctx.toolbar.buttons] = { icon = "x", label = _("Clear search"), on = true,
            action = { kind = "clear-search" }, key = "tb-clear-search" }
    end
    if sel and sel.sheet then
        ctx.sheet = LV.optionsSheet(self:selectSheetModel())
    elseif sheet then
        if sheet.kind == "jump" then
            ctx.sheet = LV.jumpSheet({ present = present, current = letters, page = self.page, pages = self.page_count })
        else
            local model = self:librarySheetModel(sheet)
            ctx.sheet = model.pick and LV.pickSheet(model) or LV.sortSheet(model)
        end
    end
    local screen = LV.build(ctx)
    return screen
end
-- The series page: header, then a summary (stacked covers, "x of N read", one
-- segment per book, Up next and Continue) over the books in reading order.
-- 1.5.16: the books can be shown in another order (the sort button by
-- Reading order); the summary above keeps the reading order.
local SERIES_SORTS = { { "series" }, { "series", "desc" }, { "title" }, { "title", "desc" },
    { "recently_added" }, { "recently_added", "asc" }, { "published" }, { "published", "asc" } }
function Browser:seriesSortLabel(params)
    if (params.sort or "series") == "series" and params.order ~= "desc" then return _("Reading order") end
    return self:sortLabel({ sort = params.sort, order = params.order })
end
function Browser:showSeriesSorts()
    local p = self.params or {}
    local entries, current = {}, 1
    for i, so in ipairs(SERIES_SORTS) do
        local sort, order = so[1], so[2]
        if (p.sort or "series") == sort and p.order == order then current = i end
        entries[#entries + 1] = { self:seriesSortLabel({ sort = sort, order = order }), function()
            if self.closed or not self.params then return end
            self.params.sort, self.params.order, self.page = sort, order, 1
            -- 1.5.17: kept, so every series page opens in this order.
            self:persistSetting("series_page_sort", (sort ~= "series" or order) and { sort = sort, order = order } or nil)
            self:updateItems()
            if sort == "published" and self.askLibraryDates then self:askLibraryDates() end
        end }
    end
    self:choices(_("Sort by"), entries, current)
end
function Browser:buildSeriesPage(m, books, view)
    local states, indexes = {}, {}
    local next_book, cur
    local finished, reading = 0, 0
    local params = self.params or {}
    local shown = books
    if (params.sort or "series") ~= "series" or params.order == "desc" then
        local lib = self:library()
        local q = {}
        for k, v in pairs(params) do q[k] = v end
        q.sort, q.order = "series", nil
        books = lib and lib:query(q) or books
    end
    for i, b in ipairs(books) do
        local st = ListData.stateOf(b)
        states[i] = st == "finished" and "finished" or st == "reading" and "reading" or "unread"
        indexes[i] = b.seriesIndex or i
        if states[i] == "finished" then finished = finished + 1 elseif states[i] == "reading" then reading = reading + 1 end
    end
    for i, b in ipairs(books) do if states[i] == "reading" then next_book, cur = b, i; break end end
    if not next_book then
        for i, b in ipairs(books) do if states[i] ~= "finished" then next_book, cur = b, i; break end end
    end
    local layout = LV.seriesLayout(m.w, m.h, view, #shown, false)
    self.page_count = layout.pages
    self.page = math.max(1, math.min(self.page, layout.pages))
    self.library_per, self.library_present = nil, nil
    -- Covers of other pages are not drawn here; drop work queued for them.
    for _i, queued in ipairs(self.cover_prefetch) do
        if self.cover_pending[queued.id] == "prefetch" then self.cover_pending[queued.id] = nil end
    end
    self.cover_prefetch = {}
    local first = self.page == 1 and 1 or (layout.first + (self.page - 2) * layout.rest + 1)
    local last = math.min(#shown, self.page == 1 and layout.first or (first + layout.rest - 1))
    local who = books[1] and books[1].authors and books[1].authors[1]
    local sub = who and (who .. " · " .. ListData.bookCount(#books)) or ListData.bookCount(#books)
    -- Holding a book starts a selection, as in the library list; while it
    -- lasts a tap adds or removes a book and the Continue button rests.
    local sel = self.select
    if sel then sub = _("Tap books to add or remove") end
    local sm = {
        entries = shown, view = view, screen_w = m.w, screen_h = m.h, local_page = self.page,
        order_label = self:seriesSortLabel(params), order_action = { kind = "series-sort" },
        states = states, indexes = indexes, current_index = cur, next_book = next_book,
        progress = { count = #books, finished = finished, reading = reading },
        select = sel ~= nil, selected = sel and function(b) return sel.ids[b.id] and true or false end,
        action = function(b)
            if sel then return { kind = "select-toggle", book_id = b.id } end
            return { kind = "detail", book_id = b.id }
        end,
        open_action = function(b)
            if sel then return { kind = "noop" } end
            return { kind = "book", book = b }
        end,
    }
    local ctx = {
        screen_w = m.w, screen_h = m.h, marks = false,
        run = function(a, _i, hold)
            if hold then
                if self.library_source == "cweb" then self:selectHold(a) return end
                if self:collectionHold(a) then return end
                if not self:selectHold(a) then self:boardHoldBook(a) end
            else self:boardRun(a) end
        end,
        env = { thumb = function(book) self:prepareCover(book); return book.cover_path end },
        header = { title = sel and (T(_("%1 selected"), sel.count)) or (self.library_title or _("Series")), title_data = not sel, sub = sub, select = sel and true or nil,
            clock = datetime.secondsToHour(os.time(), G_reader_settings:isTrue("twelve_hour_clock")) },
        body = function(f) return LV.seriesBody(sm, f) end,
        pager = { page = self.page, pages = layout.pages,
            range = #shown > 0 and T(_("Books %1 – %2"), first, last) or nil, jump = false },
    }
    if sel and sel.sheet then ctx.sheet = LV.optionsSheet(self:selectSheetModel()) end
    return LV.build(ctx)
end
-- The sort sheet's model: the sort and filter choices staged in it.
function Browser:librarySheetModel(sheet)
    local s = sheet.staged
    local cweb = self.library_source == "cweb"
    local lib = self:library() or self.local_library
    if sheet.pick == "collection" then
        local options = { { label = _("Whole library"), value = false, on = s.collection == nil } }
        for _i, c in ipairs(lib:collections()) do options[#options + 1] = { label = c.title .. " (" .. c.count .. ")", value = c.name, on = s.collection == c.name } end
        return { pick = true, title = _("Collection"), options = options, page = sheet.pick_page, empty = _("No collections yet. Create them in the file browser."),
            note = #options > 1 and _("Hold a collection to rename or delete it.") or nil }
    elseif sheet.pick == "genre" then
        local options = { { label = _("Any genre"), value = false, on = s.genre == nil } }
        for _i, g in ipairs(lib:genres()) do options[#options + 1] = { label = g.name .. " (" .. g.count .. ")", value = g.name, on = s.genre == g.name } end
        return { pick = true, title = _("Genre"), options = options, page = sheet.pick_page }
    elseif sheet.pick == "format" then
        local options = { { label = _("Any"), value = false, on = s.format == nil } }
        for _i, f in ipairs(lib:formats(self:comicsScope(self.params))) do options[#options + 1] = { label = f.name .. " (" .. f.count .. ")", value = f.name, on = s.format == f.name } end
        return { pick = true, title = _("Format"), options = options, page = sheet.pick_page }
    elseif sheet.pick == "language" then
        local options = { { label = _("Any language"), value = false, on = s.language == nil } }
        for _i, l in ipairs(lib:languages()) do options[#options + 1] = { label = l.name .. " (" .. l.count .. ")", value = l.name, on = s.language == l.name } end
        return { pick = true, title = _("Language"), options = options, page = sheet.pick_page,
            empty = _("No languages found. They come from each book's metadata.") }
    elseif sheet.pick == "pages" then
        local options = { { label = _("Any length"), value = false, on = s.pages == nil } }
        for _i, band in ipairs(lib:pageBands()) do options[#options + 1] = { label = band.name .. " (" .. band.count .. ")", value = band.id, on = s.pages == band.id } end
        return { pick = true, title = _("Pages"), options = options, page = sheet.pick_page,
            empty = _("No page counts found. They come from a Calibre page-count column, or from KOReader once a book has been opened.") }
    elseif sheet.pick == "where" then
        local n = lib.whereCounts and lib:whereCounts() or {}
        local options = { { label = _("Any"), value = false, on = s.where == nil } }
        for _i, id in ipairs(WHERE_IDS) do
            options[#options + 1] = { label = WHERE_LABELS[id] .. " (" .. (n[id] or 0) .. ")", value = id, on = s.where == id }
        end
        return { pick = true, title = _("On this device"), options = options, page = sheet.pick_page }
    elseif sheet.pick == "released" then
        local options = { { label = _("Any year"), value = false, on = s.released == nil } }
        for _i, d in ipairs(lib:decades()) do options[#options + 1] = { label = d.name .. " (" .. d.count .. ")", value = d.decade, on = s.released == d.decade } end
        return { pick = true, title = _("Released"), options = options, page = sheet.pick_page,
            empty = _("No release dates found. They come from each book's publication date (Calibre's Published column).") }
    end
    local sort_index = 1
    -- Author by last name is Author with "Last name" chosen under it.
    local by_last = s.sort == "author_last"
    local sort_ids, sort_labels = sortsFor(s.read_status)
    for i, id in ipairs(sort_ids) do if id == (by_last and "author" or s.sort or "title") then sort_index = i end end
    local time = TIME_SORTS[s.sort]
    local order_labels = time and { _("Newest"), _("Oldest") } or s.sort == "progress" and { _("Most read"), _("Least read") } or { "A–Z", "Z–A" }
    local status_index = 1
    for i, id in ipairs(STATUSES) do if id == (s.read_status or "all") then status_index = i end end
    -- 1.4.64: this device / Calibre-Web / Kindle, those offered.
    local sources
    do
        local list = self:librarySources()
        if #list > 1 then
            local labels, selected = {}, 1
            for i, src in ipairs(list) do labels[i] = src.label; if src.id == self.library_source then selected = i end end
            sources = { labels = labels, selected = selected }
        end
    end
    local rows = {
        (self.library_source ~= "cweb") and { icon = "library", label = _("Collection"), value = s.collection or _("Whole library"), chevron = true,
            action = { kind = "sheet-open-pick", pick = "collection" }, key = "collection" } or nil,
        { icon = "tag", label = _("Genre"), value = s.genre or _("Any"), chevron = true,
            action = { kind = "sheet-open-pick", pick = "genre" }, key = "genre" },
        { icon = "file-text", label = _("Format"), value = s.format or _("Any"), chevron = true,
            action = { kind = "sheet-open-pick", pick = "format" }, key = "format" },
    }
    do
        local packed = {}
        for i = 1, 3 do if rows[i] then packed[#packed + 1] = rows[i] end end
        rows = packed
    end
    if self:extraFilters() then
        rows[#rows + 1] = { icon = "globe", label = _("Language"), value = s.language or _("Any"), chevron = true,
            action = { kind = "sheet-open-pick", pick = "language" }, key = "language" }
        rows[#rows + 1] = { icon = "book-open", label = _("Pages"), value = lib.pageBandLabel(s.pages) or _("Any"), chevron = true,
            action = { kind = "sheet-open-pick", pick = "pages" }, key = "pages" }
        rows[#rows + 1] = { icon = "calendar", label = _("Released"), value = lib.decadeLabel(s.released) or _("Any"), chevron = true,
            action = { kind = "sheet-open-pick", pick = "released" }, key = "released" }
    end
    if cweb then
        local st = require("aleph_cweb_library").state()
        local value
        if st.syncing then value = _("Checking…")
        elseif st.at then
            local mins = math.floor((os.time() - st.at) / 60)
            value = mins < 1 and _("Just now") or mins < 60 and T(_("%1 min ago"), mins)
                or os.date("%Y%m%d", st.at) == os.date("%Y%m%d") and os.date("%H:%M", st.at)
                or require("aleph_dates").monthDay(st.at)
        end
        table.insert(rows, 1, { icon = "tablet", label = _("On this device"), value = WHERE_LABELS[s.where] or _("Any"), chevron = true,
            action = { kind = "sheet-open-pick", pick = "where" }, key = "where" })
        if not self.cweb_bulk then
            rows[#rows + 1] = { icon = "list-checks", label = _("Choose books to download"),
                action = { kind = "cweb-choose" }, key = "cweb-choose" }
        end
        rows[#rows + 1] = { icon = "refresh-cw", label = require("aleph_cweb").label(_("Check Calibre-Web now")), value = value, action = { kind = "cweb-refresh" }, key = "cweb-refresh" }
        local n = lib.updatable and #lib:updatable() or 0
        if n > 0 or self.cweb_bulk then
            -- 1.3.87: while it runs, the row stops it (after the book being downloaded).
            rows[#rows + 1] = { icon = self.cweb_bulk and "x" or "download", label = self.cweb_bulk
                    and T(self.cweb_bulk.down and _("Downloading %1 of %2… tap to stop") or _("Updating %1 of %2… tap to stop"),
                        math.min(self.cweb_bulk.at, self.cweb_bulk.total), self.cweb_bulk.total)
                    or T(_("Update all (%1)"), n),
                value = (not self.cweb_bulk) and require("aleph_cweb").label(_("Newer in Calibre-Web")) or nil,
                action = { kind = self.cweb_bulk and "cweb-update-stop" or "cweb-update-all" }, key = "cweb-update-all" }
        end
    end
    return {
        title = _("Sort and filter"),
        sources = sources,
        -- 1.5.16: Books or Comics (when comics are kept apart and there are any).
        kinds = self:showsComicsSwitch(self.params) and { labels = { _("Books"), _("Comics") }, selected = s.kind == "comics" and 2 or 1 } or nil,
        sorts = { labels = sort_labels, selected = sort_index },
        names = (s.sort == "author" or by_last) and { labels = { _("First name"), _("Last name") }, selected = by_last and 2 or 1 } or nil,
        order = { labels = order_labels, selected = s.order and 2 or 1 },
        shows = { labels = STATUS_LABELS, selected = status_index },
        rows = rows,
        note = self.library_scoped and _("For this list only") or _("Saved for the library"),
    }
end
function Browser:libraryOpenSheet(kind, pick)
    if kind == "jump" then self.library_sheet = { kind = "jump" }
    else
        local p = self.params
        local staged = { sort = p.sort or "title", order = p.order, read_status = p.read_status,
            kind = self.settings.library_kind == "comics" and "comics" or "books" }
        for _i, key in ipairs(FILTER_KEYS) do staged[key] = p[key] end
        self.library_sheet = { kind = "sort", pick = pick, staged = staged }
    end
    self:updateItems()
end
function Browser:libraryApplySheet()
    local sheet = self.library_sheet
    self.library_sheet = nil
    if sheet and sheet.kind == "sort" then
        local s = sheet.staged
        for _i, key in ipairs({ "sort", "order", "read_status" }) do self.params[key] = s[key] end
        for _i, key in ipairs(FILTER_KEYS) do self.params[key] = s[key] end
        if s.read_status == "all" then self.params.read_status = nil end
        if s.kind and s.kind ~= (self.settings.library_kind or "books") and self:showsComicsSwitch(self.params) then
            self:persistSetting("library_kind", s.kind)
        end
        self.page = 1
        if not self.library_scoped then self:saveLibraryParams(self.params) end
        if s.sort == "published" then self:askLibraryDates() end
    end
    self:updateItems()
end
-- 1.3.951: sorting by year needs each book's details read. Books on this
-- device only: Calibre-Web's list already has the dates.
function Browser:askLibraryDates()
    if self.library_source ~= "local" or self.settings.extra_filters == true or self.settings.library_dates == true then return end
    local count = #((self.local_library and self.local_library.books) or {})
    confirm(_("Read the publication dates?"),
        T(_("To sort by year, Aleph opens every book once and reads its details. The first time this takes a lot of time, memory and battery, more so with a big library (yours has %1 books): it can take several minutes, and the device may feel slow until it finishes. Keep it plugged in if you can. Until then, books with no year are listed last."),
            count),
        _("Read them"), function()
            self:persistSetting("library_dates", true)
            if self.scanning then self:cancelScan() end
            self:startScan()
        end)
end
-- Handles the library page's own controls. True when `a` was one of them.
function Browser:libraryRun(a)
    if self.mode ~= "library" then return false end
    local k = a.kind
    local sheet = self.library_sheet
    if k == "sort-sheet" then self:libraryOpenSheet("sort", a.pick)
    elseif k == "sheet-source" then
        local src = self:librarySources()[a.index]
        self:setLibrarySource(src and src.id or "local")
    elseif k == "library-source" then self:setLibrarySource(a.source)
    elseif k == "cweb-refresh" then self:cwebSync(true); self:updateItems()
    elseif k == "clear-search" then self:leaveSearch(false)
    elseif k == "cweb-update-stop" then
        if self.cweb_bulk then self.cweb_bulk.stop = true; toast(_("Stopping after this book…")) end
        self.library_sheet = nil; self:updateItems()
    elseif k == "cweb-choose" then
        if sheet then self:libraryApplySheet() end
        self.select = { ids = {}, count = 0 }
        self:updateItems()
    elseif k == "cweb-update-all" then
        if sheet then self:libraryApplySheet() end
        self:cwebUpdateAll()
    elseif k == "jump-sheet" then self:libraryOpenSheet("jump")
    elseif k == "close-sheet" or k == "sheet-done" then
        if sheet then self:libraryApplySheet() end
    elseif k == "sheet-sort" and sheet and sheet.staged then
        sheet.staged.sort = (sortsFor(sheet.staged.read_status))[a.index] or "title"; sheet.staged.order = nil; self:updateItems()
    elseif k == "sheet-kind" and sheet and sheet.staged then
        -- A format chosen for one is dropped: the other has other formats.
        local to = a.index == 2 and "comics" or "books"
        if sheet.staged.kind ~= to then sheet.staged.kind = to; sheet.staged.format = nil end
        self:updateItems()
    elseif k == "sheet-names" and sheet and sheet.staged then
        sheet.staged.sort = a.index == 2 and "author_last" or "author"; self:updateItems()
    elseif k == "sheet-order" and sheet and sheet.staged then
        sheet.staged.order = (a.index == 2) and (DESC_FIRST[sheet.staged.sort] and "asc" or "desc") or nil; self:updateItems()
    elseif k == "sheet-show" and sheet and sheet.staged then
        sheet.staged.read_status = STATUSES[a.index]
        -- Progress goes with Reading: another filter goes back to Last read.
        if sheet.staged.sort == "progress" and sheet.staged.read_status ~= "reading" then
            sheet.staged.sort, sheet.staged.order = "last_read", nil
        end
        self:updateItems()
    elseif k == "sheet-open-pick" and sheet then sheet.pick = a.pick; sheet.pick_page = 1; self:updateItems()
    elseif k == "sheet-back" and sheet then sheet.pick = nil; sheet.pick_page = nil; self:updateItems()
    elseif k == "sheet-page" and sheet and sheet.pick then
        sheet.pick_page = math.max(1, (sheet.pick_page or 1) + a.delta); self:updateItems()
    elseif k == "sheet-pick" and sheet and sheet.pick then
        sheet.staged[sheet.pick] = a.value or nil; sheet.pick = nil; sheet.pick_page = nil; self:updateItems()
    elseif k == "sheet-reset" and sheet then
        sheet.staged = { sort = "title" }; sheet.pick = nil; sheet.pick_page = nil; self:updateItems()
    elseif k == "jump-letter" then
        local index = self.library_present and self.library_present[a.letter]
        if index then self.page = ListData.pageOf(index, self.library_per or 1) end
        if a.close then self.library_sheet = nil end
        self:updateItems()
    elseif k == "page-to" then
        self.page = math.max(1, math.min(self.page_count or 1, a.page))
        if a.close then self.library_sheet = nil end
        self:updateItems()
    elseif k == "view" then
        self:persistSetting("library_view", a.view or (self.settings.library_view == "list" and "grid" or "list")); self.page = 1; self:updateItems()
    elseif k == "clear-filters" then
        for _i, key in ipairs(FILTER_KEYS) do self.params[key] = nil end
        self.params.read_status, self.params.search = nil, nil
        if not self.library_scoped then self:saveLibraryParams(self.params) end
        self.page = 1; self:updateItems()
    elseif k == "folders" then self:showSettings("library")
    else return false end
    return true
end
function Browser:buildDetail(m)
    local ok, screen = pcall(function()
        return self:boardRegion(function()
            local page = require("aleph_detail").build(self, m)
            if self.detail_sheet then
                page = LV.withSheet(m.w, m.h, page, LV.optionsSheet(self:detailSheetModel()), function(a, _i, hold) if not hold then self:boardRun(a) end end)
            end
            return page
        end, { kind = "noop" })
    end)
    if ok and screen then return screen end
    require("logger").warn("Aleph: book page failed:", screen)
    return self:buildDetailSimple(m)
end
function Browser:buildDetailSimple(m)
    local b = self.detail_book
    local margin = px(22); local w = m.w - 2 * margin
    local ch = math.min(px(235), math.floor(m.h * 0.31)); local cw = math.floor(ch * 0.67)
    local tw = w - cw - px(20)
    local description = require("util").htmlToPlainTextIfHtml(b.props.description or _("No description in this book's local metadata."))
    return stack({ w = m.w, h = m.h, pad = { margin, margin, margin, margin }, gap = px(18) }, {
        self:header(_("Book"), b.series or b.format, w),
        UI.hstack({ w = w, gap = px(20) }, { self:cover(b, cw, ch),
            stack({ w = tw, gap = px(12) }, { UI.text(b.title, { s = 22, b = true, w = tw, data = true }),
                UI.text(table.concat(b.authors, ", "), { s = 15, w = tw, data = true }),
                UI.text(math.floor(b.progressPercentage) .. "% · " .. b.readStatus, { s = 16, b = true, w = tw }),
                UI.text(b.rating and (b.rating .. " / 5") or _("Not rated"), { s = 13 }),
                self:button(_.pgettext("Open the book", "Read"), { kind = "open", book = b }, math.min(tw, px(200)), true) }) }),
        UI.text((require("aleph_language").name(b.props.language) or "") .. "  ·  " .. b.format .. "  ·  " .. string.format("%.1f MB", b.size / 1048576), { s = 13, w = w }),
        UI.text(description, { s = 15, w = w, lines = math.max(2, math.min(7, math.floor((m.h - ch - px(280)) / Metrics.lh(15)))), data = true }),
        UI.hstack({ w = w, gap = px(10) }, { self:button(_("Book information"), { kind = "info", book = b }, math.floor((w - px(10)) / 2)),
            self:button(_("Highlights"), { kind = "highlights", book = b }, math.floor((w - px(10)) / 2)) }),
        UI.flex(0), UI.text(T(_("On this device · %1"), b.path), { s = 11, w = w, data = true, col = Metrics.INK.g5 }),
    })
end
-- The Read widget: every finished book, apart from the library's saved
-- filters (so the list holds what the percentage counts).
function Browser:loadReadBooks()
    local ids = {}
    for _i, b in ipairs(self.local_library.books or {}) do if b.readStatus == "read" then ids[b.id] = true end end
    self:loadBooks({ read_status = "read", sort = "last_read", ids = ids }, _("Read"))
end
function Browser:loadBooks(params, title, from_index, source, page)
    params = params or {}
    self.select = nil
    self.return_to_comics = nil
    -- Opened from the Authors or Series list: Back returns to it, at the
    -- page it was on (1.4.19: it went back to the first, #–A).
    self.return_to_index = from_index and self.index_kind or nil
    self.return_index_page = from_index and self.page or nil
    self.index_kind = nil
    self.library_scoped = isScoped(params) and true or false
    -- Which books (1.3.17): the source asked for (Calibre-Web's page, a
    -- search in Calibre-Web's list), a list of one author, genre… of the
    -- device's, the whole library as it was left.
    -- 1.4.64: or the Kindle's own books.
    local function offered(src) return src and src ~= "local" and self:sourceOffered(src) and src or "local" end
    if source then self.library_source = offered(source)
    elseif self.library_scoped then self.library_source = "local"
    else self.library_source = offered(self.settings.library_source) end
    -- The plain library comes back as it was left; a list of one author,
    -- series, genre or search starts clean.
    if not self.library_scoped then
        local merged = self:savedLibraryParams()
        for key, value in pairs(params) do merged[key] = value end
        params = merged
    end
    -- 1.5.17: a series page opens in the order last chosen on one.
    local kept = self.settings.series_page_sort
    if params.series and not params.search and type(kept) == "table" and kept.sort then
        params.sort, params.order = kept.sort, kept.order
    end
    self.mode = "library"; self.params = params; self.page = page or 1; self.library_title = title or _("Library")
    self.library_sheet = nil; self.select = nil
    self:updateItems()
end
-- Drops cover work that has not started, so opening a page is not stuck
-- behind covers the reader has already left.
function Browser:dropCoverWork()
    for _i, queue in ipairs({ self.cover_queue, self.cover_prefetch }) do
        for _i, b in ipairs(queue) do self.cover_pending[b.id] = nil end
    end
    self.cover_queue, self.cover_prefetch = {}, {}
    if self.cover_task then UIManager:unschedule(self.cover_task); self.cover_task = nil end
end
-- Opens a book's page. `list` ({label, books}) is what the pager walks through;
-- it defaults to the library list the book was opened from.
function Browser:loadBookDetail(id, list)
    local b = self:bookById(id)
    if not b and type(id) == "string" and id:match("^finished%-log:") then return self:showRemovedBook(id) end
    if not b then return end
    -- 1.4.64: a Kindle book opens (kindle.koplugin prepares it); no page of its own yet.
    if b.kindle then return self:openKindleBook(b) end
    -- 1.4.85: a WebDAV book opens (downloaded first); no page of its own.
    if b.webdav then return require("aleph_webdav_library").open(self, b) end
    if self.mode ~= "detail" then self.detail_from = self.mode end
    if list then self.detail_list = list
    elseif self.mode == "library" then self.detail_list = { label = self.library_title or _("Library"), books = self.results or {} }
    elseif self.mode ~= "detail" then self.detail_list = nil end
    self:dropCoverWork()
    self.library_sheet = nil; self.detail_sheet = nil
    self.detail_book = b; self.mode = "detail"; self:updateItems()
end
-- The warning before a book is deleted, then the deleting (aleph_delete.lua).
-- 1.4.71: removing Kindle books from this Kindle (aleph_kindle_library.lua
-- KL.remove), asked first.
function Browser:confirmKindleRemove(books, with_copy)
    local KL = require("aleph_kindle_library")
    local function kbooks(n) return n == 1 and _("1 book") or T(_("%1 books"), n) end
    if #books == 0 then return end
    local name = #books == 1 and T(_("“%1”"), books[1].title) or kbooks(#books)
    local text
    if with_copy then
        text = T(_("%1: the Kindle's download and kindle.koplugin's converted copy are deleted from this Kindle, with your place, highlights, notes, status and rating in KOReader (highlights and notes are first copied to aleph-backup).\n\nBooks bought from Amazon can be downloaded again on the Kindle. A document you sent to the Kindle comes back only if Amazon keeps it in your library. Your reading statistics are kept.\n\nThis cannot be undone."), name)
    else
        text = T(_("%1: the Kindle's download is deleted from this Kindle. kindle.koplugin's converted copy stays, with your place, highlights and notes, in This device. If KOReader opened the Kindle file itself, what it kept about it is copied to aleph-backup first.\n\nBooks bought from Amazon can be downloaded again on the Kindle. A document you sent to the Kindle comes back only if Amazon keeps it in your library.\n\nThe download cannot be brought back here."), name)
    end
    require("aleph_confirm").show{
        title = with_copy and _("Remove the download and the converted copy?") or _("Remove the download?"),
        text = text, ok_label = _("Remove"),
        on_ok = function()
            local done, open, failed = 0, 0, {}
            for _i, b in ipairs(books) do
                local ok, why = KL.remove(b, with_copy, self.local_library)
                if ok then done = done + 1
                elseif why == "open" then open = open + 1
                else
                    -- 1.4.72: why in words; nothing of that book was removed.
                    local said = why == "backup" and _("A copy of its highlights and notes could not be saved, so nothing was deleted.")
                        or why == "partial" and _("Only partly removed: its converted copy was deleted, the download was kept. crash.log says what went.")
                        or why == "link" and _("Not removed: its file is reached through a link, which Aleph does not follow when deleting.")
                        or why == "missing" and _("This book is no longer on this device.") or tostring(why)
                    failed[#failed + 1] = b.title .. ": " .. said
                end
            end
            self.select = nil
            if self.closed then return end
            self:refreshData("Kindle books removed")
            -- (a partial removal changed the list too)
            if open > 0 then self:message(_("A book open in the reader was not removed. Close it first, then remove it here."))
            elseif #failed > 0 then self:message(T(_("Could not remove:\n%1"), table.concat(failed, "\n")))
            else try(function() require("aleph_toast").show(T(_("Removed %1."), kbooks(done)), { icon = "trash" }) end) end
        end,
    }
end
function Browser:confirmDelete(b, with_data)
    local Delete = require("aleph_delete")
    if Delete.openInReader(b.path) then
        return self:message(_("This book is open in the reader. Close it first, then delete it here."))
    end
    local text
    if with_data then
        text = T(_("“%1” will be deleted from this device, with everything KOReader keeps about it: highlights, notes, bookmarks, the last page read, its status and rating.\n\nYour reading statistics are kept, and a finished book still counts toward this year.\n\nThis cannot be undone."),
            b.title)
    else
        text = T(_("The file of “%1” will be deleted from this device.\n\nIts highlights, notes, bookmarks, last page, status and rating are kept: put the same file back in the same folder and KOReader finds them again. Your reading statistics are kept, and a finished book still counts toward this year.\n\nThe file itself cannot be brought back."),
            b.title)
    end
    require("aleph_confirm").show{
        title = with_data and _("Delete the book and its data?") or _("Delete the book file?"),
        text = text, ok_label = _("Delete"),
        on_ok = function()
            local ok, why = Delete.run(self.local_library, b, with_data)
            if not ok then
                if why == "open" then return self:message(_("This book is open in the reader. Close it first, then delete it here.")) end
                if why == "missing" then return self:message(_("This book is no longer on this device.")) end
                if why == "backup" then return self:message(_("A copy of its highlights and notes could not be saved, so nothing was deleted.")) end
                return self:message(T(_("Could not delete the book.\n%1"), why))
            end
            try(function() require("aleph_toast").show(T(_("Deleted “%1”."), b.title), { icon = "trash" }) end)
            if self.closed then return end
            -- A page opened on its own (from a book's menus) closes with it.
            if self.close_on_back then return self:onClose() end
            -- Back to where the book's page was opened from, without it.
            self.detail_book = nil; self.detail_sheet = nil
            if self.detail_list and self.detail_list.books then
                for i = #self.detail_list.books, 1, -1 do
                    if self.detail_list.books[i].path == b.path then table.remove(self.detail_list.books, i) end
                end
            end
            self.mode = self.detail_from or "library"
            self:refreshData()
        end,
    }
end
-- A finished book whose file was deleted: when it was finished, and a way
-- to take it off the record (aleph_finished_log.lua).
function Browser:showRemovedBook(id)
    local Log = require("aleph_finished_log")
    local T = require("ffi/util").template
    local book
    for _i, b in ipairs(Log.removed(self.local_library.books)) do if b.id == id then book = b end end
    if not book then return end
    local by = book.authors and book.authors[1] and (" · " .. book.authors[1]) or ""
    local y, m, d = book.finishedOn:match("(%d+)-(%d+)-(%d+)")
    local when = y and require("aleph_dates").dayMonthYear(os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 }) or book.finishedOn
    require("aleph_confirm").show{
        title = book.title .. by,
        text = book.source == "goodreads"
            and T(_("Read on %1, imported from Goodreads.\n\nThis book is not on this device. It counts toward the books you finished that year. Remove it from the record if it should not."), when)
            or T(_("Finished on %1.\n\nThis book is no longer on this device. It still counts toward the books you finished this year. Remove it from the record if it should not."), when),
        cancel_label = _("Close"), ok_label = _("Remove from record"),
        on_ok = function()
            Log.forget(book.key)
            if not self.closed then self:refreshData() end
        end,
    }
end
-- The previous (-1) or next (1) book in the pager's list.
function Browser:detailGo(delta)
    local list = self.detail_list
    if not list or not self.detail_book then return end
    for i, x in ipairs(list.books) do
        if x.id == self.detail_book.id then
            local target = list.books[i + delta]
            local b = target and self:bookById(target.id)
            if b then self:dropCoverWork(); self.detail_sheet = nil; self.detail_book = b; self:updateItems() end
            return
        end
    end
end
-- ------------------------------------------------ selecting several books
-- Holding a book in the library starts a selection; tapping others adds or
-- removes them. The "…" in the header opens a menu to set the reading status
-- of all of them, add them to a collection, or select everything listed.
local STATUS_ROWS = { { "unread", _("Unread"), "bookmark" }, { "reading", _("Reading"), "book-open" }, { "read", _("Finished"), "book-check" }, { "on_hold", _("On hold"), "circle-pause" },
    { "rereading", _("Rereading"), "repeat" }, { "skimmed", _("Skimmed"), "fast-forward" } }
local STATUS_NAMES = { unread = _("Unread"), reading = _("Reading"), read = _("Finished"), on_hold = _("On hold"),
    rereading = _("Rereading"), skimmed = _("Skimmed") }
function Browser:selectedBooks()
    local out = {}
    if not self.select then return out end
    for id in pairs(self.select.ids) do
        local b = self.by_id and self.by_id[id]
        -- 1.4.71: Kindle books too (and Calibre-Web's).
        if not b and type(id) == "string" then b = self:bookById(id) end
        if b then out[#out + 1] = b end
    end
    table.sort(out, function(a, b) return a.title:lower() < b.title:lower() end)
    return out
end
function Browser:selectToggle(id)
    local sel = self.select
    if not sel then return end
    if sel.ids[id] then sel.ids[id] = nil; sel.count = sel.count - 1 else sel.ids[id] = true; sel.count = sel.count + 1 end
    self:updateItems()
end
-- A long press on a book of the library list. True when it was handled.
-- Aleph modification, 2026-11-19: a collection held in the Collection list:
-- Rename or Delete. One that Aleph fills from Calibre's #collections column
-- comes back while Calibre names it: said first, with the choice to go on.
function Browser:collectionHold(a)
    local sheet = self.library_sheet
    if not (a.kind == "sheet-pick" and a.value and sheet and sheet.pick == "collection") then return false end
    local lib = self.local_library
    local name = a.value
    local title = lib:collectionTitle(name)
    local Confirm = require("aleph_confirm")
    if Local.isFavorites(name) then
        self:message(_("Favorites is KOReader's own collection: it cannot be renamed or deleted."))
        return true
    end
    local from_calibre = false
    pcall(function() from_calibre = require("aleph_calibre_collections").fromCalibre(name) end)
    local function done(new_name)
        pcall(function() require("aleph_calibre_collections").forget(name) end)
        if sheet.staged and sheet.staged.collection == name then sheet.staged.collection = new_name end
        local params = self.params
        if params and params.collection == name then params.collection = new_name end
        pcall(function() require("aleph_board_data").invalidateLocal() end)
        self:updateItems()
    end
    local function rename()
        self:input(_("Rename collection"), title, function(new_name)
            new_name = (new_name or ""):gsub("^%s+", ""):gsub("%s+$", "")
            if new_name == "" or new_name == name then return end
            local ok, err = pcall(lib.renameCollection, lib, name, new_name)
            if not ok then return self:message(_("Could not rename the collection.") .. "\n" .. tostring(err)) end
            done(new_name)
        end, _("Rename"))
    end
    local function delete()
        Confirm.show{
            title = T(_("Delete \"%1\"?"), title),
            text = _("The collection goes; its books stay on the device and in the library."),
            ok_label = _("Delete"), cancel_label = _("Cancel"),
            on_ok = function()
                local ok, err = pcall(lib.deleteCollection, lib, name)
                if not ok then return self:message(_("Could not delete the collection.") .. "\n" .. tostring(err)) end
                done(nil)
            end,
        }
    end
    local function menu()
        Confirm.show{
            title = title,
            text = _("Rename this collection or delete it. Deleting it keeps its books."),
            ok_label = _("Rename"), cancel_label = _("Close"),
            extra_label = _("Delete"),
            on_ok = rename, on_extra = delete,
        }
    end
    if from_calibre then
        Confirm.show{
            title = _("This collection comes from Calibre"),
            text = T(_("Aleph fills \"%1\" from Calibre's #collections column. Renamed or deleted here, it comes back with its books the next time Aleph reads Calibre's column (when Home opens), alongside any new name.\n\nTo change it for good, rename it or clear it in Calibre's #collections column and send the books again."), title),
            ok_label = _("Change here anyway"), cancel_label = _("Cancel"),
            on_ok = menu,
        }
    else
        menu()
    end
    return true
end

function Browser:selectHold(a)
    if self.mode ~= "library" or self.index_kind or self.detail_sheet then return false end
    if self.select then
        if a.kind == "select-toggle" then self:selectToggle(a.book_id) end
        return true
    end
    if a.kind == "detail" and a.book_id then
        self.select = { ids = { [a.book_id] = true }, count = 1 }
        self.library_sheet = nil
        self:updateItems()
        return true
    end
    return false
end
function Browser:selectEnd()
    self.select = nil
    self:updateItems()
end
local function booksText(n) return n == 1 and _("1 book") or T(_("%1 books"), n) end
-- What the selection's sheets show. Drawn by LV.optionsSheet.
function Browser:selectSheetModel()
    local sel = self.select
    local sheet = sel.sheet
    local lib = self.local_library
    local books = self:selectedBooks()
    -- 1.3.951: Calibre-Web's books: what can be done with them is download.
    if self.library_source == "cweb" then
        local n = #self:cwebToDownload()
        local all = { label = T(_("Select all (%1)"), #(self.results or {})), icon = "list-checks", chevron = true, action = { kind = "sel-all" } }
        local rows = n > 0 and { { label = T(_("Download (%1)"), n), icon = "download", chevron = true, action = { kind = "sel-download" } }, all } or { all }
        return { title = T(_("%1 selected"), sel.count),
            sub = sel.count == 0 and _("Tap books to add them") or (n == 0 and _("Already on this device")) or nil, rows = rows }
    end
    -- 1.4.85: WebDAV books: download.
    if self.library_source == "webdav" then
        local n = 0
        for _i, b in ipairs(books) do if not b.on_device then n = n + 1 end end
        local all = { label = T(_("Select all (%1)"), #(self.results or {})), icon = "list-checks", chevron = true, action = { kind = "sel-all" } }
        local rows = n > 0 and { { label = T(_("Download (%1)"), n), icon = "download", chevron = true, action = { kind = "sel-download" } }, all } or { all }
        return { title = T(_("%1 selected"), sel.count),
            sub = sel.count == 0 and _("Tap books to add them") or (n == 0 and _("Already on this device")) or nil, rows = rows }
    end
    -- 1.4.71: Kindle books: add to a collection, remove from this Kindle.
    if self.library_source == "kindle" then
        local klib = self:library() or lib
        if sheet.kind == "collections" then
            local counts = klib:collectionCounts(books)
            local rows = {}
            for _i, c in ipairs(lib:collectionList()) do
                local n = counts[c.name] or 0
                rows[#rows + 1] = { label = c.title, icon = "folder-open", toggle = (#books > 0 and n == #books),
                    value = (n > 0 and n < #books) and (n .. " of " .. #books) or nil,
                    action = { kind = "sel-toggle-collection", name = c.name, all = (#books > 0 and n == #books) } }
            end
            return { title = _("Add to collection"), sub = booksText(#books), rows = rows, page = sheet.page,
                empty = _("No collections yet. Create the first one below."),
                foot = { { label = _("New collection…"), icon = "plus", action = { kind = "sel-new-collection" } } } }
        elseif sheet.kind == "kindle-remove" then
            return { title = _("Remove from this Kindle"), sub = booksText(#books), rows = {
                { label = _("Remove the download"), sub = _("The converted copy stays, with its highlights"), icon = "trash", chevron = true, action = { kind = "sel-kindle-remove", with_copy = false } },
                { label = _("Remove the download and the converted copy"), sub = _("Highlights and notes are saved to aleph-backup first"), icon = "trash", chevron = true, action = { kind = "sel-kindle-remove", with_copy = true } },
            } }
        end
        local total = #(self.results or {})
        local rows = {
            { label = _("Add to collection"), icon = "folder-open", chevron = true, action = { kind = "sel-collections" } },
            { label = _("Remove from this Kindle"), icon = "trash", chevron = true, action = { kind = "sel-kindle-remove-choose" } },
            { label = T(_("Select all (%1)"), total), icon = "list-checks", chevron = true, action = { kind = "sel-all" } },
        }
        return { title = T(_("%1 selected"), sel.count), sub = sel.count == 0 and _("Tap books to add them") or nil, rows = sel.count > 0 and rows or { rows[3] } }
    end
    if sheet.kind == "status" then
        local shared
        for i, b in ipairs(books) do
            if i == 1 then shared = b.mark or b.readStatus elseif shared ~= (b.mark or b.readStatus) then shared = nil end
        end
        local rows = {}
        for _i, r in ipairs(STATUS_ROWS) do
            local on = shared == r[1]
            rows[#rows + 1] = { label = r[2], icon = r[3], radio = on, bold = on, action = { kind = "sel-set-status", status = r[1] } }
        end
        return { title = _("Reading status"), sub = booksText(#books), rows = rows }
    elseif sheet.kind == "collections" then
        local counts = lib:collectionCounts(books)
        local rows = {}
        for _i, c in ipairs(lib:collectionList()) do
            local n = counts[c.name] or 0
            rows[#rows + 1] = { label = c.title, icon = "folder-open", toggle = (#books > 0 and n == #books),
                value = (n > 0 and n < #books) and (n .. " of " .. #books) or nil,
                action = { kind = "sel-toggle-collection", name = c.name, all = (#books > 0 and n == #books) } }
        end
        return { title = _("Add to collection"), sub = booksText(#books), rows = rows, page = sheet.page,
            empty = _("No collections yet. Create the first one below."),
            foot = { { label = _("New collection…"), icon = "plus", action = { kind = "sel-new-collection" } } } }
    end
    local total = #(self.results or {})
    local rows = {
        { label = _("Reading status"), icon = "book-open", chevron = true, action = { kind = "sel-status" } },
        { label = _("Add to collection"), icon = "folder-open", chevron = true, action = { kind = "sel-collections" } },
        { label = T(_("Select all (%1)"), total), icon = "list-checks", chevron = true, action = { kind = "sel-all" } },
    }
    return { title = T(_("%1 selected"), sel.count), sub = sel.count == 0 and _("Tap books to add them") or nil, rows = sel.count > 0 and rows or { rows[3] } }
end
local function selectToast(text)
    try(function() require("aleph_toast").show(text) end)
end
-- The selection's own controls. True when `a` was one of them.
function Browser:selectRun(a)
    if self.mode ~= "library" or not self.select then return false end
    local sel = self.select
    local k = a.kind
    local lib = self.local_library
    -- 1.4.71: Kindle books go into KOReader's collections by their Kindle file.
    if self.library_source == "kindle" and (k == "sel-toggle-collection" or k == "sel-new-collection") then
        lib = self:library() or lib
    end
    if k == "select-toggle" then self:selectToggle(a.book_id)
    elseif k == "select-done" then self:selectEnd()
    elseif k == "select-menu" then
        sel.sheet = { kind = "menu" }; self:updateItems()
    elseif sel.sheet and k == "close-sheet" then
        sel.sheet = nil; self:updateItems()
        if self.collections_changed then self.collections_changed = nil; self:refreshData() end
    elseif sel.sheet and k == "noop" then return true
    elseif sel.sheet and k == "sheet-page" then
        sel.sheet.page = math.max(1, (sel.sheet.page or 1) + a.delta); self:updateItems()
    elseif k == "sel-download" then
        sel.sheet = nil; self:updateItems()
        -- 1.4.85: WebDAV books, one after another.
        if self.library_source == "webdav" then
            local books = self:selectedBooks()
            self.select = nil
            return require("aleph_webdav_library").downloadMany(self, books)
        end
        self:cwebDownloadSelected()
    elseif k == "sel-status" then sel.sheet = { kind = "status" }; self:updateItems()
    elseif k == "sel-kindle-remove-choose" then sel.sheet = { kind = "kindle-remove" }; self:updateItems()
    elseif k == "sel-kindle-remove" then
        sel.sheet = nil; self:updateItems()
        self:confirmKindleRemove(self:selectedBooks(), a.with_copy)
    elseif k == "sel-collections" then sel.sheet = { kind = "collections", page = 1 }; self:updateItems()
    elseif k == "sel-all" then
        sel.ids, sel.count = {}, 0
        for _i, b in ipairs(self.results or {}) do sel.ids[b.id] = true; sel.count = sel.count + 1 end
        sel.sheet = nil; self:updateItems()
    elseif k == "sel-set-status" then
        local books = self:selectedBooks()
        local failed, done = 0, 0
        for _i, b in ipairs(books) do
            local ok = pcall(lib.setStatus, lib, b, a.status, { bulk = true })
            if ok then done = done + 1 else failed = failed + 1 end
        end
        self.select = nil
        self:refreshData("status set on several books")
        if failed > 0 then
            self:message(T(_("Could not save the status for %1."), booksText(failed)))
        else
            selectToast(T(_("%1 set to %2"), booksText(done), STATUS_NAMES[a.status]))
        end
    elseif k == "sel-toggle-collection" then
        local books = self:selectedBooks()
        local ok, err = pcall(lib.setManyInCollection, lib, books, a.name, not a.all)
        if not ok then return self:message(_("Could not change the collection.") .. "\n" .. tostring(err)) or true end
        self.collections_changed = true
        self:updateItems()
    elseif k == "sel-new-collection" then
        self:input(_("New collection"), "", function(name)
            name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
            if name == "" then return end
            local ok, err = pcall(function() lib:createCollection(name); lib:setManyInCollection(self:selectedBooks(), name, true) end)
            if not ok then return self:message(_("Could not create the collection.") .. "\n" .. tostring(err)) end
            self.collections_changed = true
            if self.select then self.select.sheet = { kind = "collections", page = 1 } end
            self:updateItems()
        end)
    else return false end
    return true
end
-- Holding a book's cover anywhere opens its page.
function Browser:boardHoldBook(a)
    if self.detail_sheet then return true end
    if a.kind == "detail" and a.book_id then self:loadBookDetail(a.book_id, a.list); return true end
    if (a.kind == "book" or a.kind == "book-actions") and a.book then self:loadBookDetail(a.book.id, a.list); return true end
    return false
end
-- Sets the rating (tapping the current one clears it) and the reading status.
-- Both are written to KOReader's own sidecar for the book.
-- 1.4.55: on the book page (or the Library) the page is drawn again at once,
-- and Home's data is made again a moment later, after the screen shows the
-- change: making it first (every book of the library) kept a tap on the stars
-- waiting long enough that it looked missed, and readers tapped again.
function Browser:afterBookChange()
    if self.mode == "home" then return self:refreshData("a book's status or rating changed") end
    require("logger").info("Aleph: Home data made again: a book's status or rating changed (after the page)")
    Data.invalidateLocal()
    Data.invalidateHabits()
    Data.invalidateUnopened()
    self._dashboard_stale = true
    self:updateItems()
    if self._dashboard_task then UIManager:unschedule(self._dashboard_task) end
    self._dashboard_task = function()
        self._dashboard_task = nil
        if self.closed then return end
        self:remakeDashboard()
    end
    UIManager:scheduleIn(0.3, self._dashboard_task)
end
-- Home's data from the library, when a change left it out of date.
function Browser:remakeDashboard()
    if not self._dashboard_stale then return end
    self._dashboard_stale = nil
    if self._dashboard_task then UIManager:unschedule(self._dashboard_task); self._dashboard_task = nil end
    self.current_context.dashboard = self.local_library:dashboard()
end
function Browser:rateBook(b, rating)
    local new = rating
    if b.rating == rating then new = nil end
    local ok, err = pcall(self.local_library.setRating, self.local_library, b, new)
    if not ok then return self:message(_("Could not save the rating.") .. "\n" .. tostring(err)) end
    self:afterBookChange()
end
function Browser:setBookStatus(b, status)
    local ok, err = pcall(self.local_library.setStatus, self.local_library, b, status)
    if not ok then return self:message(_("Could not save the status.") .. "\n" .. tostring(err)) end
    self:afterBookChange()
end
-- What the book page's sheet shows: the reading status, the "…" menu, or the
-- collections the book can be put in. Drawn by LV.optionsSheet.
function Browser:detailSheetModel()
    local sheet, b, lib = self.detail_sheet, self.detail_book, self.local_library
    -- A Calibre-Web book on the device: its copy here.
    if b and b.cw then b = (self:bookById(b.id) or b).local_book or b end
    if sheet.kind == "status" then
        local rows = {}
        for _i, s in ipairs(STATUS_ROWS) do
            local on = (b.mark or b.readStatus) == s[1]
            rows[#rows + 1] = { label = s[2], icon = s[3], radio = on, bold = on, action = { kind = "set-status", status = s[1] } }
        end
        return { title = _("Reading status"), sub = b.title, rows = rows }
    elseif sheet.kind == "delete" then
        -- The file only, or the file and everything KOReader keeps about it.
        -- Each asks first.
        return { title = _("Delete book"), sub = b.title, rows = {
            { label = _("Delete book, keep its data"), icon = "trash", chevron = true, action = { kind = "menu-delete", with_data = false } },
            { label = _("Delete book and its data"), icon = "trash", chevron = true, action = { kind = "menu-delete", with_data = true } },
        } }
    elseif sheet.kind == "goodreads-pick" then
        return require("aleph_goodreads_send").sheetModel(sheet, b)
    elseif sheet.kind == "finished" or sheet.kind == "rereads" or sheet.kind == "reread" then
        return self:finishedSheetModel(sheet, b)
    elseif sheet.kind == "collections" then
        local member = lib:collectionsOf(b)
        local rows = {}
        for _i, c in ipairs(lib:collectionList()) do
            rows[#rows + 1] = { label = c.title, icon = "folder-open", toggle = member[c.name] and true or false, action = { kind = "toggle-collection", name = c.name } }
        end
        return { title = _("Add to collection"), sub = b.title, rows = rows, page = sheet.page,
            empty = _("No collections yet. Create the first one below."),
            foot = { { label = _("New collection…"), icon = "plus", action = { kind = "collection-new" } } } }
    end
    local rows = {
        { label = _("Book information"), icon = "info", chevron = true, action = { kind = "menu-info" } },
        { label = T(_("Highlights (%1)"), #(b.highlights or {})), icon = "highlighter", chevron = true, action = { kind = "menu-highlights" } },
        { label = _("Add to collection"), icon = "folder-open", chevron = true, action = { kind = "menu-collections" } },
    }
    if b.authors and b.authors[1] then
        rows[#rows + 1] = { label = T(_("More by %1"), b.authors[1]), icon = "feather", chevron = true, action = { kind = "menu-author" } }
    end
    -- Goodreads (aleph_goodreads_send.lua; Aleph's own since 1.2.32).
    rows[#rows + 1] = { label = _("Send to Goodreads"), icon = "arrow-up-right", chevron = true, action = { kind = "menu-goodreads" } }
    -- 1.4.101: hidden from the library and Home (Menu > Hidden books lists
    -- them); only for a book on this device.
    if b.path and not b.cw and lib.setHidden then
        if lib:isHidden(b) then
            rows[#rows + 1] = { label = _("Show in library and Home"), icon = "eye", action = { kind = "menu-hide", hide = false } }
        else
            rows[#rows + 1] = { label = _("Hide from library and Home"), icon = "eye-off", action = { kind = "menu-hide", hide = true } }
        end
    end
    -- Deleting, last: one entry, which opens the two ways to do it.
    rows[#rows + 1] = { label = _("Delete book"), icon = "trash", chevron = true, action = { kind = "menu-delete-choose" } }
    return { title = b.title, rows = rows }
end
-- 1.4.56: the finished day and the reads again of a book, from its page.
local function dayText(day)
    local y, m, d = tostring(day or ""):match("^(%d+)-(%d+)-(%d+)")
    if not y then return tostring(day or "") end
    local ok, out = pcall(function()
        return require("aleph_dates").dayMonthYear(os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 })
    end)
    return ok and out or day
end
function Browser:finishedSheetModel(sheet, b)
    local Log = require("aleph_finished_log")
    local rereads = Log.rereadsOf(b)
    local add = { label = _("Add a reread"), icon = "plus", action = { kind = "reread-add" } }
    if sheet.kind == "finished" then
        local day = type(b.finishedOn) == "string" and b.finishedOn:sub(1, 10) or nil
        local rows = {
            { label = _("Change the finished day"), icon = "calendar", chevron = true, action = { kind = "finished-day" } },
            add,
        }
        if #rereads > 0 then
            rows[#rows + 1] = { label = T(_("Rereads (%1)"), #rereads), icon = "repeat", chevron = true, action = { kind = "rereads-menu" } }
        end
        return { title = day and T(_("Finished: %1"), dayText(day)) or _("Finished"), sub = b.title, rows = rows }
    elseif sheet.kind == "rereads" then
        local rows = {}
        for _i, r in ipairs(rereads) do
            rows[#rows + 1] = { label = dayText(r.day), icon = "repeat", chevron = true, action = { kind = "reread-pick", key = r.key, day = r.day } }
        end
        return { title = _("Rereads"), sub = b.title, rows = rows, page = sheet.page,
            empty = _("No rereads yet."), foot = { add } }
    end
    return { title = T(_("Reread: %1"), dayText(sheet.day)), sub = b.title, rows = {
        { label = _("Change the day"), icon = "calendar", chevron = true, action = { kind = "reread-day" } },
        { label = _("Remove this read"), icon = "trash", chevron = true, action = { kind = "reread-remove" } },
    } }
end
-- The finished day / reads again actions of a book's page; true when handled.
function Browser:finishedRun(a, b)
    local k = a.kind
    local Log = require("aleph_finished_log")
    local pick = require("aleph_goal_page").pickDay
    local function done() if not self.closed then self.detail_sheet = nil; self:afterBookChange() end end
    if k == "finished-menu" then self.detail_sheet = { kind = "finished" }; self:updateItems()
    elseif k == "rereads-menu" then self.detail_sheet = { kind = "rereads", page = 1 }; self:updateItems()
    elseif k == "reread-pick" then self.detail_sheet = { kind = "reread", key = a.key, day = a.day }; self:updateItems()
    elseif k == "finished-day" then
        self.detail_sheet = nil; self:updateItems()
        local day = type(b.finishedOn) == "string" and b.finishedOn:sub(1, 10) or nil
        pick(_("The day you finished it"), day, function(new)
            local ok
            if b.removed and b.key then ok = Log.setFinished(b.key, new)
            else ok = self.local_library:setFinishedDay(b, new) end
            if ok then done() else self:message(_("Could not save the day.")) end
        end)
    elseif k == "reread-add" then
        self.detail_sheet = nil; self:updateItems()
        pick(_("The day you finished it again"), os.date("%Y-%m-%d"), function(new)
            if Log.addReread(b, new) then done() else self:message(_("Could not save the day.")) end
        end)
    elseif k == "reread-day" and self.detail_sheet and self.detail_sheet.kind == "reread" then
        local sheet = self.detail_sheet
        self.detail_sheet = nil; self:updateItems()
        pick(_("The day you finished it again"), sheet.day, function(new)
            if Log.setFinished(sheet.key, new) then done() else self:message(_("Could not save the day.")) end
        end)
    elseif k == "reread-remove" and self.detail_sheet and self.detail_sheet.kind == "reread" then
        local sheet = self.detail_sheet
        require("aleph_confirm").show{
            title = T(_("Reread: %1"), dayText(sheet.day)),
            text = _("Remove this read? The book's other reads still count."),
            ok_label = _("Remove"),
            on_ok = function() if Log.forget(sheet.key) then done() end end,
        }
    else return false end
    return true
end
-- The sheet's own actions; true when `a` was handled here.
function Browser:detailRun(a)
    if self.mode ~= "detail" then return false end
    local k = a.kind
    local b = self.detail_book
    local lib = self.local_library
    local function close() self.detail_sheet = nil end
    -- 1.3.950: Similar books / More by <author>, as tabs on the book's page.
    if k == "shelf-tab" then
        self.detail_shelf = { id = a.book_id, kind = a.value }
        self:updateItems()
        return true
    end
    if b and b.cw then
        local fresh = self:bookById(b.id) or b
        if k == "cweb-open" then
            local here = fresh.local_book or (fresh.path and { path = fresh.path })
            if here then self:openBook(here) end
            return true
        elseif k == "cweb-download" then self:cwebDownload(fresh, "download"); return true
        elseif k == "cweb-update" then
            require("aleph_confirm").show{
                title = _("Update this book?"),
                text = require("aleph_cweb").label(_("The file on this device is replaced with Calibre-Web's. Your reading position, highlights and notes stay, though a highlight can move if the text changed.")),
                ok_label = _("Update"),
                on_ok = function() if not self.closed then self:cwebDownload(self:bookById(b.id) or fresh, "update") end end,
            }
            return true
        elseif k == "cweb-format" then
            local entries = {}
            for _i, f in ipairs(fresh.cw.files or {}) do
                local size = require("aleph_detail").sizeText(f.size)
                entries[#entries + 1] = { f.ext:upper() .. (size and ("  ·  " .. size) or ""), function()
                    self.cweb_ext = self.cweb_ext or {}
                    self.cweb_ext[fresh.id] = f.ext
                    if not self.closed then self:updateItems() end
                end }
            end
            self:choices(_("Format"), entries)
            return true
        end
        -- The rest (status, the "…" menu) is about its copy on the device.
        b = fresh.local_book or b
    end
    if b and self:finishedRun(a, b) then return true end
    if k == "status-menu" then self.detail_sheet = { kind = "status" }; self:updateItems()
    elseif k == "detail-menu" then self.detail_sheet = { kind = "menu" }; self:updateItems()
    elseif k == "close-sheet" then
        if self.detail_sheet then
            close()
            if self.collections_changed then self.collections_changed = nil; self:refreshData() else self:updateItems() end
        end
    elseif k == "noop" then return true
    elseif k == "sheet-page" and self.detail_sheet then
        self.detail_sheet.page = math.max(1, (self.detail_sheet.page or 1) + a.delta); self:updateItems()
    elseif k == "set-status" then close(); self:setBookStatus(b, a.status)
    elseif k == "menu-info" then close(); self:updateItems(); self:showBookInformation(b)
    elseif k == "menu-highlights" then close(); self:updateItems(); self:showHighlights(b)
    elseif k == "menu-collections" then self.detail_sheet = { kind = "collections", page = 1 }; self:updateItems()
    elseif k == "menu-author" then
        close(); self:loadBooks({ author = b.authors[1], sort = "title" }, b.authors[1])
    elseif k == "menu-delete-choose" then self.detail_sheet = { kind = "delete" }; self:updateItems()
    elseif k == "menu-hide" then
        close()
        local lib = self.local_library
        if lib and lib.setHidden and lib:setHidden(b, a.hide) then
            self:afterBookChange()
            require("aleph_toast").show(a.hide and _("Hidden from the library and Home. Menu > Hidden books shows it again.")
                or _("Shown in the library and Home again."))
        else
            self:updateItems()
            self:message(_("Could not change this book."))
        end
    elseif k == "menu-goodreads" then
        close(); self:updateItems()
        local ok, err = pcall(function() require("aleph_goodreads_send").start(self, b) end)
        if not ok then self:message(_("Could not send to Goodreads.") .. "\n" .. tostring(err)) end
    elseif k == "gr-pick" and self.detail_sheet and self.detail_sheet.kind == "goodreads-pick" then
        local sheet = self.detail_sheet
        local data = sheet.choices and sheet.choices[a.index]
        close(); self:updateItems()
        if data then sheet.on_pick(data) end
    elseif k == "gr-search" and self.detail_sheet and self.detail_sheet.kind == "goodreads-pick" then
        local sheet = self.detail_sheet
        close(); self:updateItems()
        sheet.on_search()
    elseif k == "menu-delete" then
        close(); self:updateItems(); self:confirmDelete(b, a.with_data)
    elseif k == "toggle-collection" then
        local member = lib:collectionsOf(b)[a.name]
        local ok, err = pcall(lib.setInCollection, lib, b, a.name, not member)
        if not ok then return self:message(_("Could not change the collection.") .. "\n" .. tostring(err)) or true end
        self.collections_changed = true
        self:updateItems()
    elseif k == "collection-new" then
        self:input(_("New collection"), "", function(name)
            name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
            if name == "" then return end
            local ok, err = pcall(function() lib:createCollection(name); lib:setInCollection(b, name, true) end)
            if not ok then return self:message(_("Could not create the collection.") .. "\n" .. tostring(err)) end
            self.collections_changed = true
            self.detail_sheet = { kind = "collections", page = 1 }
            self:updateItems()
        end)
    else return false end
    return true
end
-- KOReader's own Book information. It opens the document, so say so first.
function Browser:showBookInformation(b)
    local InfoMessage = require("ui/widget/infomessage")
    local msg = InfoMessage:new{ text = _("Opening book information…") }
    UIManager:show(msg)
    UIManager:scheduleIn(0.15, function()
        local ok, err = pcall(function()
            require("apps/filemanager/filemanagerbookinfo"):new{ ui = self.plugin.ui }:show(b.path, b.props)
        end)
        UIManager:close(msg)
        if not ok then self:message(_("Could not open book information.") .. "\n" .. tostring(err)) end
    end)
end
-- The book's highlights and notes, page by page (aleph_text_pages.lua);
-- KOReader's text viewer if that page cannot be built.
function Browser:showHighlights(b)
    local ok, err = pcall(function() require("aleph_text_pages").highlights(b) end)
    if ok then return end
    require("logger").warn("Aleph: highlights page failed:", err)
    local lines = {}; for _i, h in ipairs(b.highlights or {}) do lines[#lines + 1] = h.text .. (h.note and "\n" .. h.note or "") end
    UIManager:show(require("ui/widget/textviewer"):new{ title = T(_("Highlights · %1"), b.title), text = #lines > 0 and table.concat(lines, "\n\n") or _("No local highlights.") })
end
-- About this book: the whole description, page by page.
function Browser:showAboutBook(b)
    local ok, err = pcall(function() require("aleph_text_pages").about(b) end)
    if not ok then require("logger").warn("Aleph: about page failed:", err) end
end
-- Genres & tags: every genre of the book; a tap lists that genre's books.
function Browser:showGenresSheet(b)
    local ok, err = pcall(function()
        require("aleph_text_pages").tags(b, function(g)
            if not self.closed then self:loadBooks({ genre = g, sort = "title" }, g, nil, b.cw and "cweb" or nil) end
        end)
    end)
    if not ok then require("logger").warn("Aleph: genres sheet failed:", err); self:loadSection("genres") end
end
-- Highlight of the day: the whole passage in a drawer, the book a tap away.
-- 1.5.13: Open in book (at the passage) and Next quote (Home keeps the new
-- one for the rest of the day).
function Browser:showHighlightOfTheDay(hl)
    local ok, err = pcall(function()
        local pool = Local.highlightPool(self.local_library:dashboardLists().highlights, self.settings.hotd_colours)
        require("aleph_highlight_sheet").open(hl, {
            on_details = function(id) if not self.closed then self:loadBookDetail(id) end end,
            on_open = function(h) self:openAtHighlight(h) end,
            can_next = #pool > 1,
            on_next = function() return self:nextHighlightOfTheDay() end,
            on_close = function(changed) if changed and not self.closed then self:refreshData() end end,
        })
    end)
    if not ok then require("logger").warn("Aleph: highlight drawer failed:", err); self:loadBookDetail(hl.bookId) end
end
function Browser:nextHighlightOfTheDay()
    local today = os.date("%Y-%m-%d")
    local n = Local.hotdSkip(self.settings, today) + 1
    self:persistSetting("hotd_skip", { day = today, n = n })
    return Local.highlightOfTheDay(self.local_library:dashboardLists().highlights, self.settings.hotd_colours,
        tonumber(os.date("%j")), n)
end
function Browser:openAtHighlight(h)
    local path = h and h.bookId
    if type(path) ~= "string" or not require("libs/libkoreader-lfs").attributes(path, "mode") then
        return self:message(_("This book is no longer on this device. Refresh the library."))
    end
    self:onClose()
    require("aleph_goto").open(path, h)
end
function Browser:openKindleBook(b)
    local KL = require("aleph_kindle_library")
    local ok, why = KL.open(self, b)
    if not ok then self:message(KL.whyText(why)) end
end
function Browser:openBook(b)
    if b.kindle then return self:openKindleBook(b) end
    if b.webdav then return require("aleph_webdav_library").open(self, b) end
    -- 1.3.50: a book the other e-reader is reading, not on this one: its
    -- Calibre-Web page (to download it), else a word.
    if b.remote_only then
        if type(b.id) == "string" and b.id:sub(1, 3) == "cw:" and self:bookById(b.id) then return self:loadBookDetail(b.id) end
        return self:message(T(_("%1 is being read on %2. It is not on this e-reader."), b.title or "?", b.elsewhere or _("Another device")))
    end
    if b.cw then
        if b.local_book then b = b.local_book
        elseif b.path then b = { path = b.path }
        else return self:loadBookDetail(b.id) end
    end
    if not b.path or not require("libs/libkoreader-lfs").attributes(b.path, "mode") then
        return self:message(_("This book is no longer on this device. Refresh the library."))
    end
    self:onClose()
    if self.plugin.ui.document and self.plugin.ui.document.file == b.path then return end
    require("apps/reader/readerui"):showReader(b.path)
end
function Browser:message(text)
    UIManager:show(require("ui/widget/infomessage"):new{ text = text })
end
function Browser:choices(title, entries, current)
    -- 1.3.965: a short list in the board's style; a long one (genres) in KOReader's menu.
    if #entries <= 8 then
        -- (1.3.969: only when it fits the screen; else the menu below, which scrolls)
        local ok, shown = pcall(function() return require("aleph_choice").show{ title = title, entries = entries, current = current } end)
        if ok and shown then return end
    end
    local Menu = require("ui/widget/menu")
    local menu
    local items = {}
    for _i, e in ipairs(entries) do
        local entry = e
        items[#items + 1] = { text = entry[1], callback = function() UIManager:close(menu); entry[2]() end }
    end
    menu = Menu:new{ title = title, item_table = items, width = Device.screen:getWidth(), is_popout = false, is_borderless = true }
    UIManager:show(menu)
end
-- A text prompt in the Aleph style (aleph_input.lua).
function Browser:input(title, value, callback, ok_label, hint, input_type)
    local ok, err = pcall(function()
        require("aleph_input").prompt{ title = title, text = value, ok_label = ok_label or _("Save"), hint = hint, input_type = input_type, on_ok = callback }
    end)
    if ok then return end
    -- The styled prompt could not be built: KOReader's own.
    require("logger").warn("Aleph: prompt failed:", err)
    local dialog
    dialog = require("ui/widget/inputdialog"):new{ title = title, input = tostring(value or ""), input_type = input_type, buttons = { {
        { text = _("Cancel"), callback = function() UIManager:close(dialog) end },
        { text = _("Save"), is_enter_default = true, callback = function() local v = dialog:getInputText(); UIManager:close(dialog); callback(v) end },
    } } }
    UIManager:show(dialog); dialog:onShowKeyboard()
end
-- 1.3.88: out of a search's results. back: to where the search was started (the
-- Home page, or the library as it was left); not back (Clear search): always the
-- whole library of the same source.
function Browser:leaveSearch(back)
    local from = self.search_from
    self.search_from = nil
    if back and from and from.mode ~= "library" then
        self.mode = "home"; self.index_kind = nil; self.return_to_index = nil; self.library_scoped = false
        self:updateItems()
    else
        self:loadBooks({}, nil, nil, (from and from.source) or self.library_source)
    end
end
function Browser:promptSearch()
    -- In Calibre-Web's list, a search of Calibre-Web's books.
    local source = self.mode == "library" and self.library_source or nil
    if not (self.mode == "library" and self.params and self.params.search) then
        self.search_from = { mode = self.mode, source = self.mode == "library" and self.library_source or nil }
    end
    self:input(_("Search title, author or series"), self.params.search, function(q)
        self:loadBooks({ search = q }, _("Search"), nil, source)
    end, _("Search"), _("Title, author or series"))
end
-- Lists the genres (Calibre tags) found in the library; `apply` gets the
-- chosen genre, or nil for all genres.
function Browser:pickGenre(apply)
    local entries = { { _("All genres"), function() apply(nil) end } }
    for _i, group in ipairs(self.local_library:genres()) do
        local g = group
        entries[#entries + 1] = { g.name .. " (" .. g.count .. ")", function() apply(g.name) end }
    end
    if #entries == 1 then
        return self:message(_("No genres found. Genres come from each book's tags (EPUB subjects, or a Calibre metadata.opf next to the book). Use Refresh local library to read them."))
    end
    self:choices(_("Genre"), entries)
end
function Browser:loadSection(kind)
    if kind == "genres" then
        return self:pickGenre(function(genre)
            if genre then self:loadBooks({ genre = genre }, genre) else self:loadBooks({}) end
        end)
    end
    if kind ~= "authors" and kind ~= "series" then return self:loadBooks({}) end
    self:loadIndex(kind)
end
-- The Authors and Series lists: BookOrbit's index pages, drawn from the local
-- books, with the A-Z thumb index, Sort and Show controls and a List / Grid switch.
-- page: the page to open at (Back from an author or a series: where it was;
-- the list's page count clamps it).
function Browser:loadIndex(kind, page)
    self.select = nil
    self.mode = "library"; self.index_kind = kind; self.params = {}; self.page = tonumber(page) or 1
    self.library_title = kind == "authors" and _("Authors") or _("Series")
    self.library_scoped = true; self.library_sheet = nil; self.return_to_index = nil
    self:dropCoverWork()
    self:updateItems()
end
local INDEX_SHOWS = { authors = { _("Everyone"), _("Reading now"), _("Read") }, series = { _("All series"), _("In progress"), _("Finished") } }
local INDEX_FILTERS = { false, "reading", "finished" }
function Browser:indexPrefs(kind)
    local p = (self.settings.index_prefs or {})[kind] or {}
    return p.sort or "name", p.filter
end
function Browser:indexSave(kind, sort, filter)
    local all = {}
    for k, v in pairs(self.settings.index_prefs or {}) do all[k] = v end
    all[kind] = { sort = sort or "name", filter = filter or nil }
    self:persistSetting("index_prefs", all)
end
function Browser:indexSheetModel(sheet)
    local s = sheet.staged
    local by_books = s.sort == "books"
    -- Authors sort by first name or by last name; series by name.
    local sorts
    if self.index_kind == "authors" then
        local by_last = s.sort == "last" or s.sort == "last_desc"
        sorts = { labels = { _("First name"), _("Last name"), _("Most books") }, selected = by_books and 3 or by_last and 2 or 1 }
    else
        sorts = { labels = { _("Name"), _("Most books") }, selected = by_books and 2 or 1 }
    end
    return {
        title = _("Sort and filter"),
        sorts = sorts,
        order = not by_books and { labels = { "A–Z", "Z–A" }, selected = (s.sort == "name_desc" or s.sort == "last_desc") and 2 or 1 } or nil,
        shows = { labels = INDEX_SHOWS[self.index_kind], selected = s.filter == "reading" and 2 or s.filter == "finished" and 3 or 1 },
        rows = {}, note = _("Saved for this list"),
    }
end
function Browser:buildIndexPage(m)
    local kind = self.index_kind
    local sort, filter = self:indexPrefs(kind)
    local all = self.local_library:groupEntries(kind, sort)
    local entries_all = all
    if filter then
        entries_all = {}
        for _i, e in ipairs(all) do
            if filter == "reading" then
                if e.readingCount > 0 then entries_all[#entries_all + 1] = e end
            elseif e.count > 0 and e.finishedCount >= e.count then entries_all[#entries_all + 1] = e end
        end
    end
    local view = self.settings.index_view == "grid" and "grid" or "list"
    local alpha = sort ~= "books"
    local by_last = sort == "last" or sort == "last_desc"
    local groupOf = function(e) return by_last and e.last_letter or e.letter end
    local present = alpha and ListData.bucketsOf(entries_all, groupOf) or nil
    local per = LV.groupsGeometry(m.w, m.h, { rail = alpha, view = view, kind = kind }).per
    self.library_per, self.library_present = per, present
    self.page_count = math.max(1, math.ceil(#entries_all / per)); self.page = math.max(1, math.min(self.page, self.page_count))
    local first = (self.page - 1) * per
    local entries = {}
    for i = first + 1, math.min(#entries_all, first + per) do entries[#entries + 1] = entries_all[i] end
    -- Author portraits (Settings > Author portraits): the ones already
    -- downloaded are shown; the rest of this page are looked up in the background.
    if kind == "authors" then
        local wanted = self.settings.author_portraits == true
        local ok_p, Portraits = pcall(require, "aleph_portraits")
        local missing = {}
        for _i, e in ipairs(entries) do
            e.portrait = (wanted and ok_p) and Portraits.pathFor(e.title) or nil
            if wanted and ok_p and not e.portrait then missing[#missing + 1] = e.title end
        end
        if wanted and ok_p then
            Portraits.setListener(function()
                if not self.closed and self.mode == "library" and self.index_kind == "authors" and not self.library_sheet then self:updateItems() end
            end)
            Portraits.request(missing)
        end
    end
    -- Only the covers on this page are wanted.
    for _i, queued in ipairs(self.cover_prefetch) do
        if self.cover_pending[queued.id] == "prefetch" then self.cover_pending[queued.id] = nil end
    end
    self.cover_prefetch = {}
    local letters = alpha and ListData.lettersOf(entries, groupOf) or {}
    local count = kind == "authors" and ListData.plural(#entries_all, _("%1 author"), _("%1 authors")) or ListData.plural(#entries_all, _("%1 series"), _("%1 series"))
    local order = sort == "books" and _("most books first") or (sort == "name_desc" or sort == "last_desc") and "Z–A" or "A–Z"
    if by_last then order = T(_("by last name, %1"), order) end
    local sort_label = sort == "books" and _("Most books") or sort == "name_desc" and _("Name Z–A") or sort == "last" and _("Last name A–Z")
        or sort == "last_desc" and _("Last name Z–A") or (kind == "authors" and _("First name A–Z") or _("Name A–Z"))
    local show_label = INDEX_SHOWS[kind][filter == "reading" and 2 or filter == "finished" and 3 or 1]
    local empty
    if #entries_all == 0 then
        if filter then
            empty = { icon = kind == "authors" and "feather" or "layers-2", title = _("Nothing matches this filter"), body = _("Show everyone to see more."),
                action = { label = _("Clear filter"), action = { kind = "clear-filters" } } }
        elseif self.scanning and #self.local_library.books == 0 then
            empty = { icon = "book", title = _("Scanning your library…"), body = _("Books appear here as they are found.") }
        else
            empty = kind == "authors" and { icon = "feather", title = _("No authors yet"), body = _("Authors appear here as books with author metadata are added.") }
                or { icon = "layers-2", title = _("No series yet"), body = _("Series appear here as books that belong to one are added.") }
        end
    end
    local sheet = self.library_sheet
    local ctx = {
        screen_w = m.w, screen_h = m.h, marks = false,
        run = function(a, _i, hold) if hold then self:boardHoldBook(a) else self:boardRun(a) end end,
        env = { thumb = function(book) self:prepareCover(book); return book.cover_path end },
        header = { title = self.library_title, sub = count .. " · " .. order,
            clock = datetime.secondsToHour(os.time(), G_reader_settings:isTrue("twelve_hour_clock")) },
        toolbar = { view = view, buttons = {
            { icon = "arrow-up-down", label = sort_label, action = { kind = "sort-sheet" }, key = "tb-sort" },
            { icon = "list-filter", label = show_label, on = filter ~= nil, action = { kind = "sort-sheet" }, key = "tb-show" },
        } },
        body = function(f)
            return LV.groupsBody({ kind = kind, view = view, entries = entries, rail = alpha, letters = letters, present = present or {},
                groupOf = groupOf, gutter = alpha and 34 or 0, screen_w = m.w, screen_h = m.h,
                action = function(e) return { kind = "open-group", entry = e } end, empty = empty }, f)
        end,
        pager = { page = self.page, pages = self.page_count, range = alpha and ListData.letterRange(letters) or nil,
            jump = self.page_count > 1 or (alpha and #entries_all > 0) or false },
    }
    if sheet then
        if sheet.kind == "jump" then
            ctx.sheet = LV.jumpSheet({ present = present, current = letters, page = self.page, pages = self.page_count })
        else ctx.sheet = LV.sortSheet(self:indexSheetModel(sheet)) end
    end
    return LV.build(ctx)
end
-- The Authors / Series list's own controls; the rest (Jump, pages) are the
-- library page's. True when `a` was handled here.
function Browser:indexRun(a)
    local kind = self.index_kind
    if not kind or self.mode ~= "library" then return false end
    local k = a.kind
    local sheet = self.library_sheet
    local sort, filter = self:indexPrefs(kind)
    if k == "sort-sheet" then
        self.library_sheet = { kind = "sort", staged = { sort = sort, filter = filter } }; self:updateItems()
    elseif k == "close-sheet" or k == "sheet-done" then
        if sheet and sheet.kind == "sort" then
            self:indexSave(kind, sheet.staged.sort, sheet.staged.filter); self.page = 1
        end
        self.library_sheet = nil; self:updateItems()
    elseif k == "sheet-sort" and sheet and sheet.staged then
        if kind == "authors" then
            sheet.staged.sort = a.index == 3 and "books" or a.index == 2 and "last" or "name"
        else sheet.staged.sort = a.index == 2 and "books" or "name" end
        self:updateItems()
    elseif k == "sheet-order" and sheet and sheet.staged then
        local last = sheet.staged.sort == "last" or sheet.staged.sort == "last_desc"
        sheet.staged.sort = a.index == 2 and (last and "last_desc" or "name_desc") or (last and "last" or "name"); self:updateItems()
    elseif k == "sheet-show" and sheet and sheet.staged then
        sheet.staged.filter = INDEX_FILTERS[a.index] or nil; self:updateItems()
    elseif k == "sheet-reset" and sheet and sheet.staged then
        sheet.staged = { sort = "name" }; self:updateItems()
    elseif k == "clear-filters" then
        self:indexSave(kind, sort, nil); self.page = 1; self:updateItems()
    elseif k == "view" then
        self:persistSetting("index_view", a.view or (self.settings.index_view == "grid" and "list" or "grid")); self.page = 1; self:updateItems()
    elseif k == "open-group" then
        local name = a.entry.title
        self:loadBooks({ [kind == "authors" and "author" or "series"] = name, sort = kind == "series" and "series" or "title" }, name, true)
    else return false end
    return true
end
function Browser:showMenu()
    local ok, err = pcall(function()
        require("aleph_menu_sheet").open(self, function(page, a) self:menuRun(page, a) end)
    end)
    if not ok then
        require("logger").warn("Aleph: menu failed:", err)
        self:message(_("The menu could not open.") .. "\n" .. tostring(err))
    end
end
-- What the menu sheet's controls do. The sheet closes first, so what they open
-- is drawn over the board and not over the sheet.
function Browser:menuRun(page, a)
    local k = a.kind
    if k == "link" then
        page:close()
        local link = a.link
        if link == "library" then
            -- 1.5.14: Menu > Library is the books (Menu > Comics the comics).
            if self.settings.library_kind == "comics" then self:persistSetting("library_kind", "books") end
            self:loadBooks({})
        elseif link == "read" then self:loadReadBooks()
        elseif link == "collections" then self:loadBooks({}); self:libraryOpenSheet("sort", "collection")
        elseif link == "history" then self:loadHistory()
        elseif link == "hidden" then self:loadHiddenBooks()
        elseif link == "comics" then self:loadComics()
        elseif link == "authors" or link == "series" or link == "genres" then self:loadSection(link)
        elseif link == "cweb" then self:loadBooks({}, nil, nil, "cweb") end
    elseif k == "customize" then
        page:close(); self.mode = "home"; self:updateItems(); self:boardEnterEdit()
    elseif k == "home" then
        page:close(); self.mode = "home"; self:updateItems()
    elseif k == "exit" then
        page:close(); self:onClose()
    elseif k == "settings" then
        page:close(); self:showSettings()
    elseif k == "about" then
        page:close(); self:showAbout()
    elseif k == "owner" then
        page:close(); require("aleph_owner").open(self)
    elseif k == "search" then
        page:close(); self:promptSearch()
    end
end
-- 1.4.101: the books hidden from the library and Home; each one's page
-- (menu) shows it again.
function Browser:loadHiddenBooks()
    local lib = self.local_library
    if not (lib and lib.hiddenCount and lib:hiddenCount() > 0) then return self:message(_("No hidden books.")) end
    self:loadBooks({ hidden = "only", sort = "title" }, _("Hidden books"), nil, "local")
end
-- 1.5.13: the comics, apart from the Library list (Settings > Library).
-- 1.5.14: the Library with its switch on Comics.
function Browser:loadComics()
    local lib = self.local_library
    if not (lib and lib.comicCount and lib:comicCount() > 0) then return self:message(_("No comics on this device.")) end
    self:persistSetting("library_kind", "comics")
    self:loadBooks({}, nil, nil, "local")
end
-- The books that were opened, most recent first.
function Browser:loadHistory()
    local ids = {}
    local any = false
    for _i, b in ipairs(self.local_library.books) do
        if (b.last_open or 0) > 0 then ids[b.id] = true; any = true end
    end
    if not any then return self:message(_("No books opened yet.")) end
    self:loadBooks({ ids = ids, sort = "last_read" }, _("History"))
end
function Browser:showSettings(view)
    local ok, err = pcall(function() require("aleph_settings_page").open(self, view) end)
    if not ok then
        require("logger").warn("Aleph: settings failed:", err)
        self:message(_("Settings could not open.") .. "\n" .. tostring(err))
    end
end
function Browser:showAbout()
    local dialog
    dialog = require("ui/widget/buttondialog"):new{ title = "Aleph " .. require("aleph_prefs").VERSION, text =
        "Powered by BookOrbit\nCopyright (C) 2025-2026 neon.\nAdditional copyright is held by the respective BookOrbit contributors.\nOriginal project: https://github.com/bookorbit/bookorbit\n\n" ..
        "This is a modified version of BookOrbit and is not an official BookOrbit release. Modified 2026-12-16.\n\n" ..
        "Licensed under the GNU Affero General Public License, version 3 only, with additional terms. This software is provided without warranty. You may redistribute and modify it under those terms.\n\n" ..
        "Complete source is included in aleph.koplugin. See LICENSE, ADDITIONAL_TERMS.md and MODIFICATIONS.md. Books and statistics come from KOReader; Syncthing operates independently.",
        buttons = { { { text = _("Powered by BookOrbit ↗"), callback = function()
            if Device.openLink then Device:openLink("https://github.com/bookorbit/bookorbit")
            else self:message("https://github.com/bookorbit/bookorbit") end
        end } }, { { text = _("Close"), callback = function() UIManager:close(dialog) end } } } }
    UIManager:show(dialog)
end
function Browser:refreshData(why)
    -- 1.3.70: said in crash.log, to tell what made Home rebuild (a sync
    -- rebuilt it two to five times).
    if why then require("logger").info("Aleph: Home data made again:", why) end
    Data.invalidateLocal()
    Data.invalidateHabits()
    Data.invalidateUnopened()
    self._dashboard_stale = nil
    if self._dashboard_task then UIManager:unschedule(self._dashboard_task); self._dashboard_task = nil end
    self.current_context.dashboard = self.local_library:dashboard()
    self:updateItems()
end
-- 1.3.951: Shelf from your library: what it shows is chosen as it is added.
function Browser:boardPickShelfSource(entry)
    local lib = self.local_library
    local function add(source, value, title)
        self:boardEditRun({ kind = "sheet-add", entry = entry,
            props = { source = source, params = { [source] = value }, title = title } })
    end
    local function pick(source, heading, list)
        if #list == 0 then self:message(_("Nothing here yet.")); return end
        local entries = {}
        for _i, x in ipairs(list) do
            local value, title = x.name, x.title or x.name
            entries[#entries + 1] = { x.count and (title .. " (" .. x.count .. ")") or title, function() add(source, value, title) end }
        end
        self:choices(heading, entries)
    end
    self:choices(_("Shelf from your library"), {
        { _("Collection"), function() pick("collection", _("Collection"), lib:collections()) end },
        { _("Genre"), function() pick("genre", _("Genre"), lib:genres()) end },
        { _("Series"), function() pick("series", _("Series"), lib:groups("series")) end },
        { _("Author"), function() pick("author", _("Author"), lib:groups("authors")) end },
    })
end
function Browser:startScan()
    if self.scanning or self.closed then return end
    self.scanning = true
    local co = self.local_library:scanCoroutine()
    local shown = self.local_library.partial_saves
    self.scan_task = function()
        if self.closed or not self.scanning then return end
        local ok, value = coroutine.resume(co)
        if not ok then
            self.scanning = false; self:message(_("Library scan stopped; the previous index was kept.") .. "\n" .. tostring(value)); return
        end
        if coroutine.status(co) == "dead" then
            self.scanning = false
            -- An unchanged library keeps the board as it is: no rebuild, no redraw.
            if self.local_library.last_scan_changed ~= false or #self.local_library.errors > 0 then self:refreshData("library scan changed something") end
            if #self.local_library.errors > 0 then self:message(T(_("Indexed %1 books. %2 files could not be read."),
                #self.local_library.books, #self.local_library.errors) .. "\n" .. self.local_library.errors[1]) end
            if #self.local_library.books == 0 and #self.settings.library_roots == 0 then self:showSettings("library") end
            self:syncCalibreCollections(true)
        else
            -- 1.3.955: books found so far, shown while the scan goes on.
            if self.local_library.partial_saves ~= shown then
                shown = self.local_library.partial_saves
                self:refreshData("library scan so far")
            end
            UIManager:scheduleIn(0.01, self.scan_task)
        end
    end
    UIManager:nextTick(self.scan_task)
end
-- The scan when Home opens: only when one is due (aleph_local.lua, scanDue).
-- The book just closed has been read again by itself, so most times Home is
-- already right and the whole library is not gone through.
function Browser:startScanIfDue()
    local ok, due = pcall(self.local_library.scanDue, self.local_library)
    if not ok or due then self:startScan() else self:syncCalibreCollections() end
end
-- Aleph modification, 2026-11-17: the books into the collections Calibre's
-- #collections column names (aleph_calibre_collections.lua), in the
-- background; Home or the library drawn again when something changed.
function Browser:syncCalibreCollections(force)
    if self.settings.calibre_collections == false then return end
    local lib = self.local_library
    if not (lib and type(lib.books) == "table" and #lib.books > 0) then return end
    try(function()
        require("aleph_calibre_collections").sync(lib.books, function(n)
            if n > 0 and not self.closed and (self.mode == "home" or self.mode == "library") then self:updateItems() end
        end, force)
    end)
end
function Browser:cancelScan()
    -- 1.3.955: what a stopped scan has read is not read again.
    local lib = self.local_library
    if self.scanning and lib and lib.keepScan then
        pcall(lib.keepScan)
        lib.keepScan = nil
    end
    self.scanning = false
    if self.scan_task then UIManager:unschedule(self.scan_task) end
end
function Browser:boardRefreshIfMissing() self:updateItems() end
function Browser:boardRefreshTile() self:updateItems() end
function Browser:boardFlip(delta)
    if self.mode == "detail" then return self:detailGo(delta) end
    -- A sort or filter sheet covers the page; turning pages behind it would
    -- change what is being filtered.
    if self.mode == "library" and self.library_sheet and self.library_sheet.kind == "sort" then return end
    if self.mode == "library" and self.select and self.select.sheet then return end
    if self.mode == "home" then
        -- Over the pages shown (a page with no widgets is skipped).
        local step = delta > 0 and 1 or -1
        local at = self:boardPage()
        for _i = 1, math.abs(delta) do
            local nxt = self:boardNextPage(at, step)
            if not nxt then break end
            at = nxt
        end
        self.current_context.board_page = at
    else self.page = math.max(1, math.min(self.page_count or 1, self.page + delta)) end
    self:updateItems()
end
function Browser:onNext() self:boardFlip(1); return true end
function Browser:onPrev() self:boardFlip(-1); return true end
-- Swipe left or right turns the page; a swipe down from the top edge opens
-- KOReader's top menu, as its own menu gesture does elsewhere.
function Browser:onSwipe(_i, ges)
    local dir = ges and ges.direction
    -- A diagonal swipe clears ghosting: the whole screen is redrawn with a full
    -- e-ink refresh, as in KOReader's own screens.
    if dir == "northeast" or dir == "northwest" or dir == "southeast" or dir == "southwest" then
        UIManager:setDirty("all", "full")
        return true
    end
    if self.detail_sheet or self.library_sheet then return true end
    -- Swipe up or down along the left edge for brightness, along the right edge
    -- for warmth, on every page of the board (as the LiveLight plugin does).
    if (dir == "north" or dir == "south") and ges.pos and not self.board_edit and self:adjustLight(ges) then return true end
    if dir == "west" then return self:onNext() elseif dir == "east" then return self:onPrev()
    elseif dir == "south" and ges.pos and ges.pos.y < self.dimen.h / 8 and not self.board_edit then
        return self:showKOReaderMenu()
    end
end
-- A vertical swipe that starts in the left fifth of the screen changes the
-- frontlight, one in the right fifth the warmth, by as much as the swipe is
-- long (a swipe over the whole height covers a bit more than the whole range).
function Browser:adjustLight(ges)
    local width = self.dimen.w
    local zone = ges.pos.x < width * 0.2 and "brightness" or ges.pos.x > width * 0.8 and "warmth" or nil
    if not zone then return false end
    local Device = require("device")
    local powerd = Device:getPowerDevice()
    local fraction = (ges.distance or math.abs((ges.end_pos and ges.end_pos.y or ges.pos.y) - ges.pos.y)) / self.dimen.h
    local sign = ges.direction == "north" and 1 or -1
    local label, icon, value
    if zone == "brightness" then
        if not Device:hasFrontlight() then return false end
        local low, high = powerd.fl_min, powerd.fl_max
        local step = math.max(1, math.floor(fraction * (high - low) * 1.2 + 0.5))
        value = math.max(low, math.min(high, powerd:frontlightIntensity() + sign * step))
        powerd:setIntensity(value)
        label, icon = _("Brightness"), "sun"
    else
        if not Device:hasNaturalLight() then return false end
        local low, high = powerd.fl_warmth_min, powerd.fl_warmth_max
        local step = math.max(1, math.floor(fraction * (high - low) * 1.2 + 0.5))
        value = math.max(low, math.min(high, powerd:toNativeWarmth(powerd:frontlightWarmth()) + sign * step))
        powerd:setWarmth(powerd:fromNativeWarmth(value))
        label, icon = _("Warmth"), "thermometer-sun"
    end
    try(function() require("aleph_toast").show(label .. " " .. value, { icon = icon }) end)
    return true
end
function Browser:showKOReaderMenu()
    local ui = self.plugin and self.plugin.ui
    if not ui then
        local fm = require("apps/filemanager/filemanager").instance
        ui = fm
    end
    local menu = ui and ui.menu
    if menu and menu.onShowMenu then
        menu:onShowMenu()
        return true
    end
    return false
end
function Browser:onSetDimensions() self:updateItems() end
-- Plugging in or unplugging a cable: redraw the battery after the device has
-- settled (the next minute's clock redraw catches it otherwise).
function Browser:chargingChanged()
    if self.closed or not self.status_refresh then return end
    UIManager:unschedule(self.status_refresh)
    UIManager:scheduleIn(1, self.status_refresh)
end
function Browser:onCharging() self:chargingChanged() end
function Browser:onNotCharging() self:chargingChanged() end
function Browser:onCharged() self:chargingChanged() end
-- The board's page for one book, opened from the reader (for example from
-- TopBar's cover). Back closes the board and returns to the book. False
-- when the book is not in the board's library.
function Browser:openBookPage(path)
    for _i, b in ipairs(self.local_library.books) do
        if b.path == path then
            self.close_on_back = true
            self:loadBookDetail(b.id)
            return true
        end
    end
    return false
end
function Browser:onBack()
    -- Picking a book (Olympus): Back from the list gives it up.
    if self.pick and self.mode == "library" and not self.library_sheet and not self.select then return self:onClose() end
    if self.mode == "detail" and self.close_on_back and not self.detail_sheet then return self:onClose() end
    -- 1.4.69: Back while placing a widget stops placing it.
    if self.board_edit and self.board_edit.placing then self.board_edit.placing = nil; self:updateItems(nil, true)
    -- 1.4.79: Back closes the move bar (the moves are kept).
    elseif self.board_edit and self.board_edit.moving then self.board_edit.moving = nil; self:updateItems(nil, true)
    elseif self.board_edit then self:boardExitEdit()
    elseif self.mode == "detail" and self.detail_sheet then self:detailRun({ kind = "close-sheet" })
    elseif self.mode == "library" and self.select then
        -- Back closes the selection menu, then ends the selection.
        if self.select.sheet then self.select.sheet = nil else self.select = nil end
        self:updateItems()
    elseif self.mode == "library" and self.library_sheet then
        if self.library_sheet.pick then self.library_sheet.pick = nil; self:updateItems()
        else self.library_sheet = nil; self:updateItems() end
    elseif self.mode == "detail" then self.mode = self.detail_from or "library"; self:updateItems()
    elseif self.mode == "library" and self.return_to_index and not self.index_kind then
        local kind, page = self.return_to_index, self.return_index_page
        self.return_to_index, self.return_index_page = nil, nil
        self:loadIndex(kind, page)
    elseif self.mode == "library" and self.return_to_comics and not self.index_kind then
        self:loadBooks({}, nil, nil, "local", self.return_to_comics)
    elseif self.mode == "library" and self.params and self.params.search then
        -- 1.3.85/88: Back from a search goes to where the search was started:
        -- the whole library (same source, Calibre-Web's or the device's) as it was
        -- left, or the Home page.
        self:leaveSearch(true)
    elseif self.mode ~= "home" then self.mode = "home"; self.index_kind = nil; self.return_to_index = nil; self:updateItems()
    else self:onClose() end
    return true
end
function Browser:onClose()
    if self.closed then return true end
    -- Closed without a book chosen (Back): the caller is told (Olympus puts
    -- its own screens back).
    local gave_up = self.pick
    self.pick = nil
    if gave_up and gave_up.on_cancel then UIManager:nextTick(function() try(gave_up.on_cancel) end) end
    if self.board_edit then self:boardExitEdit() end
    self:cancelScan(); self.closed = true
    if self._rebuild_task then UIManager:unschedule(self._rebuild_task); self._rebuild_task = nil end
    if self.light_sheet then self.light_sheet:close() end
    if self.cover_task then UIManager:unschedule(self.cover_task) end
    if self.clock_task then UIManager:unschedule(self.clock_task) end
    -- The wallpaper's scaled picture (aleph_wallpaper.lua) is let go.
    try(function() require("aleph_wallpaper").release() end)
    -- 1.4.83: and the Picture widgets' pictures (only if one was drawn).
    try(function() local P = package.loaded["aleph_picture_widget"]; if P then P.release() end end)
    if self.status_refresh then UIManager:unschedule(self.status_refresh) end
    if self.cover_listener then CoverJob.unlisten(self.cover_listener) end
    UIManager:close(self)
    -- The covers Home drew stay decoded for the next time it opens (after a
    -- book, most times): the few drawn last, within a smaller budget.
    UI.trimCoverCache(16, 6 * 1024 * 1024)
    -- The file browser under the board was not rebuilt when the screen
    -- turned (main.lua): it is now, before it shows.
    try(function()
        local fm = require("apps/filemanager/filemanager").instance
        if not (fm and fm._aleph_rotate_pending) then return end
        fm._aleph_rotate_pending = nil
        -- Not while the file browser itself is closing (Exit, Restart).
        local shown = false
        for _i, window in ipairs(UIManager._window_stack or {}) do if window.widget == fm then shown = true end end
        if shown then fm:reinit() end
    end)
    require("aleph_picture").collectSoon()
    return true
end
-- ------------------------------------------------------ Home's actions
-- What a tap on Home does, by the action's kind: one function each,
-- (self, a) with a the action a widget or a button carries. boardRun finds
-- the kind's function here once the book page, the lists, a selection and
-- the library have had their say.
local BOARD_ACTIONS = {}

BOARD_ACTIONS["noop"] = function() end
BOARD_ACTIONS["series-sort"] = function(self) self:showSeriesSorts() end
-- 1.5.14: a series of comics from the Comics list: its series page; Back
-- returns to the list, at the page it was on.
BOARD_ACTIONS["comics-series"] = function(self, a)
    local page = self.page
    self:loadBooks({ series = a.series, sort = "series" }, a.series, nil, "local")
    self.return_to_comics = page
end
BOARD_ACTIONS["back"] = function(self) self:onBack() end
BOARD_ACTIONS["menu"] = function(self) self:showMenu() end
BOARD_ACTIONS["page"] = function(self, a) self:boardFlip(a.delta) end
BOARD_ACTIONS["search"] = function(self) self:promptSearch() end
BOARD_ACTIONS["book"] = function(self, a) self:openBook(a.book) end
BOARD_ACTIONS["open"] = BOARD_ACTIONS["book"]
BOARD_ACTIONS["detail"] = function(self, a) self:loadBookDetail(a.book_id, a.list) end
BOARD_ACTIONS["detail-go"] = function(self, a) self:detailGo(a.delta) end
BOARD_ACTIONS["rate"] = function(self, a) self:rateBook(a.book, a.rating) end
BOARD_ACTIONS["book-actions"] = function(self, a) self:loadBookDetail(a.book.id) end
BOARD_ACTIONS["books"] = function(self, a) self:loadBooks(a.params, a.title, nil, a.source) end
BOARD_ACTIONS["folders"] = function(self) self:showSettings("library") end
BOARD_ACTIONS["goal-settings"] = function(self) self:showSettings("profile") end
-- 1.4.18: the Reading goal page (after mdgalati, GitHub issue 16).
BOARD_ACTIONS["goal-list"] = function(self)
    require("aleph_goal_page").open(self.local_library, function()
        if not self.closed then self:refreshData("goal") end
    end, self.plugin)
end
BOARD_ACTIONS["bingo"] = function() require("aleph_bingo_page").open() end
BOARD_ACTIONS["shuffle"] = function(self)
    pcall(self.local_library.reshuffleDiscover, self.local_library)
    self:refreshData("shuffle")
end
BOARD_ACTIONS["sync-status"] = function() try(function() require("aleph_sync_status").show() end) end
BOARD_ACTIONS["sync-now"] = function(self)
    -- 1.4.6: BookOrbit sync, while it is on.
    if require("aleph_bo_prefs").syncOn() then
        require("aleph_bo_settings").syncNow(self.plugin.ui, function(ok)
            if not self.closed and ok then self:startScan() end
        end)
        return
    end
    local Cloud = require("aleph_cloud_sync")
    Cloud.syncAll(self.plugin.ui, function(ok, n)
        if self.closed then return end
        if ok and n > 0 then self:startScan() elseif self.mode == "home" then self:updateItems() end
    end)
end
BOARD_ACTIONS["silverfish"] = function() return require("aleph_integrations").openSilverfish() end
-- Aleph modification, 2026-11-16: the weather's settings.
BOARD_ACTIONS["weather"] = function(self) return require("aleph_weather").openMenu(self) end
-- 1.4.85: the WebDAV library read again (aleph_webdav_library.lua).
BOARD_ACTIONS["webdav-refresh"] = function(self)
    local WL = require("aleph_webdav_library")
    WL.state().err = nil
    WL.refresh(self)
    self:updateItems()
end
-- 1.4.83: the Picture widget (aleph_picture_widget.lua).
BOARD_ACTIONS["picture"] = function(self, a) return require("aleph_picture_widget").openMenu(self, a.id) end
-- Aleph modification, 2026-11-20: the Games widget (aleph_games.lua).
BOARD_ACTIONS["game"] = function(self, a) require("aleph_games").launch(a.name) end
-- Aleph modification, 2026-11-21: Calibre-Web (in the Library since
-- 1.3.17), or its settings while no server is set.
BOARD_ACTIONS["cweb"] = function(self)
    if require("aleph_cweb").configured() then self:loadBooks({}, nil, nil, "cweb")
    else self:showSettings("library") end
end
-- 1.4.5: The Booksheet (booksheet.koplugin), from its widget.
BOARD_ACTIONS["booksheet"] = function(self)
    local Booksheet = require("aleph_booksheet")
    if not Booksheet.installed() or not Booksheet.open(self.ui or require("aleph_games").ui()) then
        pcall(function() require("aleph_toast").show(_("The Booksheet is not installed, or is turned off in KOReader's plugin manager."), { icon = "info", timeout = 3 }) end)
    end
end
-- 1.4.15: the Battery widget's details page.
BOARD_ACTIONS["battery"] = function() require("aleph_battery").open() end
BOARD_ACTIONS["olympus"] = function(self)
    local Plugins = require("aleph_plugins")
    if not Plugins.dispatch(self.ui or require("aleph_games").ui(), "olympus_open") then
        require("aleph_games").launch("olympus")
    end
end

BOARD_ACTIONS["games-settings"] = function(self)
    require("aleph_games_page").open(function() if not self.closed then self:updateItems() end end)
end
BOARD_ACTIONS["insights"] = function(self, a) return require("aleph_integrations").openInsights(self.plugin.ui, a.view) end
BOARD_ACTIONS["night"] = function(self) UIManager:broadcastEvent(Event:new("ToggleNightMode")); self:updateItems() end
BOARD_ACTIONS["rotate"] = function() UIManager:broadcastEvent(Event:new("IterateRotation")) end
BOARD_ACTIONS["frontlight"] = function(self) require("aleph_light_sheet").open(self) end
BOARD_ACTIONS["wifi"] = function(self) self:boardToggleWifi() end
BOARD_ACTIONS["light"] = function(self, a) self:boardAdjustLight(a.what, a.delta) end
BOARD_ACTIONS["info"] = function(self, a) self:showBookInformation(a.book) end
BOARD_ACTIONS["highlights"] = function(self, a) self:showHighlights(a.book) end
BOARD_ACTIONS["highlight"] = function(self, a) self:showHighlightOfTheDay(a.highlight) end

-- A link to one of the library's lists.
BOARD_ACTIONS["link"] = function(self, a)
    if a.link == "authors" or a.link == "series" or a.link == "genres" then self:loadSection(a.link)
    elseif a.link == "collections" then self:loadBooks({}); self:libraryOpenSheet("sort", "collection")
    elseif a.link == "history" then self:loadHistory()
    elseif a.link == "hidden" then self:loadHiddenBooks()
    elseif a.link == "comics" then self:loadComics()
    elseif a.link == "search" then self:promptSearch()
    elseif a.link == "read" then self:loadReadBooks()
    else self:loadBooks({}) end
end

-- A shelf widget's "See all": the list the shelf was drawn from.
BOARD_ACTIONS["shelf"] = function(self, a)
    local source = a.props and a.props.source
    local params = {}
    if source == "in-progress" or source == "pick-back-up" then params = { read_status = "reading", sort = "last_read" }
    elseif source == "want-to-read" then params = { read_status = "unread" }
    elseif source == "finished" then params = { read_status = "read" }
    elseif source == "recently-added" then params = { sort = "recently_added" } end
    -- 1.3.951: a chosen collection, genre, series or author: its whole list.
    if a.props and type(a.props.params) == "table" then
        for k, v in pairs(a.props.params) do params[k] = v end
        params.sort = source == "series" and "series" or "title"
    end
    local shelf = self.current_context.dashboard.boardShelves[source]
    if shelf then
        params.ids = {}
        for _i, book in ipairs(shelf) do params.ids[book.id] = true end
    end
    self:loadBooks(params, require("aleph_board_widgets").shelfTitle(a.props or {}))
end

-- The quick controls' refresh button. With KOSyncthing+ installed it starts
-- Syncthing instead of rescanning; Settings still has the library rescan.
BOARD_ACTIONS["refresh"] = function(self)
    local Integrations = require("aleph_integrations")
    local Chain = require("aleph_sync_chain")
    local Cloud = require("aleph_cloud_sync")
    if require("aleph_bo_prefs").syncOn() then
        -- 1.4.6: BookOrbit sync; the library is read again after, for the
        -- statuses and stars it brought.
        require("aleph_bo_settings").syncNow(self.plugin.ui, function(ok)
            if ok and not self.closed then self:startScan() end
        end)
    elseif Cloud.enabled() then
        -- Aleph's own Dropbox sync (aleph_cloud_sync.lua); the library is
        -- read again after, for what the other e-reader sent.
        Cloud.syncAll(self.plugin.ui, function(ok, n)
            if ok and n > 0 and not self.closed then self:startScan() end
        end)
    elseif Chain.available(self.plugin.ui) then
        -- KOSyncthing+ and Syncery: the whole chain, both e-readers
        -- (aleph_sync_chain.lua); the library is read again after.
        Chain.run(self.plugin.ui, { on_done = function(ok)
            if ok and not self.closed then self:startScan() end
        end })
    elseif Integrations.syncthing() then
        -- The page is redrawn only when Syncthing's state changes, so the
        -- button lights once it is up and nothing flashes meanwhile.
        local function redraw() if not self.closed and self.mode == "home" then self:updateItems() end end
        Integrations.startSyncthing(redraw)
        Integrations.watchSyncthing(redraw)
    else
        -- Without KOSyncthing+ the button rescans the library, and says so.
        try(function() require("aleph_toast").show(_("KOSyncthing+ was not found. Rescanning the library.")) end)
        self:startScan()
    end
end

-- An action of KOReader's or a plugin's, put on a button or a widget.
BOARD_ACTIONS["dispatch"] = function(self, a)
    require("aleph_plugins").dispatch(self.plugin.ui, a.id)
    if not self.closed then self:updateItems() end
end

BOARD_ACTIONS["about"] = function(self, a)
    local b = a.book or self.detail_book
    if b and b.cw then pcall(function() require("aleph_cweb_library").fillDescription(b) end) end
    if b then self:showAboutBook(self.by_id[b.id] or b) end
end

BOARD_ACTIONS["genres-sheet"] = function(self, a)
    local b = a.book or self.detail_book
    if b then self:showGenresSheet(self.by_id[b.id] or b) end
end

BOARD_ACTIONS["lookup"] = function(self, a)
    if self.plugin.ui.dictionary then self.plugin.ui.dictionary:onLookupWord(a.word) end
end

-- Gathering dust: the next unopened book, for today.
BOARD_ACTIONS["dust-next"] = function(self)
    local day = os.date("%Y-%m-%d")
    local state = self.settings.board_dust or {}
    self:persistSetting("board_dust", { day = day, skip = (state.day == day and state.skip or 0) + 1 })
    self:updateItems()
end

Browser.BOARD_ACTIONS = BOARD_ACTIONS

-- Aleph modification, 2026-11-29: the library as a book picker (Olympus's
-- incubator asks for a book through Board:pickBook, main.lua). A tap on a
-- book hands it to on_pick instead of opening its page.
function Browser:startPick(opts)
    opts = opts or {}
    self.pick = { on_pick = opts.on_pick, on_cancel = opts.on_cancel }
    local ids, n = {}, 0
    for _i, b in ipairs(self.local_library.books or {}) do
        if b.readStatus == "reading" and b.path then ids[b.id] = true; n = n + 1 end
    end
    -- The books being read, last read first; none: the whole library.
    -- 1.4.21: opts.all: the whole library (the Reading goal's book read again).
    if n > 0 and not opts.all then
        self:loadBooks({ read_status = "reading", sort = "last_read", ids = ids }, opts.title or _("Choose a book"), nil, "local")
    else
        self:loadBooks({}, opts.title or _("Choose a book"), nil, "local")
    end
end
function Browser:pickRun(a)
    local k = a.kind
    local b
    if k == "detail" then b = self:bookById(a.book_id)
    elseif k == "book" or k == "open" then b = a.book
    else return false end
    if not b then return true end
    if b.cw then b = b.local_book or (b.path and { path = b.path }) or nil end
    if not b or not b.path or not require("libs/libkoreader-lfs").attributes(b.path, "mode") then
        self:message(_("This book is no longer on this device. Refresh the library."))
        return true
    end
    local pick, path = self.pick, b.path
    self.pick = nil
    self:onClose()
    UIManager:nextTick(function() try(function() pick.on_pick(path) end) end)
    return true
end

function Browser:boardRun(a)
    if not a then return end
    local k = a.kind
    if self.pick and self.mode == "library" and self:pickRun(a) then return end
    if self:detailRun(a) then return end
    if self:indexRun(a) then return end
    if self:selectRun(a) then return end
    if self:libraryRun(a) then return end
    if k:match("^edit%-") or k:match("^sheet%-") then return self:boardEditRun(a) end
    local handler = BOARD_ACTIONS[k]
    if handler then return handler(self, a) end
end
return Browser
