-- Aleph modification, 2026-12-07 (1.4.18): the Reading goal page, after
-- mdgalati's idea (GitHub issue 16): see and correct what the yearly goal
-- counted.
--[[--
A tap on Goal pace opens it. It lists every book the year's goal counts,
with the day it was finished, then the books marked not to count. A tap on a
book offers:

  Change the finished day   a book finished in late December but marked in
                            January. On the device the day is written into
                            the book's own settings (Local:setFinishedDay),
                            where KOReader keeps it, so it stays and Aleph
                            sync takes it to the other e-reader.
  Don't count it / Count it again   it stays a finished book; only the goal
                            leaves it out (re-reads, short stories, books
                            given up but marked finished)
  Remove from the record    a book no longer on the device (as on its page)

At the foot (1.4.94: and Year in books, aleph_year_books.lua): Add a book read elsewhere (paper books, library audiobooks:
title, author and day), and Folders not counted (articles saved as EPUBs,
KOReader's Wallabag and News downloader folders): their books are never on
the record, and those already there are taken off.

A book the other e-reader finished (Aleph sync) can be left out of the count
here; its day is changed on that e-reader.
]]

local Device = require("device")
local UIManager = require("ui/uimanager")
local T = require("ffi/util").template
local _ = require("aleph_gettext")
local try = require("aleph_try").call

local BoardMetrics = require("aleph_board_metrics")
local BoardUI = require("aleph_board_ui")
local MenuPage = require("aleph_menu_page")
local MenuUI = require("aleph_menu_ui")

local INK = BoardMetrics.INK
local px = BoardMetrics.px
local text, vstack, hstack, space, flex = BoardUI.text, BoardUI.vstack, BoardUI.hstack, BoardUI.space, BoardUI.flex

local Page = {}

local function Log() return require("aleph_finished_log") end

local function authorsOf(a)
    if type(a) == "table" then return table.concat(a, ", ") end
    if type(a) == "string" then return (a:gsub("\n", ", ")) end
    return ""
end

local function dayLabel(day)
    local y, m, d = tostring(day or ""):match("^(%d+)-(%d+)-(%d+)")
    if not y then return tostring(day or "") end
    local t = os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 }
    local ok, s = pcall(function() return require("aleph_dates").dayMonthYear(t) end)
    return ok and s or day
end

-- The year's books as rows: { key, title, authors, day, where, book, entry,
-- off, other, manual, counted }. Sorted newest first.
function Page.items(lib, year)
    local yf = lib:yearFinished(year)
    local L = Log()
    local out = {}
    for _i, b in ipairs(yf.done) do
        local key = L.goalKey(b)
        local where
        if b.source == "reread" then where = _("Read again")
        elseif b.source == "manual" then where = _("Added by hand")
        elseif b.source == "goodreads" then where = _("From Goodreads")
        elseif b.removed then where = _("Not on this device")
        -- 1.4.57: an entry of the record kept from an earlier copy of the
        -- file (1.4.22), shown as the book on the device: said so, since that
        -- book itself may not be marked Finished (a reader could not tell why
        -- it counted). Its sheet offers Remove from the record.
        elseif b.record_entry then where = _("Kept from an earlier copy of the file") end
        out[#out + 1] = { key = key, title = b.title or "?", authors = authorsOf(b.authors), day = b.finishedOn,
            where = where, book = (not b.removed and not b.reread and not b.record_entry) and b or nil,
            off = (b.removed or b.reread or b.record_entry) and true or false, reread = b.source == "reread",
            manual = b.source == "manual", counted = L.counts(key), src = b }
    end
    for _i, e in ipairs(yf.elsewhere) do
        local key = e.md5 and ("md5:" .. e.md5) or nil
        -- 1.4.23: a title the other e-reader has not sent yet, said so.
        out[#out + 1] = { key = key, title = e.title or _("Title not known yet"), authors = authorsOf(e.authors), day = e.done,
            where = T(_("On %1"), tostring(e.label or _("the other e-reader"))), other = true, counted = L.counts(key), src = e }
    end
    table.sort(out, function(a, b)
        if a.day ~= b.day then return tostring(a.day) > tostring(b.day) end
        return a.title < b.title
    end)
    local counted, uncounted = {}, {}
    for _i, it in ipairs(out) do
        if it.counted then counted[#counted + 1] = it else uncounted[#uncounted + 1] = it end
    end
    return counted, uncounted
end

-- ------------------------------------------------------------------ choose
local function sheet(title, buttons)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    local rows = {}
    for _i, b in ipairs(buttons) do
        rows[#rows + 1] = { { text = b[1], callback = function() UIManager:close(dialog); b[2]() end } }
    end
    local function show()
        dialog = ButtonDialog:new{ title = title, buttons = rows }
        UIManager:show(dialog)
    end
    local shown = false
    try(function() require("aleph_dialog_sheet").capture(show, { title = title }); shown = true end)
    if not shown then show() end
end

-- A day from KOReader's date picker (year, month, day), or typed.
function Page.pickDay(title, day, on_day)
    local y, m, d = tostring(day or os.date("%Y-%m-%d")):match("^(%d+)-(%d+)-(%d+)")
    local ok = pcall(function()
        UIManager:show(require("ui/widget/datetimewidget"):new{
            year = tonumber(y), month = tonumber(m), day = tonumber(d),
            year_min = 1900, year_max = tonumber(os.date("%Y")) + 1,
            title_text = title, ok_text = _("Save"),
            callback = function(time)
                on_day(string.format("%04d-%02d-%02d", time.year, time.month, time.day))
            end,
        })
    end)
    if ok then return end
    require("aleph_input").prompt{ title = title, text = day or os.date("%Y-%m-%d"), hint = "YYYY-MM-DD", ok_label = _("Save"),
        on_ok = function(text)
            text = tostring(text or ""):match("^%s*(%d%d%d%d%-%d%d%-%d%d)%s*$")
            if text then on_day(text) end
        end }
end

local function toast(msg, icon)
    try(function() require("aleph_toast").show(msg, { icon = icon or "check" }) end)
end

-- ------------------------------------------------------------------- page
local function turn(page, delta)
    local to = math.max(1, math.min(page.count or 1, (page.index or 1) + delta))
    if to == page.index then return end
    page.index = to
    page:refresh(Device:hasEinkScreen() and "partial" or "ui")
end

local function row(w, it, index)
    local sub = dayLabel(it.day)
    if it.authors ~= "" then sub = it.authors .. " · " .. sub end
    if it.where then sub = sub .. " · " .. it.where end
    return MenuUI.row(w, { label = it.title, data = true, sub = sub, sub_data = true, chevron = true, h = 60,
        action = { kind = "goal-book", index = index } })
end

local function build(page, sw, sh)
    local lib = page.lib
    local counted, uncounted = Page.items(lib, page.year)
    page.rows = {}
    for _i, it in ipairs(counted) do page.rows[#page.rows + 1] = it end
    for _i, it in ipairs(uncounted) do page.rows[#page.rows + 1] = it end
    local goal = tonumber(lib.settings and lib.settings.year_goal) or 12
    local mx = MenuUI.mx()
    local w = sw - 2 * mx
    local iw = MenuUI.rowsIn(w)
    local top, bottom = px(6), px(8)
    local header = MenuUI.pageHeader(w, _("Reading goal"), { sub = T(_("%1 of %2 books in %3"), #counted, goal, page.year) })
    local add = BoardUI.hit(MenuUI.pill(_("Add a book"), { icon = "plus", s = 14, h = 40 }), { kind = "goal-add" })
    local fold = BoardUI.hit(MenuUI.pill(_("Folders not counted"), { icon = "folder-open", kind = "outline", s = 14, h = 40 }), { kind = "goal-folders" })
    -- 1.4.94: Year in books (aleph_year_books.lua), beside Folders not counted.
    local year = BoardUI.hit(MenuUI.pill(_("Year in books"), { icon = "sparkles", kind = "outline", s = 14, h = 40 }), { kind = "goal-year" })
    -- Side by side, or one over the other when the words are long; in the
    -- middle (1.4.21: they sat on the left).
    local foot
    local g = px(10)
    local function line(list)
        local l = { flex(0) }
        for i, x in ipairs(list) do
            if i > 1 then l[#l + 1] = space(g, 1) end
            l[#l + 1] = x
        end
        l[#l + 1] = flex(0)
        return hstack({ w = w }, l)
    end
    local aw, fw, yw = add:getSize().w, fold:getSize().w, year:getSize().w
    if aw + fw + yw + 2 * g <= w then
        foot = line({ add, fold, year })
    elseif fw + yw + g <= w then
        foot = vstack({ w = w }, { line({ add }), space(nil, px(8)), line({ fold, year }) })
    else
        foot = vstack({ w = w }, {
            line({ add }), space(nil, px(8)), line({ fold }), space(nil, px(8)), line({ year }),
        })
    end
    local room = sh - top - bottom - header:getSize().h - px(10) - foot:getSize().h - px(10) - px(40)
    -- Rows, in pages: the counted books, then "Not counted".
    local blocks = {}
    for i, it in ipairs(page.rows) do
        if i == #counted + 1 then
            blocks[#blocks + 1] = { label = true, w = MenuUI.label(w, _("Not counted")) }
        end
        blocks[#blocks + 1] = { w = row(iw, it, i) }
    end
    if #page.rows == 0 then
        blocks[1] = { w = text(T(_("No books finished in %1 yet."), page.year), { s = 14, col = INK.g4, w = w }) }
    end
    local pages, cur, used = {}, {}, 0
    for _i, b in ipairs(blocks) do
        local h = b.w:getSize().h + (b.label and px(14) or MenuUI.hair())
        if #cur > 0 and used + h > room then pages[#pages + 1] = cur; cur, used = {}, 0 end
        cur[#cur + 1] = b
        used = used + h
    end
    if #cur > 0 then pages[#pages + 1] = cur end
    page.count = math.max(1, #pages)
    page.index = math.max(1, math.min(page.index or 1, page.count))
    local items, group = {}, {}
    local function flush()
        if #group > 0 then items[#items + 1] = MenuUI.group(w, group); group = {} end
    end
    for _i, b in ipairs(pages[page.index] or {}) do
        if b.label then
            flush()
            items[#items + 1] = space(nil, px(10))
            items[#items + 1] = b.w
            items[#items + 1] = space(nil, px(4))
        else
            group[#group + 1] = b.w
        end
    end
    flush()
    items[#items + 1] = flex(0)
    local pager = page.count > 1 and require("aleph_text_pages").pager(w, page.index, page.count) or space(nil, px(40))
    return vstack({ w = sw, h = sh, pad = { top, mx, bottom, mx }, top = true }, {
        header, space(nil, px(10)),
        vstack({ w = w, h = room }, items),
        space(nil, px(10)), foot, space(nil, px(8)), pager,
    })
end

local function changed(page)
    page.changed = true
    if not page.closed then page:refresh() end
end

local function bookActions(page, it)
    local L = Log()
    local buttons = {}
    if not it.other then
        buttons[#buttons + 1] = { _("Change the finished day"), function()
            Page.pickDay(it.title, it.day, function(day)
                local done
                if it.book then done = page.lib:setFinishedDay(it.book, day)
                else done = L.setFinished(it.key, day) end
                if done then
                    if day:sub(1, 4) ~= page.year then toast(T(_("Now counted in %1."), day:sub(1, 4))) end
                    changed(page)
                end
            end)
        end }
    end
    if it.key then
        buttons[#buttons + 1] = it.counted
            and { _("Don't count it"), function() L.setCounted(it.key, false); changed(page) end }
            or { _("Count it again"), function() L.setCounted(it.key, true); changed(page) end }
    end
    if it.off then
        buttons[#buttons + 1] = { it.reread and _("Remove this read") or _("Remove from the record"), function()
            require("aleph_confirm").show{
                title = it.title,
                -- 1.4.21: an extra read goes; the book's other reads stay.
                text = it.reread and _("Remove this read? The book's other reads still count.")
                    or _("Remove this book from the record of finished books? It no longer counts for any year."),
                ok_label = _("Remove"),
                on_ok = function() if L.forget(it.key) then changed(page) end end,
            }
        end }
    end
    if it.other then
        buttons[#buttons + 1] = { _("Its day is changed on the e-reader that finished it"), function() end }
    end
    sheet(it.title, buttons)
end

-- 1.4.21: a book on this device read again (Aleph's library as a book
-- picker, as for Olympus), on the day it was finished this time.
local function addReread(page)
    local plugin = page.plugin
    local function onPath(path)
        local book
        for _i, b in ipairs(page.lib.books or {}) do if b.path == path then book = b end end
        if not book then return end
        Page.pickDay(book.title or "", os.date("%Y-%m-%d"), function(day)
            if Log().addReread(book, day) then
                toast(T(_("Added: %1"), book.title or ""))
                changed(page)
            end
        end)
    end
    if not (plugin and plugin.pickBook and plugin:pickBook{ title = _("Which book did you read again?"), all = true, on_pick = onPath }) then
        toast(_("The library could not be opened to choose a book."), "info")
    end
end

local function addElsewhere(page)
    local Input = require("aleph_input")
    Input.prompt{ title = _("Book read elsewhere: title"), ok_label = _("Next"), on_ok = function(title)
        title = tostring(title or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if title == "" then return end
        Input.prompt{ title = _("Author (or leave empty)"), ok_label = _("Next"), on_ok = function(author)
            Page.pickDay(_("The day you finished it"), os.date("%Y-%m-%d"), function(day)
                if Log().addManual(title, author, day) then
                    toast(T(_("Added: %1"), title))
                    changed(page)
                end
            end)
        end }
    end }
end

local function addBook(page)
    sheet(_("Add a book"), {
        { _("A book on this device, read again"), function() addReread(page) end },
        { _("A book read elsewhere (paper, audiobook)"), function() addElsewhere(page) end },
    })
end

local function folders(page)
    local L = Log()
    local buttons = {}
    for _i, dir in ipairs(L.skipFolders()) do
        buttons[#buttons + 1] = { T(_("Count again: %1"), dir), function()
            L.setSkipFolder(dir, false)
            changed(page)
        end }
    end
    buttons[#buttons + 1] = { _("Add a folder…"), function()
        local home = G_reader_settings:readSetting("home_dir") or "/"
        UIManager:show(require("ui/widget/pathchooser"):new{
            select_directory = true, select_file = false, path = home,
            onConfirm = function(path)
                local n = L.setSkipFolder(path, true)
                toast(n > 0 and T(_.ngettext("Folder not counted. 1 book taken off the record.", "Folder not counted. %1 books taken off the record.", n), n)
                    or _("Folder not counted."))
                changed(page)
            end,
        })
    end }
    sheet(_("Books in these folders are never counted (articles, Wallabag, News downloader)."), buttons)
end

Page._build = build -- tests

-- lib: Aleph's local library (aleph_local.lua). on_change: run once after
-- the page closes if anything changed (Home's data is made again).
-- plugin: Aleph's plugin (its book picker, Board:pickBook).
function Page.open(lib, on_change, plugin)
    local page = MenuPage:new{
        name = "aleph_goal",
        index = 1,
        lib = lib,
        plugin = plugin,
        year = os.date("%Y"),
        build = build,
        on_action = function(page, action)
            local k = action.kind
            if k == "page" then turn(page, action.delta)
            elseif k == "goal-book" then
                local it = page.rows and page.rows[action.index]
                if it then bookActions(page, it) end
            elseif k == "goal-add" then addBook(page)
            elseif k == "goal-folders" then folders(page)
            elseif k == "goal-year" then
                -- 1.4.94: the books the goal counts this year.
                local counted = Page.items(page.lib, page.year)
                require("aleph_year_books").open(page.lib, page.year, counted)
            end
            return true
        end,
        on_swipe = function(page, ges)
            if ges.direction == "west" then turn(page, 1) return true end
            if ges.direction == "east" then turn(page, -1) return true end
            return false
        end,
        on_page_key = function(page, delta) turn(page, delta) end,
        on_close = function(page)
            if page.changed then
                try(function() lib:touch() end)
                if on_change then on_change() end
            end
        end,
    }
    UIManager:show(page, "ui")
    return page
end

return Page
