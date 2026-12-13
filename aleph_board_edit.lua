-- Modified for Aleph, 2026-11-07. Unofficial local-only fork. See NOTICE.
--[[--
Customizing the widget dashboard.

Hold any widget (or choose Customize dashboard in the menu) to edit. A tap
selects a widget and shows its bar: Earlier, Later (1.4.95: they make the page's
widgets flow in order again), Size, Page and Remove; or Move (Settings > Home >
Move widgets freely).
There is no dragging, so editing works on e-ink and on D-pad devices alike.
Add widget opens a sheet of live previews.

The first edit turns the starter layout into the reader's own pages for this
column count. Every change is checked against the board's smallest row
height before it is kept, so a page can never hold more than fits.
]]

local T = require("ffi/util").template
local _ = require("aleph_gettext")

local BoardLayout = require("aleph_board_layout")
local BoardMetrics = require("aleph_board_metrics")
local BoardStore = require("aleph_board_store")

local px = BoardMetrics.px

local BoardEdit = {}

-- The widgets a reader can add. Sizes are the codes in BoardLayout.sizeDims;
-- the first is the size a new widget gets.
BoardEdit.LIBRARY = {
    { type = "forecast", name = function() return _("Finish forecast") end,
        desc = function() return _("When your book ends at your pace") end, sizes = { "M", "S", "L" }, tab = "reading",
        new = true },
    { type = "heatmap", name = function() return _("Year in reading") end, desc = function() return _("One square a day for a whole year") end, sizes = { "XL", "L" }, tab = "stats", new = true },
    -- Aleph modification, 2026-11-20: after the Reading Log plugin's charts.
    { type = "time_read", name = function() return _("Time read") end, desc = function() return _("The hours you read each month this year") end, sizes = { "XL", "L" }, tab = "stats", new = true },
    { type = "books_pages", name = function() return _("Books and pages") end, desc = function() return _("Books finished and pages read each month this year") end, sizes = { "XL", "L" }, tab = "stats", new = true },
    { type = "goalpace", name = function() return _("Goal pace") end, desc = function() return _("Ahead or behind on your yearly goal") end, sizes = { "M", "S" }, tab = "stats", new = true },
    { type = "light", name = function() return _.pgettext("Frontlight", "Light") end, desc = function() return _("Brightness and warmth steppers") end, sizes = { "M", "S" }, tab = "device", new = true },
    { type = "word", name = function() return _("Word of the day") end, desc = function() return _("A word you looked up, in context") end, sizes = { "M", "L" }, tab = "reading", new = true },
    { type = "cweb", name = function() return require("aleph_cweb").label(_("Calibre-Web")) end, desc = function() return require("aleph_cweb").label(_("Browse and download books from your Calibre-Web")) end, sizes = { "S", "M" }, tab = "library", new = true },
    { type = "games", name = function() return _("Games") end, desc = function() return _("Your installed games, a tap away") end, sizes = { "M", "S", "W", "L" }, tab = "device", new = true },
    -- 1.4.5: The Booksheet's headlines (aleph_booksheet.lua; GitHub issue 12).
    { type = "booksheet", name = function() return "The Booksheet" end, desc = function() return _("Book news headlines from The Booksheet") end, sizes = { "L", "M", "XL" }, tab = "reading", new = true },
    -- 1.4.15: Battery (after mdgalati, GitHub issue 14; aleph_battery.lua).
    { type = "battery", name = function() return _("Battery") end, desc = function() return _("Battery left, and what drains it") end, sizes = { "M", "S", "L" }, tab = "device", new = true },
    { type = "olympus", name = function() return "Olympus" end, desc = function() return _("Your Olympus companion, in colour") end, sizes = { "M", "L" }, tab = "device", new = true },
    { type = "toggles", name = function() return _("Quick settings") end,
        desc = function() return _("Wi-Fi, light, night mode and more: you choose the buttons") end,
        sizes = { "M", "S" }, tab = "device", new = true },
    -- Aleph modification, 2026-11-18: daily, weekly, monthly and yearly goals.
    { type = "goals", name = function() return _("Goals") end, desc = function() return _("Today, this week, this month and this year") end, sizes = { "L", "M" }, tab = "stats", new = true },
    { type = "goal_day", name = function() return _("Daily goal") end, desc = function() return _("Minutes read today") end, sizes = { "S", "M" }, tab = "stats", new = true },
    { type = "month_ring", name = function() return _("Month ring") end, desc = function() return _("Every day of the month as a bar round a ring") end, sizes = { "M", "L" }, tab = "stats", new = true },
    { type = "goal_pages", name = function() return _("Daily pages goal") end, desc = function() return _("Pages read today, against your goal") end, sizes = { "S", "M" }, tab = "stats", new = true },
    { type = "goal_week", name = function() return _("Weekly goal") end, desc = function() return _("Days read this week") end, sizes = { "S", "M" }, tab = "stats", new = true },
    { type = "goal_month", name = function() return _("Monthly goal") end, desc = function() return _("Books finished this month") end, sizes = { "S", "M" }, tab = "stats", new = true },
    -- Aleph modification, 2026-11-18: after BookOrbit's (aleph_more_stats.lua).
    { type = "challenge", name = function() return _("Monthly challenge") end, desc = function() return _("One challenge a month, chosen for how you read") end, sizes = { "M", "S" }, tab = "stats", new = true },
    { type = "rhythm", name = function() return _("Reading rhythm") end, desc = function() return _("The last 14 days, and how steady you are") end, sizes = { "M", "W", "L" }, tab = "stats", new = true },
    { type = "hours_total", name = function() return _("Hours read") end, desc = function() return _("All the hours you have read on this device") end, sizes = { "S", "M" }, tab = "stats", new = true },
    { type = "projection", name = function() return _("Year projection") end, desc = function() return _("Books, pages and hours by the end of the year") end, sizes = { "M", "L" }, tab = "stats", new = true },
    { type = "diversity", name = function() return _("Diversity score") end, desc = function() return _("How widely you read: genres, authors, eras, languages") end, sizes = { "L", "M" }, tab = "stats", new = true },
    { type = "bingo", name = function() return _("Book bingo") end, desc = function() return _("A card of reading challenges, filled as you finish books") end, sizes = { "L", "XL", "M" }, tab = "stats", new = true },
    { type = "dna", name = function() return _("Reading DNA") end, desc = function() return _("What kind of reader you are, in five traits") end, sizes = { "L", "M" }, tab = "stats", new = true },
    { type = "records", name = function() return _("Reading records") end, desc = function() return _("Your longest and average sessions") end, sizes = { "L", "M" }, tab = "stats", new = true },
    { type = "hours", name = function() return _("When you read") end, desc = function() return _("Your reading by hour of the day") end, sizes = { "M", "L" }, tab = "stats", new = true },
    { type = "shelf", name = function() return _("Finished this year") end,
        desc = function() return _("Covers of the books you finished") end, sizes = { "L", "XL" }, tab = "stats",
        new = true, props = { source = "finished" } },
    { type = "shelf", name = function() return _("Pick back up") end,
        desc = function() return _("Books you put down a while ago") end, sizes = { "XL", "L" }, tab = "library",
        new = true, props = { source = "pick-back-up" } },
    { type = "shelf", name = function() return _("Want to read") end,
        desc = function() return _("Books waiting for their turn") end, sizes = { "L", "XL" }, tab = "library",
        new = true, props = { source = "want-to-read" } },
    { type = "hero", name = function() return _("Continue reading") end, desc = function() return _("Your current book with Resume") end, sizes = { "W", "M", "L" }, tab = "reading", chrome = "ink" },
    { type = "also", name = function() return _("Also reading") end, desc = function() return _("The rest of your pile") end, sizes = { "L", "M" }, tab = "reading" },
    { type = "highlight", name = function() return _("Highlight of the day") end,
        desc = function() return _("One of your highlights, daily") end, sizes = { "L", "M", "W" }, tab = "reading",
        chrome = "fill" },
    { type = "streak", name = function() return _("Streak") end, desc = function() return _("Days in a row, and your best") end, sizes = { "S", "M" }, tab = "stats" },
    { type = "week", name = function() return _("This week") end, desc = function() return _("Minutes read each day") end, sizes = { "M", "S" }, tab = "stats" },
    { type = "today", name = function() return _("Today") end, desc = function() return _("Minutes read today") end, sizes = { "S" }, tab = "stats" },
    { type = "calendar", name = function() return _("Reading calendar") end, desc = function() return _("This month, one square a day") end, sizes = { "M", "L" }, tab = "stats" },
    -- 1.3.951, after BookOrbit's.
    { type = "shelf", name = function() return _("Continue reading shelf") end,
        desc = function() return _("Covers of the books you are reading") end, sizes = { "XL", "L" }, tab = "library",
        new = true, props = { source = "in-progress" } },
    { type = "shelf", name = function() return _("Shelf from your library") end,
        desc = function() return _("One collection, genre, series or author") end, sizes = { "XL", "L" }, tab = "library",
        new = true, pick = true, props = { source = "random" } },
    { type = "yearago", name = function() return _("A year ago") end,
        desc = function() return _("What you were reading this time last year") end, sizes = { "M", "L" }, tab = "stats", new = true },
    { type = "sync", name = function() return _("Sync status") end,
        desc = function() return _("When Aleph last synced, with Sync now") end, sizes = { "S", "M" }, tab = "device", new = true },
    { type = "shelf", name = function() return _("Up next in series") end,
        desc = function() return _("The next book in each series you read") end, sizes = { "L", "XL" }, tab = "library",
        props = { source = "up-next-in-series" } },
    { type = "shelf", name = function() return _("Discover") end,
        desc = function() return _("Unread books to start, the next of each series") end, sizes = { "XL", "L" },
        tab = "library", props = { source = "random", shuffle = true } },
    { type = "shelf", name = function() return _("Recently added") end,
        desc = function() return _("The newest books in your library") end, sizes = { "XL", "L" }, tab = "library",
        props = { source = "recently-added" } },
    { type = "link", name = function() return _("Library") end, desc = function() return _("All your books") end, sizes = { "S" }, tab = "library", props = { link = "library" } },
    { type = "link", name = function() return _.pgettext("Widget", "Read") end,
        desc = function() return _("How much of your library you have read") end, sizes = { "S" }, tab = "library",
        props = { link = "read" }, new = true },
    { type = "link", name = function() return _("Series") end, desc = function() return _("Every series") end, sizes = { "S" }, tab = "library", props = { link = "series" } },
    { type = "link", name = function() return _("Authors") end, desc = function() return _("Every author") end, sizes = { "S" }, tab = "library", props = { link = "authors" } },
    { type = "link", name = function() return _("Collections") end,
        desc = function() return _("Your collections, and how many") end, sizes = { "S" }, tab = "library",
        props = { link = "collections" } },
    { type = "link", name = function() return _("History") end, desc = function() return _("Books in progress, newest first") end, sizes = { "S" }, tab = "library", props = { link = "history" } },
    { type = "link", name = function() return _("On device") end,
        desc = function() return _("Books on this device, and space left") end, sizes = { "S" }, tab = "device",
        props = { link = "device" } },
    { type = "link", name = function() return _("Search") end, desc = function() return _("Search your library") end, sizes = { "S" }, tab = "library", props = { link = "search" } },
    { type = "clock", name = function() return _("Clock") end, desc = function() return _("Time and date, each minute") end, sizes = { "S", "M" }, tab = "device", chrome = "ink" },
    -- Aleph modification, 2026-11-16: the weather (aleph_weather.lua).
    { type = "weather", name = function() return _("Weather") end, desc = function() return _("Today's weather where you are, with Wi-Fi on") end, sizes = { "S", "M", "W" }, tab = "device", new = true },
    { type = "silverfish", name = function() return _("Silverfish") end, desc = function() return _("Your companion from the Silverfish plugin") end, sizes = { "L", "M" }, tab = "decor", new = true },
    { type = "buddy", name = function() return _("Reading buddy") end, desc = function() return _("A cat that keeps you company") end, sizes = { "L", "M", "S" }, tab = "decor", new = true },
    { type = "buddy", name = function() return _("Reading dog") end,
        desc = function() return _("A floppy-eared friend for every chapter") end, sizes = { "L", "M", "S" },
        tab = "decor", new = true, props = { animal = "dog" } },
    { type = "buddy", name = function() return _("Reading rabbit") end,
        desc = function() return _("A quiet companion with a curious nose") end, sizes = { "L", "M", "S" },
        tab = "decor", new = true, props = { animal = "rabbit" } },
    { type = "buddy", name = function() return _("Reading owl") end,
        desc = function() return _("A feathered friend for one more page") end, sizes = { "L", "M", "S" },
        tab = "decor", new = true, props = { animal = "owl" } },
    { type = "buddy", name = function() return _("Reading penguin") end,
        desc = function() return _("A little bookworm in a feathered coat") end, sizes = { "L", "M", "S" },
        tab = "decor", new = true, props = { animal = "penguin" } },
    { type = "buddy", name = function() return _("Reading robot") end,
        desc = function() return _("Recharges with a good book") end, sizes = { "L", "M", "S" }, tab = "decor",
        new = true, props = { animal = "robot" } },
    { type = "buddy", name = function() return _("Reading vampire") end,
        desc = function() return _("A tiny night owl with a cape and fangs") end, sizes = { "L", "M", "S" },
        tab = "decor", new = true, props = { animal = "vampire" } },
    { type = "buddy", name = function() return _("Reading dragon") end,
        desc = function() return _("A little dragon guarding a hoard of stories") end, sizes = { "L", "M", "S" },
        tab = "decor", new = true, props = { animal = "dragon" } },
    { type = "buddy", name = function() return _("Reading ghost") end,
        desc = function() return _("A friendly spirit between the pages") end, sizes = { "L", "M", "S" }, tab = "decor",
        new = true, props = { animal = "ghost" } },
    { type = "buddy", name = function() return _("Reading mimic") end,
        desc = function() return _("A book that reads you back") end, sizes = { "L", "M", "S" }, tab = "decor",
        new = true, props = { animal = "mimic" } },
    { type = "buddy", name = function() return _("Reading mummy") end,
        desc = function() return _("Three thousand years of catching up") end, sizes = { "L", "M", "S" }, tab = "decor",
        new = true, props = { animal = "mummy" } },
    { type = "buddy", name = function() return _("Reading witch") end,
        desc = function() return _("Never without her spellbook") end, sizes = { "L", "M", "S" }, tab = "decor",
        new = true, props = { animal = "witch" } },
    { type = "buddy", name = function() return _("Reading skeleton") end,
        desc = function() return _("Reads to the bone") end, sizes = { "L", "M", "S" }, tab = "decor", new = true,
        props = { animal = "skeleton" } },
    { type = "buddy", name = function() return _("Reading candle") end,
        desc = function() return _("Burns the midnight oil") end, sizes = { "L", "M", "S" }, tab = "decor", new = true,
        props = { animal = "candle" } },
    { type = "buddy", name = function() return _("Reading alien") end,
        desc = function() return _("Came a long way for a good book") end, sizes = { "L", "M", "S" }, tab = "decor",
        new = true, props = { animal = "alien" } },
    { type = "chapters", name = function() return _("Chapter line") end,
        desc = function() return _("Your book as a line, chapters as stops") end, sizes = { "L", "M", "W", "S" },
        tab = "decor", new = true },
    { type = "dust", name = function() return _("Gathering dust") end, desc = function() return _("Books you downloaded and never opened") end, sizes = { "M", "L", "S" }, tab = "decor", new = true },
    { type = "rings", name = function() return _("Tree rings") end, desc = function() return _("A ring for every month you read") end, sizes = { "L", "M" }, tab = "decor", new = true },
    { type = "odometer", name = function() return _("Pages turned") end, desc = function() return _("Every page, on a counter") end, sizes = { "M", "S" }, tab = "decor", new = true },
    { type = "glyph", name = function() return _("Glyph of the day") end, desc = function() return _("One letter from your fonts") end, sizes = { "S", "M", "L" }, tab = "decor", new = true },
    { type = "litclock", name = function() return _("Literary clock") end,
        desc = function() return _("The time in a line from a book, each minute") end, sizes = { "L", "W", "XL", "M" },
        tab = "decor", new = true },
    -- 1.4.83: a picture of the reader's own (aleph_picture_widget.lua); pick: the
    -- picture is chosen before the widget is added.
    { type = "picture", name = function() return _("Picture") end,
        desc = function() return _("A picture of your own from this device") end, sizes = { "M", "S", "L", "W", "XL" },
        tab = "decor", new = true, pick = true },
    { type = "analog", name = function() return _("Analog clock") end, desc = function() return _("A clock face, each minute") end, sizes = { "S", "M" }, tab = "decor", new = true, chrome = "ink" },
    { type = "moon", name = function() return _("Moon phase") end, desc = function() return _("Tonight's moon") end, sizes = { "S", "M" }, tab = "decor", new = true, chrome = "ink" },
}

BoardEdit.TABS = {
    { id = "new", label = function() return _("New") end },
    { id = "reading", label = function() return _("Reading") end },
    { id = "stats", label = function() return _("Stats") end },
    { id = "library", label = function() return _("Library") end },
    { id = "device", label = function() return _("Device") end },
    { id = "decor", label = function() return _("Decor") end },
}

local function sameProps(a, b)
    a, b = a or {}, b or {}
    return a.source == b.source and a.link == b.link and (a.animal or "cat") == (b.animal or "cat")
end

-- The library entry an item came from, for its supported sizes.
function BoardEdit.entryFor(item)
    local picked = item.type == "shelf" and item.props
        and item.props.params ~= nil
    for _i, entry in ipairs(BoardEdit.LIBRARY) do
        if picked and entry.pick then return entry end
        if entry.type == item.type and (entry.type ~= "shelf" and entry.type ~= "link" and entry.type ~= "buddy" or sameProps(entry.props, item.props)) then
            return entry
        end
    end
    return nil
end

function BoardEdit.sizeCode(item, cols)
    for _i, code in ipairs({ "S", "M", "L", "W", "XL" }) do
        local cw, rh = BoardLayout.sizeDims(code, cols)
        if cw == math.min(item.cw, cols) and rh == item.rh then return code end
    end
    return nil
end

-- 1.4.16: free width and height (after mdgalati's idea, GitHub issue 15).
-- A widget can be any number of columns wide and 1 to 4 rows tall, but never
-- smaller than the smallest size it was made for: its narrowest declared
-- width and its shortest declared height. Every widget was drawn in every
-- shape these limits allow (tools/tests/test272.lua) and none ran over its
-- tile more than at its own sizes. Returns min_w, max_w, min_h, max_h.
BoardEdit.MAX_ROWS = 4
function BoardEdit.limits(item, cols)
    local entry = BoardEdit.entryFor(item)
    local min_w, min_h
    for _i, code in ipairs(entry and entry.sizes or {}) do
        local cw, rh = BoardLayout.sizeDims(code, cols)
        min_w = math.min(min_w or cw, cw)
        min_h = math.min(min_h or rh, rh)
    end
    -- A widget the catalogue does not know keeps its own size as its least.
    min_w = min_w or math.min(item.cw or 1, cols)
    min_h = min_h or (item.rh or 1)
    return min_w, cols, min_h, math.max(min_h, BoardEdit.MAX_ROWS)
end

local function copyItem(it)
    local props = nil
    if it.props then
        props = {}
        for k, v in pairs(it.props) do props[k] = v end
    end
    -- 1.4.69: its own place on the page (free placement), when it has one.
    local at = type(it.at) == "table" and { x = it.at.x, y = it.at.y } or nil
    return { type = it.type, cw = it.cw, rh = it.rh, chrome = it.chrome, props = props, colour = it.colour, at = at }
end
BoardEdit._copyItem = copyItem

-- ------------------------------------------------------------- state
function BoardEdit:boardEditing()
    return self.board_edit ~= nil
end

function BoardEdit:boardGeometry()
    local m = BoardMetrics.get()
    local _top, bottom = self:menuChromeHeight()
    return BoardLayout.geometry(px, self.inner_dimen.w, self.inner_dimen.h - bottom, m.LW)
end

-- The pages being edited, as they are currently drawn: the reader's own or
-- the starter layout, fitted to this screen. A saved page that no longer fits
-- (a larger interface size, a shelf grown to two rows) is edited as shown,
-- never as an overfull grid the editor could not change; the widgets it has
-- no room for are kept aside as hidden.
function BoardEdit:boardEditablePages(g)
    local pages = self:boardPages(g.cols)
    local out = {}
    for index = 1, BoardStore.count(pages) do
        local page = pages[index] or { base = {} }
        local items, hidden = {}, {}
        local packed = BoardLayout.fitPage(g, page.base, page.extras)
        for _i, it in ipairs(packed.placed) do table.insert(items, copyItem(it)) end
        for _i, it in ipairs(packed.dropped) do table.insert(hidden, copyItem(it)) end
        out[index] = { id = page.id, items = items, hidden = hidden }
    end
    return out
end

-- Hidden widgets are saved after the ones on screen, so a smaller interface
-- size shows them again.
function BoardEdit:boardSavePages(g, pages, before)
    local m = BoardMetrics.get()
    local saved = {}
    for index, page in ipairs(pages) do
        local items = {}
        for _i, it in ipairs(page.items or {}) do table.insert(items, it) end
        for _i, it in ipairs(page.hidden or {}) do table.insert(items, it) end
        saved[index] = { id = page.id, items = items }
    end
    local state = BoardStore.withCustomPages(self.settings, g.cols, saved, m.w > m.h)
    -- 1.4.69: the first free placement on this layout keeps the layout before it.
    if before ~= nil then state = BoardStore.keepBeforeFree(state, g.cols, m.w > m.h, before) end
    self:persistSetting(BoardStore.SETTING_KEY, state)
end

function BoardEdit:boardPageFits(g, items)
    if #items == 0 then return true end
    local packed = BoardLayout.pack(items, g.cols, { max_rows = BoardLayout.maxRows(g) })
    return BoardLayout.rowHeight(g, packed.rows) >= g.min_row
end

-- ------------------------------------------------------- free placement
-- 1.4.69: free placement of widgets (after mdgalati's idea, GitHub issue 15).
-- Move on a selected widget, then a tap on any cell of the page: the widget's
-- top left corner goes there (moved left when it would run over the edge);
-- the others flow round it. A widget already placed there gives way (it
-- flows again). "Let it flow" takes a widget's place away again.
--
-- The way back: the first time a widget is placed on a screen layout, the
-- layout as it was is kept (board_layout.before_free[<layout>]), until the
-- reader uses it: Pages > Undo free placement puts it all back as it was
-- (later changes too go), Pages > Let all widgets flow keeps the widgets and
-- sizes and only takes their places away. Reset all pages also works as before.

-- The rows a page shows while placing: one row more than it uses, when the
-- screen has room for it, so a widget can go below the others.
function BoardEdit.placingRows(g, used)
    local rows = math.max(1, used)
    if BoardLayout.rowHeight(g, rows + 1) >= g.min_row then rows = rows + 1 end
    return rows
end

-- Places items[index] with its top left at column x, row y. Returns true, or
-- false and why ("room": the page would not fit).
function BoardEdit.placeItem(g, items, index, x, y)
    local it = items[index]
    if not it then return false, "none" end
    local cw = math.min(it.cw, g.cols)
    x = math.max(0, math.min(x, g.cols - cw))
    y = math.max(0, y)
    local saved = {}
    for i, other in ipairs(items) do saved[i] = other.at end
    -- Pinned widgets under its new place give way.
    for i, other in ipairs(items) do
        local at = i ~= index and type(other.at) == "table" and other.at
        if at then
            local ow = math.min(other.cw, g.cols)
            if at.x < x + cw and x < at.x + ow and at.y < y + it.rh and y < at.y + other.rh then other.at = nil end
        end
    end
    it.at = { x = x, y = y }
    local max_rows = BoardLayout.maxRows(g)
    local packed = BoardLayout.pack(items, g.cols, { max_rows = max_rows })
    if not packed.placed[index].pinned or BoardLayout.rowHeight(g, packed.rows) < g.min_row then
        for i, other in ipairs(items) do other.at = saved[i] end
        return false, "room"
    end
    return true
end

-- 1.4.79 (the move bar, Settings > Home > Move with arrows; mdgalati's design, GitHub issue 15): every widget on the page
-- pinned where it is now, on the first move, so moving one leaves the others,
-- and any blank space, where they are. Returns how many were given a place.
function BoardEdit.pinAll(g, items)
    local packed = BoardLayout.pack(items, g.cols, { max_rows = BoardLayout.maxRows(g) })
    local n = 0
    for i, it in ipairs(items) do
        local p = packed.placed[i]
        if p and not p.pinned then
            it.at = { x = p.x, y = p.y }
            n = n + 1
        end
    end
    return n
end

-- 1.4.79: items[index] one cell left/right/up/down (dx, dy), jumping over
-- cells taken by other widgets. Returns true, or false and why ("edge": no
-- room further that way; boardPageFits' rule decides, through placeItem).
function BoardEdit.stepItem(g, items, index, dx, dy)
    local max_rows = BoardLayout.maxRows(g)
    local packed = BoardLayout.pack(items, g.cols, { max_rows = max_rows })
    local me = packed.placed[index]
    if not me then return false, "none" end
    local cw, rh = me.cw, me.rh
    local function taken(x, y)
        for j, o in ipairs(packed.placed) do
            if j ~= index and o.x < x + cw and x < o.x + o.cw and o.y < y + rh and y < o.y + o.rh then return true end
        end
        return false
    end
    local step = 1
    while true do
        local x, y = me.x + dx * step, me.y + dy * step
        if x < 0 or x + cw > g.cols or y < 0 or y + rh > max_rows then return false, "edge" end
        if not taken(x, y) and BoardEdit.placeItem(g, items, index, x, y) then return true end
        step = step + 1
    end
end

-- Each item's own place taken away. Returns how many had one.
function BoardEdit.unpinAll(items)
    local n = 0
    for _i, it in ipairs(items or {}) do
        if it.at ~= nil then it.at = nil; n = n + 1 end
    end
    return n
end

function BoardEdit:boardEnterEdit(select_index)
    if not self:dashboardMode() then return end
    local g = self:boardGeometry()
    local m = BoardMetrics.get()
    local state = BoardStore.read(self.settings)
    local key = BoardStore.layoutKey(g.cols, m.w > m.h)
    self.board_edit = {
        -- 1.4.69: the layout as stored when editing began (none: the starter
        -- pages), kept as the way back the first time a widget is placed.
        stored_before = BoardStore.copy(state.custom[key]) or false,
        pages = self:boardEditablePages(g),
        selected = select_index,
        sheet = false,
        sheet_tab = "new",
        sheet_page = 1,
        cols = g.cols,
    }
    self:updateItems(nil, true)
end

function BoardEdit:boardExitEdit()
    local edit = self.board_edit
    if not edit then return end
    self.board_edit = nil
    if edit.changed then
        self:boardSavePages(self:boardGeometry(), edit.pages, edit.placed_any and edit.stored_before)
    end
    self:boardRefreshIfMissing()
end

-- Redraws the board, then fetches the dashboard again only when it now shows
-- a shelf or a list of names the cached body does not hold. Drawing first
-- keeps the screen current while offline; covers stay cached either way.

local function full(text)
    require("aleph_toast").error(text)
end

-- ------------------------------------------------------------- actions
function BoardEdit:boardEditRun(action)
    local edit = self.board_edit
    if not edit then return end
    local g = self:boardGeometry()
    local page = self:boardPage()
    local items = edit.pages[page].items
    local kind = action.kind
    if kind == "edit-done" then
        return self:boardExitEdit()
    elseif kind == "edit-select" then
        if edit.selected == action.index then edit.selected = nil else edit.selected = action.index end
        edit.colour_open = nil
        edit.placing = nil
        edit.moving = nil
    -- Aleph modification, 2026-11-20: a colour for the selected widget.
    elseif kind == "edit-colour" then
        edit.colour_open = not edit.colour_open or nil
    elseif kind == "edit-colour-set" then
        local it = items[edit.selected or 0]
        if it then
            it.colour = action.fam
            edit.changed = true
        end
    -- Aleph modification, 2026-11-21: any colour, from the colour wheel
    -- (aleph_color_wheel.lua); kept as "#rrggbb", its shades made from it.
    elseif kind == "edit-colour-wheel" then
        local it = items[edit.selected or 0]
        if not it then return end
        local Colour = require("aleph_board_colour")
        local start = Colour.isHex(it.colour) and it.colour
            or Colour.FAM[it.colour] and Colour.FAM[it.colour].ink
            or (Colour.FAM[Colour.HUE[Colour.keyFor(it.type, it.props)] or "blue"] or Colour.FAM.blue).ink
        require("aleph_color_wheel").open{
            title = _("Widget colour"), hex = start,
            on_use = function(hex)
                if self.board_edit ~= edit then return end
                it.colour = hex
                edit.changed = true
                self:updateItems(nil, true)
            end,
            on_reset = function()
                if self.board_edit ~= edit then return end
                it.colour = nil
                edit.changed = true
                self:updateItems(nil, true)
            end,
        }
        return
    elseif kind == "edit-place-start" then
        if items[edit.selected or 0] then
            edit.placing = edit.selected
            edit.colour_open = nil
        end
    elseif kind == "edit-place-cancel" then
        edit.placing = nil
    elseif kind == "edit-place" then
        local i = edit.placing
        if not (i and items[i]) then edit.placing = nil
        else
            local ok = BoardEdit.placeItem(g, items, i, action.x, action.y)
            if not ok then
                return full(_("There is not enough room on this page to put it there."))
            end
            edit.placing = nil
            edit.selected = i
            edit.changed = true
            edit.placed_any = true
            pcall(function() require("logger").info("Aleph: Home: widget", items[i].type, "placed at column", items[i].at.x + 1, "row", items[i].at.y + 1) end)
        end
    elseif kind == "edit-move-start" then
        -- 1.4.79 (Settings > Home > Move with arrows): the move bar in place
        -- of the edit bar, ← ↑ ↓ → | Page | Auto | ✓ (mdgalati's design).
        if items[edit.selected or 0] then
            edit.moving = edit.selected
            edit.colour_open = nil
        end
    elseif kind == "edit-move-done" then
        edit.moving = nil
    elseif kind == "edit-step" then
        local i = edit.moving
        if not (i and items[i]) then edit.moving = nil
        else
            -- The first move on a page pins every widget where it is.
            local pinned_now = BoardEdit.pinAll(g, items)
            local ok, why = BoardEdit.stepItem(g, items, i, action.dx or 0, action.dy or 0)
            if pinned_now > 0 then edit.changed = true; edit.placed_any = true end
            if not ok then
                if why == "edge" then return full(_("It can't go further that way.")) end
                return
            end
            edit.changed = true
            edit.placed_any = true
            pcall(function() require("logger").info("Aleph: Home: widget", items[i].type, "moved to column", items[i].at.x + 1, "row", items[i].at.y + 1) end)
        end
    elseif kind == "edit-unpin" then
        -- Let it flow (placing) or Auto (the move bar, which stays open).
        local it = items[edit.moving or edit.placing or edit.selected or 0]
        if it and it.at then
            it.at = nil
            edit.changed = true
        end
        edit.placing = nil
    elseif kind == "edit-move" then
        local i = edit.selected
        local j = i and i + action.delta
        if i and j and j >= 1 and j <= #items then
            -- 1.4.95 (the user: "my widgets don't move now" with Earlier and
            -- Later): a widget given a place of its own (the move bar, or
            -- 1.4.69's Place) stayed there whatever its order. Earlier and
            -- Later move widgets as in BookOrbit: the page's widgets flow in
            -- their order again, then the two change places.
            local kept = {}
            for k, it in ipairs(items) do kept[k] = it.at end
            local freed = BoardEdit.unpinAll(items)
            items[i], items[j] = items[j], items[i]
            if freed > 0 and not self:boardPageFits(g, items) then
                items[i], items[j] = items[j], items[i]
                for k, it in ipairs(items) do it.at = kept[k] end
                return full(_("There is not enough room on this page to put it there."))
            end
            if freed > 0 then
                pcall(function() require("logger").info("Aleph: Home: Earlier/Later: the page's", freed, "placed widget(s) flow in order again") end)
            end
            edit.selected = j
            edit.changed = true
        end
    elseif kind == "edit-size" then
        local it = items[edit.selected or 0]
        if it then
            local cw, rh = BoardLayout.sizeDims(action.code, g.cols)
            local old_cw, old_rh = it.cw, it.rh
            it.cw, it.rh = cw, rh
            if not self:boardPageFits(g, items) then
                it.cw, it.rh = old_cw, old_rh
                return full(_("There is not enough room on this page for that size."))
            end
            edit.changed = true
        end
    elseif kind == "edit-dim" then
        -- 1.4.16: one column or one row more or less (the steppers).
        local it = items[edit.selected or 0]
        if it then
            local min_w, max_w, min_h, max_h = BoardEdit.limits(it, g.cols)
            local cw, rh = math.min(it.cw, g.cols), it.rh
            if action.dim == "w" then cw = cw + action.delta else rh = rh + action.delta end
            if cw < min_w or rh < min_h then
                return full(_("This widget cannot be smaller."))
            end
            if cw > max_w or rh > max_h then
                return full(_("This widget cannot be larger."))
            end
            local old_cw, old_rh = it.cw, it.rh
            it.cw, it.rh = cw, rh
            if not self:boardPageFits(g, items) then
                it.cw, it.rh = old_cw, old_rh
                return full(_("There is not enough room on this page for that size."))
            end
            edit.changed = true
        end
    elseif kind == "edit-remove" then
        local i = action.index or edit.selected
        if i and items[i] then
            table.remove(items, i)
            edit.selected = nil
            edit.moving = nil
            edit.colour_open = nil
            edit.changed = true
        end
    elseif kind == "edit-page" then
        -- 1.4.20: a list of the other pages, with how many widgets each has
        -- (it went to the next page, round the four).
        local i = edit.selected
        if i and items[i] then
            local names = BoardStore.pageNames(edit.pages)
            local choices = {}
            for target = 1, #edit.pages do
                if target ~= page then
                    local n = #(edit.pages[target].items or {})
                    choices[#choices + 1] = { index = target, label = names[target] .. " · " .. (n == 0 and _("Empty") or T(_.ngettext("%1 widget", "%1 widgets", n), n)) }
                end
            end
            self:boardChoosePage(_("Move this widget to"), choices, function(target)
                self:boardEditRun({ kind = "edit-page-to", target = target })
            end)
            return
        end
    elseif kind == "edit-page-to" then
        local i = edit.selected
        local target = action.target
        if i and items[i] and target and edit.pages[target] and target ~= page then
            local moved = items[i]
            moved.at = nil
            local dest = edit.pages[target].items
            table.insert(dest, moved)
            if not self:boardPageFits(g, dest) then
                table.remove(dest)
                return full(T(_("%1 is full. Remove a widget there first."), BoardStore.pageNames(edit.pages)[target]))
            end
            table.remove(items, i)
            edit.selected = nil
            edit.moving = nil
            edit.changed = true
            full(T(_("Moved to %1."), BoardStore.pageNames(edit.pages)[target]))
        end
    elseif kind == "edit-wallpaper" then
        -- The wallpaper's own sheet (aleph_wallpaper.lua).
        require("aleph_wallpaper").openSheet(self)
        return
    elseif kind == "edit-add" then
        edit.sheet = true
        edit.sheet_page = 1
    elseif kind == "sheet-close" then
        edit.sheet = false
    elseif kind == "sheet-tab" then
        edit.sheet_tab = action.tab
        edit.sheet_page = 1
    elseif kind == "sheet-page" then
        edit.sheet_page = math.max(1, (edit.sheet_page or 1) + action.delta)
    elseif kind == "sheet-add" and action.entry.pick and not action.props then
        edit.sheet = false
        self:updateItems(nil, true)
        -- 1.4.83: the Picture widget asks for its picture first.
        if action.entry.type == "picture" then return require("aleph_picture_widget").chooseNew(self, action.entry) end
        return self:boardPickShelfSource(action.entry)
    elseif kind == "sheet-add" then
        local entry = action.entry
        local cw, rh = BoardLayout.sizeDims(entry.sizes[1], g.cols)
        local item = { type = entry.type, cw = cw, rh = rh, chrome = entry.chrome or "line", props = action.props or entry.props and copyItem(entry).props or nil }
        table.insert(items, item)
        if not self:boardPageFits(g, items) then
            -- Try the smallest size it offers before giving up.
            local smallest = entry.sizes[#entry.sizes]
            item.cw, item.rh = BoardLayout.sizeDims(smallest, g.cols)
            for _i, code in ipairs(entry.sizes) do
                local tcw, trh = BoardLayout.sizeDims(code, g.cols)
                if tcw * trh < item.cw * item.rh then item.cw, item.rh = tcw, trh end
            end
            if not self:boardPageFits(g, items) then
                table.remove(items)
                return full(_("This page is full. Remove a widget first, or add it on another page."))
            end
        end
        edit.sheet = false
        edit.selected = #items
        edit.changed = true
    elseif kind == "edit-pages" then
        return self:boardShowPagesMenu()
    end
    self:updateItems(nil, true)
end

-- Which list to pick a shelf from. The list opens in pick mode: tapping an
-- entry adds it as a shelf instead of opening it.

-- Aleph modification, 2026-11-24 (1.3.45): the Pages panel in the board's
-- style, with the pages' order (aleph_board_pages.lua); it was a plain
-- KOReader list.
function BoardEdit:boardShowPagesMenu()
    return require("aleph_board_pages").show(self)
end

function BoardEdit:boardGoToPage(index)
    if not self.current_context then return end
    local count = (self.board_edit and self.board_edit.pages and #self.board_edit.pages)
        or (self.boardPageCount and self:boardPageCount()) or BoardStore.PAGE_COUNT
    self.current_context.board_page = math.max(1, math.min(count, index))
    if self.board_edit then self.board_edit.selected = nil; self.board_edit.placing = nil; self.board_edit.moving = nil end
    self:updateItems(nil, true)
end

-- Page `from` to place `to` (its neighbour): the two change places. The page
-- on screen stays on screen. Saved with the rest when Customize closes.
function BoardEdit:boardMovePage(from, to)
    local edit = self.board_edit
    if not edit or to < 1 or to > #edit.pages or from == to or not edit.pages[from] or not edit.pages[to] then
        return false
    end
    -- Names by page from now on, so they move with their pages.
    BoardStore.pinPageNames(edit.pages)
    edit.pages[from], edit.pages[to] = edit.pages[to], edit.pages[from]
    local cur = self:boardPage()
    if cur == from then self.current_context.board_page = to
    elseif cur == to then self.current_context.board_page = from end
    edit.selected = nil
    edit.changed = true
    self:updateItems(nil, true)
    return true
end

-- 1.4.20: a choice of pages ({ index, label }), in Aleph's sheet.
function BoardEdit:boardChoosePage(title, choices, on_choose)
    local UIManager = require("ui/uimanager")
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    local buttons = {}
    for _i, c in ipairs(choices) do
        buttons[#buttons + 1] = { { text = c.label, callback = function() UIManager:close(dialog); on_choose(c.index) end } }
    end
    local function show()
        dialog = ButtonDialog:new{ title = title, buttons = buttons }
        UIManager:show(dialog)
    end
    local ok = pcall(function() require("aleph_dialog_sheet").capture(show, { title = title }) end)
    if not ok then show() end
end

-- 1.4.20: one more page, after the last (empty; widgets are added to it as
-- to any page). It is shown at once.
function BoardEdit:boardAddPage()
    local edit = self.board_edit
    if not edit then return false end
    if #edit.pages >= BoardStore.MAX_PAGES then
        require("aleph_toast").error(T(_("Home has %1 pages, the most it can have."), BoardStore.MAX_PAGES))
        return false
    end
    BoardStore.pinPageNames(edit.pages)
    table.insert(edit.pages, { id = BoardStore.newPageId(edit.pages), items = {}, hidden = {} })
    edit.changed = true
    self.current_context.board_page = #edit.pages
    edit.selected = nil
    self:updateItems(nil, true)
    return true
end

-- 1.4.20: a page the reader added goes again, with its widgets (asked first
-- when it has any). Home's own four pages are emptied instead, not removed.
function BoardEdit:boardRemovePage(index, confirmed)
    local edit = self.board_edit
    local page = edit and edit.pages[index]
    if not page or not BoardStore.isAdded(page.id) then return false end
    local n = #(page.items or {}) + #(page.hidden or {})
    if n > 0 and not confirmed then
        require("aleph_confirm").show{
            title = T(_("Remove %1?"), BoardStore.pageNames(edit.pages)[index]),
            text = T(_.ngettext("Its widget goes with it.", "Its %1 widgets go with it.", n), n),
            ok_label = _("Remove"),
            on_ok = function() self:boardRemovePage(index, true) end,
        }
        return false
    end
    BoardStore.pinPageNames(edit.pages)
    table.remove(edit.pages, index)
    BoardStore.forgetPageName(page.id)
    edit.changed = true
    edit.selected = nil
    local cur = self:boardPage()
    if cur >= index then self.current_context.board_page = math.max(1, cur - 1) end
    self:updateItems(nil, true)
    return true
end

function BoardEdit:boardRenameCurrentPage()
    local page = self:boardPage()
    local pages = self.board_edit and self.board_edit.pages
    local names = BoardStore.pageNames(pages)
    require("aleph_input").prompt{
        title = _("Rename this page"),
        text = names[page],
        hint = _("Empty: its usual name"),
        ok_label = _("Save"),
        on_ok = function(name)
            BoardStore.renamePage(page, name, pages)
            self:updateItems(nil, true)
        end,
    }
end

function BoardEdit:boardResetPage(page)
    local edit = self.board_edit
    if not edit then return end
    local g = self:boardGeometry()
    local state = BoardStore.read(self.settings)
    local m = BoardMetrics.get()
    -- 1.3.45: the starter page with this page's id (pages can change order).
    local starters = BoardStore.starterPages(g.cols, state.preset, self:boardHasLight(), m.w > m.h)
    local starter = starters[page]
    local id = edit.pages[page] and edit.pages[page].id
    for _i, sp in ipairs(starters) do if sp.id == id then starter = sp end end
    -- 1.4.20: a page the reader added starts empty.
    if BoardStore.isAdded(id) or not starter then starter = { base = {}, extras = {} } end
    local packed = BoardLayout.fitPage(g, starter.base, starter.extras)
    local items = {}
    for _i, it in ipairs(packed.placed) do table.insert(items, copyItem(it)) end
    edit.pages[page].items = items
    edit.selected = nil
    edit.changed = true
    self:updateItems(nil, true)
end

-- 1.4.69: whether a widget on any page being edited has a place of its own,
-- and whether the layout before free placement is kept.
function BoardEdit:boardFreeState()
    local edit = self.board_edit
    local any = false
    for _i, page in ipairs(edit and edit.pages or {}) do
        if BoardLayout.anyPinned(page.items) or BoardLayout.anyPinned(page.hidden) then any = true end
    end
    local g = self:boardGeometry()
    local m = BoardMetrics.get()
    -- (or placed for the first time in this session: the layout as it was
    -- when Customize opened is the way back)
    local kept = BoardStore.beforeFree(self.settings, g.cols, m.w > m.h) ~= nil
        or (edit and edit.placed_any and edit.stored_before ~= nil) or false
    return any, kept
end

-- Every widget on every page flows again (places taken away; widgets, sizes,
-- colours and pages stay). Saved when Customize closes, as other changes.
function BoardEdit:boardUnpinAll()
    local edit = self.board_edit
    if not edit then return 0 end
    local n = 0
    for _i, page in ipairs(edit.pages) do
        n = n + BoardEdit.unpinAll(page.items) + BoardEdit.unpinAll(page.hidden)
    end
    if n > 0 then edit.changed = true end
    edit.placing = nil
    edit.moving = nil
    self:updateItems(nil, true)
    return n
end

-- Home as it was before the first widget was placed on this screen layout:
-- saved at once, and Customize closes.
function BoardEdit:boardUndoFree()
    local g = self:boardGeometry()
    local m = BoardMetrics.get()
    local state, ok = BoardStore.withBeforeFree(self.settings, g.cols, m.w > m.h)
    local edit = self.board_edit
    if not ok and edit and edit.placed_any and edit.stored_before ~= nil then
        -- Placed only in this session: Home as it was when Customize opened.
        state = BoardStore.read(self.settings)
        state.custom[BoardStore.layoutKey(g.cols, m.w > m.h)] = edit.stored_before and BoardStore.copy(edit.stored_before) or nil
        ok = true
    end
    if not ok then
        require("aleph_toast").error(_("There is no earlier layout to go back to."))
        return false
    end
    self:persistSetting(BoardStore.SETTING_KEY, state)
    pcall(function() require("logger").info("Aleph: Home: layout put back as it was before free placement") end)
    self.board_edit = nil
    self:boardRefreshIfMissing()
    return true
end

function BoardEdit:boardResetAll()
    local state = BoardStore.read(self.settings)
    self:persistSetting(BoardStore.SETTING_KEY, BoardStore.withPreset(self.settings, state.preset))
    self.board_edit = nil
    self:boardRefreshIfMissing()
end

-- Shelves a reader picked for the old four-slot dashboard (one library,
-- collection, SmartScope, author or series) carry over onto the board once it
-- has started, on the first page with room for them. The old setting is then
-- dropped, so this runs once. Returns true when it ran.

-- ------------------------------------------------------------- settings
function BoardEdit:boardSetTiles(tiles)
    self:persistSetting(BoardStore.SETTING_KEY, BoardStore.withTiles(self.settings, tiles))
    if self:dashboardMode() then self:updateItems(nil, true) end
end

function BoardEdit:boardSetColour(colour)
    self:persistSetting(BoardStore.SETTING_KEY, BoardStore.withColour(self.settings, colour))
    require("aleph_board_ui").clearSnapshots()
    if self:dashboardMode() then self:updateItems(nil, true) end
end

function BoardEdit.install(Host)
    for name, fn in pairs(BoardEdit) do
        if name ~= "install" and type(fn) == "function" and name:match("^board") then
            Host[name] = fn
        end
    end
end

return BoardEdit
