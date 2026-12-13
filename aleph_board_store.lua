-- Modified for Aleph, 2026-11-07. Unofficial local-only fork. See NOTICE.
--[[--
What is on each page of the widget dashboard, and where it is kept.

A board is four pages, each with one job: Home is now, Insights is the
longer view of your reading, Library is shelves and browsing, and Decor is
the pictures (a reading buddy, the chapter line, the moon). No widget
appears on two of them. The pages are defined per column count and, for four
columns, per orientation, so the same layout reads well on a phone, an
e-reader, a turned e-reader and a landscape tablet. The starter layouts
(Reader, Stats, Library) only change which of the first three comes first;
Decor is always last.

A reader who customizes a board gets their own pages stored for that screen
layout; until then the starter pages are computed fresh, so new widgets and
device differences (a frontlight or not) apply without a migration.

Stored under board_layout (under another name before 1.1.46: aleph_migrate.lua moves it), keyed by column count plus "l" in landscape:
  { version = 1, preset = "reader", tiles = "outline", colour = "accents", started = true,
    custom = { ["4"] = { pages = { { items = {...} }, ... } }, ["4l"] = ... } }
]]

local _ = require("aleph_gettext")
local T = require("ffi/util").template

local BoardColour = require("aleph_board_colour")

local BoardStore = {}

BoardStore.SETTING_KEY = "board_layout"
BoardStore.VERSION = 1
BoardStore.PRESETS = { "reader", "stats", "library" }
BoardStore.TILE_STYLES = { "outline", "soft", "ink" }
BoardStore.COLOURS = BoardColour.SCHEMES
-- Home's own four pages. 1.4.20: the reader can add pages after them (ids
-- "page5", "page6"...), up to MAX_PAGES in all, and remove those again; the
-- four can be emptied (an empty page is not shown outside Customize Home).
BoardStore.PAGE_COUNT = 4
BoardStore.MAX_PAGES = 8
BoardStore.PAGE_IDS = { "home", "insights", "library", "decor" }

local PAGE_NAMES = {
    home = function() return _("Home") end,
    insights = function() return _("Insights") end,
    library = function() return _("Library") end,
    decor = function() return _("Decor") end,
}

-- 1.4.20: a page the reader added.
function BoardStore.isAdded(id)
    return type(id) == "string" and id:match("^page%d+$") ~= nil
end

-- The id for one more page: one past the highest number in use (from 5).
function BoardStore.newPageId(pages)
    local n = BoardStore.PAGE_COUNT
    for _i, page in ipairs(pages or {}) do
        local k = tonumber(type(page) == "table" and type(page.id) == "string" and page.id:match("^page(%d+)$") or nil)
        if k and k > n then n = k end
    end
    return "page" .. (n + 1)
end

-- index: the page's place, for an added page's name ("Page 5").
function BoardStore.pageName(id, index)
    if PAGE_NAMES[id] then return PAGE_NAMES[id]() end
    if BoardStore.isAdded(id) then return T(_("Page %1"), index or tonumber(id:match("%d+")) or "") end
    return PAGE_NAMES.home()
end

-- How many pages `pages` has (the four when none are given).
function BoardStore.count(pages)
    return (type(pages) == "table" and #pages > 0) and #pages or BoardStore.PAGE_COUNT
end

-- The names of a list of pages, in order: the reader's own name for a page
-- (Pages > Rename) when given, else the page's.
-- 1.3.45: a name is kept by the page's id ("home", "insights", ...), so it
-- follows the page when the pages change order; names kept by place ("1"..
-- "4", before 1.3.45) still count until the page is renamed or moved.
local function ownNames()
    local own = {}
    pcall(function()
        local stored = require("aleph_prefs").get().page_names
        if type(stored) == "table" then own = stored end
    end)
    return own
end
function BoardStore.pageNames(pages)
    local names = {}
    local own = ownNames()
    for index = 1, BoardStore.count(pages) do
        local page = pages and pages[index]
        local id = page and page.id or BoardStore.PAGE_IDS[index]
        local mine = own[id]
        if mine == nil and index <= BoardStore.PAGE_COUNT then mine = own[tostring(index)] end
        names[index] = (type(mine) == "string" and mine ~= "") and mine or BoardStore.pageName(id, index)
    end
    return names
end

-- Names kept by place moved to their pages' ids (`pages` in their order now).
function BoardStore.pinPageNames(pages)
    local own = ownNames()
    local names, moved = {}, false
    for k, v in pairs(own) do names[k] = v end
    for index = 1, math.min(BoardStore.PAGE_COUNT, BoardStore.count(pages)) do
        local key = tostring(index)
        local page = pages and pages[index]
        local id = page and page.id or BoardStore.PAGE_IDS[index]
        if names[key] ~= nil then
            if names[id] == nil then names[id] = names[key] end
            names[key] = nil
            moved = true
        end
    end
    if moved then require("aleph_prefs").set("page_names", next(names) and names or nil) end
end

-- index: the page's place in `pages` (its id names it).
function BoardStore.renamePage(index, name, pages)
    BoardStore.pinPageNames(pages)
    local Prefs = require("aleph_prefs")
    local stored = Prefs.get().page_names
    local names = {}
    if type(stored) == "table" then for k, v in pairs(stored) do names[k] = v end end
    local page = pages and pages[index]
    local id = page and page.id or BoardStore.PAGE_IDS[index]
    name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    names[id] = name ~= "" and name or nil
    Prefs.set("page_names", next(names) and names or nil)
end

-- 1.4.20: an added page's own name goes with it.
function BoardStore.forgetPageName(id)
    local Prefs = require("aleph_prefs")
    local stored = Prefs.get().page_names
    if type(stored) ~= "table" or stored[id] == nil then return end
    local names = {}
    for k, v in pairs(stored) do if k ~= id then names[k] = v end end
    Prefs.set("page_names", next(names) and names or nil)
end

-- The pages that are shown outside Customize Home: the ones with widgets.
-- The first page always is, and so is `keep` (the page on screen).
function BoardStore.shownPages(pages, keep)
    local out = {}
    for index = 1, BoardStore.count(pages) do
        local page = pages and pages[index]
        local items = page and (page.items or page.base) or nil
        local any = type(items) == "table" and #items > 0
        if index == 1 or index == keep or any then out[#out + 1] = index end
    end
    return out
end

-- Shelf sources a shelf widget can show. Selectors of a list carry params.
BoardStore.SHELVES = {
    wtr = { source = "want-to-read" },
    upnext = { source = "up-next-in-series" },
    discover = { source = "random", shuffle = true },
    recent = { source = "recently-added" },
    progress = { source = "in-progress" },
    pickup = { source = "pick-back-up" },
    finished = { source = "finished" },
}

-- The key a shelf's books are stored under: its source, plus the filter for
-- shelves that show one library, collection, SmartScope, author or series.
function BoardStore.shelfKey(props)
    props = props or {}
    local source = props.source or "random"
    if type(props.params) ~= "table" then return source end
    local keys = {}
    for k in pairs(props.params) do table.insert(keys, k) end
    table.sort(keys)
    local parts = { source }
    for _i, k in ipairs(keys) do table.insert(parts, k .. "=" .. tostring(props.params[k])) end
    return table.concat(parts, ":")
end

local function L(type_, cw, rh, chrome, props)
    return { type = type_, cw = cw, rh = rh, chrome = chrome or "line", props = props }
end

local function link(kind)
    return L("link", 1, 1, "line", { link = kind })
end

local function links(kinds)
    local out = {}
    for _i, kind in ipairs(kinds) do table.insert(out, link(kind)) end
    return out
end

-- Shelves are never one row tall: a single row leaves covers too small to
-- recognise.
local function shelf(key, cw, rh)
    local props = {}
    for k, v in pairs(BoardStore.SHELVES[key]) do props[k] = v end
    return L("shelf", cw, rh, "line", props)
end

local function concat(...)
    local out = {}
    for _i, list in ipairs({ ... }) do
        for _i, it in ipairs(list) do table.insert(out, it) end
    end
    return out
end

-- The four starter pages for a screen layout, in the order the preset puts
-- them. has_light swaps the Library page's Light for a reading calendar on
-- devices without a frontlight.
function BoardStore.starterPages(cols, preset, has_light, landscape)
    -- The last Library row, dropped first on short screens.
    local function deviceRow(cw)
        return { L("clock", cw, 1, "ink"), has_light and L("light", cw, 1) or L("calendar", cw, 1) }
    end
    local home, insights, library, decor
    if cols == 2 then
        home = concat({ L("hero", 2, 2, "ink"), L("streak", 1, 1), L("week", 1, 1), L("goalpace", 1, 1), L("toggles", 1, 1), L("also", 2, 2),
            L("buddy", 2, 1), shelf("discover", 2, 2), L("highlight", 2, 1, "fill") }, links({ "library", "authors", "series", "device" }), { shelf("recent", 2, 2) })
        insights = { L("heatmap", 2, 2), L("forecast", 2, 1), L("hours", 2, 1), L("records", 2, 2), shelf("finished", 2, 2), L("week", 2, 1), L("word", 2, 1) }
        library = concat({ shelf("pickup", 2, 2), shelf("upnext", 2, 2), shelf("wtr", 2, 2) }, links({ "search" }),
            { L("today", 1, 1) }, deviceRow(2))
        decor = { L("chapters", 2, 2), L("analog", 1, 1, "ink"), L("moon", 1, 1, "ink"), L("buddy", 2, 1), L("odometer", 2, 1),
            L("dust", 2, 1), L("rings", 2, 1), L("glyph", 2, 1) }
    elseif cols == 6 then
        home = concat({ L("hero", 2, 2, "ink"), L("streak", 1, 1), L("week", 1, 1), L("also", 2, 2), L("goalpace", 1, 1), L("toggles", 1, 1),
            L("buddy", 2, 1), L("highlight", 2, 1, "fill"), shelf("discover", 2, 2), shelf("recent", 2, 2) },
            links({ "library", "authors", "series", "device" }))
        insights = { L("heatmap", 4, 2), L("records", 2, 2), L("forecast", 2, 1), L("hours", 2, 1), L("word", 2, 1), shelf("finished", 4, 2), L("week", 2, 2) }
        library = concat({ shelf("pickup", 4, 2), shelf("upnext", 2, 2), shelf("wtr", 4, 2) }, links({ "collections", "history", "search" }), { L("today", 1, 1), L("clock", 2, 1, "ink") })
        decor = { L("buddy", 2, 2), L("rings", 2, 2), L("glyph", 2, 2), L("chapters", 6, 1), L("analog", 1, 1, "ink"), L("odometer", 2, 1), L("moon", 1, 1, "ink"), L("dust", 2, 1) }
    elseif landscape then
        home = concat({ L("hero", 2, 2, "ink"), L("streak", 1, 1), L("week", 1, 1), L("goalpace", 1, 1), L("toggles", 1, 1), L("also", 2, 2),
            shelf("discover", 2, 2) }, links({ "library", "authors", "series", "device" }))
        insights = { L("heatmap", 4, 2), L("forecast", 2, 1), L("hours", 2, 1), L("records", 2, 2), L("week", 2, 2) }
        library = concat({ shelf("pickup", 4, 2), shelf("upnext", 2, 2), shelf("wtr", 2, 2) }, links({ "collections", "history", "search" }), { L("today", 1, 1) })
        decor = { L("buddy", 2, 2), L("chapters", 2, 2), L("analog", 1, 1, "ink"), L("odometer", 2, 1), L("moon", 1, 1, "ink"), L("buddy", 2, 2), L("dust", 2, 1), L("glyph", 2, 1) }
    else
        home = concat({ L("hero", 2, 2, "ink"), L("streak", 1, 1), L("toggles", 1, 1), L("week", 1, 1), L("goalpace", 1, 1), L("also", 2, 2),
            L("buddy", 2, 1), L("highlight", 2, 1, "fill"), shelf("discover", 2, 2), shelf("recent", 2, 2) }, links({ "library", "authors", "series", "device" }))
        insights = { L("heatmap", 4, 2), L("forecast", 2, 1), L("hours", 2, 1), L("records", 2, 2), L("week", 2, 2), shelf("finished", 2, 2), L("word", 2, 2) }
        library = concat({ shelf("pickup", 4, 2), shelf("upnext", 2, 2), shelf("wtr", 2, 2) }, links({ "collections", "history", "search" }),
            { L("today", 1, 1) }, deviceRow(2))
        decor = { L("chapters", 2, 2), L("buddy", 2, 2), L("analog", 1, 1, "ink"), L("odometer", 2, 1), L("moon", 1, 1, "ink"),
            L("rings", 2, 2), L("dust", 2, 1), L("glyph", 2, 1) }
    end
    local pages = {
        home = { id = "home", base = home, extras = {} },
        insights = { id = "insights", base = insights, extras = {} },
        library = { id = "library", base = library, extras = {} },
        decor = { id = "decor", base = decor, extras = {} },
    }
    local order = { "home", "insights", "library" }
    if preset == "stats" then
        order = { "insights", "home", "library" }
    elseif preset == "library" then
        order = { "library", "home", "insights" }
    end
    return { pages[order[1]], pages[order[2]], pages[order[3]], pages.decor }
end

local function readState(settings)
    local stored = settings and settings[BoardStore.SETTING_KEY]
    if type(stored) ~= "table" or stored.version ~= BoardStore.VERSION then
        return { version = BoardStore.VERSION, preset = "reader", tiles = "outline", colour = BoardColour.DEFAULT, started = false, custom = {} }
    end
    local state = {
        version = BoardStore.VERSION,
        preset = stored.preset,
        tiles = stored.tiles,
        colour = BoardColour.normalize(stored.colour),
        started = stored.started == true,
        custom = type(stored.custom) == "table" and stored.custom or {},
        -- 1.4.69: each screen layout as it was before its first free placement.
        before_free = type(stored.before_free) == "table" and stored.before_free or nil,
    }
    local valid_preset, valid_tiles = false, false
    for _i, p in ipairs(BoardStore.PRESETS) do valid_preset = valid_preset or p == state.preset end
    for _i, t in ipairs(BoardStore.TILE_STYLES) do valid_tiles = valid_tiles or t == state.tiles end
    if not valid_preset then state.preset = "reader" end
    if not valid_tiles then state.tiles = "outline" end
    return state
end

BoardStore.read = readState

-- A portrait and a landscape screen can share a column count but not a
-- height, so each keeps its own pages.
function BoardStore.layoutKey(cols, landscape)
    return tostring(cols) .. (landscape and "l" or "")
end

-- Pages saved before shelves had a two-row minimum still hold one-row shelves.
local function storedItem(it)
    if type(it) ~= "table" or it.type ~= "shelf" or (tonumber(it.rh) or 1) >= 2 then return it end
    local copy = {}
    for k, v in pairs(it) do copy[k] = v end
    copy.rh = 2
    return copy
end

-- The pages to draw for this screen: the reader's own, or the starter.
function BoardStore.pages(settings, cols, has_light, landscape)
    local state = readState(settings)
    local custom = state.custom[BoardStore.layoutKey(cols, landscape)]
    if type(custom) == "table" and type(custom.pages) == "table" and #custom.pages > 0 then
        local pages = {}
        local starter = nil
        -- 1.4.20: the four, and the pages the reader added after them.
        local count = math.min(BoardStore.MAX_PAGES, math.max(BoardStore.PAGE_COUNT, #custom.pages))
        for index = 1, count do
            local page = custom.pages[index]
            -- A board saved before the Decor page existed gets it as it starts.
            -- A Decor page the reader emptied is saved, so it stays empty.
            if page == nil and BoardStore.PAGE_IDS[index] == "decor" then
                starter = starter or BoardStore.starterPages(cols, state.preset, has_light, landscape)
                page = { id = starter[index].id, items = starter[index].base }
            end
            local items = {}
            if type(page) == "table" and type(page.items) == "table" then
                for _i, it in ipairs(page.items) do table.insert(items, storedItem(it)) end
            end
            local id = type(page) == "table" and (PAGE_NAMES[page.id] or BoardStore.isAdded(page.id)) and page.id
                or BoardStore.PAGE_IDS[index] or BoardStore.newPageId(pages)
            pages[index] = { id = id, base = items, extras = {} }
        end
        return pages, true
    end
    return BoardStore.starterPages(cols, state.preset, has_light, landscape), false
end

-- 1.4.15: whether a widget of this type is on any page of any screen layout
-- the reader saved (the Battery widget logs only while it is on Home).
function BoardStore.hasType(settings, widget_type)
    local state = readState(settings)
    for _key, layout in pairs(state.custom) do
        if type(layout) == "table" and type(layout.pages) == "table" then
            for _i, page in pairs(layout.pages) do
                if type(page) == "table" and type(page.items) == "table" then
                    for _j, it in ipairs(page.items) do
                        if type(it) == "table" and it.type == widget_type then return true end
                    end
                end
            end
        end
    end
    return false
end

-- Writes the reader's pages for one screen layout. Returns the new setting.
function BoardStore.withCustomPages(settings, cols, pages, landscape)
    local state = readState(settings)
    local out = { pages = {} }
    for index, page in ipairs(pages) do
        local items = {}
        for _i, it in ipairs(page.items or page.base or {}) do
            -- 1.4.69: with its own place (free placement), when it has one.
            local at = type(it.at) == "table" and tonumber(it.at.x) and tonumber(it.at.y)
                and { x = math.floor(tonumber(it.at.x)), y = math.floor(tonumber(it.at.y)) } or nil
            table.insert(items, { type = it.type, cw = it.cw, rh = it.rh, chrome = it.chrome, props = it.props, colour = it.colour, at = at })
        end
        out.pages[index] = { id = page.id, items = items }
    end
    state.custom[BoardStore.layoutKey(cols, landscape)] = out
    return state
end

-- A deep copy of a stored value (tables copied, the rest as it is).
function BoardStore.copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = BoardStore.copy(x) end
    return out
end

-- 1.4.69: the layout before free placement, kept once per screen layout.
-- before: the stored layout ({ pages = ... }) or false for the starter pages.
-- A layout already kept is not replaced (the way back is to the first one).
function BoardStore.keepBeforeFree(state, cols, landscape, before)
    local key = BoardStore.layoutKey(cols, landscape)
    state.before_free = state.before_free or {}
    if state.before_free[key] == nil then
        state.before_free[key] = { at = os.time(), starter = before == false or nil,
            pages = type(before) == "table" and BoardStore.copy(before.pages) or nil }
    end
    return state
end

-- The kept layout for this screen layout, or nil.
function BoardStore.beforeFree(settings, cols, landscape)
    local state = readState(settings)
    return state.before_free and state.before_free[BoardStore.layoutKey(cols, landscape)] or nil
end

-- The state with the kept layout put back (and no longer kept), and true;
-- or the state as it is and false when none is kept.
function BoardStore.withBeforeFree(settings, cols, landscape)
    local state = readState(settings)
    local key = BoardStore.layoutKey(cols, landscape)
    local kept = state.before_free and state.before_free[key]
    if type(kept) ~= "table" then return state, false end
    if kept.starter or type(kept.pages) ~= "table" then state.custom[key] = nil
    else state.custom[key] = { pages = BoardStore.copy(kept.pages) } end
    state.before_free[key] = nil
    if next(state.before_free) == nil then state.before_free = nil end
    return state, true
end

function BoardStore.withPreset(settings, preset)
    local state = readState(settings)
    state.preset = preset
    state.started = true
    state.custom = {}
    return state
end

function BoardStore.withTiles(settings, tiles)
    local state = readState(settings)
    state.tiles = tiles
    return state
end

function BoardStore.withColour(settings, colour)
    local state = readState(settings)
    state.colour = BoardColour.normalize(colour)
    return state
end

return BoardStore
