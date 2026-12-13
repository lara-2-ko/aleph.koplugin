-- Modified for Aleph, 2026-11-07. Unofficial local-only fork. See NOTICE.
--[[--
The book page, laid out after BookOrbit's: the cover beside the series, title,
author, rating and status, where you stand and the Read / Details actions;
then the key facts, the description, genre chips, a shelf of similar books and
a pager through the list the page was opened from.

Everything comes from the local index (and KOReader's own sidecar data). There
is no download, sync or server state. Sections are fitted to the screen by
priority and the description takes the room that is left, so the page never
scrolls. Every tappable part is a BoardUI hit area, handled by the Browser.
]]

local UI = require("aleph_board_ui")
local Metrics = require("aleph_board_metrics")
local _ = require("aleph_gettext")
local try = require("aleph_try").call

local INK = Metrics.INK
local px, lh = Metrics.px, Metrics.lh
local text, hstack, vstack, flex, space, icon = UI.text, UI.hstack, UI.vstack, UI.flex, UI.space, UI.icon

local Detail = {}

local function wOf(widget) return widget:getSize().w end
local function hOf(widget) return widget:getSize().h end
local function hair() return math.max(1, px(0.75)) end
local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

-- A vertical stack with a gap between its present items.
local function stack(o, items)
    if o.gap then
        local spaced = {}
        for _i, item in ipairs(items) do
            if item then
                if #spaced > 0 then spaced[#spaced + 1] = space(nil, o.gap) end
                spaced[#spaced + 1] = item
            end
        end
        items = spaced
    end
    return vstack(o, items)
end

local function textWidth(str, o)
    local t = text(str, o)
    local width = wOf(t)
    if t.free then t:free() end
    return width
end

local function rule(w, col)
    return UI.rect(w, hair(), col or INK.gc)
end

local STATUS = {
    unread = { label = _("Unread"), icon = "bookmark" },
    reading = { label = _("Reading"), icon = "book-open" },
    read = { label = _("Finished"), icon = "book-check" },
    on_hold = { label = _("On hold"), icon = "circle-pause" },
    rereading = { label = _("Rereading"), icon = "repeat" },
    skimmed = { label = _("Skimmed"), icon = "fast-forward" },
}

-- Plain text for a description: HTML removed, stray markdown emphasis
-- (**bold**, *italic*) dropped, paragraphs run together.
local function cleanDescription(str)
    if type(str) ~= "string" or str == "" then return nil end
    local ok, plain = pcall(require("util").htmlToPlainTextIfHtml, str)
    if ok and type(plain) == "string" then str = plain end
    str = str:gsub("%*%*(.-)%*%*", "%1")
    str = str:gsub("%*(.-)%*", "%1")
    str = str:gsub("%s*\n+%s*", " ")
    str = str:gsub("^%s+", ""):gsub("%s+$", "")
    return str ~= "" and str or nil
end

local function seriesIndexText(index)
    local value = tonumber(index)
    if not value then return nil end
    if value == math.floor(value) then return tostring(math.floor(value)) end
    return (string.format("%.2f", value):gsub("0+$", ""):gsub("%.$", ""))
end

local function shortDate(t)
    if not t or t <= 0 then return nil end
    return require("aleph_dates").monthDay(t)
end

-- ----------------------------------------------------------------- pieces
-- A pill button. o: kind ("solid" or "outline"), icon, label, w, h, s.
local function pill(o)
    local h = o.h or px(46)
    local solid = o.kind == "solid"
    local fg = solid and "white" or "black"
    local items = {}
    if o.icon then
        items[#items + 1] = icon(o.icon, px(o.icon_size or 18), { col = fg, sw = 2.25, fill = o.icon == "play" })
    end
    if o.label then
        items[#items + 1] = text(o.label, { s = o.s or 15, b = true, col = solid and INK.white or INK.black })
    end
    if o.trail then items[#items + 1] = icon(o.trail, px(14), { col = fg, sw = 2.5 }) end
    local ring = solid and 0 or math.max(1, px(1.5))
    local inner = hstack({ gap = px(8) }, items)
    local pad = o.label and px(o.icon and 16 or 20) or 0
    local w = o.w or (o.label and (2 * pad + wOf(inner)) or h)
    local content = hstack({ w = w - 2 * ring, h = h - 2 * ring }, { flex(0), inner, flex(0) })
    return UI.box({ w = w, h = h, radius = math.floor(h / 2), border = ring, border_col = INK.black,
        bg = solid and INK.black or INK.white }, content)
end

-- Five stars, each two tap targets: the left part of a star gives a half
-- star, the rest the whole star; tapping the current rating again clears it.
-- 1.4.55: the half-star part is the left third of the star (was its left
-- half): a tap on the middle of a star gave half a star, which looks almost
-- like no change, so readers tapped again.
local function starsRow(book, size, gap)
    local items = {}
    local rating = tonumber(book.rating) or 0
    local half_w = math.floor(size / 3)
    for i = 1, 5 do
        local star
        if i <= rating then
            star = icon("star", size, { sw = 1.75, col = "black", fill = true })
        elseif i - 0.5 <= rating then
            -- Half: the outline, its left half filled.
            star = UI.overlay(size, size, {
                { widget = icon("star", size, { sw = 1.75, col = "g8" }) },
                { widget = icon("star-half", size, { sw = 1.75, col = "black", fill = true }) },
            })
        else
            star = icon("star", size, { sw = 1.75, col = "g8" })
        end
        local cell = hstack({ w = size + gap, h = px(40) }, { star, flex(0) })
        items[#items + 1] = UI.overlay(size + gap, px(40), {
            { widget = cell },
            { widget = UI.hit(UI.space(half_w, px(40)), { kind = "rate", book = book, rating = i - 0.5 }), x = 0 },
            { widget = UI.hit(UI.space(size + gap - half_w, px(40)), { kind = "rate", book = book, rating = i }), x = half_w },
        })
    end
    return hstack({}, items)
end

-- Stars, then the status; the stars shrink and the status loses its icon
-- before anything collides.
local function verdictRow(b, w)
    local st = STATUS[b.mark or b.readStatus] or STATUS.unread
    local function build(star, no_icon)
        local stars = starsRow(b, px(star), px(star >= 20 and 6 or 4))
        -- The status opens a list to change it, hence the chevron.
        local status = UI.hit(pill({ kind = "outline", icon = not no_icon and st.icon or nil, label = st.label,
            h = px(36), s = 13, icon_size = 16, trail = "chevron-down" }), { kind = "status-menu", book = b })
        return stars, status
    end
    local choice = { 16, true }
    for _i, variant in ipairs({ { 20, false }, { 20, true }, { 17, true } }) do
        local stars, status = build(variant[1], variant[2])
        if wOf(stars) + wOf(status) + px(10) <= w then choice = variant; break end
    end
    local stars, status = build(choice[1], choice[2])
    return hstack({ w = w, gap = px(10) }, { stars, flex(0), status })
end

-- 1.3.951, after BookOrbit's: the time left at this book's own pace and the
-- day it would be finished, from KOReader's reading statistics of this
-- device. The day only when the book was read in the last two weeks.
function Detail.timeLeft(b)
    local line
    try(function()
        local Data = require("aleph_board_data")
        local f = Data.forecast(b, b.md5)
        if not f or f.minutes_left < 1 then return end
        line = require("ffi/util").template(_("%1 left"), Data.formatDuration(f.minutes_left))
        if not f.recent then return end
        local day = f.days_out < 7 and f.day or f.date
        line = line .. " · " .. require("ffi/util").template(_("Finish: %1"), day)
    end)
    return line
end

-- Where the reader stands: a big percentage with the last read day, how it
-- ended, or that it is not started.
local function standing(b, w)
    local pct = math.floor((b.progressPercentage or 0) + 0.5)
    -- Another e-reader further on (Syncery's files): said under it.
    local remote, info
    try(function() remote, info = require("aleph_remote_progress").note(b) end)
    local function remoteLine()
        if not remote then return nil end
        local line = remote
        if info and info.other_copy then line = line .. " · " .. _("another copy of the file") end
        return text(line, { s = 12, b = true, col = INK.g2, w = w, lines = 2, data = true })
    end
    local function two(a, c)
        local items = { text(a, { s = 14, b = true, w = w }) }
        if c then items[#items + 1] = text(c, { s = 12, col = INK.g3, w = w }) end
        local r = remoteLine()
        if r then items[#items + 1] = r end
        return vstack({ w = w }, items)
    end
    if b.readStatus == "read" then
        local done = type(b.finishedOn) == "string" and b.finishedOn:sub(1, 10) or nil
        local head = b.mark == "skimmed" and _("Skimmed") or _("Finished")
        -- 1.4.56: a tap on it changes the finished day or adds a read again;
        -- the reads again sit beside it, the latest with "+N" for the others,
        -- and a tap lists them all.
        local rereads = {}
        if b.path or b.md5 then try(function() rereads = require("aleph_finished_log").rereadsOf(b) end) end
        if #rereads == 0 then return UI.hit(two(head, done), { kind = "finished-menu" }) end
        -- 1.4.61: Reread right after Finished (a fixed gap), not at the
        -- middle of the column (the user: "too far away").
        local gap = px(28)
        local latest = rereads[1].day
        if #rereads > 1 then latest = latest .. "  +" .. (#rereads - 1) end
        local function natural(a, c)
            local t1, t2 = text(a, { s = 14, b = true }), text(c or "", { s = 12 })
            local nw = math.max(wOf(t1), wOf(t2))
            if t1.free then t1:free() end
            if t2.free then t2:free() end
            return nw
        end
        local lw = math.min(natural(head, done), math.floor((w - gap) / 2))
        local rw = math.max(px(40), w - lw - gap)
        local function col(cw, a, c)
            return vstack({ w = cw }, { text(a, { s = 14, b = true, w = cw }), text(c or "", { s = 12, col = INK.g3, w = cw }) })
        end
        local items = { hstack({ w = w, gap = gap }, {
            UI.hit(col(lw, head, done), { kind = "finished-menu" }),
            UI.hit(col(rw, _("Reread"), latest), { kind = "rereads-menu" }),
        }) }
        local r = remoteLine()
        if r then items[#items + 1] = r end
        return vstack({ w = w }, items)
    end
    if pct <= 0 then return two(remote and _("Not started here") or _("Not started"), nil) end
    local big = text(pct .. "%", { s = 26, b = true })
    local rw = math.max(px(40), w - wOf(big) - px(12))
    local first = b.readStatus == "on_hold" and _("On hold") or (b.mark == "rereading" and _("Rereading")) or _("In progress")
    local last = shortDate(b.last_open)
    local items = { text(first, { s = 14, b = true, w = rw }) }
    if last then items[#items + 1] = text(_("Last read") .. " " .. last, { s = 12, col = INK.g3, w = rw }) end
    local r = remoteLine()
    local left = b.readStatus ~= "on_hold" and Detail.timeLeft(b) or nil
    return vstack({ w = w }, {
        hstack({ w = w, gap = px(12) }, { big, vstack({ w = rw }, items) }),
        space(nil, px(8)),
        UI.bar(w, px(6), pct, { track = INK.gd, fill = INK.black, r = px(3) }),
        left and space(nil, px(6)) or false,
        left and text(left, { s = 12, col = INK.g2, w = w, lines = 2, data = true }) or false,
        r and space(nil, px(6)) or false,
        r or false,
    })
end

-- ----------------------------------------------------------------- header
function Detail.header(br, back_label, w, no_more)
    local box = px(44)
    local maxw = math.floor(w * 0.45)
    local label = text(back_label, { s = 15, b = true, data = true })
    if wOf(label) > maxw then label = text(back_label, { s = 15, b = true, w = maxw, data = true }) end
    local back = UI.hit(hstack({ h = box, gap = px(2) }, {
        icon("chevron-left", px(24), { sw = 2.25 }), label, space(px(8), 1),
    }), { kind = "back" })
    local more = no_more and space(box, box)
        or UI.hit(hstack({ w = box, h = box }, { flex(0), icon("ellipsis", px(24), { sw = 2.25 }), flex(0) }), { kind = "detail-menu" })
    local status = UI.statusCluster({ clock = os.date("%H:%M") })
    return hstack({ w = w, h = px(48) }, { back, flex(0), status, space(px(10), 1), more })
end

-- ----------------------------------------------------------------- jacket
-- The next book of this one's series on the device: the lowest number above
-- its own, or nil.
function Detail.nextInSeries(lib, b)
    local index = tonumber(b.seriesIndex)
    if not lib or not b.series or b.series == "" or not index then return nil end
    for _i, x in ipairs(lib:query({ series = b.series, sort = "series" })) do
        if x.id ~= b.id and (tonumber(x.seriesIndex) or 0) > index then return x end
    end
end

local function columnItems(br, b, tw, nxt)
    local items = {}
    if b.series and b.series ~= "" then
        local index = seriesIndexText(b.seriesIndex)
        local label = (index and (_("Book") .. " " .. index .. " · ") or "") .. b.series
        local chev = icon("chevron-right", px(14), { sw = 2.5, col = "g3" })
        local t = text(label, { s = 13, b = true, col = INK.g3, data = true })
        if wOf(t) + px(2) + px(14) > tw then
            t = text(label, { s = 13, b = true, col = INK.g3, w = tw - px(2) - px(14), data = true })
        end
        items[#items + 1] = UI.hit(hstack({ w = tw }, { t, space(px(2), 1), chev, flex(0) }),
            { kind = "books", params = { series = b.series, sort = "series" }, title = b.series })
        if nxt then
            local nindex = seriesIndexText(nxt.seriesIndex) or "?"
            local line = require("ffi/util").template(_("Next: Book %1, %2"), nindex, nxt.title or "")
            local c = icon("chevron-right", px(14), { sw = 2.5, col = "g3" })
            local nt = text(line, { s = 12, col = INK.g3, data = true })
            if wOf(nt) + px(2) + px(14) > tw then
                nt = text(line, { s = 12, col = INK.g3, w = tw - px(2) - px(14), data = true })
            end
            items[#items + 1] = space(nil, px(3))
            items[#items + 1] = UI.hit(hstack({ w = tw }, { nt, space(px(2), 1), c, flex(0) }), { kind = "detail", book_id = nxt.id })
        end
        items[#items + 1] = space(nil, px(5))
    end
    local tf = UI.fitTitle(b.title, { b = true }, tw, { 24, 22, 20, 18, 17 }, 3)
    items[#items + 1] = text(b.title, { s = tf.s, b = true, lines = tf.lines > 1 and tf.lines or nil, w = tw, data = true })
    items[#items + 1] = space(nil, px(4))
    local authors = table.concat(b.authors or {}, ", ")
    if authors == "" then
        items[#items + 1] = text(_("Author unknown"), { s = 15, col = INK.g5, i = true, w = tw })
    else
        -- Aleph modification, 2026-11-18: a tap on an author lists their
        -- books, as "More by" does. Each name on its own when they fit on
        -- the line; one author, or names too long for it: the whole line (the
-- first author's books).
        local function authorAction(name)
            return { kind = "books", params = { author = name, sort = "title" }, title = name }
        end
        local parts, used = {}, 0
        for i, name in ipairs(b.authors) do
            local t = text(name, { s = 15, col = INK.g2, data = true })
            used = used + wOf(t)
            if i > 1 then
                local comma = text(", ", { s = 15, col = INK.g2 })
                used = used + wOf(comma)
                parts[#parts + 1] = comma
            end
            parts[#parts + 1] = UI.hit(t, authorAction(name))
        end
        if #b.authors > 1 and used <= tw then
            parts[#parts + 1] = flex(0)
            items[#items + 1] = hstack({ w = tw }, parts)
        else
            items[#items + 1] = UI.hit(text(authors, { s = 15, col = INK.g2, w = tw, data = true }), authorAction(b.authors[1]))
        end
    end
    items[#items + 1] = space(nil, px(10))
    items[#items + 1] = verdictRow(b, tw)
    items[#items + 1] = flex(px(12))
    items[#items + 1] = standing(b, tw)
    items[#items + 1] = space(nil, px(12))
    -- The action and Details side by side; Details folds to an icon when narrow.
    local gap, h = px(8), px(44)
    local full = pill({ kind = "outline", icon = "info", label = _("Details"), h = h, s = 14, icon_size = 18 })
    local det = (tw - wOf(full) - gap < px(120)) and pill({ kind = "outline", icon = "info", h = h, icon_size = 18 }) or full
    local pct = b.progressPercentage or 0
    local verb = b.readStatus == "read" and _("Read again") or (pct > 0 and _("Resume") or _.pgettext("Open the book", "Read"))
    local primary = UI.hit(pill({ kind = "solid", icon = "play", label = verb, w = tw - wOf(det) - gap, h = h, s = 14 }),
        { kind = "open", book = b })
    items[#items + 1] = hstack({ w = tw, gap = gap }, { primary, UI.hit(det, { kind = "info", book = b }) })
    return items
end

function Detail.jacket(br, b, w)
    local gut = px(16)
    local box_w = math.min(px(150), math.floor(w * 0.36 + 0.5))
    local box_h = math.floor(box_w * 1.5 + 0.5)
    local tw = w - box_w - gut
    local nxt
    try(function() nxt = Detail.nextInSeries(br.local_library, b) end)
    -- A measuring pass: its hit areas are dropped again.
    local mark = UI.hitMark()
    local col_h = hOf(vstack({ w = tw }, columnItems(br, b, tw, nxt)))
    UI.hitTrim(mark)
    local column = vstack({ w = tw, h = math.max(box_h, col_h) }, columnItems(br, b, tw, nxt))
    br:prepareCover(b)
    local cover = UI.cover(b, box_w, box_h, { path = b.cover_path, border = math.max(1, px(1)), border_col = INK.g6, valign = "top" })
    return hstack({ w = w, valign = "top", gap = gut }, { cover, column })
end

-- ------------------------------------------------------------------ facts
function Detail.facts(b, w)
    local pad = px(12)
    local size = b.size and string.format("%.1f MB", b.size / 1048576) or nil
    local year = Detail.yearOf(b)
    local cells = {
        year and { tostring(year), _("Published") } or { require("aleph_dates").monthYear(b.added or os.time()), _("Added") },
        { (b.props and require("aleph_language").name(b.props.language)) or "—", _("Language") },
    }
    -- The page count: Calibre's when it has one, otherwise KOReader's.
    local ok, pages = pcall(function() return require("aleph_pages").of(b) end)
    if ok and pages then
        cells[#cells + 1] = { tostring(pages.pages), pages.calibre and _("Pages") or _("Pages in KOReader") }
    end
    cells[#cells + 1] = { (b.format and b.format ~= "" and b.format or "—") .. (size and (" · " .. size) or ""), _("On this device") }
    local cw = math.floor(w / #cells)
    local cell_h = lh(16) + lh(13) + px(4)
    local parts = {}
    for i, c in ipairs(cells) do
        local inner_w = cw - (i > 1 and (hair() + pad) or 0)
        local col = vstack({ w = inner_w }, {
            text(c[1], { s = 16, b = true, w = inner_w, data = true }),
            text(c[2], { s = 13, col = INK.g4, w = inner_w, data = true }),
        })
        if i > 1 then
            parts[#parts + 1] = UI.rect(hair(), cell_h, INK.gc)
            parts[#parts + 1] = space(pad, 1)
        end
        parts[#parts + 1] = col
    end
    local row = hstack({ w = w, h = cell_h }, parts)
    return vstack({ w = w }, { rule(w), space(nil, px(8)), row, space(nil, px(8)), rule(w) })
end

-- ------------------------------------------------------------------ chips
-- Genre chips on one row, then "+N" for the ones that did not fit.
function Detail.chips(b, w, source)
    local genres = b.genres or {}
    if #genres == 0 then return nil end
    local h = px(34)
    local ring = math.max(1, px(1.25))
    local gap, padx, plus_w = px(8), px(14), px(46)
    local parts, used, shown = {}, 0, 0
    for i, g in ipairs(genres) do
        local label = text(g, { s = 13, data = true })
        local cw = wOf(label) + 2 * padx
        local next_used = used + (shown > 0 and gap or 0) + cw
        local reserve = (i < #genres) and (gap + plus_w) or 0
        if next_used + reserve > w then
            if shown > 0 then break end
            cw = w - reserve
            label = text(g, { s = 13, w = math.max(px(16), cw - 2 * padx), data = true })
            next_used = cw
        end
        parts[#parts + 1] = UI.hit(UI.box({ w = cw, h = h, radius = math.floor(h / 2), border = ring, border_col = INK.black, bg = INK.white },
            hstack({ w = cw - 2 * ring, h = h - 2 * ring }, { flex(0), label, flex(0) })),
            { kind = "books", params = { genre = g, sort = "title" }, title = g, source = source })
        used, shown = next_used, shown + 1
    end
    if shown < #genres then
        local plus = text("+" .. (#genres - shown), { s = 13, b = true })
        parts[#parts + 1] = UI.hit(UI.box({ w = plus_w, h = h, radius = math.floor(h / 2), bg = INK.ge },
            hstack({ w = plus_w, h = h }, { flex(0), plus, flex(0) })), { kind = "genres-sheet", book = b })
    end
    parts[#parts + 1] = flex(0)
    return hstack({ w = w, h = h, gap = gap }, parts)
end

-- ----------------------------------------------------------------- shelf
local function shelfSize(w)
    local gap = px(10)
    local cw = math.floor((w - 4 * gap) / 5)
    local ch = math.floor(cw * 1.5)
    return gap, cw, ch, lh(14) + px(8) + ch
end

-- The height of the shelf's heading: a line of text, or the tabs (taller, to
-- be tapped, with the rule under the chosen one).
-- 1.3.953: `compact`, for a full page: the tabs, their rule and a smaller gap
-- take exactly the room of the plain label, so neither tab is ever dropped.
local function shelfHeadHeight(tabs, compact)
    if #tabs < 2 then return lh(14) end
    if compact then return lh(14) + px(4) end
    return math.max(px(32), lh(14) + px(6))
end

local function shelfGap(tabs, compact)
    return (compact and #tabs > 1) and px(4) or px(8)
end

function Detail.shelfHeight(w, tabs, compact)
    local _gap, _cw, ch = shelfSize(w)
    return shelfHeadHeight(tabs, compact) + shelfGap(tabs, compact) + ch
end

-- 1.3.950, after BookOrbit's: one label, or Similar books and More by <author>
-- as tabs, the chosen one underlined; on the author's tab, "All" lists them.
local function shelfHead(b, w, tabs, chosen, source, compact)
    if #tabs < 2 then return text(chosen.label, { s = 14, b = true, w = w, data = true }) end
    local h = shelfHeadHeight(tabs, compact)
    local all
    if chosen.kind == "author" then
        all = hstack({ h = h, gap = px(2) }, { text(_("All"), { s = 13, b = true }), icon("chevron-right", px(15), { sw = 2.5 }) })
    end
    local gap = px(20)
    local avail = w - (all and (wOf(all) + px(12)) or 0) - gap * (#tabs - 1)
    local labels, widths, total = {}, {}, 0
    for i, tab in ipairs(tabs) do
        labels[i], widths[i] = tab.label, textWidth(tab.label, { s = 14, b = true, data = true })
        total = total + widths[i]
    end
    -- A long author name gives way to "More by this author", then is cut.
    for i, tab in ipairs(tabs) do
        if total > avail and tab.short then
            local short = textWidth(tab.short, { s = 14, b = true, data = true })
            total = total - widths[i] + short
            labels[i], widths[i] = tab.short, short
        end
    end
    local items = {}
    for i, tab in ipairs(tabs) do
        local lw = widths[i]
        if total > avail and tab.kind == "author" then lw = math.max(px(40), lw - (total - avail)) end
        local on = tab.kind == chosen.kind
        local cell = vstack({ w = lw, h = h }, {
            flex(0),
            text(labels[i], { s = 14, b = true, col = on and INK.black or INK.g4, w = lw, data = true }),
            space(nil, compact and px(2) or px(4)),
            UI.rect(lw, px(2), on and INK.black or INK.white),
        })
        items[#items + 1] = UI.hit(cell, { kind = "shelf-tab", value = tab.kind, book_id = b.id })
        if i < #tabs then items[#items + 1] = space(gap, 1) end
    end
    items[#items + 1] = flex(0)
    if all then
        items[#items + 1] = UI.hit(all, { kind = "books", params = { author = chosen.author, sort = "title" },
            title = chosen.author, source = source })
    end
    return hstack({ w = w, h = h, valign = "bottom" }, items)
end

-- The tab last chosen on this book's page, else the first.
local function chosenTab(br, b, tabs)
    local want = br.detail_shelf and br.detail_shelf.id == b.id and br.detail_shelf.kind
    for _i, tab in ipairs(tabs) do
        if tab.kind == want then return tab end
    end
    return tabs[1]
end

function Detail.shelf(br, b, tabs, w, source, compact)
    local gap, cw, ch = shelfSize(w)
    local chosen = chosenTab(br, b, tabs)
    local books, cells = chosen.books, {}
    for i = 1, 5 do
        local book = books[i]
        if book then
            cells[#cells + 1] = UI.hit(br:cover(book, cw, ch), { kind = "detail", book_id = book.id, list = { label = chosen.label, books = books } })
        else
            cells[#cells + 1] = space(cw, ch)
        end
    end
    return stack({ w = w, gap = shelfGap(tabs, compact) }, { shelfHead(b, w, tabs, chosen, source, compact), hstack({ w = w, gap = gap }, cells) })
end

-- Books sharing this one's genres, and the author's other books: each a tab
-- when there is any of it.
local function shelfTabs(lib, b)
    local tabs = {}
    local similar = lib:similar(b, 5)
    if #similar > 0 then tabs[#tabs + 1] = { kind = "similar", label = _("Similar books"), books = similar } end
    local author = b.authors and b.authors[1]
    if author then
        local others = {}
        for _i, x in ipairs(lib:query({ author = author, sort = "title" })) do
            if x.id ~= b.id then
                others[#others + 1] = x
                if #others == 5 then break end
            end
        end
        if #others > 0 then
            tabs[#tabs + 1] = { kind = "author", author = author, label = _("More by") .. " " .. author,
                short = _("More by this author"), books = others }
        end
    end
    return tabs
end

-- The shelf for the room left (`avail`, after a gap `g`), compact when the
-- page is short of room; or nil.
local function fittedShelf(br, lib, b, w, avail, g, source)
    local _gap, _cw, _ch, plain_h = shelfSize(w)
    if avail < g + plain_h then return nil end
    local tabs = shelfTabs(lib, b)
    if #tabs == 0 then return nil end
    local compact = #tabs > 1 and avail < g + Detail.shelfHeight(w, tabs)
    return Detail.shelf(br, b, tabs, w, source, compact), Detail.shelfHeight(w, tabs, compact)
end

-- The year a book came out, for the facts: the library's, else read from its
-- OPF now (once; the filters read it only when Extra filters is on).
function Detail.yearOf(b)
    if not b.year and b.path and b.opf == nil then
        try(function() require("aleph_local").fillOpf(b, b.path, b.koreader_pages, true) end)
    end
    return tonumber(b.year)
end

-- ------------------------------------------------------------------ pager
function Detail.pager(br, b, w)
    local list = br.detail_list
    if not list or not list.books or #list.books < 2 then return nil end
    local idx
    for i, x in ipairs(list.books) do
        if x.id == b.id then idx = i; break end
    end
    if not idx then return nil end
    local fh = px(48)
    local label = list.label or ""
    local mid_w = math.floor(clamp(textWidth(label, { s = 11 }) + px(12), px(92), w * 0.36) + 0.5)
    local side_w = math.floor((w - mid_w) / 2)
    local function side(dir)
        local other = list.books[idx + dir]
        if not other then return space(side_w, 1) end
        local chev = icon(dir < 0 and "chevron-left" or "chevron-right", px(20), { sw = 2.5 })
        local room = side_w - px(20) - px(4)
        local t = text(other.title, { s = 13, b = true, data = true })
        if wOf(t) > room then t = text(other.title, { s = 13, b = true, w = room, data = true }) end
        local items = dir < 0 and { chev, t, flex(0) } or { flex(0), t, chev }
        return UI.hit(hstack({ w = side_w, h = fh, gap = px(4) }, items), { kind = "detail-go", delta = dir })
    end
    local mid = vstack({ w = mid_w, align = "center" }, {
        text(idx .. " " .. _("of") .. " " .. #list.books, { s = 13, b = true }),
        text(label, { s = 11, col = INK.g4, w = mid_w, align = "center", data = true }),
    })
    local row = hstack({ w = w, h = fh - hair() }, { side(-1), mid, side(1) })
    return vstack({ w = w }, { rule(w, INK.gb), row })
end

-- ------------------------------------------------------------------- page
function Detail.build(br, m)
    local b = (br.bookById and br:bookById(br.detail_book.id)) or br.by_id[br.detail_book.id] or br.detail_book
    if b.cw then return Detail.buildCweb(br, m, b) end
    local margin = px(20)
    local w = m.w - 2 * margin
    local g = px(14)
    local back_label = br.detail_from == "home" and _("Home") or (br.library_title or _("Library"))

    local header = Detail.header(br, back_label, w)
    local jacket = Detail.jacket(br, b, w)
    local facts = Detail.facts(b, w)
    local pager = Detail.pager(br, b, w)

    local avail = m.h - 2 * margin - (hOf(header) + g + hOf(jacket) + g + hOf(facts) + (pager and (g + hOf(pager)) or 0))
    local line_h = lh(14)
    local desc_text = cleanDescription(b.props and b.props.description)
    local min_desc = desc_text and (g + 2 * line_h) or 0

    local chips = Detail.chips(b, w)
    if chips then
        if avail - min_desc >= g + hOf(chips) then avail = avail - g - hOf(chips) else chips = nil end
    end
    local shelf, shelf_h = fittedShelf(br, br.local_library, b, w, avail - min_desc, g)
    if shelf then avail = avail - g - shelf_h end

    local items = { header, jacket, facts }
    if desc_text then
        -- Cut short, the description ends in "Read all", and either opens
        -- About this book with the whole of it, page by page.
        local lines = clamp(math.floor((avail - g) / line_h), 1, 7)
        local more_h = lh(14) + px(2)
        local cut = false
        try(function() cut = require("aleph_text_pages").linesNeeded(desc_text, { s = 14 }, w) > lines end)
        local show_more = cut and avail - g >= lines * line_h + more_h
        if cut and not show_more and lines > 1 then lines, show_more = lines - 1, true end
        local about = text(desc_text, { s = 14, w = w, lines = lines, data = true })
        if show_more then
            local more = hstack({ gap = px(2) }, { text(_("Read all"), { s = 13, b = true }), icon("chevron-right", px(15), { sw = 2.5 }) })
            about = vstack({ w = w }, { about, space(nil, px(2)), more })
        end
        items[#items + 1] = UI.hit(about, { kind = "about", book = b })
    else
        items[#items + 1] = text(_("No description in this book's metadata."), { s = 14, col = INK.g5, i = true, w = w })
    end
    if chips then items[#items + 1] = chips end
    if shelf then items[#items + 1] = shelf end
    items[#items + 1] = flex(0)
    if pager then items[#items + 1] = pager end
    return stack({ w = m.w, h = m.h, pad = { margin, margin, margin, margin }, gap = g }, items)
end

-- ============================================== a book in Calibre-Web
-- Aleph modification, 2026-11-21 (1.3.17): a book of Calibre-Web's, opened
-- from the Library showing Calibre-Web (aleph_cweb_library.lua), laid out as
-- a book on the device is: cover, series, title, authors, rating and status,
-- then Read (on the device) or Download, the facts, the description (without
-- the RATING / TAGS / SERIES lines Calibre puts before it), the genres and
-- more books from Calibre-Web. A book that is on the device shows its
-- reading status and progress, and Update when Calibre-Web has a newer file.
local function cwebStars(b, mine, size, gap)
    if mine then return starsRow(mine, size, gap) end
    local items = {}
    local rating = tonumber(b.rating) or 0
    for i = 1, 5 do
        local star
        if i <= rating then star = icon("star", size, { sw = 1.75, col = "black", fill = true })
        elseif i - 0.5 <= rating then
            star = UI.overlay(size, size, {
                { widget = icon("star", size, { sw = 1.75, col = "g8" }) },
                { widget = icon("star-half", size, { sw = 1.75, col = "black", fill = true }) },
            })
        else star = icon("star", size, { sw = 1.75, col = "g8" }) end
        items[#items + 1] = hstack({ w = size + gap, h = px(40) }, { star, flex(0) })
    end
    return hstack({}, items)
end

local function cwebVerdict(b, w)
    local mine = b.local_book
    local function build(star, no_icon)
        local stars = cwebStars(b, mine, px(star), px(star >= 20 and 6 or 4))
        local status
        if mine then
            local st = STATUS[mine.mark or mine.readStatus] or STATUS.unread
            status = UI.hit(pill({ kind = "outline", icon = not no_icon and st.icon or nil, label = st.label,
                h = px(36), s = 13, icon_size = 16, trail = "chevron-down" }), { kind = "status-menu", book = mine })
        else
            status = pill({ kind = "outline", icon = not no_icon and "cloud" or nil, label = require("aleph_cweb").label(_("Calibre-Web")), h = px(36), s = 13, icon_size = 16 })
        end
        return stars, status
    end
    local choice = { 16, true }
    for _i, variant in ipairs({ { 20, false }, { 20, true }, { 17, true } }) do
        local stars, status = build(variant[1], variant[2])
        if wOf(stars) + wOf(status) + px(10) <= w then choice = variant; break end
    end
    local stars, status = build(choice[1], choice[2])
    return hstack({ w = w, gap = px(10) }, { stars, flex(0), status })
end

local function sizeText(bytes)
    if not bytes or bytes <= 0 then return nil end
    if bytes >= 1048576 then return string.format("%.1f MB", bytes / 1048576) end
    return string.format("%d KB", math.max(1, math.floor(bytes / 1024)))
end
Detail.sizeText = sizeText

-- The file Download takes: the format chosen on this page, else EPUB.
function Detail.cwebFile(br, b)
    return require("aleph_cweb").bestFile(b.cw, br.cweb_ext and br.cweb_ext[b.id] or nil)
end

local function cwebColumn(br, b, tw)
    local items = {}
    local function books(params, title) return { kind = "books", params = params, title = title, source = "cweb" } end
    if b.series and b.series ~= "" then
        local index = seriesIndexText(b.seriesIndex)
        local label = (index and (_("Book") .. " " .. index .. " · ") or "") .. b.series
        local chev = icon("chevron-right", px(14), { sw = 2.5, col = "g3" })
        local t = text(label, { s = 13, b = true, col = INK.g3, data = true })
        if wOf(t) + px(2) + px(14) > tw then
            t = text(label, { s = 13, b = true, col = INK.g3, w = tw - px(2) - px(14), data = true })
        end
        items[#items + 1] = UI.hit(hstack({ w = tw }, { t, space(px(2), 1), chev, flex(0) }), books({ series = b.series, sort = "series" }, b.series))
        items[#items + 1] = space(nil, px(5))
    end
    local tf = UI.fitTitle(b.title, { b = true }, tw, { 24, 22, 20, 18, 17 }, 3)
    items[#items + 1] = text(b.title, { s = tf.s, b = true, lines = tf.lines > 1 and tf.lines or nil, w = tw, data = true })
    items[#items + 1] = space(nil, px(4))
    local authors = table.concat(b.authors or {}, ", ")
    if authors == "" then
        items[#items + 1] = text(_("Author unknown"), { s = 15, col = INK.g5, i = true, w = tw })
    else
        items[#items + 1] = UI.hit(text(authors, { s = 15, col = INK.g2, w = tw, lines = 2, data = true }),
            books({ author = b.authors[1], sort = "title" }, b.authors[1]))
    end
    items[#items + 1] = space(nil, px(10))
    items[#items + 1] = cwebVerdict(b, tw)
    items[#items + 1] = flex(px(12))
    local mine = b.local_book
    if mine then
        items[#items + 1] = standing(mine, tw)
    elseif b.on_device then
        items[#items + 1] = vstack({ w = tw }, { text(_("On this device"), { s = 14, b = true, w = tw }) })
    else
        local file = Detail.cwebFile(br, b)
        local size = file and sizeText(file.size)
        items[#items + 1] = vstack({ w = tw }, {
            text(_("Not on this device"), { s = 14, b = true, w = tw }),
            file and text(file.ext:upper() .. (size and (" · " .. size) or ""), { s = 12, col = INK.g3, w = tw }) or false,
        })
    end
    if b.update and not br.cweb_busy then
        items[#items + 1] = space(nil, px(6))
        items[#items + 1] = text(require("aleph_cweb").label(_("Calibre-Web has a newer file.")), { s = 12, b = true, col = INK.g2, w = tw, lines = 2 })
    end
    items[#items + 1] = space(nil, px(12))
    local gap, h = px(8), px(44)
    local busy = br.cweb_busy and br.cweb_busy.id == b.id and br.cweb_busy.mode or nil
    if busy then
        items[#items + 1] = pill({ kind = "outline", icon = "download", label = busy == "update" and _("Updating…") or _("Downloading…"), w = tw, h = h, s = 14 })
    elseif b.on_device then
        local second
        if b.update then
            local full = pill({ kind = "outline", icon = "refresh-cw", label = _("Update"), h = h, s = 14, icon_size = 18 })
            second = (tw - wOf(full) - gap < px(120)) and pill({ kind = "outline", icon = "refresh-cw", h = h, icon_size = 18 }) or full
            second = UI.hit(second, { kind = "cweb-update", book = b })
        elseif mine then
            local full = pill({ kind = "outline", icon = "info", label = _("Details"), h = h, s = 14, icon_size = 18 })
            second = (tw - wOf(full) - gap < px(120)) and pill({ kind = "outline", icon = "info", h = h, icon_size = 18 }) or full
            second = UI.hit(second, { kind = "info", book = mine })
        end
        local pct = mine and mine.progressPercentage or 0
        local verb = mine and mine.readStatus == "read" and _("Read again") or (pct > 0 and _("Resume") or _.pgettext("Open the book", "Read"))
        local primary = UI.hit(pill({ kind = "solid", icon = "play", label = verb, w = tw - (second and (wOf(second) + gap) or 0), h = h, s = 14 }),
            { kind = "cweb-open", book = b })
        items[#items + 1] = hstack({ w = tw, gap = gap }, { primary, second or false })
    else
        local file = Detail.cwebFile(br, b)
        local n = #(b.cw.files or {})
        local second
        if n > 1 then
            second = UI.hit(pill({ kind = "outline", label = file and file.ext:upper() or _("Format"), h = h, s = 14, trail = "chevron-down" }),
                { kind = "cweb-format", book = b })
        end
        local primary = UI.hit(pill({ kind = "solid", icon = "download", label = _("Download"), w = tw - (second and (wOf(second) + gap) or 0), h = h, s = 14 }),
            { kind = "cweb-download", book = b })
        items[#items + 1] = hstack({ w = tw, gap = gap }, { primary, second or false })
    end
    return items
end

local function cwebJacket(br, b, w)
    local gut = px(16)
    local box_w = math.min(px(150), math.floor(w * 0.36 + 0.5))
    local box_h = math.floor(box_w * 1.5 + 0.5)
    local tw = w - box_w - gut
    local mark = UI.hitMark()
    local col_h = hOf(vstack({ w = tw }, cwebColumn(br, b, tw)))
    UI.hitTrim(mark)
    local column = vstack({ w = tw, h = math.max(box_h, col_h) }, cwebColumn(br, b, tw))
    br:prepareCover(b)
    local cover
    if b.cover_path then
        cover = UI.cover(b, box_w, box_h, { path = b.cover_path, border = math.max(1, px(1)), border_col = INK.g6, valign = "top" })
    else
        cover = UI.box({ w = box_w, h = box_h, border = math.max(1, px(1)), border_col = INK.g6, bg = INK.ge },
            hstack({ w = box_w - 2, h = box_h - 2 }, { flex(0), icon("book", math.floor(box_w * 0.4), { sw = 1.75, col = "gb" }), flex(0) }))
    end
    return hstack({ w = w, valign = "top", gap = gut }, { cover, column })
end

local function cwebFacts(br, b, w)
    local pad = px(12)
    local cells = {}
    local year = tonumber(b.year) or (b.local_book and Detail.yearOf(b.local_book))
    if year then
        cells[#cells + 1] = { tostring(year), _("Published") }
    elseif b.added_real and b.added and b.added > 0 then
        cells[#cells + 1] = { require("aleph_dates").monthYear(b.added), _("Added") }
    end
    cells[#cells + 1] = { (b.props and b.props.language and require("aleph_language").name(b.props.language)) or "—", _("Language") }
    local file = b.on_device and nil or Detail.cwebFile(br, b)
    local fmt = b.on_device and (b.local_book and b.local_book.format or (b.local_ext and b.local_ext:upper()))
        or (file and file.ext:upper()) or b.format or "—"
    local size = b.on_device and (b.local_book and b.local_book.size) or (file and file.size)
    cells[#cells + 1] = { fmt .. ((sizeText(size)) and (" · " .. sizeText(size)) or ""), b.on_device and _("On this device") or require("aleph_cweb").label(_("Calibre-Web")) }
    while #cells > 4 do table.remove(cells, 1) end
    local cw = math.floor(w / #cells)
    local cell_h = lh(16) + lh(13) + px(4)
    local parts = {}
    for i, c in ipairs(cells) do
        local inner_w = cw - (i > 1 and (hair() + pad) or 0)
        local col = vstack({ w = inner_w }, {
            text(c[1], { s = 16, b = true, w = inner_w, data = true }),
            text(c[2], { s = 13, col = INK.g4, w = inner_w, data = true }),
        })
        if i > 1 then
            parts[#parts + 1] = UI.rect(hair(), cell_h, INK.gc)
            parts[#parts + 1] = space(pad, 1)
        end
        parts[#parts + 1] = col
    end
    local row = hstack({ w = w, h = cell_h }, parts)
    return vstack({ w = w }, { rule(w), space(nil, px(8)), row, space(nil, px(8)), rule(w) })
end


function Detail.buildCweb(br, m, b)
    -- 1.3.25: descriptions are kept in files of their own, read here.
    pcall(function() require("aleph_cweb_library").fillDescription(b) end)
    local margin = px(20)
    local w = m.w - 2 * margin
    local g = px(14)
    local back_label = br.detail_from == "home" and _("Home") or (br.library_title_shown or br.library_title or require("aleph_cweb").label(_("Calibre-Web")))
    local header = Detail.header(br, back_label, w, not b.local_book)
    local jacket = cwebJacket(br, b, w)
    local facts = cwebFacts(br, b, w)
    local pager = Detail.pager(br, b, w)
    local avail = m.h - 2 * margin - (hOf(header) + g + hOf(jacket) + g + hOf(facts) + (pager and (g + hOf(pager)) or 0))
    local line_h = lh(14)
    local desc_text = cleanDescription(b.props and b.props.description)
    local min_desc = desc_text and (g + 2 * line_h) or 0
    local chips = Detail.chips(b, w, "cweb")
    if chips then
        if avail - min_desc >= g + hOf(chips) then avail = avail - g - hOf(chips) else chips = nil end
    end
    local shelf, shelf_h
    try(function()
        local lib = br.library and br:library()
        if lib then shelf, shelf_h = fittedShelf(br, lib, b, w, avail - min_desc, g, "cweb") end
    end)
    if shelf then avail = avail - g - shelf_h end
    local items = { header, jacket, facts }
    if desc_text then
        local lines = clamp(math.floor((avail - g) / line_h), 1, 7)
        local more_h = lh(14) + px(2)
        local cut = false
        try(function() cut = require("aleph_text_pages").linesNeeded(desc_text, { s = 14 }, w) > lines end)
        local show_more = cut and avail - g >= lines * line_h + more_h
        if cut and not show_more and lines > 1 then lines, show_more = lines - 1, true end
        local about = text(desc_text, { s = 14, w = w, lines = lines, data = true })
        if show_more then
            local more = hstack({ gap = px(2) }, { text(_("Read all"), { s = 13, b = true }), icon("chevron-right", px(15), { sw = 2.5 }) })
            about = vstack({ w = w }, { about, space(nil, px(2)), more })
        end
        items[#items + 1] = UI.hit(about, { kind = "about", book = b })
    else
        items[#items + 1] = text(_("No description in this book's metadata."), { s = 14, col = INK.g5, i = true, w = w })
    end
    if chips then items[#items + 1] = chips end
    if shelf then items[#items + 1] = shelf end
    items[#items + 1] = flex(0)
    if pager then items[#items + 1] = pager end
    return stack({ w = m.w, h = m.h, pad = { margin, margin, margin, margin }, gap = g }, items)
end
Detail._cleanDescription = cleanDescription

Detail._starsRow = starsRow -- tests
Detail._standing = standing -- tests

return Detail
