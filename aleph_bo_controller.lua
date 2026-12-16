-- Aleph modification, 2026-12-07 (1.4.6): BookOrbit sync in Aleph.
--[[--
The controller of BookOrbit's sync, taken from BookOrbit's KOReader plugin
(bookorbit.koplugin 2.5.0, main.lua; AGPL-3.0, see NOTICE) with everything
that is not sync left out: BookOrbit's catalog and Home (Aleph has its own,
and reads BookOrbit's catalog as a library, aleph_cweb.lua), its menus, its
provisioning file and its self-updater. What is left keeps BookOrbit's names
and order, so it can be compared with BookOrbit's own code; Aleph's changes
are marked "Aleph:". The sync itself is BookOrbit's code, in the aleph_bo_*
files.

It is a module of the reader and of the file browser (registered by Aleph's
main.lua), so it hears the same events BookOrbit's plugin hears: a book
opened, page turns, the book closed, sleep, Wi-Fi.

What it syncs, with the books BookOrbit knows (matched, like BookOrbit's
plugin, by the file's partial MD5): the reading position (asked on opening
when BookOrbit is further ahead), status and stars, and in later stages
highlights, notes and bookmarks (STAGE.highlights) and reading time
(STAGE.stats). Its settings are G_reader_settings "aleph_bookorbit": server,
username, the password's MD5 (as BookOrbit keeps it), and on/off.

While it is on, Aleph's Dropbox sync leaves books alone (goals and
statistics still go through Dropbox): Cloud.booksPaused, aleph_cloud_sync.lua.
]]

local Device = require("device")
local NetworkMgr = require("ui/network/manager")
local Trapper = require("ui/trapper")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local T = require("ffi/util").template
local _ = require("aleph_gettext")

local Toast = setmetatable({}, { __index = function(_t, key) return require("aleph_bo_toast")[key] end })

local BookOrbitActivity = require("aleph_bo_activity")
local BookOrbitAnnotations = require("aleph_bo_annotations")
local BookOrbitBookmarks = require("aleph_bo_bookmarks")
local BookOrbitApi = require("aleph_bo_api")
local BookOrbitBookSync = require("aleph_bo_book_sync")
local BookOrbitHighlightSummary = require("aleph_bo_highlight_summary")
local BookOrbitLifecycleOutbox = require("aleph_bo_lifecycle_outbox")
local BookOrbitOpenAnnotationScheduler = require("aleph_bo_open_annotation_scheduler")
local BookOrbitState = require("aleph_bo_state")
local BookOrbitStateManager = require("aleph_bo_state_manager")
local BookOrbitStatsReader = require("aleph_bo_stats_reader")
local BookOrbitSyncCoordinator = require("aleph_bo_sync_coordinator")
local BookOrbitSyncJobRunner = require("aleph_bo_sync_job_runner")
local BookOrbitNoteStamp = require("aleph_bo_note_stamp")
local BookOrbitProgressSync = require("aleph_bo_progress_sync")
local BookOrbitSidecar = require("aleph_bo_sidecar")
local BookOrbitSweep = require("aleph_bo_sweep")

-- Aleph: the version BookOrbit's server is told (its "pluginVersion"): the
-- BookOrbit plugin code these files come from, so the server answers as it
-- answers that plugin.
local PLUGIN_VERSION = "2.5.0"

-- Aleph: what this stage of BookOrbit sync in Aleph sends. Stage 1 (1.4.6):
-- position, status and stars. Highlights, notes and bookmarks (stage 2) and
-- reading time (stage 3) follow once BookOrbit users have tried stage 1.
local STAGE = { highlights = false, stats = false }

local SETTINGS_KEY = require("aleph_bo_prefs").KEY

local SYNC_STRATEGY = {
    PROMPT = 1,
    SILENT = 2,
    DISABLE = 3,
}

local SYNC_JOB_PRIORITY = BookOrbitSyncCoordinator.PRIORITY
local OPEN_ANNOTATION_SYNC_DELAY = 2
local OPEN_HIGHLIGHT_RETRY_DELAY = 8
local OPEN_HIGHLIGHT_MAX_RETRIES = 2

local BookOrbit = WidgetContainer:extend{
    name = "aleph_bookorbit",

    push_timestamp = nil,
    pull_timestamp = nil,
    last_page = nil,
    last_page_turn_timestamp = nil,
    progress_compared_digest = nil,

    settings = nil,
}

BookOrbit.PLUGIN_VERSION = PLUGIN_VERSION
BookOrbit.SYNC_STRATEGY = SYNC_STRATEGY
BookOrbit.STAGE = STAGE

BookOrbitProgressSync.install(BookOrbit)

-- Aleph: auto_sync is "Sync with BookOrbit" (on/off in Settings > Library).
BookOrbit.default_settings = {
    settings_version = 2,
    server_url = nil,
    username = nil,
    userkey = nil,
    auto_sync = false,
    skip_sync_when_offline = true, -- Aleph 1.5.3: "Only sync when Wi-Fi is on"
    annotation_sync = true,
    pages_before_update = 3,
    sync_forward = SYNC_STRATEGY.PROMPT,
    sync_backward = SYNC_STRATEGY.DISABLE,
}

-- Aleph: the settings, without making an instance (Settings, the Sync
-- buttons, Dropbox's pause).
function BookOrbit.readSettings()
    local s = G_reader_settings:readSetting(SETTINGS_KEY)
    if type(s) ~= "table" then
        s = {}
        for k, v in pairs(BookOrbit.default_settings) do s[k] = v end
        G_reader_settings:saveSetting(SETTINGS_KEY, s)
    end
    -- Aleph 1.5.3: "Only sync when Wi-Fi is on" now has a switch and is on
    -- by default. Before, it was saved as off with no way to change it, so it
    -- is turned on once for e-readers already signed in.
    if (tonumber(s.settings_version) or 1) < 2 then
        s.skip_sync_when_offline = true
        s.settings_version = 2
        G_reader_settings:saveSetting(SETTINGS_KEY, s)
    end
    for k, v in pairs(BookOrbit.default_settings) do
        if s[k] == nil then s[k] = v end
    end
    return s
end

function BookOrbit.signedIn(s)
    return require("aleph_bo_prefs").signedIn(s)
end

-- Aleph: BookOrbit sync is on (signed in and turned on): Dropbox's book sync
-- pauses, and the Sync buttons run this one.
function BookOrbit.syncOn()
    return require("aleph_bo_prefs").syncOn()
end

-- Aleph: the instance that serves the screen in front (the reader's when a
-- book is open), for the Sync buttons and Settings.
local instances = setmetatable({}, { __mode = "k" })
function BookOrbit.current()
    local best
    for inst in pairs(instances) do
        if not inst.closed then
            if inst.in_reader and inst.ui and inst.ui.document then return inst end
            best = best or inst
        end
    end
    return best
end

-- Aleph: made by Aleph's main.lua for the reader and the file browser.
function BookOrbit.attach(ui, path)
    if not ui or type(ui.registerModule) ~= "function" then return nil end
    local inst = BookOrbit:new{ ui = ui, path = path }
    ui:registerModule("aleph_bookorbit", inst)
    return inst
end

function BookOrbit:init()
    self.push_timestamp = 0
    self.pull_timestamp = 0
    self.last_page = -1
    self.last_page_turn_timestamp = 0
    self.page_update_counter = 0
    self.periodic_push_scheduled = false
    self.periodic_push_task = function()
        self.periodic_push_scheduled = false
        self.page_update_counter = 0
        if self.settings.auto_sync and (self.settings.pages_before_update or 0) > 0 then
            self:requestProgressPush(false, false, "periodic")
        end
    end

    self.settings = BookOrbit.readSettings()
    self.device_id = G_reader_settings:readSetting("device_id")
    BookOrbitStateManager.setAccount(self.settings)

    if self.settings.auto_sync and Device:hasSeamlessWifiToggle() and G_reader_settings:readSetting("wifi_enable_action") ~= "turn_on" then
        -- Aleph: as BookOrbit does: automatic sync needs Wi-Fi to come on by
        -- itself. Said in Settings when it is turned on.
        logger.warn("Aleph: BookOrbit: Wi-Fi does not turn on by itself; automatic sync may wait for it")
    end

    self.in_reader = self.ui ~= nil and self.ui.document ~= nil
    if not self.in_reader then self:registerEvents() end
    instances[self] = true
    UIManager:scheduleIn(5, function()
        if self.closed then return end
        self:requestLifecycleOutboxDrain("startup")
    end)
end

-- Aleph: reading time and highlights follow the stage.
function BookOrbit:annotationSync()
    return STAGE.highlights and self.settings.annotation_sync ~= false
end
function BookOrbit:skipStats()
    return not STAGE.stats
end

function BookOrbit:apiOpts(background_requests)
    BookOrbitStateManager.setAccount(self.settings)
    return {
        server_url = self.settings.server_url,
        username = self.settings.username,
        userkey = self.settings.userkey,
        device_id = self.device_id,
        device_model = Device.model,
        plugin_version = PLUGIN_VERSION,
        background_requests = background_requests == true,
        no_verify = self.settings.no_verify == true, -- Aleph: the certificate check turned off
    }
end

function BookOrbit:newClient()
    return BookOrbitApi.new(self:apiOpts(true))
end

function BookOrbit:runInSyncCoroutine(fn)
    if Trapper:isWrapped() then
        return fn()
    end
    return Trapper:wrap(fn)
end

function BookOrbit:isLoggedIn()
    return BookOrbit.signedIn(self.settings)
end

function BookOrbit:errorLabel(err, fallback)
    return BookOrbitActivity.errorLabel(err, fallback)
end

local BOOK_EVENTS = { book_sync = true, progress_push = true, progress_pull = true }

function BookOrbit:recordSyncSuccess(event, message)
    if event ~= "connection_test" then
        self.settings.last_sync = {
            event = event,
            at = os.time(),
            message = BookOrbitActivity.detailText(message),
            detail = type(message) == "table" and message or nil,
        }
        self.settings.last_error = nil
    elseif self.settings.last_error and self.settings.last_error.event == "connection_test" then
        self.settings.last_error = nil
    end
    BookOrbitActivity.recordSuccess(self.settings, event, message)
    if BOOK_EVENTS[event] and self.ui and self.ui.document then
        local digest = self:getDocumentDigest()
        if digest then
            self.book_sync_marks = self.book_sync_marks or {}
            self.book_sync_marks[digest] = os.time()
        end
    end
    G_reader_settings:flush()
end

function BookOrbit:recordSyncError(event, err, message)
    local detail = message == nil and (type(err) == "string" or type(err) == "number") and BookOrbitActivity.detail("error", err) or nil
    local error_message = message or self:errorLabel(err)
    if event ~= "connection_test" or not self.settings.last_error or self.settings.last_error.event == "connection_test" then
        self.settings.last_error = {
            event = event,
            at = os.time(),
            code = err,
            message = error_message,
            detail = detail,
        }
    end
    BookOrbitActivity.recordError(self.settings, event, detail or error_message)
    G_reader_settings:flush()
end

function BookOrbit:recordHighlightSync(summary, err)
    summary = BookOrbitHighlightSummary.normalize(summary)
    summary.message = summary.message or BookOrbitHighlightSummary.message(summary)
    self.settings.last_highlight_sync = summary
    BookOrbitActivity.recordHighlights(self.settings, summary)

    local code = BookOrbitHighlightSummary.actionableError(summary, err)
    if code then
        local message
        if code == "unsupported_server" then
            message = _("BookOrbit server needs an update for two-way highlights.")
        end
        self:recordSyncError("highlight_sync", code, message)
    else
        G_reader_settings:flush()
    end
end

function BookOrbit:shouldSkipAutoSyncOffline(event)
    if self.settings.skip_sync_when_offline and not NetworkMgr:isConnected() then
        logger.dbg("Aleph: BookOrbit: automatic sync skipped while offline:", event)
        return true
    end
    return false
end

function BookOrbit:getSyncCoordinator()
    if not self.sync_coordinator then
        self.sync_coordinator = BookOrbitSyncCoordinator.new{}
    end
    return self.sync_coordinator
end

function BookOrbit:getLifecycleOutbox()
    if not self.lifecycle_outbox then
        self.lifecycle_outbox = BookOrbitLifecycleOutbox.open()
    end
    return self.lifecycle_outbox
end

function BookOrbit:getLifecycleOutboxStatus()
    return self:getLifecycleOutbox():diagnostics()
end

function BookOrbit:recordLifecycleOutboxError(err)
    local message = self:errorLabel("outbox_persistence")
    if err == "hard_limit" then
        message = _("BookOrbit: too many syncs are waiting. Connect to Wi-Fi and sync before closing more books.")
    end
    self:recordSyncError("lifecycle_outbox", "outbox_persistence", message)
    require("aleph_bo_dialog_ui").notice{ title = _("BookOrbit could not save a sync"), text = message }
end

function BookOrbit:enqueueLifecycleSnapshot(snap, reason)
    local entry, status_or_err = self:getLifecycleOutbox():enqueue(snap, {
        reason = reason,
        annotation_sync = self:annotationSync(),
    })
    if not entry then
        self:recordLifecycleOutboxError(status_or_err)
        return nil
    end
    if status_or_err and status_or_err.soft_limit then
        local message = _("BookOrbit: many syncs are waiting. Connect to Wi-Fi soon to send them.")
        self:recordSyncError("lifecycle_outbox", "outbox_persistence", message)
        Toast.error(message)
    end
    return entry
end

-- `interactive` drains may bring Wi-Fi up (and prompt); lifecycle and
-- background drains only run when a connection already exists, so closing or
-- suspending never triggers a connectivity prompt or leaves the radio on.
function BookOrbit:requestLifecycleOutboxDrain(source, interactive)
    if not self:isLoggedIn() then return false end

    local submit = function()
        UIManager:nextTick(function()
            if not NetworkMgr:isConnected() then return end
            local outbox = self:getLifecycleOutbox()
            local entry = outbox:nextEntry{ include_blocked = interactive == true }
            if not entry then
                self:scheduleLifecycleOutboxRetry()
                return
            end
            self:submitSyncJob{
                family = "lifecycle_outbox",
                label = "Lifecycle sync",
                source = source or "recovery",
                priority = SYNC_JOB_PRIORITY.lifecycle,
                interactive = false,
                async = true,
                run = function(done)
                    local current = outbox:readLatest(entry.id)
                        or outbox:nextEntry{ include_blocked = interactive == true }
                    if not current then
                        done()
                        return
                    end
                    local started, start_err = outbox:markStarted(current.id, current.generation)
                    if not started then
                        self:recordLifecycleOutboxError(start_err)
                        done()
                        return
                    end

                    local generation = started.generation
                    local function update(method, ...)
                        local updated, err = outbox[method](outbox, started.id, generation, ...)
                        if not updated then
                            self:recordLifecycleOutboxError(err)
                            return false
                        end
                        generation = updated.generation
                        return true
                    end

                    local snap = started.snapshot
                    snap.stats_ids = snap.stats_ids or {}
                    if (not snap.file or lfs.attributes(snap.file, "mode") ~= "file") then
                        local state_book = BookOrbitStateManager.getBook(snap.digest)
                        if state_book and state_book.file
                                and lfs.attributes(state_book.file, "mode") == "file" then
                            snap.file = state_book.file
                        end
                    end

                    local finished = false
                    local function finishEntry(err)
                        if finished then return end
                        finished = true
                        local latest = outbox:readLatest(started.id)
                        local unmatched = err == "unmatched"
                        local complete = unmatched or outbox:isComplete(latest)
                        if complete then
                            outbox:removeEntry(started.id)
                            if unmatched then
                                local last_error = self.settings.last_error
                                if last_error and last_error.event == "lifecycle_outbox"
                                        and last_error.code == "outbox_blocked" then
                                    self.settings.last_error = nil
                                end
                                BookOrbitActivity.recordSuccess(
                                    self.settings, "lifecycle_unmatched", snap.title)
                                G_reader_settings:flush()
                            end
                        else
                            outbox:markFinished(started.id)
                            self:scheduleLifecycleOutboxRetry()
                            if latest and latest.remote_pending then
                                self:recordSyncError(
                                    "lifecycle_outbox",
                                    "remote_apply_pending",
                                    _("BookOrbit: changes for a book wait until that book is on this device."))
                            end
                            if outbox:isBlocked(latest) then
                                self:recordSyncError(
                                    "lifecycle_outbox",
                                    "outbox_blocked",
                                    _("BookOrbit: a book's sync keeps failing and was set aside. Open the book and use Sync to try again."))
                            end
                        end
                        done()
                        if complete and (not err or unmatched) then
                            self:requestLifecycleOutboxDrain("recovery")
                        end
                    end

                    local started_sync = BookOrbitBookSync.run{
                        api = self:apiOpts(true),
                        snap = snap,
                        reason = "recovery",
                        origin = started.reason,
                        interactive = false,
                        plugin = self,
                        annotation_sync = started.annotation_sync,
                        skip_stats = self:skipStats(), -- Aleph
                        acknowledged = started.acknowledged,
                        remote_pending = started.remote_pending,
                        on_phase_ack = function(phase)
                            return update("acknowledge", phase)
                        end,
                        on_remote_pending = function(kind, payload)
                            return update("recordRemotePending", kind, payload)
                        end,
                        on_remote_applied = function(kind)
                            return update("clearRemotePending", kind)
                        end,
                        on_finish = finishEntry,
                    }
                    if started_sync == false then finishEntry("not_started") end
                end,
            }
        end)
    end

    if NetworkMgr:isConnected() then
        submit()
        return true
    end
    if not interactive or self.settings.skip_sync_when_offline then return false end
    NetworkMgr:willRerunWhenConnected(submit)
    return false
end

function BookOrbit:scheduleLifecycleOutboxRetry()
    local outbox = self:getLifecycleOutbox()
    local at = outbox:nextRetryAt()
    if not at then return end
    if self.lifecycle_retry_task then UIManager:unschedule(self.lifecycle_retry_task) end
    self.lifecycle_retry_task = function()
        self.lifecycle_retry_task = nil
        self:requestLifecycleOutboxDrain("retry")
    end
    UIManager:scheduleIn(math.max(1, at - outbox.now()), self.lifecycle_retry_task)
end

function BookOrbit:getSyncCoordinatorStatus()
    if not self.sync_coordinator then
        return { pending_count = 0 }
    end
    return self.sync_coordinator:status()
end

function BookOrbit:getOpenAnnotationScheduler()
    if not self.open_annotation_scheduler then
        self.open_annotation_scheduler = BookOrbitOpenAnnotationScheduler.new{
            delay = OPEN_ANNOTATION_SYNC_DELAY,
            schedule_in = function(delay, callback)
                UIManager:scheduleIn(delay, callback)
            end,
        }
    end
    return self.open_annotation_scheduler
end

function BookOrbit:isOpenBookMatched(digest)
    if not digest then return false end
    return BookOrbitStateManager.getBook(digest) ~= nil
end

function BookOrbit:isOpenBookPositionIncompatible(digest)
    local book = digest and BookOrbitStateManager.getBook(digest) or nil
    return book ~= nil and book.positionIncompatible == true
end

function BookOrbit:recordOpenAnnotationUnmatched(reason)
    self:recordHighlightSync({
        event = "open_book",
        reason = reason or "annotation_open",
        skipped = 1,
    }, "unmatched")
end

function BookOrbit:scheduleOpenAnnotationSync(digest, reason, opts)
    return self:getOpenAnnotationScheduler():schedule(self, digest, reason or "annotation_open", opts)
end

function BookOrbit:submitSyncJob(job)
    local prepared_job = BookOrbitSyncJobRunner.prepare(job)
    local result = self:getSyncCoordinator():submit(prepared_job)
    if (result == "queued" or result == "kept") and job.interactive then
        if job.on_queued then
            job.on_queued()
        else
            Toast.show(_("BookOrbit: waiting for another sync to finish"), { icon = "hourglass" })
        end
    end
    return result
end

-- Aleph: BookOrbit's plugin checks here for an update of itself; Aleph has
-- its own (Settings > About), so nothing.
function BookOrbit:requestUpdateCheck() end
function BookOrbit:maybeCheckForUpdate() end

function BookOrbit:requestProgressPush(ensure_networking, interactive, source, priority)
    self:submitSyncJob{
        family = "progress_push",
        label = "Progress push",
        source = source or (interactive and "manual" or "auto"),
        priority = priority or (interactive and SYNC_JOB_PRIORITY.manual or SYNC_JOB_PRIORITY.auto),
        interactive = interactive == true,
        run = function()
            self:updateProgress(ensure_networking, interactive)
        end,
    }
end

function BookOrbit:requestProgressPull(ensure_networking, interactive, source, priority)
    self:submitSyncJob{
        family = "progress_pull",
        label = "Progress pull",
        source = source or (interactive and "manual" or "auto"),
        priority = priority or (interactive and SYNC_JOB_PRIORITY.manual or SYNC_JOB_PRIORITY.auto),
        interactive = interactive == true,
        run = function()
            self:getProgress(ensure_networking, interactive)
        end,
    }
end

function BookOrbit:requestAnnotationExchange(source)
    if not self:annotationSync() then return end -- Aleph: not in this stage
    self:submitSyncJob{
        family = "annotation_exchange",
        label = "Highlight sync",
        source = source or "auto",
        priority = SYNC_JOB_PRIORITY.auto,
        interactive = false,
        async = true,
        run = function(done)
            local execute = function()
                self:exchangeAnnotationsForOpenBook(source or "auto")
                done()
            end
            if NetworkMgr:willRerunWhenConnected(function()
                    self:runInSyncCoroutine(execute)
                end) then
                return
            end
            execute()
        end,
    }
end

function BookOrbit:scheduleOpenHighlightRetry(reason, retry_count)
    retry_count = retry_count or 0
    if retry_count >= OPEN_HIGHLIGHT_MAX_RETRIES then
        self.open_highlight_retry_status = nil
        return
    end
    self.open_highlight_retry_status = {
        pending = true,
        reason = reason or "annotation_retry",
        retry_count = retry_count + 1,
        max_retries = OPEN_HIGHLIGHT_MAX_RETRIES,
    }
    UIManager:scheduleIn(OPEN_HIGHLIGHT_RETRY_DELAY, function()
        self.open_highlight_retry_status = nil
        if self:shouldSkipAutoSyncOffline("annotation_retry") then return end
        self:submitSyncJob{
            family = "annotation_exchange",
            label = "Highlight sync",
            source = reason or "annotation_retry",
            priority = SYNC_JOB_PRIORITY.auto,
            interactive = false,
            async = true,
            run = function(done)
                local execute = function()
                    self:exchangeAnnotationsForOpenBook(reason or "annotation_retry", retry_count + 1)
                    done()
                end
                if NetworkMgr:willRerunWhenConnected(function()
                        self:runInSyncCoroutine(execute)
                    end) then
                    return
                end
                execute()
            end,
        }
    end)
end

function BookOrbit:requestOpenBookMatch(source, opts)
    opts = opts or {}
    self:submitSyncJob{
        family = "match_open_book",
        label = "Open book match",
        source = source or "auto",
        priority = SYNC_JOB_PRIORITY.auto,
        interactive = false,
        async = true,
        run = function(done)
            self:matchOpenBookForAutoSync(function(matched)
                done()
                if not matched then return end
                if opts.schedule_annotation_sync and self:annotationSync() then
                    self:scheduleOpenAnnotationSync(opts.annotation_digest or self:getDocumentDigest(), "annotation_open")
                end
                if opts.skip_progress_pull then return end
                self:requestProgressPull(true, false, "reader_ready")
            end)
        end,
    }
end

-- opts: full_recheck; quiet with on_progress(text) and on_done(err).
function BookOrbit:requestSweep(interactive, source, opts)
    opts = opts or {}
    local submit = function()
        self:submitSyncJob{
            family = "sweep",
            label = opts.full_recheck and "Book match recheck" or "Library sync",
            source = source or (interactive and "manual" or "auto"),
            priority = interactive and SYNC_JOB_PRIORITY.manual or SYNC_JOB_PRIORITY.auto,
            interactive = interactive == true,
            async = true,
            on_queued = opts.quiet and opts.on_progress and function()
                opts.on_progress(_("BookOrbit: waiting for another sync to finish"))
            end or nil,
            run = function(done)
                local started = BookOrbitSweep.run{
                    api = self:apiOpts(true),
                    interactive = interactive == true,
                    quiet = opts.quiet == true,
                    on_progress = opts.on_progress,
                    full_recheck = opts.full_recheck == true,
                    annotation_sync = self:annotationSync(),
                    skip_stats = self:skipStats(), -- Aleph
                    plugin = self,
                    on_finish = function(err)
                        done()
                        if opts.on_done then pcall(opts.on_done, err) end
                    end,
                }
                if started == false then
                    done()
                    if opts.on_done then pcall(opts.on_done, "not_started") end
                end
            end,
        }
    end

    if NetworkMgr:willRerunWhenConnected(submit) then
        return
    end
    submit()
end

function BookOrbit:requestManualBookSync(snap, opts)
    if not snap then return end
    opts = opts or {}
    local api_opts = self:apiOpts(true)
    local function finished(err)
        if opts.on_done then pcall(opts.on_done, err) end
    end

    self:submitSyncJob{
        family = "book_snapshot",
        label = "Book sync",
        source = "manual",
        priority = SYNC_JOB_PRIORITY.manual,
        interactive = true,
        async = true,
        on_queued = opts.quiet and function() end or nil,
        run = function(done)
            local function run_book_sync(skip_progress, after_sync)
                local latest_snap = BookOrbitBookSync.capture(self)
                if not latest_snap then
                    Toast.error(_("BookOrbit: this book's data could not be read."))
                    done()
                    finished("capture")
                    return
                end
                if latest_snap.digest ~= snap.digest then
                    Toast.error(_("BookOrbit: the open book changed. Sync again."))
                    done()
                    finished("changed")
                    return
                end
                local started = BookOrbitBookSync.run{
                    api = api_opts,
                    snap = latest_snap,
                    reason = "manual",
                    interactive = true,
                    quiet = opts.quiet == true,
                    plugin = self,
                    annotation_sync = self:annotationSync(),
                    skip_stats = self:skipStats(), -- Aleph
                    skip_progress = skip_progress,
                    on_finish = function(err)
                        done()
                        finished(err)
                        if not err and after_sync then after_sync() end
                    end,
                }
                if started == false then
                    done()
                    finished("not_started")
                end
            end

            local run = function()
                self:syncBookThenProgress(snap.digest, run_book_sync)
            end
            if NetworkMgr:willRerunWhenConnected(function()
                    self:runInSyncCoroutine(run)
                end) then
                return
            end
            run()
        end,
    }
end

-- Aleph: signed out, a message pointing to Settings (BookOrbit's plugin opens
-- its own sign-in page).
function BookOrbit:promptLogin()
    Toast.error(_("Sign in to BookOrbit first: Settings > Library > BookOrbit sync."))
end

function BookOrbit:onReaderReady()
    if not self.settings.auto_sync then return end -- Aleph: off, nothing at all
    local reloading = self.ui.reloading == true
    if self:isLoggedIn() then
        UIManager:nextTick(function()
            BookOrbitStatsReader.primeIdentity(self:getDocumentDigest())
        end)
    end
    UIManager:nextTick(function()
        self:requestLifecycleOutboxDrain("book_open")
        if self:shouldSkipAutoSyncOffline("reader_ready") then return end
        local digest = self:getDocumentDigest()
        if self:annotationSync() then
            if self:isOpenBookMatched(digest) then
                self:scheduleOpenAnnotationSync(digest, "annotation_open")
            end
        end
        self:requestOpenBookMatch("reader_ready", {
            schedule_annotation_sync = self:annotationSync(),
            annotation_digest = digest,
            skip_progress_pull = self:continuesReloadedBook(reloading),
        })
    end)
    if self:annotationSync() then BookOrbitNoteStamp.install(self.ui) end -- Aleph: only with highlights
    self:registerEvents()

    self.last_page = self.ui:getCurrentPage()
end

local function titleFromFile(file)
    if not file or file == "" then return nil end
    local name = file:gsub(".*/", "")
    if name == "" then return nil end
    local title = name:gsub("%.[^%.]+$", "")
    return title ~= "" and title or name
end

function BookOrbit:matchOpenBookForAutoSync(on_done)
    if not self:isLoggedIn() or not self.ui or not self.ui.document then
        if on_done then on_done(false) end
        return
    end

    local digest = self:getDocumentDigest()
    if not digest then
        if on_done then on_done(false) end
        return
    end

    local state = BookOrbitStateManager.session({
        digests = { digest },
        files = { self.ui.document.file },
    })
    local local_book = state:getBook(digest)
    local had_local_match = local_book ~= nil
    if BookOrbitState.isMatchFresh(state:getBook(digest), state.global) then
        if on_done then on_done(true) end
        return
    end

    local run = function()
        if not self.ui or not self.ui.document then
            if on_done then on_done(false) end
            return
        end
        local body, err = self:newClient():matchCheck({ digest }, {
            [digest] = {
                title = titleFromFile(self.ui.document.file),
                source = "current_file",
                book_file_id = local_book and local_book.fileId or nil,
            },
        })
        if not body then
            self:recordSyncError("match_open_book", err)
            if on_done then on_done(had_local_match) end
            return
        end

        BookOrbitState.applyLibraryVersion(state, body.libraryVersion)
        local matched = false
        for _i, match in ipairs(body.matches or {}) do
            if match.hash == digest then
                state:setMatched(match.hash, match.bookFileId, match.bookId, self.ui.document.file, nil, match.positionCompatible)
                matched = true
                break
            end
        end
        state:flush()
        if on_done then on_done(matched) end
    end

    if self:shouldSkipAutoSyncOffline("match_open_book") then
        if on_done then on_done(false) end
        return
    end
    if NetworkMgr:willRerunWhenConnected(function()
            self:runInSyncCoroutine(run)
        end) then
        return
    end
    self:runInSyncCoroutine(run)
end

-- Two-way annotation pull/push for the open book. Runs once per book open;
-- safe to call again manually, guarded against concurrent syncs.
function BookOrbit:exchangeAnnotationsForOpenBook(reason, retry_count)
    if not self:annotationSync() then return end -- Aleph: not in this stage
    if self.annotation_exchange_running then return end
    if not self:isLoggedIn() or not self.ui or not self.ui.document then return end
    if BookOrbitBookSync.isRunning() or BookOrbitSweep.isRunning() then return end

    local digest = self:getDocumentDigest()
    if not digest then return end
    local state = BookOrbitStateManager.session({
        digests = { digest },
        global = false,
    })
    if not state:getBook(digest) then
        self:recordHighlightSync({
            event = "open_book",
            reason = reason or "auto",
            skipped = 1,
        }, "unmatched")
        return
    end

    self.annotation_exchange_running = true
    local client = self:newClient()
    local sidecar_state = BookOrbitSidecar.sidecarState(BookOrbitSidecar.isMarked(self.ui.doc_settings),
        #(self.ui.annotation and self.ui.annotation.annotations or {}))
    local ok, result, err = pcall(BookOrbitAnnotations.exchangeOpenBook, {
        client = client,
        state = state,
        digest = digest,
        ui = self.ui,
        sidecar_state = sidecar_state,
    })
    local bm_ok, bm_result, bm_err
    local bm_done = true
    if BookOrbitBookmarks.enabled(client, self:annotationSync()) then
        bm_ok, bm_result, bm_err = pcall(BookOrbitBookmarks.exchangeOpenBook, {
            client = client,
            state = state,
            digest = digest,
            ui = self.ui,
            sidecar_state = sidecar_state,
        })
        if bm_ok and bm_err == "unsupported_server" then
            BookOrbitBookmarks.markUnsupported(client)
        else
            bm_done = bm_ok and bm_result ~= nil and not bm_result.had_errors and not bm_result.incompatible
        end
    end
    if ok and result and not result.had_errors and not result.incompatible and bm_done then
        BookOrbitSidecar.markLive(self.ui.doc_settings)
    end
    state:flush()
    self.annotation_exchange_running = false

    local summary = { event = "open_book", reason = reason or "auto" }
    local error_code
    if not ok then
        logger.err("Aleph: BookOrbit: annotation exchange error:", result)
        summary.failed = 1
        error_code = "partial_failure"
    elseif result then
        summary = BookOrbitHighlightSummary.add(summary, result)
    elseif err then
        summary.skipped = err == "unmatched" and 1 or 0
        summary.failed = (err == "network" or err == "unsupported_server") and 1 or 0
        error_code = err
    end

    if bm_ok == false then
        logger.err("Aleph: BookOrbit: bookmark exchange error:", bm_result)
        summary = BookOrbitHighlightSummary.addBookmarks(summary, { had_errors = true })
        error_code = error_code or "partial_failure"
    elseif bm_result then
        summary = BookOrbitHighlightSummary.addBookmarks(summary, bm_result)
    elseif bm_err and bm_err ~= "unmatched" and bm_err ~= "unsupported_server" then
        summary = BookOrbitHighlightSummary.addBookmarks(summary, { had_errors = true })
        error_code = error_code or bm_err
    end

    self:recordHighlightSync(summary, error_code)
    if BookOrbitHighlightSummary.hasRemoteChanges(summary) then
        Toast.show(T(_("BookOrbit: %1 highlight(s) updated"), summary.applied + summary.deleted))
    end
    if BookOrbitHighlightSummary.hasRemoteBookmarkChanges(summary) then
        Toast.show(T(_("BookOrbit: %1 bookmark(s) updated"), summary.bm_applied + summary.bm_deleted))
    end
    if ok and result then
        if reason == "annotation_open" and (summary.failed or 0) > 0 then
            self:scheduleOpenHighlightRetry(reason, retry_count or 0)
        elseif (summary.failed or 0) == 0 then
            self.open_highlight_retry_status = nil
        end
    end
end

-- Manual sync triggers

-- Aleph: "Sync" (Home's Quick settings, the reader menu): every book.
function BookOrbit:startSweep(opts)
    if not self:isLoggedIn() then
        self:promptLogin()
        return
    end
    self:requestLifecycleOutboxDrain("manual", true)
    self:requestSweep(true, "manual", opts)
end

function BookOrbit:startMatchRecheck(opts)
    if not self:isLoggedIn() then
        self:promptLogin()
        return
    end
    opts = opts or {}
    opts.full_recheck = true
    self:requestSweep(true, "recheck", opts)
end

-- Aleph: "Sync" while reading: this book, then its place.
function BookOrbit:syncThisBook(opts)
    if type(opts) ~= "table" then opts = nil end
    if not self:isLoggedIn() then
        self:promptLogin()
        return
    end
    if not self.ui or not self.ui.document then
        return self:startSweep()
    end

    local snap = BookOrbitBookSync.capture(self)
    if not snap then
        Toast.error(_("BookOrbit: this book's data could not be read."))
        return
    end

    self:requestLifecycleOutboxDrain("manual", true)
    self:requestManualBookSync(snap, opts)
end

-- Events

function BookOrbit:_onCloseDocument()
    logger.dbg("Aleph: BookOrbit: onCloseDocument")
    self.onResume = nil
    self.onSuspend = nil
    UIManager:unschedule(self.periodic_push_task)
    self.periodic_push_scheduled = false

    if not self:isLoggedIn() then return end

    local snap = BookOrbitBookSync.capture(self)
    if not snap then return end
    if not self:enqueueLifecycleSnapshot(snap, "close") then return end
    self:requestLifecycleOutboxDrain("close")
end

function BookOrbit:_onPageUpdate(page)
    if page == nil then return end
    if self.last_page ~= page then
        self.last_page = page
        self.last_page_turn_timestamp = os.time()
        self.page_update_counter = self.page_update_counter + 1
        if self.settings.auto_sync and (self.periodic_push_scheduled
                or (self.settings.pages_before_update or 0) > 0 and self.page_update_counter >= self.settings.pages_before_update) then
            self:schedulePeriodicPush()
        end
    end
end

function BookOrbit:_onResume()
    logger.dbg("Aleph: BookOrbit: onResume")
    if Device:hasWifiRestore() and NetworkMgr.wifi_was_on and G_reader_settings:isTrue("auto_restore_wifi") then
        return
    end
    if self:shouldSkipAutoSyncOffline("resume") then return end
    UIManager:scheduleIn(1, function()
        self:requestProgressPull(true, false, "resume")
    end)
end

function BookOrbit:_onSuspend()
    logger.dbg("Aleph: BookOrbit: onSuspend")
    UIManager:unschedule(self.periodic_push_task)
    self.periodic_push_scheduled = false

    if not self:isLoggedIn() then return end
    local snap = BookOrbitBookSync.capture(self)
    if not snap then return end
    if not self:enqueueLifecycleSnapshot(snap, "suspend") then return end
    self:requestLifecycleOutboxDrain("suspend")
end

function BookOrbit:_onNetworkConnected()
    logger.dbg("Aleph: BookOrbit: onNetworkConnected")
    UIManager:scheduleIn(0.5, function()
        if self:shouldSkipAutoSyncOffline("network_connected") then return end
        self:requestLifecycleOutboxDrain("network_connected")
        if self.in_reader then -- Aleph: a pull needs an open book
            self:requestProgressPull(false, false, "network_connected")
        end
    end)
end

function BookOrbit:_onNetworkDisconnecting()
    logger.dbg("Aleph: BookOrbit: onNetworkDisconnecting")
    if self:shouldSkipAutoSyncOffline("network_disconnecting") then return end
    self:requestProgressPush(false, false, "network_disconnecting", SYNC_JOB_PRIORITY.lifecycle)
end

-- Aleph: turned on or off in Settings > Library > BookOrbit sync.
function BookOrbit:setAutoSync(on, quiet)
    on = on and true or false
    if on == (self.settings.auto_sync == true) then return true end
    self.settings.auto_sync = on
    G_reader_settings:saveSetting(SETTINGS_KEY, self.settings)
    G_reader_settings:flush()
    self:registerEvents()
    if on then
        if self.in_reader then self:requestProgressPull(true, not quiet, "auto_enabled") end
    else
        UIManager:unschedule(self.periodic_push_task)
        self.periodic_push_scheduled = false
        self.page_update_counter = 0
        if self.in_reader then self:requestProgressPush(true, not quiet, "auto_disabled") end
    end
    return true
end

function BookOrbit:registerEvents()
    if not self.in_reader then
        self.onNetworkConnected = self.settings.auto_sync and self._onNetworkConnected or nil
        return
    end
    self.onPageUpdate = self.settings.auto_sync and self._onPageUpdate or nil -- Aleph: only while on
    if self.settings.auto_sync then
        self.onCloseDocument = self._onCloseDocument
        self.onResume = self._onResume
        self.onSuspend = self._onSuspend
        self.onNetworkConnected = self._onNetworkConnected
        self.onNetworkDisconnecting = self._onNetworkDisconnecting
    else
        self.onCloseDocument = nil
        self.onResume = nil
        self.onSuspend = nil
        self.onNetworkConnected = nil
        self.onNetworkDisconnecting = nil
    end
end

function BookOrbit:onCloseWidget()
    self.closed = true
    instances[self] = nil
    if self.periodic_push_task then
        UIManager:unschedule(self.periodic_push_task)
        self.periodic_push_task = nil
    end
    if self.lifecycle_retry_task then
        UIManager:unschedule(self.lifecycle_retry_task)
        self.lifecycle_retry_task = nil
    end
end

-- Real teardown, unlike document close: the sweep is a module singleton that
-- deliberately outlives a reader session, but nothing should keep scheduling
-- chunks or hold the statistics connection into a shutdown.
-- Returns nothing on purpose: a truthy return would consume the broadcast.
function BookOrbit:tearDownBackgroundWork()
    BookOrbitSweep.cancel("teardown")
end

BookOrbit.onPowerOff = BookOrbit.tearDownBackgroundWork
BookOrbit.onReboot = BookOrbit.tearDownBackgroundWork

return BookOrbit
