--[[--
The widget dashboard, installed over the Home screen (aleph_browser.lua).

Draws the board for the current page: a header (greeting, date, device
status, search and menu), the packed grid of widget tiles, and a footer that
moves between the pages. Swipes and page-turn keys flip pages too.

Every tile is one InputContainer, so a change refreshes only that tile's
rectangle. Widgets record the regions a tap can land on while they paint, so
a tap goes to exactly what was drawn there: a cover, a stepper, a button. A
D-pad press is a tap at the focused tile's centre, which lands on the tile's
own action.
]]

local Device = require("device")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local NetworkMgr = require("ui/network/manager")
local T = require("ffi/util").template
local _ = require("aleph_gettext")

local BoardData = require("aleph_board_data")
local BoardEdit = require("aleph_board_edit")
local BoardLayout = require("aleph_board_layout")
local BoardMetrics = require("aleph_board_metrics")
local BoardStore = require("aleph_board_store")
local BoardUI = require("aleph_board_ui")
local BoardWidgets = require("aleph_board_widgets")

local INK = BoardMetrics.INK
local px, lh1 = BoardMetrics.px, BoardMetrics.lh1
local text, runs, vstack, hstack, flex, space, icon = BoardUI.text, BoardUI.runs, BoardUI.vstack, BoardUI.hstack, BoardUI.flex, BoardUI.space, BoardUI.icon

local BoardHost = {}

-- --------------------------------------------------------------- tiles
local BoardTile = InputContainer:extend{
    item = nil,
    menu = nil,
    hits = nil,
}

function BoardTile:init()
    self.ges_events = {
        TapSelect = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } },
        HoldSelect = { GestureRange:new{ ges = "hold", range = function() return self.dimen end } },
    }
end

function BoardTile:actionAt(pos)
    if pos and self.hits then
        for index = #self.hits, 1, -1 do
            local area = self.hits[index]
            if area.dimen and pos:intersectWith(area.dimen) then return area.action end
        end
    end
    return self.item.action
end

function BoardTile:onTapSelect(_, ges)
    local action = self:actionAt(ges and ges.pos)
    if action then self.menu:boardRun(action, self) end
    return true
end

-- The action of a hit area drawn under `pos`, if any (no fallback).
function BoardTile:hitAt(pos)
    if pos and self.hits then
        for index = #self.hits, 1, -1 do
            local area = self.hits[index]
            if area.dimen and pos:intersectWith(area.dimen) then return area.action end
        end
    end
end

-- Holding a book's cover opens its page. Holding any other part of a widget
-- starts editing the board with that widget selected.
function BoardTile:onHoldSelect(_, ges)
    local menu = self.menu
    if not menu:boardEditing() then
        local pos = ges and ges.pos
        -- A plain region (a library cell) acts as one hit area; a board tile
        -- only counts the covers drawn inside it.
        local action = self.item.index == nil and self:actionAt(pos) or self:hitAt(pos)
        if action and menu.boardHoldBook and menu:boardHoldBook(action) then return true end
        if self.item.index then menu:boardEnterEdit(self.item.index) end
    end
    return true
end

-- A clock widget's place on the board: it remembers where it was last
-- painted on the screen, so the minute redraw can put a new tile there and
-- refresh only that rectangle (boardRefreshMinuteTiles).
local TileSlot = WidgetContainer:extend{}
function TileSlot:getSize() return self[1]:getSize() end
function TileSlot:paintTo(bb, x, y)
    local size = self[1]:getSize()
    self.dimen = Geom:new{ x = x, y = y, w = size.w, h = size.h }
    self.on_screen = rawequal(bb, Device.screen.bb)
    self[1]:paintTo(bb, x, y)
end

-- -------------------------------------------------------------- context
function BoardHost:boardHasLight()
    return Device:hasFrontlight()
end

function BoardHost:boardLandscape()
    local m = BoardMetrics.get()
    return m.w > m.h
end

function BoardHost:boardPages(cols)
    return BoardStore.pages(self.settings, cols, self:boardHasLight(), self:boardLandscape())
end

-- The names of the pages on screen, in order: a Stats or Library starter puts
-- a different page first.
function BoardHost:boardPageNames(cols)
    if self.board_edit then return BoardStore.pageNames(self.board_edit.pages) end
    return BoardStore.pageNames(self:boardPages(cols))
end

-- The pages Home turns through: every page while customizing, else the
-- pages with widgets (an emptied page is skipped, not shown blank).
function BoardHost:boardShownPages()
    if self.board_edit then
        local all = {}
        for index = 1, #self.board_edit.pages do all[index] = index end
        return all
    end
    local cols = self._board_geometry and self._board_geometry.cols or BoardLayout.columnsFor(BoardMetrics.layoutW())
    local ok, shown = pcall(function() return BoardStore.shownPages(self:boardPages(cols), self:boardPage()) end)
    if ok and type(shown) == "table" and #shown > 0 then return shown end
    local all = {}
    for index = 1, self:boardPageCount() do all[index] = index end
    return all
end

-- 1.4.20: how many pages Home has (four, and those the reader added).
function BoardHost:boardPageCount()
    if self.board_edit and self.board_edit.pages then return math.max(1, #self.board_edit.pages) end
    local cols = self._board_geometry and self._board_geometry.cols or BoardLayout.columnsFor(BoardMetrics.layoutW())
    local ok, pages = pcall(function() return self:boardPages(cols) end)
    return ok and BoardStore.count(pages) or BoardStore.PAGE_COUNT
end

-- The page shown next to `page` going `delta` (1 or -1), or nil.
function BoardHost:boardNextPage(page, delta)
    local shown = self:boardShownPages()
    local best
    for _i, index in ipairs(shown) do
        if delta > 0 and index > page and (not best or index < best) then best = index end
        if delta < 0 and index < page and (not best or index > best) then best = index end
    end
    return best
end

-- The page shown, kept on the dashboard context so going into a book and
-- back returns to the same page.
function BoardHost:boardPage()
    local context = self.current_context or {}
    local page = tonumber(context.board_page) or 1
    return math.max(1, math.min(self:boardPageCount(), page))
end

function BoardHost:boardHeader(d, w, mode, page_name)
    local box = px(44)
    local tap_pad = math.floor((box - px(24)) / 2)
    local function iconButton(name, action, nudge)
        local btn = hstack({ w = box, h = box }, { flex(0), icon(name, px(23), { sw = 2 }), flex(0) })
        return BoardUI.hit(btn, action), nudge
    end
    if mode == "edit" then
        -- Aleph modification, 2026-11-19: the Done button is a button, not
        -- text over the wallpaper: drawn without the text colour and outline
        -- of "Text over the wallpaper".
        local done = BoardUI.withInk(nil, function()
            local done_inner = hstack({ h = px(40) }, { space(px(20), 1), text(_("Done"), { s = 15, b = true, col = INK.white }), space(px(20), 1) })
            return BoardUI.hit(BoardUI.box({ w = done_inner:getSize().w, h = px(40), radius = px(20), bg = INK.black }, done_inner), { kind = "edit-done" })
        end)
        local tw = w - done:getSize().w - px(12)
        local edit_page = self.board_edit and self.board_edit.pages[self:boardPage()]
        local hidden = edit_page and edit_page.hidden and #edit_page.hidden or 0
        local hint = hidden > 0
            and T(_.ngettext("%1 widget does not fit at this interface size", "%1 widgets do not fit at this interface size", hidden), hidden)
            or _("Tap a widget to move, resize or remove it")
        return hstack({ w = w, h = px(64) }, {
            vstack({ w = tw }, {
                text(T(_("Edit %1"), page_name), { s = 22, b = true, w = tw }),
                text(hint, { s = 13, col = INK.g4, w = tw }),
            }),
            space(px(12), 1),
            done,
        })
    end
    local status = BoardUI.statusCluster(d)
    local search = iconButton("search", { kind = "search" })
    local menu = iconButton("menu", { kind = "menu" })
    local right_w = status:getSize().w + px(6) + 2 * box - tap_pad
    local tw = w - right_w
    local function fits(parts) return runs(parts, { s = 13 }):getSize().w <= tw end
    local parts
    if d.online or not d.stale then
        parts = { { t = d.date_long } }
    else
        -- Offline: the date gives way first, then when it was saved.
        local offline = { t = _("Offline"), b = true, col = INK.black }
        local saved = { t = d.updated and (", " .. T(_("saved %1"), d.updated)) or "" }
        parts = { { t = d.date_long .. " · " }, offline, saved }
        if not fits(parts) then parts = { offline, saved } end
        if not fits(parts) then parts = { offline } end
    end
    local sub = runs(parts, { s = 13, col = INK.g4, w = tw })
    -- A long greeting steps down to 18 before it is cut.
    local greet_s = BoardUI.fitSize(d.greeting, { s = 22, b = true }, tw, 18)
    return hstack({ w = w + tap_pad, h = px(64) }, {
        vstack({ w = tw }, { text(d.greeting, { s = greet_s, b = true, w = tw }), sub }),
        status,
        space(px(6), 1),
        search,
        menu,
    })
end

function BoardHost:boardFooter(w, page, mode)
    local fh = px(40)
    local names = self:boardPageNames(self._board_geometry and self._board_geometry.cols or BoardLayout.columnsFor(BoardMetrics.layoutW()))
    local function chev(name, enabled, delta)
        local btn = hstack({ w = px(44), h = fh }, { flex(0), icon(name, px(20), { sw = 2.5, col = enabled and "black" or "gb" }), flex(0) })
        return BoardUI.hit(btn, enabled and { kind = "page", delta = delta } or { kind = "noop" })
    end
    local dot_items = {}
    for _i, index in ipairs(self:boardShownPages()) do
        table.insert(dot_items, BoardUI.dot(px(7), index == page, { off = INK.g8 }))
    end
    local dots = hstack({ gap = px(6) }, dot_items)
    if mode == "edit" and self.board_edit and self.board_edit.placing then
        -- 1.4.69: placing a widget: what to do, Let it flow, Cancel.
        local edit = self.board_edit
        local items = edit.pages[page] and edit.pages[page].items or {}
        local it = items[edit.placing]
        local built = BoardUI.withInk(nil, function()
            local function pill(label, ic, action, dark)
                local inner = hstack({ h = px(38), gap = px(6) }, { space(px(6), 1), icon(ic, px(16), { col = dark and "white" or "black", sw = 2.5 }),
                    text(label, { s = 14, b = true, col = dark and INK.white or INK.black }), space(px(10), 1) })
                local border = math.max(1, px(1.5))
                return BoardUI.hit(BoardUI.box({ w = inner:getSize().w + (dark and 0 or 2 * border), h = px(38), radius = px(19), bg = dark and INK.black or INK.white,
                    border = dark and 0 or border, border_col = INK.black }, dark and inner or hstack({ w = inner:getSize().w, h = px(38) - 2 * border }, { inner })), action)
            end
            return { it and it.at and pill(_("Let it flow"), "undo-2", { kind = "edit-unpin" }) or false,
                pill(_("Cancel"), "x", { kind = "edit-place-cancel" }, true) }
        end)
        local hint = text(_("Tap where it should go"), { s = 13, b = true, w = math.max(px(60), w - (built[1] and built[1]:getSize().w or 0) - built[2]:getSize().w - px(24)), lines = 2 })
        return hstack({ w = w, h = fh, gap = px(8) }, { hint, flex(0), built[1] or space(1, 1), built[2] })
    end
    if mode == "edit" then
        -- Aleph modification, 2026-11-19: the buttons (Add widget, the
        -- wallpaper) are drawn without the text colour and outline of "Text
        -- over the wallpaper"; the page name and Pages keep them.
        local border = math.max(1, px(1.5))
        local built = BoardUI.withInk(nil, function()
            local add_inner = hstack({ h = px(38), gap = px(8) },
                { space(px(6), 1), icon("plus", px(17), { col = "white", sw = 2.75 }), text(_("Add widget"), { s = 14, b = true, col = INK.white }), space(px(10), 1) })
            local add_b = BoardUI.hit(BoardUI.box({ w = add_inner:getSize().w, h = px(38), radius = px(19), bg = INK.black }, add_inner), { kind = "edit-add" })
            -- Beside it, the wallpaper (aleph_wallpaper.lua).
            local wall_inner = hstack({ h = px(38), gap = px(8) }, { space(px(6), 1), icon("plus", px(17), { sw = 2.75 }), text(_("Add wallpaper"), { s = 14, b = true }), space(px(10), 1) })
            local wall_b = BoardUI.hit(BoardUI.box({ w = wall_inner:getSize().w + 2 * border, h = px(38), radius = px(19), bg = INK.white, border = border, border_col = INK.black },
                hstack({ w = wall_inner:getSize().w, h = px(38) - 2 * border }, { wall_inner })), { kind = "edit-wallpaper" })
            local wall_i = BoardUI.hit(BoardUI.box({ w = px(38), h = px(38), radius = px(19), bg = INK.white, border = border, border_col = INK.black },
                hstack({ w = px(38) - 2 * border, h = px(38) - 2 * border }, { flex(0), icon("image", px(17), { sw = 2.25 }), flex(0) })), { kind = "edit-wallpaper" })
            return { add_b, wall_b, wall_i }
        end)
        local add, wall, wall_icon = built[1], built[2], built[3]
        local side = px(120)
        local function pagesButton(with_label)
            local items = { flex(0), icon("layout-grid", px(16), { sw = 2.25 }) }
            if with_label then items[#items + 1] = text(_("Pages"), { s = 13, b = true }) end
            return BoardUI.hit(hstack({ w = with_label and side or px(44), h = fh, gap = px(4) }, items), { kind = "edit-pages" })
        end
        -- Everything on one line when it fits; at a large interface size the
        -- page name and the word "Pages" go first, then the wallpaper
        -- button keeps only its icon, so Pages is never pushed off screen.
        local function need(left, mid_w, right) return left + mid_w + right + 2 * px(4) end
        local addw, wallw, dotw = add:getSize().w, wall:getSize().w, dots:getSize().w
        if need(side, addw + px(10) + wallw, side) <= w then
            return hstack({ w = w, h = fh }, {
                hstack({ w = side, gap = px(8) }, { dots, text(names[page], { s = 13, b = true, w = side - dotw - px(8), data = true }) }),
                flex(0), add, space(px(10), 1), wall, flex(0),
                pagesButton(true),
            })
        end
        if need(dotw, addw + px(10) + wallw, px(44)) <= w then
            return hstack({ w = w, h = fh }, { dots, flex(0), add, space(px(10), 1), wall, flex(0), pagesButton(false) })
        end
        return hstack({ w = w, h = fh }, { dots, flex(0), add, space(px(10), 1), wall_icon, flex(0), pagesButton(false) })
    end
    return hstack({ w = w, h = fh }, {
        flex(0),
        chev("chevron-left", self:boardNextPage(page, -1) ~= nil, -1), space(px(6), 1),
        dots, space(px(6), 1), space(px(4), 1), space(px(6), 1),
        text(names[page], { s = 13, b = true }), space(px(6), 1),
        chev("chevron-right", self:boardNextPage(page, 1) ~= nil, 1),
        flex(0),
    })
end

-- Default tap action for each widget type. Widgets that draw their own
-- buttons (Resume, steppers, covers) route those taps themselves.
function BoardHost:boardItemAction(item, d)
    local t = item.type
    local lead = d.continue_reading[1]
    local tap_resumes = self.settings.board_tap_resumes ~= false
    if t == "hero" or t == "forecast" then
        if lead then return { kind = "book", book = lead, resume = tap_resumes, list = { label = _("Continue reading"), books = d.continue_reading } } end
        return { kind = "books", params = { sort = "title" }, title = _("All books") }
    elseif t == "also" then
        return { kind = "books", params = { sort = "recently_read", readStatus = "reading" }, title = _("In progress") }
    elseif t == "highlight" and d.highlight then
        return { kind = "highlight", highlight = d.highlight }
    elseif t == "shelf" then
        local source = item.props and item.props.source
        return { kind = "shelf", source = source, props = item.props }
    elseif t == "link" then
        return { kind = "link", link = item.props and item.props.link }
    elseif t == "sync" then
        return { kind = "sync-status" }
    elseif t == "yearago" and d.year_ago and d.year_ago.here then
        return { kind = "detail", book_id = d.year_ago.book.id }
    elseif t == "word" and d.word then
        return { kind = "lookup", word = d.word.word }
    elseif t == "chapters" and lead then
        return { kind = "book", book = lead, resume = tap_resumes, list = { label = _("Continue reading"), books = d.continue_reading } }
    elseif t == "silverfish" then
        return { kind = "silverfish" }
    elseif t == "weather" then
        return { kind = "weather" }
    elseif t == "picture" then
        -- 1.4.83: Change picture, Fill / Whole (aleph_picture_widget.lua).
        return { kind = "picture", id = item.props and item.props.id }
    elseif t == "cweb" then
        return { kind = "cweb" }
    elseif t == "battery" then
        -- The breakdown (1.4.15, aleph_battery_page.lua).
        return { kind = "battery" }
    elseif t == "booksheet" then
        -- Opens The Booksheet (1.4.5).
        return { kind = "booksheet" }
    elseif t == "olympus" then
        -- Opens the Olympus game.
        return { kind = "olympus" }
    elseif t == "games" then
        -- A tap beside the games: which games, and their icons.
        return { kind = "games-settings" }
    elseif t == "streak" then
        -- Reading insights (readinginsights.koplugin), when it is installed.
        return { kind = "insights", view = "streak" }
    elseif t == "heatmap" then
        return { kind = "insights", view = "habits" }
    elseif t == "goalpace" then
        -- 1.4.18: the Reading goal page: the books the goal counts, to check
        -- and correct (aleph_goal_page.lua). It opened the finished shelf.
        return { kind = "goal-list" }
    elseif t == "week" or t == "today" then
        -- Its popup has the yearly reading goal and today among all time.
        return { kind = "insights", view = "insights" }
    elseif t == "time_read" or t == "books_pages" then
        return { kind = "insights", view = "insights" }
    elseif t == "hours_total" or t == "month_ring" then
        -- Reading insights opens on all time.
        return { kind = "insights", view = "insights" }
    elseif t == "records" or t == "dna" or t == "diversity" then
        return { kind = "insights", view = "records" }
    elseif t == "goals" or t == "goal_day" or t == "goal_pages" or t == "goal_week" or t == "goal_month" then
        -- Where the goals are set.
        return { kind = "goal-settings" }
    elseif t == "hours" then
        -- Reading habits has the time of day breakdown.
        return { kind = "insights", view = "habits" }
    elseif t == "bingo" then
        return { kind = "bingo" }
    elseif t == "rhythm" or t == "challenge" then
        return { kind = "insights", view = "streak" }
    elseif t == "projection" then
        return { kind = "shelf", source = "finished", props = { source = "finished" } }
    elseif t == "calendar" then
        return { kind = "insights", view = "streak" }
    elseif t == "dust" then
        local dust = d.dust
        if dust and dust.book then return { kind = "detail", book_id = dust.book.id } end
    end
    return nil
end

function BoardHost:boardBuildTile(ctx, item, w, h, edit)
    local frame, hits = BoardUI.collectHits(function() return BoardWidgets.tile(ctx, item, w, h) end)
    return BoardTile:new{
        dimen = Geom:new{ w = w, h = h },
        item = item,
        menu = self,
        -- In edit mode a tap selects the widget, whatever is drawn under it.
        hits = not edit and hits or nil,
        frame,
    }
end

-- A tappable region that is not a widget tile: the header, the footer, the
-- edit bar, a sheet.
function BoardHost:boardRegion(build, action)
    local widget, hits = BoardUI.collectHits(build)
    local size = widget:getSize()
    return BoardTile:new{
        dimen = Geom:new{ w = size.w, h = size.h },
        item = { action = action },
        menu = self,
        hits = hits,
        widget,
    }
end

-- ---------------------------------------------------------- edit overlays
local SIZE_ORDER = { "S", "M", "L", "W", "XL" }
local SIZE_LABELS = { S = "S", M = "M", L = "L", W = function() return _("Wide") end, XL = "XL" }

local function sizeLabel(code)
    local l = SIZE_LABELS[code]
    return type(l) == "function" and l() or l
end

-- Aleph modification, 2026-11-20: the selected widget's colours, in place
-- of its bar: Default (its own colour), then each family as a swatch, the
-- one chosen ringed; its name on the left. Two rows if one is too wide.
function BoardHost:boardColourBar(item, g)
    local BoardColour = require("aleph_board_colour")
    local bar_h = px(52)
    local d = px(28)
    local ring = math.max(2, px(2.5))
    local chosen = type(item.colour) == "string" and BoardColour.FAM[item.colour] and item.colour or nil
    -- Aleph modification, 2026-11-21: or a colour from the wheel.
    local custom = BoardColour.isHex(item.colour) and item.colour or nil
    local function swatch(fam_name, hex)
        local on = chosen == fam_name
        local disc = BoardUI.circle(d, { border = math.max(1, px(1)), border_col = INK.white, bg = BoardColour.paint(hex) }, space(1, 1))
        local cell = on and BoardUI.circle(d + 2 * ring + px(2), { border = ring, border_col = INK.white, bg = INK.black }, disc) or disc
        return BoardUI.hit(hstack({ w = d + 2 * ring + px(2), h = bar_h }, { flex(0), cell, flex(0) }), { kind = "edit-colour-set", fam = fam_name })
    end
    local own = BoardColour.keyFor(item.type, item.props)
    local default_hex = BoardColour.FAM[BoardColour.HUE[own] or "blue"] and BoardColour.FAM[BoardColour.HUE[own] or "blue"].ink or BoardColour.FAM.blue.ink
    local function defaultPill()
        local label = text(_("Default"), { s = 12, b = true, col = (chosen or custom) and INK.white or INK.black })
        local w = label:getSize().w + d + px(16)
        local inner = hstack({ h = px(32), gap = px(5) }, { space(px(3), 1),
            BoardUI.circle(px(16), { border = math.max(1, px(1)), border_col = INK.white, bg = BoardColour.paint(default_hex) }, space(1, 1)), label })
        return BoardUI.hit(hstack({ h = bar_h }, { space(px(4), 1), BoardUI.box({ w = w, h = px(32), radius = px(16), bg = not (chosen or custom) and INK.white or nil,
            border = (chosen or custom) and math.max(1, px(1)) or 0, border_col = INK.g8 }, inner), space(px(4), 1) }), { kind = "edit-colour-set" })
    end
    local function back()
        return BoardUI.hit(hstack({ h = bar_h }, { space(px(8), 1), icon("check", px(19), { col = "white", sw = 2.5 }), space(px(10), 1) }), { kind = "edit-colour" })
    end
    local name = text(chosen and BoardColour.choiceName(chosen) or custom or _("Default"), { s = 11, b = true, col = INK.gb, data = custom ~= nil })
    local swatches = {}
    for _i, c in ipairs(BoardColour.CHOICES) do swatches[#swatches + 1] = swatch(c.fam, BoardColour.FAM[c.fam].ink) end
    -- The wheel: any colour. Ringed with the colour picked on it, if one was.
    do
        local inside = custom and BoardUI.circle(d, { border = math.max(1, px(1)), border_col = INK.white, bg = BoardColour.paint(custom) }, space(1, 1))
            or BoardUI.circle(d, { border = math.max(1, px(1)), border_col = INK.white, bg = INK.black }, icon("palette", px(18), { col = "white", sw = 2.25 }))
        local cell = custom and BoardUI.circle(d + 2 * ring + px(2), { border = ring, border_col = INK.white, bg = INK.black }, inside) or inside
        swatches[#swatches + 1] = BoardUI.hit(hstack({ w = d + 2 * ring + px(2), h = bar_h }, { flex(0), cell, flex(0) }), { kind = "edit-colour-wheel" })
    end
    local function row(list) return hstack({ h = bar_h, gap = px(2) }, list) end
    local head = { space(px(10), 1), name, space(px(8), 1), defaultPill() }
    local one = {}
    for _i, v in ipairs(head) do one[#one + 1] = v end
    for _i, s in ipairs(swatches) do one[#one + 1] = s end
    one[#one + 1] = back()
    local inner = row(one)
    if inner:getSize().w > g.w - px(8) then
        local first, second = {}, {}
        for _i, v in ipairs(head) do first[#first + 1] = v end
        for i, sw in ipairs(swatches) do if i <= 6 then first[#first + 1] = sw else second[#second + 1] = sw end end
        second[#second + 1] = back()
        inner = vstack({ align = "center" }, { row(first), row(second) })
    end
    local w, h = inner:getSize().w + px(8), inner:getSize().h
    local outer = 2
    return BoardUI.overlay(w + 2 * outer, h + 2 * outer, {
        { widget = BoardUI.rect(w + 2 * outer, h + 2 * outer, INK.white, px(12) + outer) },
        { widget = BoardUI.box({ w = w, h = h, radius = px(12), bg = INK.black }, hstack({ w = w, h = h }, { flex(0), inner, flex(0) })), x = outer, y = outer },
    })
end

function BoardHost:boardEditBar(item, index, g)
    if self.board_edit and self.board_edit.colour_open then return self:boardColourBar(item, g) end
    local bar_h = px(52)
    -- Aleph modification, 2026-11-20: without their names (icons only) when
    -- the bar with them would be wider than the screen.
    local compact = false
    local function button(name, label, action)
        local inner = compact and icon(name, px(21), { col = "white", sw = 2.25 }) or vstack({ align = "center" }, {
            icon(name, px(19), { col = "white", sw = 2.25 }),
            space(nil, px(2)),
            text(label, { s = 11, b = true, col = INK.white }),
        })
        return BoardUI.hit(hstack({ h = bar_h }, { space(px(compact and 8 or 10), 1), inner, space(px(compact and 8 or 10), 1) }), action)
    end
    local function divider()
        return BoardUI.rect(math.max(1, px(1)), px(30), INK.g5)
    end
    -- 1.4.79: the move bar (Settings > Home > Move with arrows; mdgalati's design): ← ↑ ↓ → | Page | Auto | ✓.
    if self.board_edit and self.board_edit.moving == index then
        local function arrow(name, dx, dy)
            return BoardUI.hit(hstack({ h = bar_h }, { space(px(8), 1), icon(name, px(21), { col = "white", sw = 2.5 }), space(px(8), 1) }),
                { kind = "edit-step", dx = dx, dy = dy })
        end
        local function build()
            return hstack({ h = bar_h, gap = px(2) }, {
                space(px(6) - px(2), 1),
                arrow("arrow-left", -1, 0), arrow("arrow-up", 0, -1), arrow("arrow-down", 0, 1), arrow("arrow-right", 1, 0),
                divider(),
                button("layout-grid", _("Page"), { kind = "edit-page" }),
                button("undo-2", _.pgettext("Home widget", "Auto"), { kind = "edit-unpin" }),
                button("check", _("Done"), { kind = "edit-move-done" }),
                space(px(6) - px(2), 1),
            })
        end
        local inner = build()
        if inner:getSize().w > g.w - px(8) then
            compact = true
            inner = build()
        end
        local w, h = inner:getSize().w, inner:getSize().h
        local ring = px(2)
        return BoardUI.overlay(w + 2 * ring, h + 2 * ring, {
            { widget = BoardUI.rect(w + 2 * ring, h + 2 * ring, INK.white, px(12) + ring) },
            { widget = BoardUI.box({ w = w, h = h, radius = px(12), bg = INK.black }, inner), x = ring, y = ring },
        })
    end
    -- 1.4.16: width and height steppers instead of the S/M/L sizes
    -- (after mdgalati, GitHub issue 15). A button the widget's limits rule
    -- out is drawn faint; it still answers, to say why.
    local min_w, max_w, min_h, max_h = BoardEdit.limits(item, g.cols)
    local cur_w, cur_h = math.min(item.cw, g.cols), item.rh
    local function stepper(dim, label, value, lo, hi)
        local function step(name, delta, on)
            local col = on and "white" or "g6"
            local b = BoardUI.box({ w = px(30), h = px(30), radius = px(6), border = math.max(1, px(1)), border_col = on and INK.g8 or INK.g5 },
                hstack({ w = px(30) - 2 * math.max(1, px(1)), h = px(30) - 2 * math.max(1, px(1)) }, { flex(0), icon(name, px(15), { col = col, sw = 2.5 }), flex(0) }))
            return BoardUI.hit(b, { kind = "edit-dim", dim = dim, delta = delta })
        end
        local num = text(tostring(value), { s = 15, b = true, col = INK.white, w = px(22), align = "center", data = true })
        local parts = {}
        -- Narrow screens: an arrow for width or height instead of the word.
        if compact then parts[#parts + 1] = icon(dim == "w" and "arrow-left-right" or "arrow-up-down", px(16), { col = "white", sw = 2.25 })
        else parts[#parts + 1] = text(label, { s = 11, b = true, col = INK.gb }) end
        parts[#parts + 1] = step("minus", -1, value > lo)
        parts[#parts + 1] = num
        parts[#parts + 1] = step("plus", 1, value < hi)
        return hstack({ h = bar_h, gap = px(4) }, parts)
    end
    -- 1.4.53: the steppers unless Settings > Home > Standard widget sizes is
    -- on; then each widget's own sizes (S, M, L, Wide, XL), as before 1.4.16.
    local free = not (self.settings and self.settings.standard_sizes == true)
    local function sizeButtons()
        local entry = BoardEdit.entryFor(item)
        local current = BoardEdit.sizeCode(item, g.cols)
        local segs = { text(_("Size"), { s = 11, b = true, col = INK.gb }) }
        local offered = {}
        for _i, code in ipairs(entry and entry.sizes or { current }) do offered[code] = true end
        local seen_dims = {}
        for _i, code in ipairs(SIZE_ORDER) do
            local cw, rh = BoardLayout.sizeDims(code, g.cols)
            local dims = cw .. "x" .. rh
            if offered[code] and not seen_dims[dims] then
                seen_dims[dims] = true
                local on = cw == math.min(item.cw, g.cols) and rh == item.rh
                local label = text(sizeLabel(code), { s = 13, b = true, col = on and INK.black or INK.white })
                local sw = math.max(px(30), label:getSize().w + 2 * px(6))
                local seg = BoardUI.box({ w = sw, h = px(30), radius = px(6), bg = on and INK.white or nil, border = on and 0 or math.max(1, px(1)), border_col = INK.g8 },
                    hstack({ w = sw - (on and 0 or 2 * math.max(1, px(1))), h = px(30) - (on and 0 or 2 * math.max(1, px(1))) }, { flex(0), label, flex(0) }))
                segs[#segs + 1] = BoardUI.hit(seg, { kind = "edit-size", code = code })
            end
        end
        return hstack({ h = bar_h, gap = px(5) }, { space(px(8) - px(5), 1), unpack(segs) })
    end
    local function sizeControls()
        if not free then return sizeButtons() end
        return hstack({ h = bar_h, gap = px(10) }, {
            space(px(8) - px(10), 1),
            stepper("w", _("Width"), cur_w, min_w, max_w),
            stepper("h", _("Height"), cur_h, min_h, max_h),
        })
    end
    local function buttonsBefore()
        -- 1.4.79: Settings > Home > Move widgets freely: one Move button
        -- (the move bar) instead of Earlier and Later.
        if self.settings and self.settings.move_bar == true then
            return { button("move", _.pgettext("Home widget", "Move"), { kind = "edit-move-start" }) }
        end
        -- 1.4.95: as in BookOrbit: Earlier and Later only (1.4.69's Place,
        -- a tap on the page, is gone; free movement is the setting's).
        return { button("chevron-left", _("Earlier"), { kind = "edit-move", delta = -1 }),
            button("chevron-right", _("Later"), { kind = "edit-move", delta = 1 }) }
    end
    local function buttonsAfter()
        return {
            button("layout-grid", _("Page"), { kind = "edit-page" }),
            -- Aleph modification, 2026-11-20: its colour, on a colour screen.
            require("aleph_board_colour").on(self._board_ctx) and button("palette", _("Colour"), { kind = "edit-colour" }) or false,
            button("x", _("Remove"), { kind = "edit-remove", index = index }),
        }
    end
    -- One row: every button and the steppers.
    local function build()
        local row = { space(px(6) - px(2), 1) }
        for _i, b in ipairs(buttonsBefore()) do row[#row + 1] = b end
        row[#row + 1] = divider()
        row[#row + 1] = sizeControls()
        row[#row + 1] = space(px(8), 1)
        row[#row + 1] = divider()
        for _i, b in ipairs(buttonsAfter()) do row[#row + 1] = b end
        row[#row + 1] = space(px(6) - px(2), 1)
        return hstack({ h = bar_h, gap = px(2) }, row)
    end
    -- 1.4.16: two rows, the buttons with their names over the steppers, when
    -- one row is too wide (most e-readers): the names are kept.
    local function buildTwo()
        local row = { space(px(6) - px(2), 1) }
        for _i, b in ipairs(buttonsBefore()) do row[#row + 1] = b end
        row[#row + 1] = divider()
        for _i, b in ipairs(buttonsAfter()) do row[#row + 1] = b end
        row[#row + 1] = space(px(6) - px(2), 1)
        local top = hstack({ h = bar_h, gap = px(2) }, row)
        local bottom = sizeControls()
        local w = math.max(top:getSize().w, bottom:getSize().w + px(16))
        return vstack({ w = w }, {
            hstack({ w = w, h = bar_h }, { flex(0), top, flex(0) }),
            hstack({ w = w }, { flex(0), BoardUI.rect(w - px(24), math.max(1, px(1)), INK.g4), flex(0) }),
            hstack({ w = w, h = bar_h }, { flex(0), bottom, flex(0) }),
        })
    end
    local room = g.w - px(8)
    local inner = build()
    if inner:getSize().w > room then inner = buildTwo() end
    if inner:getSize().w > room then
        compact = true
        inner = build()
    end
    local w, h = inner:getSize().w, inner:getSize().h
    local ring = px(2)
    return BoardUI.overlay(w + 2 * ring, h + 2 * ring, {
        { widget = BoardUI.rect(w + 2 * ring, h + 2 * ring, INK.white, px(12) + ring) },
        { widget = BoardUI.box({ w = w, h = h, radius = px(12), bg = INK.black }, inner), x = ring, y = ring },
    })
end

-- ------------------------------------------------------------ the sheet
function BoardHost:boardPreview(ctx, entry, box_w, box_h, g)
    -- Previews are drawn at the narrowest real column (132dp, a 6" panel),
    -- so a preview never shows a widget smaller than any board does.
    local unit = px(132)
    local cw, rh = BoardLayout.sizeDims(entry.sizes[1], 4)
    local pw = cw == 1 and unit or cw * unit + (cw - 1) * px(10)
    local ph = rh * unit + (rh - 1) * px(10)
    local scale = math.min(1, (box_h - px(16)) / ph, (box_w - px(20)) / pw)
    local sw, sh = math.floor(pw * scale + 0.5), math.floor(ph * scale + 0.5)
    local item = { type = entry.type, cw = cw, rh = rh, chrome = entry.chrome or "line", props = entry.props }
    local key = "preview:" .. entry.type .. ":" .. tostring(entry.props and (entry.props.source or entry.props.link or entry.props.animal) or "") .. ":" .. pw .. "x" .. ph .. ":" .. sw
    local shot = BoardUI.snapshot(key, pw, ph, sw, sh, function()
        return BoardWidgets.tile({ d = ctx.d, tiles = "outline", colour = ctx.colour, menu = self }, item, pw, ph)
    end)
    return BoardUI.box({ w = box_w, h = box_h, radius = px(12), bg = INK.ge }, hstack({ w = box_w, h = box_h }, { flex(0), shot, flex(0) }))
end

-- A card's caption in the Add a widget sheet: the name with its sizes beside
-- it, the description under them. look.stacked is set (and stays set) once
-- a name does not fit beside its sizes: every caption then puts them under.
local function sheetCaption(entry, card_w, look)
    local chips = {}
    for _i, code in ipairs(entry.sizes) do
        local label = text(sizeLabel(code), { s = 11, b = true, col = INK.g3 })
        table.insert(chips, BoardUI.box({ w = label:getSize().w + 2 * px(5), h = label:getSize().h, radius = px(4), border = math.max(1, px(1)), border_col = INK.g8 },
            hstack({ w = label:getSize().w + 2 * px(5) - 2 * math.max(1, px(1)) }, { flex(0), label, flex(0) })))
    end
    local chip_row = hstack({ gap = px(4) }, chips)
    local name_w = card_w - chip_row:getSize().w - px(6)
    local name_s = BoardUI.fitSize(entry.name(), { s = 14, b = true }, name_w, 12)
    -- A name that does not fit beside its sizes even at 12 takes the
    -- line, with the sizes under it, and then so does every name so the
    -- cards line up on every tab.
    if text(entry.name(), { s = name_s, b = true }):getSize().w > name_w then look.stacked = true end
    local name_row
    if not look.stacked then
        name_row = BoardUI.spread(card_w, text(entry.name(), { s = name_s, b = true, w = name_w }), chip_row)
    else
        local s2 = BoardUI.fitSize(entry.name(), { s = 14, b = true }, card_w, 11)
        name_row = vstack({ w = card_w }, { text(entry.name(), { s = s2, b = true, w = card_w }), space(nil, px(4)), chip_row })
    end
    return vstack({ w = card_w }, {
        space(nil, px(6)),
        name_row,
        space(nil, px(6)),
        text(entry.desc(), { s = 12, col = INK.g4, lines = 2, w = card_w }),
    })
end

-- Rows are as tall as their tallest caption (a description can take two
-- lines). Every widget's caption is measured, not just this tab's, so
-- each tab keeps the same rows and cards per page.
local function sheetCaptionHeight(caption)
    local text_h = 0
    local measured = BoardEdit.LIBRARY
    for _i, entry in ipairs(measured) do
        local sample = caption(entry)
        if sample.free then sample:free() end
    end
    for _i, entry in ipairs(measured) do
        local sample = caption(entry)
        text_h = math.max(text_h, sample:getSize().h)
        if sample.free then sample:free() end
    end
    return text_h
end

-- The tabs across the top of the sheet, the chosen one underlined.
local function sheetTabs(edit, w)
    local tabs = {}
    for _i, tab in ipairs(BoardEdit.TABS) do
        local on = tab.id == edit.sheet_tab
        local label = text(tab.label(), { s = 14, b = on, col = on and INK.black or INK.g4 })
        table.insert(tabs, BoardUI.hit(vstack({ w = label:getSize().w, h = px(40) }, {
            flex(0), label, flex(0), on and BoardUI.rect(label:getSize().w, px(3), INK.black) or space(nil, px(3)),
        }), { kind = "sheet-tab", tab = tab.id }))
    end
    local tab_row = vstack({ w = w }, {
        hstack({ w = w, h = px(40), gap = px(BoardMetrics.layoutW() < 560 and 16 or 22), valign = "bottom" }, tabs),
        BoardUI.rect(w, math.max(1, px(1)), INK.gb),
    })
    return tab_row
end

-- The page arrows and "1 of 3" at the foot of the sheet.
local function sheetPager(edit, pager_h, pages, w)
    local function chev(name, enabled, delta)
        local b = hstack({ w = px(44), h = pager_h }, { flex(0), icon(name, px(22), { sw = 2.5, col = enabled and "black" or "gb" }), flex(0) })
        return BoardUI.hit(b, enabled and { kind = "sheet-page", delta = delta } or { kind = "noop" })
    end
    local pager = vstack({ w = w }, {
        BoardUI.rect(w, math.max(1, px(0.75)), INK.gc),
        hstack({ w = w, h = pager_h - math.max(1, px(0.75)), gap = px(18) }, {
            flex(0), chev("chevron-left", edit.sheet_page > 1, -1),
            text(T(_("%1 of %2"), edit.sheet_page, pages), { s = 13, b = true }),
            chev("chevron-right", edit.sheet_page < pages, 1), flex(0),
        }),
    })
    return pager
end

-- The cards of this page, in rows.
local function sheetGrid(card, cols_n, entries, first, gap, rows_fit, vgap)
    local grid_rows = {}
    for r = 0, rows_fit - 1 do
        local cards = {}
        for c = 0, cols_n - 1 do
            local entry = entries[first + r * cols_n + c]
            if entry then table.insert(cards, card(entry)) end
        end
        if #cards > 0 then
            if #grid_rows > 0 then table.insert(grid_rows, space(nil, vgap)) end
            table.insert(grid_rows, hstack({ gap = gap, valign = "top" }, cards))
        end
    end
    return grid_rows
end

function BoardHost:boardSheet(ctx, g, screen_w, screen_h)
    local edit = self.board_edit
    local sheet_h = math.floor(screen_h * 0.7 + 0.5)
    local mx = g.mx
    local w = screen_w - 2 * mx
    local pad = px(18)
    local entries, new_count = {}, 0
    for _i, entry in ipairs(BoardEdit.LIBRARY) do
        if entry.new then new_count = new_count + 1 end
        if (edit.sheet_tab == "new" and entry.new) or entry.tab == edit.sheet_tab then table.insert(entries, entry) end
    end
    local tab_row = sheetTabs(edit, w)
    local cols_n = BoardMetrics.layoutW() >= 700 and 3 or 2
    local gap = px(14)
    local card_w = math.floor((w - (cols_n - 1) * gap) / cols_n)
    local preview_h
    local look = { stacked = false }
    local function caption(entry) return sheetCaption(entry, card_w, look) end
    local function card(entry)
        return BoardUI.hit(vstack({ w = card_w }, {
            self:boardPreview(ctx, entry, card_w, preview_h, g),
            caption(entry),
        }), { kind = "sheet-add", entry = entry })
    end
    local head_h = pad + lh1(20) + lh1(13) + px(10) + px(40) + math.max(1, px(1)) + px(16)
    local pager_h = px(52)
    -- Rows are as tall as their tallest caption (a description can take two
    -- lines). Every widget's caption is measured, not just this tab's, so
    -- each tab keeps the same rows and cards per page.
    local text_h = sheetCaptionHeight(caption)
    local vgap = px(16)
    -- As many rows as fit with previews at least 80dp tall, the previews then
    -- grown to fill the sheet (up to a little taller than a card is wide), so
    -- a larger interface size leaves no band of empty sheet under the last
    -- row.
    local grid_h = sheet_h - head_h - pager_h
    local rows_fit = math.max(1, math.floor((grid_h + vgap) / (px(80) + text_h + vgap)))
    local preview_max = math.max(px(150), math.floor(card_w * 1.2))
    preview_h = math.max(px(64), math.min(preview_max, math.floor((grid_h + vgap) / rows_fit - vgap - text_h)))
    local per_page = rows_fit * cols_n
    local pages = math.max(1, math.ceil(#entries / per_page))
    edit.sheet_page = math.min(edit.sheet_page or 1, pages)
    local first = (edit.sheet_page - 1) * per_page + 1
    local grid_rows = sheetGrid(card, cols_n, entries, first, gap, rows_fit, vgap)
    local pager = sheetPager(edit, pager_h, pages, w)
    local close = BoardUI.hit(BoardUI.circle(px(40), { border = math.max(1, px(1.5)), bg = INK.white }, icon("x", px(20), { sw = 2.5 })), { kind = "sheet-close" })
    local title = vstack({}, {
        text(_("Add a widget"), { s = 20, b = true }),
        text(T(_("%1 widgets · %2 new"), #BoardEdit.LIBRARY, new_count), { s = 13, col = INK.g4 }),
    })
    local body = vstack({ w = screen_w, h = sheet_h, pad = { pad, mx, 0, mx } }, {
        BoardUI.spread(w, title, close),
        space(nil, px(10)),
        tab_row,
        space(nil, px(16)),
        vstack({ w = w }, grid_rows),
        flex(0),
        pager,
    })
    local line = math.max(1, px(2))
    local r = px(18)
    return BoardUI.overlay(screen_w, sheet_h + line, {
        { widget = BoardUI.rect(screen_w, sheet_h + line + r, INK.black, r) },
        { widget = BoardUI.rect(screen_w, sheet_h + r, INK.white, r), y = line },
        { widget = body, y = line },
    })
end

-- ----------------------------------------------------------- first run
function BoardHost:boardBuildScreen(ctx, g, page, screen_w, screen_h, opts)
    opts = opts or {}
    local d = ctx.d
    local edit = not opts.snapshot and self.board_edit or nil
    local packed
    if edit then
        packed = BoardLayout.pack(edit.pages[page].items, g.cols, { max_rows = BoardLayout.maxRows(g) })
        -- 1.4.69: while placing a widget, a row more when there is room.
        if edit.placing then packed.rows = BoardEdit.placingRows(g, packed.rows) end
        packed.row_h = math.min(g.max_row, BoardLayout.rowHeight(g, packed.rows))
        packed.grid_h = packed.rows * packed.row_h + math.max(0, packed.rows - 1) * g.gap
    else
        local pages
        if opts.preset then
            pages = BoardStore.starterPages(g.cols, opts.preset, self:boardHasLight(), self:boardLandscape())
        else
            pages = self:boardPages(g.cols)
        end
        packed = BoardLayout.fitPage(g, pages[page].base, pages[page].extras)
    end
    local tiles = {}
    local layers = {}
    local rows = {}
    local selected
    local Wallpaper = require("aleph_wallpaper")
    local wall = Wallpaper.config(self.settings)
    for index, item in ipairs(packed.placed) do
        local tw = BoardLayout.spanWidth(g, item.x, item.cw)
        local th = item.rh * packed.row_h + (item.rh - 1) * g.gap
        local x, y = BoardLayout.cellX(g, item.x), item.y * (packed.row_h + g.gap)
        local placed = {}
        for k, v in pairs(item) do placed[k] = v end
        placed.index = index
        -- A tap opens the widget's usual page, or what was chosen for it
        -- (Settings > Widget actions).
        placed.action = edit and { kind = "edit-select", index = index }
            or require("aleph_actions").tapFor(item, self:boardItemAction(item, d))
        local tile = self:boardBuildTile(ctx, placed, tw, th, edit ~= nil)
        local slot
        if not edit and not opts.snapshot and BoardWidgets.MINUTE_TYPES[item.type] then
            slot = TileSlot:new{ tile }
            tile = slot
        end
        -- Over a wallpaper, at the widget opacity chosen (aleph_wallpaper.lua).
        if wall and wall.widgets < 0.999 then tile = Wallpaper.Veil:new{ op = wall.widgets, tile } end
        if edit and edit.selected == index then
            -- The selection ring: white, then black, outside the tile.
            local r = px(12)
            table.insert(layers, { widget = BoardUI.rect(tw + 2 * px(6), th + 2 * px(6), INK.black, r + px(6)), x = x - px(6), y = y - px(6) })
            table.insert(layers, { widget = BoardUI.rect(tw + 2 * px(3), th + 2 * px(3), INK.white, r + px(3)), x = x - px(3), y = y - px(3) })
            selected = { item = placed, index = index, x = x, y = y, w = tw, h = th }
        end
        table.insert(tiles, { tile = tile, item = placed, x = x, y = y, w = tw, h = th, slot = slot })
        table.insert(layers, { widget = tile, x = x, y = y })
        rows[item.y + 1] = rows[item.y + 1] or {}
        table.insert(rows[item.y + 1], tile)
    end
    if edit and edit.placing then
        -- 1.4.69: every cell of the page is a place to tap; the free ones
        -- are drawn as dashed-looking frames, the widget being placed is
        -- ringed, and nothing else answers until it is placed or Cancel.
        local cell_r = px(8)
        for r = 0, packed.rows - 1 do
            for c = 0, g.cols - 1 do
                local cx, cy = BoardLayout.cellX(g, c), r * (packed.row_h + g.gap)
                local cw_ = BoardLayout.spanWidth(g, c, 1)
                local used = packed.occ and packed.occ[r] and packed.occ[r][c]
                local look = used and BoardUI.space(cw_, packed.row_h)
                    or BoardUI.box({ w = cw_, h = packed.row_h, radius = cell_r, border = math.max(1, px(1.5)), border_col = INK.g6 },
                        hstack({ w = cw_ - 2 * math.max(1, px(1.5)), h = packed.row_h - 2 * math.max(1, px(1.5)) }, { flex(0), icon("plus", px(18), { sw = 2, col = "g5" }), flex(0) }))
                local cell = self:boardRegion(function() return look end, { kind = "edit-place", x = c, y = r })
                table.insert(layers, { widget = cell, x = cx, y = cy })
            end
        end
    elseif edit then
        local badge = px(26)
        for _i, entry in ipairs(tiles) do
            local b = self:boardRegion(function()
                return BoardUI.circle(badge, { border = math.max(1, px(1.5)), bg = INK.white }, icon("x", px(15), { sw = 3 }))
            end, { kind = "edit-remove", index = entry.item.index })
            table.insert(layers, { widget = b, x = entry.x - px(7), y = entry.y - px(7) })
            -- 1.4.69: a widget with a place of its own shows a pin.
            if entry.item.pinned then
                local pin = BoardUI.circle(badge, { border = math.max(1, px(1.5)), bg = INK.black }, icon("pin", px(14), { sw = 2.5, col = "white" }))
                table.insert(layers, { widget = pin, x = entry.x + entry.w - badge + px(7), y = entry.y - px(7) })
            end
        end
        -- The Add widget sheet covers the bottom of the board; the bar for the
        -- selected widget comes back when it closes.
        if selected and not edit.sheet then
            local bar = self:boardRegion(function() return self:boardEditBar(selected.item, selected.index, g) end, { kind = "noop" })
            local bw, bh = bar:getSize().w, bar:getSize().h
            local left = math.max(0, math.min(g.w - bw, selected.x + math.floor((selected.w - bw) / 2)))
            local top = BoardLayout.editBarTop(selected.y, selected.h, bh, px(12), g.avail)
            packed.grid_h = math.max(packed.grid_h, top + bh)
            table.insert(layers, { widget = bar, x = left, y = top })
        end
    end
    local grid = BoardUI.overlay(g.w, packed.grid_h, layers)
    local mode = edit and "edit" or "normal"
    -- Over a wallpaper, Home's own text in the colour chosen for it, or the
    -- one the picture behind it needs (aleph_wallpaper.lua, inkFor).
    local ink_head, ink_foot
    if wall then
        local head_h, foot_h = px(64), px(40)
        ink_head = Wallpaper.inkFor(wall, screen_w, screen_h, g.top, g.top + head_h)
        ink_foot = Wallpaper.inkFor(wall, screen_w, screen_h, screen_h - g.bottom - foot_h, screen_h - g.bottom)
    end
    local header = self:boardRegion(function()
        return BoardUI.withInk(ink_head, function() return self:boardHeader(d, g.w, mode, self:boardPageNames(g.cols)[page]) end)
    end)
    local footer = self:boardRegion(function()
        return BoardUI.withInk(ink_foot, function() return self:boardFooter(g.w, page, mode) end)
    end)
    local board = vstack({ w = screen_w, h = screen_h, pad = { g.top, g.mx, g.bottom, g.mx } }, {
        header,
        space(nil, g.header_gap),
        grid,
        flex(g.footer_gap),
        footer,
    })
    if wall then
        board = BoardUI.overlay(screen_w, screen_h, {
            { widget = Wallpaper.Wall:new{ w = screen_w, h = screen_h, conf = wall } },
            { widget = board },
        })
    end
    if not opts.snapshot then
        -- Aleph modification, 2026-11-18: memory left and the widgets on the
        -- page, in crash.log, to tell what happened if the device slows down
        -- (aleph_mem.lua).
        pcall(function()
            local types = {}
            for _i, entry in ipairs(tiles) do types[#types + 1] = entry.item.type end
            local Mem = require("aleph_mem")
            require("logger").info("Aleph: Home page " .. tostring(page) .. " built, " .. Mem.summary() .. ": " .. table.concat(types, ", "))
            -- 1.4.89: KOReader's Cover browser starts its covers for the file
            -- browser under Home now; Aleph's optional work waits a moment
            -- (then for that process, aleph_job.lua).
            pcall(function() require("aleph_job").quietFor(6) end)
            -- Aleph modification, 2026-11-19 (1.2.51): memory low: what is
            -- no longer used is given back now, not when Lua next gets to it.
            pcall(function() require("aleph_startup").homeBuilt() end)
            Mem.relieve("after Home page " .. tostring(page), { collect_later = true })
            Mem.afterBuild()
        end)
        self._board_tiles = tiles
        self._board_header = header
        self._board_origin = { x = g.mx, y = g.top + g.header_h + g.header_gap }
    end
    return board, rows, packed
end

-- The clock widgets drawn again for a new minute, in place: each gets a new
-- tile in its slot. Returns the rectangles to refresh (none when the page
-- has no clock widget), or nil when it cannot be done in place (a clock not
-- on the screen yet): then the page is built again.
function BoardHost:boardRefreshMinuteTiles(now)
    local ctx = self._board_ctx
    local rects = {}
    local entries = {}
    for _i, entry in ipairs(self._board_tiles or {}) do
        if BoardWidgets.MINUTE_TYPES[entry.item.type] then
            local slot = entry.slot
            if not (slot and slot.on_screen and slot.dimen and slot[1]) then return nil end
            entries[#entries + 1] = entry
        end
    end
    if #entries == 0 then return rects end
    if not (ctx and ctx.d) then return nil end
    BoardData.tickTime(ctx.d, now)
    for _i, entry in ipairs(entries) do
        local slot = entry.slot
        local fresh = self:boardBuildTile(ctx, entry.item, entry.w, entry.h, false)
        local old = slot[1]
        slot[1] = fresh
        if old and old.free then old:free() end
        rects[#rects + 1] = slot.dimen:copy()
    end
    return rects
end

function BoardHost:boardAdjustLight(what, delta)
    if not BoardData.adjustLight(what, delta) then return end
    for _i, entry in ipairs(self._board_tiles or {}) do
        if entry.item.type == "light" then self:boardRefreshTile(entry) end
    end
end

function BoardHost:boardToggleWifi()
    if NetworkMgr:isWifiOn() then
        NetworkMgr:toggleWifiOff(function() self:updateItems(nil, true) end)
    else
        NetworkMgr:toggleWifiOn(function() self:updateItems(nil, true) end)
    end
end

-- ------------------------------------------------------------ sources
-- The shelves and names the board's pages show, so a refresh fetches only
-- what some widget will draw.

function BoardHost.install(Host)
    BoardEdit.install(Host)
    for name, fn in pairs(BoardHost) do
        if name ~= "install" and type(fn) == "function" then Host[name] = fn end
    end
end

return BoardHost
