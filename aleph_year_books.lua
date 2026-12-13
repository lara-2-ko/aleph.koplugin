-- Aleph modification, 2026-12-12 (1.4.94): Year in books, after Goodreads'
-- page of the same name. Opened from the Reading goal page ("Year in books",
-- beside Folders not counted).
--[[--
The year's books as the goal counts them (aleph_goal_page.lua Page.items:
the books finished that year and counted, read again, added by hand, finished
on the other e-reader), and from them:

  books read, pages read (the page counts of the books whose length is known),
  shortest and longest book, average length, average rating (the books rated)
  and the highest rated, the most read author (two books or more), the first
  and the last book of the year;
  highlights and notes made that year (KOReader's date on each highlight, in
  every book on this device, finished or not);
  time read that year and the busiest month (this e-reader's statistics);

then the covers of the year's books, newest first. In pages, like the goal
page; nothing on it is changed from here.
]]

local Device = require("device")
local UIManager = require("ui/uimanager")
local T = require("ffi/util").template
local _ = require("aleph_gettext")
local try = require("aleph_try").call

local YB = {}

local function num(n)
    n = math.floor((tonumber(n) or 0) + 0.5)
    local neg = n < 0 and "-" or ""
    local s = tostring(math.abs(n))
    local sep = _.pgettext and _.pgettext("Thousands separator", ",") or ","
    local parts = {}
    while #s > 3 do
        table.insert(parts, 1, s:sub(-3))
        s = s:sub(1, -4)
    end
    table.insert(parts, 1, s)
    return neg .. table.concat(parts, sep)
end
YB.num = num

local function firstAuthor(a)
    if type(a) == "table" then a = a[1] end
    a = tostring(a or ""):gsub("\n.*$", ""):gsub(",.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
    return a
end

-- rows: the counted rows of aleph_goal_page Page.items (each with .src, the
-- book or entry it came from). books: the device's books (highlights).
-- months: { seconds = {12}, pages = {12} } (the statistics) or nil.
-- Pure, for tests.
function YB.stats(rows, books, year, months)
    year = tostring(year)
    local s = { books = #rows, pages = 0, known = 0, rated = 0, rating_sum = 0, rereads = 0,
        highlights = 0, notes = 0, hl_books = 0 }
    local authors, author_order = {}, {}
    for _i, it in ipairs(rows) do
        local src = it.src or {}
        local p = tonumber(src.pages)
        if p and p > 0 then
            p = math.floor(p + 0.5)
            s.pages, s.known = s.pages + p, s.known + 1
            if not s.shortest or p < s.shortest.pages then s.shortest = { title = it.title, pages = p, item = it } end
            if not s.longest or p > s.longest.pages then s.longest = { title = it.title, pages = p, item = it } end
        end
        local r = tonumber(src.rating)
        if r and r > 0 then
            s.rated, s.rating_sum = s.rated + 1, s.rating_sum + r
            if not s.top or r > s.top.rating then s.top = { title = it.title, rating = r, item = it } end
        end
        if it.reread then s.rereads = s.rereads + 1 end
        local a = firstAuthor(it.authors)
        if a ~= "" then
            if not authors[a] then authors[a] = 0; author_order[#author_order + 1] = a end
            authors[a] = authors[a] + 1
        end
        local day = tostring(it.day or "")
        if day ~= "" then
            if not s.first or day < tostring(s.first.day) then s.first = it end
            if not s.last or day > tostring(s.last.day) then s.last = it end
        end
    end
    if s.known > 0 then s.average = math.floor(s.pages / s.known + 0.5) end
    if s.rated > 0 then s.rating = s.rating_sum / s.rated end
    for _i, a in ipairs(author_order) do
        if authors[a] >= 2 and (not s.author or authors[a] > s.author.books) then s.author = { name = a, books = authors[a] } end
    end
    for _i, b in ipairs(books or {}) do
        local here = 0
        for _j, h in ipairs(type(b.highlights) == "table" and b.highlights or {}) do
            if tostring(h.datetime or ""):sub(1, 4) == year then
                here = here + 1
                if type(h.note) == "string" and h.note:match("%S") then s.notes = s.notes + 1 end
            end
        end
        if here > 0 then
            s.highlights, s.hl_books = s.highlights + here, s.hl_books + 1
            if not s.hl_top or here > s.hl_top.n then s.hl_top = { title = b.title or "?", n = here, item = { title = b.title, src = b } } end
        end
    end
    if type(months) == "table" and type(months.seconds) == "table" then
        local total, best = 0, nil
        for m = 1, 12 do
            local sec = tonumber(months.seconds[m]) or 0
            total = total + sec
            if sec > 0 and (not best or sec > months.seconds[best]) then best = m end
        end
        s.seconds, s.busiest = total, best
    end
    return s
end

-- --------------------------------------------------------------- the page
local function turn(page, delta)
    local to = math.max(1, math.min(page.count or 1, (page.index or 1) + delta))
    if to == page.index then return end
    page.index = to
    page:refresh(Device:hasEinkScreen() and "partial" or "ui")
end

local function dayLabel(day)
    local y, m, d = tostring(day or ""):match("^(%d+)-(%d+)-(%d+)")
    if not y then return tostring(day or "") end
    local t = os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 }
    local ok, str = pcall(function() return require("aleph_dates").dayMonth(t) end)
    return ok and str or day
end

local function ratingLabel(r)
    local str = string.format("%.1f", r)
    return (str:gsub("%.0$", ""))
end

local function hoursLabel(sec)
    local m = math.floor((sec or 0) / 60 + 0.5)
    if m < 60 then return T(_("%1 min"), m) end
    return T(_("%1 h"), num(m / 60))
end

-- The page's blocks: { w = widget, label = true|nil }, top to bottom.
local function blocks(page, w)
    local BoardMetrics = require("aleph_board_metrics")
    local BoardUI = require("aleph_board_ui")
    local MenuUI = require("aleph_menu_ui")
    local INK, px = BoardMetrics.INK, BoardMetrics.px
    local text, vstack, hstack, space, flex = BoardUI.text, BoardUI.vstack, BoardUI.hstack, BoardUI.space, BoardUI.flex
    local s, rows = page.stats, page.rows
    local out = {}
    local iw = MenuUI.rowsIn(w)

    -- Two big numbers.
    local gap = px(10)
    local tw = math.floor((w - gap) / 2)
    local function tile(n, label, icon_name)
        return MenuUI.card(tw, {
            space(nil, px(14)),
            hstack({ w = tw - 2 * px(MenuUI.CARD_PAD or 16) }, { BoardUI.icon(icon_name, px(22), { sw = 2 }), flex(0) }),
            space(nil, px(6)),
            text(n, { s = 34, b = true, data = true, w = tw - 2 * px(MenuUI.CARD_PAD or 16) }),
            text(label, { s = 14, col = INK.g4, w = tw - 2 * px(MenuUI.CARD_PAD or 16) }),
            space(nil, px(14)),
        }, { fill = true })
    end
    out[#out + 1] = { w = hstack({ w = w }, {
        tile(num(s.books), _.ngettext("book read", "books read", s.books), "book-check"), space(gap, 1),
        tile(num(s.pages), _.ngettext("page read", "pages read", s.pages), "book-open-text"),
    }) }
    if s.known < s.books and s.books > 0 then
        out[#out + 1] = { w = vstack({ w = w }, { space(nil, px(6)),
            text(T(_("Pages counted for %1 of %2 books (the others' length is not known)."), s.known, s.books), { s = 12, col = INK.g4, w = w, lines = 2 }) }) }
    end

    local Local
    try(function() Local = require("aleph_local") end)
    local function coverPath(it)
        local path
        if it and it.src and it.src.path and Local and Local.cachedCover then
            try(function() path = Local.cachedCover(it.src) end)
        end
        return path
    end
    -- Aleph modification, 2026-12-13 (1.4.105): the shortest and the longest
    -- book show their cover beside the page count. 1.4.108: bigger, and on
    -- the most highlighted, first and latest book too; the most read
    -- author's portrait when Author portraits has one.
    local CW, CH = 44, 66
    local ROW_H = CH + 16
    local function smallCover(it)
        if not it then return nil end
        local path = coverPath(it)
        return BoardUI.cover({ title = it.title }, px(CW), px(CH), { path = path, border = path and math.max(1, px(1)) or nil, border_col = INK.g8 })
    end
    local function portrait(name)
        if not page.portraits or not name then return nil end
        local pic
        try(function()
            local Portraits = require("aleph_portraits")
            local path = Portraits.pathFor(name)
            if path then pic = Portraits.widget(path, px(CH - 6)) end
        end)
        return pic
    end
    local function pages(n) return T(_.ngettext("%1 page", "%1 pages", n), num(n)) end
    local function section(title, list)
        local r = {}
        for _i, x in ipairs(list) do if x then r[#r + 1] = MenuUI.row(iw, x) end end
        if #r == 0 then return end
        out[#out + 1] = { label = true, w = MenuUI.label(w, title) }
        out[#out + 1] = { w = MenuUI.group(w, r), rows = r }
    end
    section(_("Length"), {
        s.shortest and { icon = "minimize-2", label = _("Shortest book"), sub = s.shortest.title, sub_data = true, value = pages(s.shortest.pages),
            trail = smallCover(s.shortest.item), h = ROW_H },
        s.longest and s.longest.item ~= (s.shortest and s.shortest.item) and { icon = "maximize-2", label = _("Longest book"), sub = s.longest.title, sub_data = true, value = pages(s.longest.pages),
            trail = smallCover(s.longest.item), h = ROW_H },
        s.average and { icon = "gauge", label = _("Average book length"), value = pages(s.average) },
    })
    section(_("Ratings"), {
        s.rating and { icon = "star", label = _("Average rating"),
            sub = T(_.ngettext("from 1 rated book", "from %1 rated books", s.rated), s.rated), value = ratingLabel(s.rating), value_bold = true },
        s.top and s.rated > 1 and { icon = "heart", label = _("Highest rated"), sub = s.top.title, sub_data = true, value = ratingLabel(s.top.rating),
            trail = smallCover(s.top.item), h = ROW_H },
    })
    section(_("Highlights"), {
        { icon = "highlighter", label = _("Highlights"),
            sub = s.highlights > 0 and T(_.ngettext("in 1 book", "in %1 books", s.hl_books), s.hl_books) or _("None made this year"),
            value = num(s.highlights), value_bold = true },
        s.notes > 0 and { icon = "pen-line", label = _("Notes"), value = num(s.notes) },
        s.hl_top and s.hl_books > 1 and { icon = "bookmark", label = _("Most highlighted"), sub = s.hl_top.title, sub_data = true, value = num(s.hl_top.n),
            trail = smallCover(s.hl_top.item), h = ROW_H },
    })
    local month_name
    if s.busiest then
        try(function() month_name = require("aleph_dates").longMonth(os.time{ year = tonumber(page.year), month = s.busiest, day = 15, hour = 12 }) end)
    end
    section(_("Time"), {
        s.seconds and s.seconds > 0 and { icon = "clock", label = _("Time spent reading"), sub = _("On this e-reader"), value = hoursLabel(s.seconds), value_bold = true },
        month_name and { icon = "calendar", label = _("Busiest month"), value = month_name },
    })
    local author_pic = s.author and portrait(s.author.name)
    section(_("Books"), {
        s.first and { icon = "sunrise", label = _("First book of the year"), sub = s.first.title, sub_data = true, value = dayLabel(s.first.day),
            trail = smallCover(s.first), h = ROW_H },
        s.last and s.last ~= s.first and { icon = "calendar-check", label = _("Latest book"), sub = s.last.title, sub_data = true, value = dayLabel(s.last.day),
            trail = smallCover(s.last), h = ROW_H },
        s.author and { icon = "user", label = _("Most read author"), sub = s.author.name, sub_data = true,
            value = T(_.ngettext("%1 book", "%1 books", s.author.books), s.author.books),
            trail = author_pic, h = author_pic and ROW_H or nil },
        s.rereads > 0 and { icon = "repeat", label = _("Read again"), value = num(s.rereads) },
    })

    -- The covers, newest first, in rows.
    if #rows > 0 then
        local cols = MenuUI.wide and MenuUI.wide() and 7 or 5
        local cg = px(8)
        local cw = math.floor((w - (cols - 1) * cg) / cols)
        local ch = math.floor(cw * 1.5)
        out[#out + 1] = { label = true, covers_label = true, w = MenuUI.label(w, T(_("The books of %1"), page.year)) }
        for i = 1, #rows, cols do
            local line = {}
            for j = i, math.min(#rows, i + cols - 1) do
                local it = rows[j]
                local path = coverPath(it)
                if j > i then line[#line + 1] = space(cg, 1) end
                line[#line + 1] = BoardUI.cover({ title = it.title }, cw, ch, { path = path, border = path and math.max(1, px(1)) or nil, border_col = INK.g8 })
            end
            line[#line + 1] = flex(0)
            out[#out + 1] = { w = hstack({ w = w, h = ch }, line), cover = true }
        end
    end
    return out
end

local function build(page, sw, sh)
    local BoardMetrics = require("aleph_board_metrics")
    local BoardUI = require("aleph_board_ui")
    local MenuUI = require("aleph_menu_ui")
    local px = BoardMetrics.px
    local vstack, space, flex = BoardUI.vstack, BoardUI.space, BoardUI.flex
    local mx = MenuUI.mx()
    local w = sw - 2 * mx
    local top, bottom = px(6), px(8)
    local header = MenuUI.pageHeader(w, T(_("%1 in books"), page.year), { sub = _("Your year in books") })
    local room = sh - top - bottom - header:getSize().h - px(10) - px(10) - px(40)
    local list = blocks(page, w)
    -- The numbers, then the covers on pages of their own (1.4.97: rows
    -- spread evenly down the page, as many as the screen holds, with the
    -- same spacing on every page of covers; they sat at the top).
    local pages, cur, used = {}, {}, 0
    local stats_list, covers_label, cover_rows = {}, nil, {}
    for _i, b in ipairs(list) do
        if b.covers_label then covers_label = b
        elseif b.cover then cover_rows[#cover_rows + 1] = b
        else stats_list[#stats_list + 1] = b end
    end
    -- 1.4.109: a section too long for what is left of a page is cut
    -- between its rows and goes on at the top of the next page, so pages
    -- are not left half empty; its label never ends a page.
    page.filled, page.room = {}, room -- tests
    local function groupH(rows) return MenuUI.group(w, rows):getSize().h end
    local function slice(rows, a, z)
        local t = {}
        for k = a, z do t[#t + 1] = rows[k] end
        return t
    end
    local function flush()
        local carry
        if cur[#cur] and cur[#cur].label then
            carry = table.remove(cur)
        end
        if #cur > 0 then pages[#pages + 1] = cur; page.filled[#pages] = used - (carry and carry.w:getSize().h + px(18) or 0) end
        cur, used = {}, 0
        if carry then
            cur[1] = carry
            used = carry.w:getSize().h + px(18)
        end
    end
    for i, b in ipairs(stats_list) do
        local h = b.w:getSize().h + (b.label and px(18) or px(8))
        if b.rows and used + h > room then
            local rows, k = b.rows, 1
            while k <= #rows do
                local take = 0
                for n = #rows - k + 1, 1, -1 do
                    if used + groupH(slice(rows, k, k + n - 1)) + px(8) <= room then take = n break end
                end
                -- nothing fits here: the next page (one row at least on an empty one)
                local empty = #cur == 0 or (#cur == 1 and cur[1].label)
                if take == 0 and not empty then flush()
                else
                    take = math.max(1, take)
                    local sub = slice(rows, k, k + take - 1)
                    local g = MenuUI.group(w, sub)
                    cur[#cur + 1] = { w = g }
                    used = used + g:getSize().h + px(8)
                    k = k + take
                    if k <= #rows then flush() end
                end
            end
        else
            -- a section's label never ends a page: it goes with the first row
            local need = h
            local nxt = stats_list[i + 1]
            if b.label and nxt then
                need = h + (nxt.rows and groupH({ nxt.rows[1] }) or nxt.w:getSize().h)
            end
            if #cur > 0 and used + need > room then flush() end
            cur[#cur + 1] = b
            used = used + h
        end
    end
    if #cur > 0 then pages[#pages + 1] = cur end
    if covers_label and #cover_rows > 0 then
        local ch = cover_rows[1].w:getSize().h
        local min_gap = px(14)
        local lab_h = covers_label.w:getSize().h + px(18)
        -- per rows take per * (ch + gap): half a gap above, gaps between, half below
        local per = math.max(1, math.floor(room / (ch + min_gap)))
        local gap = math.max(min_gap, math.floor((room - per * ch) / per))
        page.cover_gap = gap
        local first = math.max(1, math.floor((room - lab_h) / (ch + gap)))
        local k = 1
        local pg = { covers_label }
        while k <= #cover_rows do
            local n = (#pg > 0 and pg[1] == covers_label) and first or per
            for _j = 1, n do
                if k > #cover_rows then break end
                pg[#pg + 1] = cover_rows[k]
                k = k + 1
            end
            pages[#pages + 1] = pg
            pg = {}
        end
    end
    page.count = math.max(1, #pages)
    page.index = math.max(1, math.min(page.index or 1, page.count))
    local items = {}
    local got_cover = false
    for _i, b in ipairs(pages[page.index] or {}) do
        if b.label then
            items[#items + 1] = space(nil, px(10))
            items[#items + 1] = b.w
            items[#items + 1] = space(nil, px(8))
        elseif b.cover then
            -- half the gap above the first row and below the last
            if got_cover then items[#items + 1] = space(nil, page.cover_gap or px(8))
            else items[#items + 1] = space(nil, math.floor((page.cover_gap or 0) / 2)) end
            got_cover = true
            items[#items + 1] = b.w
        else
            items[#items + 1] = b.w
            items[#items + 1] = space(nil, px(8))
        end
    end
    items[#items + 1] = flex(0)
    local pager = page.count > 1 and require("aleph_text_pages").pager(w, page.index, page.count) or space(nil, px(40))
    return vstack({ w = sw, h = sh, pad = { top, mx, bottom, mx }, top = true }, {
        header, space(nil, px(10)),
        vstack({ w = w, h = room }, items),
        space(nil, px(10)), pager,
    })
end
YB._build = build -- tests

-- The year's statistics (this device's), or nil.
local function monthStats(year)
    local y = tonumber(year)
    if not y then return nil end
    local months
    try(function()
        months = require("aleph_stats_reader").getMonthStats(os.time{ year = y, month = 1, day = 1, hour = 0 },
            os.time{ year = y + 1, month = 1, day = 1, hour = 0 })
    end)
    return months
end

-- lib: Aleph's local library. rows: the counted rows (Page.items).
function YB.open(lib, year, rows)
    year = tostring(year or os.date("%Y"))
    local stats = YB.stats(rows or {}, lib and lib.books or {}, year, monthStats(year))
    local MenuPage = require("aleph_menu_page")
    local page = MenuPage:new{
        name = "aleph_year_books",
        index = 1,
        year = year,
        rows = rows or {},
        stats = stats,
        portraits = type(lib) == "table" and type(lib.settings) == "table" and lib.settings.author_portraits == true,
        build = build,
        on_action = function(page, action)
            if action.kind == "page" then turn(page, action.delta) end
            return true
        end,
        on_swipe = function(page, ges)
            if ges.direction == "west" then turn(page, 1) return true end
            if ges.direction == "east" then turn(page, -1) return true end
            return false
        end,
        on_page_key = function(page, delta) turn(page, delta) end,
    }
    UIManager:show(page, "ui")
    return page
end

return YB
