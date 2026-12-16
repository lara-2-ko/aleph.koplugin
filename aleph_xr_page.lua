-- Aleph modification, 2026-11-14: the X-Ray sheet.
--[[--
What Aleph's X-Ray (aleph_xr.lua) shows, in one sheet with two faces:

  The list     the names of the book mentioned up to the page being read,
               the most mentioned first, a few to a page of the sheet. With
               descriptions (aleph_xr_ai.lua) they can be shown as People,
               Places or Other. Under them: Describe with AI, Underline
               names, Find names again.
  A name       what it is (when described), the other ways it is written,
               and its mentions so far: page, chapter and the words around
               each. A mention goes to its place in the book (KOReader's
               "back" returns).

It opens from the reader menu's This book tab, from the X-Ray button of the
text menu (on the name selected), and from a tap on an underlined name.

    Page.open(ui, text)        the list, or the name found in text
    Page.openEntry(ui, index)  one name
]]

local UIManager = require("ui/uimanager")
local T = require("ffi/util").template
local _ = require("aleph_gettext")

local BoardMetrics = require("aleph_board_metrics")
local BoardUI = require("aleph_board_ui")
local MenuUI = require("aleph_menu_ui")
local SheetUI = require("aleph_sheet_ui")
local XR = require("aleph_xr")
local try = require("aleph_try").call

local INK = BoardMetrics.INK
local px = BoardMetrics.px
local text, hstack, space, flex = BoardUI.text, BoardUI.hstack, BoardUI.space, BoardUI.flex
local floor = math.floor

local Page = {}

local function toast(str, o)
    try(function() require("aleph_toast").show(str, o) end)
end

local FILTERS = { "all", "person", "place", "other" }
local function filterLabels()
    return { _("All"), _("People"), _("Places"), _("Other") }
end

-- Which of the filters a name falls under.
local function groupOf(entry)
    if entry.kind == "person" or (not entry.kind and entry.person) then return "person" end
    if entry.kind == "place" then return "place" end
    return "other"
end

local function kindLabel(entry)
    local kind = entry.kind
    if kind == "person" or (not kind and entry.person) then return _("Person") end
    if kind == "place" then return _("Place") end
    if kind == "group" then return _("Group") end
    if kind == "thing" then return _("Thing") end
    return nil
end

-- The names to list: { index, entry, seen, total }, the most mentioned so
-- far first. Names not met yet are left out unless Settings shows them all.
function Page.listed(ui, filter)
    local data = XR.names(ui)
    local out = {}
    if not data then return out end
    local all = XR.spoilers()
    for index, entry in ipairs(data.names) do
        if not entry.hidden and (filter == nil or filter == "all" or groupOf(entry) == filter) then
            local seen, total = XR.count(ui, index)
            if seen > 0 or (all and total > 0) then
                out[#out + 1] = { index = index, entry = entry, seen = seen, total = total }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.seen ~= b.seen then return a.seen > b.seen end
        return a.entry.name < b.entry.name
    end)
    return out
end

-- "‹  2 / 7  ›" under a list that has more than one page.
local function pager(w, page, pages, kind)
    if pages <= 1 then return false end
    local left = MenuUI.iconButton("chevron-left", page > 1 and { kind = kind, delta = -1 } or nil, { size = 20 })
    local right = MenuUI.iconButton("chevron-right", page < pages and { kind = kind, delta = 1 } or nil, { size = 20 })
    return hstack({ w = w }, { flex(0), left, space(px(6), 1),
        text(T(_("%1 / %2"), page, pages), { s = 13, col = INK.g4 }), space(px(6), 1), right, flex(0) })
end

local function pagesOf(count, per)
    return math.max(1, math.ceil(count / per))
end

-- --------------------------------------------------------------- the story
-- Names | Story, under the sheet's title.
local function tabs(w, at)
    return MenuUI.segmented(w, { _("Names"), _("Story") }, at, function(i) return { kind = "tab", view = i == 1 and "list" or "story" } end)
end

-- ----------------------------------------------------------------- the list
local function listBody(sheet, w, max_body)
    local ui = sheet.ui
    local iw = MenuUI.rowsIn(w)
    local items = {}
    if not XR.supported(ui) then
        items[#items + 1] = SheetUI.titleRow(w, _("X-Ray"), sheet.book_title)
        items[#items + 1] = SheetUI.note(w, "info", _("X-Ray works with books KOReader lays out itself (EPUB and the like), not with PDFs or comics."), { lines = 3 })
        return items
    end
    local data = XR.names(ui)
    if XR.scanning(ui) then
        items[#items + 1] = SheetUI.titleRow(w, _("X-Ray"), sheet.book_title)
        items[#items + 1] = SheetUI.note(w, "hourglass", _("Reading the book for its names. This takes a minute or two; you can close this and keep reading."), { lines = 3 })
        return items
    end
    if not data then
        items[#items + 1] = SheetUI.titleRow(w, _("X-Ray"), sheet.book_title)
        items[#items + 1] = tabs(w, 1)
        items[#items + 1] = SheetUI.note(w, "info", _("Aleph can read this book once for its names and where each is mentioned. Nothing is sent anywhere."), { lines = 3 })
        items[#items + 1] = SheetUI.pillRow(w, { { label = _("Find names in this book"), icon = "search", action = { kind = "scan" } } })
        return items
    end
    local listed = Page.listed(ui, sheet.filter)
    local every = sheet.filter == "all" and listed or Page.listed(ui, "all")
    items[#items + 1] = SheetUI.titleRow(w, _("X-Ray"),
        XR.spoilers() and T(_("%1 names in the book"), #every) or T(_("%1 names so far"), #every))
    items[#items + 1] = tabs(w, 1)
    -- The filters, once the names have been described.
    if data.ai then
        local at = 1
        for i, id in ipairs(FILTERS) do if id == sheet.filter then at = i end end
        items[#items + 1] = MenuUI.segmented(w, filterLabels(), at, function(i) return { kind = "filter", filter = FILTERS[i] } end)
    end
    -- As many names as the sheet has room for.
    local per = math.max(3, math.min(7, floor(((max_body or px(600)) - px(300)) / px(62))))
    sheet.per = per
    local pages = pagesOf(#listed, per)
    sheet.page = math.max(1, math.min(sheet.page or 1, pages))
    sheet.pages = pages
    if #listed == 0 then
        items[#items + 1] = SheetUI.note(w, "info",
            #every == 0 and _("No names were found in the pages read so far.") or _("None of this kind in the pages read so far."), { lines = 2 })
    else
        local rows = {}
        for i = (sheet.page - 1) * per + 1, math.min(sheet.page * per, #listed) do
            local it = listed[i]
            local sub = it.entry.about
            if not sub or sub == "" then
                sub = #(it.entry.aliases or {}) > 0 and table.concat(it.entry.aliases, ", ") or nil
            end
            rows[#rows + 1] = MenuUI.row(iw, { label = it.entry.name, data = true, sub = sub, sub_data = true, h = sub and 60 or 52,
                value = tostring(it.seen), chevron = true, action = { kind = "entry", index = it.index } })
        end
        items[#items + 1] = MenuUI.group(w, rows)
        local p = pager(w, sheet.page, pages, "page")
        if p then items[#items + 1] = p end
    end
    local AI = require("aleph_xr_ai")
    local ai_sub
    if AI.busy() then ai_sub = _("Asking… you can keep reading")
    elseif not AI.ready() then ai_sub = _("Needs a provider's key: Aleph's Settings > X-Ray")
    elseif data.ai then ai_sub = T(_("Described at %1% of the book · ask again from here"), data.ai.percent or 0)
    else ai_sub = T(_("Who and what each name is, from what you have read · %1"), AI.config().label) end
    items[#items + 1] = MenuUI.group(w, {
        MenuUI.row(iw, { icon = "sparkles", label = _("Describe with AI"), sub = ai_sub, h = 58, chevron = not AI.busy(), action = { kind = "describe" } }),
        MenuUI.row(iw, { icon = "pen-line", label = _("Underline names"), sub = _("Tap an underlined name to open it"), h = 58,
            toggle = XR.underlined(), action = { kind = "underline" } }),
        MenuUI.row(iw, { icon = "refresh-cw", label = _("Find names again"), sub = _("Reads the book again; descriptions are kept"), h = 58, action = { kind = "rescan" } }),
    })
    return items
end

-- ------------------------------------------------------------------ a name
-- Aleph modification, 2026-11-18: where a name comes up and who with, from
-- its mentions on this device (aleph_xr_more.lua): mentions per chapter as
-- bars, first seen / most mentions / latest, and the names often near it.
-- Kept for the sheet while the page read does not change.
-- 1.4.70: `level` drops parts when the page would not fit (see entryBody):
-- 0 all; 1 no chapter cells; 2 no bars either; 3 no "Often with".
local function entryDetails(sheet, w, level)
    level = level or 0
    local ui = sheet.ui
    local More = require("aleph_xr_more")
    local key = tostring(sheet.entry) .. "|" .. tostring(XR.readSoFar(ui))
    if sheet._details_key ~= key then
        sheet._details = { stats = More.stats(ui, sheet.entry), often = More.oftenWith(ui, sheet.entry, 4) }
        sheet._details_key = key
    end
    local st, often = sheet._details.stats, sheet._details.often
    local items = {}
    if st.first and level < 2 then
        -- The bars: one a chapter up to the one being read (grouped when
        -- there are many).
        local upto = st.upto
        local per = math.max(1, math.ceil(upto / 40))
        local cols = math.ceil(upto / per)
        local gap = px(cols > 24 and 2 or 4)
        local bw = math.max(px(2), floor((w - gap * (cols - 1)) / cols))
        local bh = px(40)
        local sums, top = {}, 1
        for c = 1, cols do
            local n = 0
            for ch = (c - 1) * per + 1, math.min(c * per, upto) do n = n + (st.counts[ch] or 0) end
            sums[c] = n
            top = math.max(top, n)
        end
        local bars = {}
        for c = 1, cols do
            local n = sums[c]
            local here = st.current and st.current > (c - 1) * per and st.current <= c * per
            local h = n > 0 and math.max(px(4), floor(bh * n / top)) or px(2)
            bars[#bars + 1] = BoardUI.rect(bw, h, n > 0 and (here and INK.g4 or INK.black) or INK.g8, 0)
        end
        items[#items + 1] = MenuUI.label(w, _("Where it comes up"))
        items[#items + 1] = hstack({ w = w, h = bh, gap = gap, valign = "bottom" }, bars)
        if level < 1 then
            local third = floor((w - 2 * px(10)) / 3)
            local function cell(label, value)
                return BoardUI.vstack({ w = third }, {
                    text(label, { s = 12, col = INK.g4, w = third, lines = 1 }),
                    text(value or "–", { s = 14, b = true, w = third, lines = 2, data = true }),
                })
            end
            local function title(c) return c and st.chapters[c] and st.chapters[c].title or nil end
            items[#items + 1] = hstack({ w = w, gap = px(10), valign = "top" }, {
                cell(_("First seen"), title(st.first)),
                cell(_("Most mentions"), st.busiest and (title(st.busiest) .. " (" .. st.busiest_n .. ")") or nil),
                cell(_("Latest"), title(st.latest)),
            })
        end
    end
    if #often > 0 and level < 3 then
        local chips = {}
        for _i, o in ipairs(often) do chips[#chips + 1] = SheetUI.chip(o.name, w, { kind = "entry", index = o.index }) end
        items[#items + 1] = MenuUI.label(w, _("Often with"))
        items[#items + 1] = SheetUI.wrap(w, chips)
    end
    return items
end

-- The space ListView.sheet puts between the parts of a sheet.
Page.GAP = 14
-- How much of the description shows at each step down (see entryBody).
Page.ABOUT_LINES = { 10, 7, 5, 4, 3, 2 }
-- The most mentions to a page of the sheet.
Page.MAX_MENTIONS = 5

local function sumHeights(items)
    local h, n = 0, 0
    for _i, it in ipairs(items) do
        if it then h = h + it:getSize().h; n = n + 1 end
    end
    return h + math.max(0, n - 1) * px(Page.GAP)
end
Page._sumHeights = sumHeights

-- 1.4.70: a name's page never runs past the sheet. Its parts are measured,
-- then the mentions get the room left: as many as fit (at most five) with
-- room for each to take two lines of words. When not even one fits, the
-- page gives up detail step by step until one does: a shorter description,
-- then no chapter cells, no bars, no "Often with", no "Also"; with none of
-- them and still no room, the mentions are left out (the sheet still fits).
-- (A reader's photo, 9 Dec: Cyrus Talbot's page all but ran off the bottom.)
local function entryBody(sheet, w, max_body)
    local ui = sheet.ui
    local iw = MenuUI.rowsIn(w)
    local data = XR.names(ui)
    local entry = data and data.names[sheet.entry]
    if not entry then return { SheetUI.titleRow(w, _("X-Ray"), nil) } end
    local seen, total = XR.count(ui, sheet.entry)
    local kind = kindLabel(entry)
    local counted = XR.spoilers() and T(_("%1 mentions"), total) or T(_("%1 mentions so far"), seen)
    local room = max_body or px(600)
    local gap = px(Page.GAP)
    local mark = BoardUI.hitMark()
    -- A mention row as tall as one can be (two lines of words), for the count.
    local function rowFor(nth, with_action)
        local m = XR.mention(ui, sheet.entry, nth)
        if not m then return nil end
        local where = m.page and T(_("Page %1"), m.page) or _("Mention")
        if m.chapter and m.chapter ~= "" then where = where .. " · " .. m.chapter end
        local before, name, after = XR.snippet(ui, m.hit)
        local words = before and ("…" .. before .. name .. after .. "…"):gsub("%s+", " ") or nil
        return MenuUI.row(iw, { label = where, data = true, s = 14, sub = words, sub_data = true, sublines = 2,
            chevron = true, action = with_action and { kind = "goto", nth = nth } or nil })
    end
    local tallest = MenuUI.row(iw, { label = "Page 0000 · " .. string.rep("W", 60), data = true, s = 14,
        sub = string.rep("w ", 120), sub_data = true, sublines = 2, chevron = true })
    local row_h = tallest:getSize().h
    local divider_h = MenuUI.divider(iw, 0):getSize().h
    local group1_h = MenuUI.group(w, { tallest }):getSize().h
    local function groupH(n) return group1_h + (n - 1) * (row_h + divider_h) end
    -- The pager (one line) when there is more than one page of them.
    local pager_h = MenuUI.iconButton("chevron-left", nil, { size = 20 }):getSize().h
    BoardUI.hitTrim(mark)
    local steps = #Page.ABOUT_LINES + 4
    -- The parts at one level of detail, and how many mentions fit with them.
    local function buildAt(level)
        BoardUI.hitTrim(mark)
        local about_lines = Page.ABOUT_LINES[math.min(level + 1, #Page.ABOUT_LINES)]
        local detail_level = math.max(0, level - (#Page.ABOUT_LINES - 1))
        local parts = { SheetUI.titleRow(w, entry.name, kind and (kind .. " · " .. counted) or counted) }
        if entry.about and entry.about ~= "" then
            parts[#parts + 1] = text(entry.about, { s = 15, w = w, lines = about_lines, data = true })
        end
        if #(entry.aliases or {}) > 0 and detail_level < 4 then
            parts[#parts + 1] = text(T(_("Also: %1"), table.concat(entry.aliases, ", ")), { s = 13, col = INK.g4, w = w, lines = 2, data = true })
        end
        local details = {}
        if detail_level < 4 then try(function() details = entryDetails(sheet, w, detail_level) end) end
        for _i, d in ipairs(details) do parts[#parts + 1] = d end
        parts[#parts + 1] = SheetUI.pillRow(w, {
            { label = _("All names"), icon = "list", kind = "outline", action = { kind = "list" } },
            { label = _("Not a name"), icon = "eye-off", kind = "outline", action = { kind = "hide" } },
        })
        if seen == 0 then return parts, 0 end
        local left = room - sumHeights(parts)
        for n = Page.MAX_MENTIONS, 1, -1 do
            if gap + groupH(n) + (seen > n and (gap + pager_h) or 0) <= left then return parts, n end
        end
        return parts, 0
    end
    -- At least two mentions when giving up some detail makes room for them
    -- (a page of one mention is a poor page), else one, else none.
    local want = math.min(2, seen)
    local chosen
    for _round = 1, 2 do
        for level = 0, steps do
            local _parts, n = buildAt(level)
            if n >= want then chosen = level; break end
        end
        if chosen or want <= 1 then break end
        want = 1
    end
    local fixed, per = buildAt(chosen or steps)
    if per ~= sheet.mper and sheet.mper then
        -- Fewer or more to a page: stay on the page with the same first mention.
        local first = ((sheet.mpage or 1) - 1) * sheet.mper + 1
        sheet.mpage = per > 0 and (math.floor((first - 1) / per) + 1) or 1
    end
    sheet.mper = math.max(1, per)
    local items = {}
    for i = 1, #fixed - 1 do items[#items + 1] = fixed[i] end
    if per > 0 then
        local pages = pagesOf(seen, per)
        sheet.mpage = math.max(1, math.min(sheet.mpage or 1, pages))
        sheet.mpages = pages
        local rows = {}
        for nth = (sheet.mpage - 1) * per + 1, math.min(sheet.mpage * per, seen) do
            local r = rowFor(nth, true)
            if r then rows[#rows + 1] = r end
        end
        if #rows > 0 then items[#items + 1] = MenuUI.group(w, rows) end
        local p = pager(w, sheet.mpage, pages, "mpage")
        if p then items[#items + 1] = p end
    else
        sheet.mpages = 1
    end
    items[#items + 1] = fixed[#fixed]
    return items
end
Page._entryBody = entryBody

local function previousLabel(prev)
    if prev.title and prev.title ~= "" then return prev.title end
    return T(_("Book %1 of %2"), tostring(prev.index - 1), prev.series)
end

-- The story so far, the book before, and the chapters read.
local function storyBody(sheet, w, max_body)
    local ui = sheet.ui
    local iw = MenuUI.rowsIn(w)
    local Story = require("aleph_xr_story")
    local AI = require("aleph_xr_ai")
    local items = { SheetUI.titleRow(w, _("X-Ray"), sheet.book_title), tabs(w, 2) }
    if not XR.supported(ui) then
        items[#items + 1] = SheetUI.note(w, "info", _("X-Ray works with books KOReader lays out itself (EPUB and the like), not with PDFs or comics."), { lines = 3 })
        return items
    end
    local story = Story.read(ui)
    local told = Story.told(ui)
    if Story.busy() then
        local at = Story.progress()
        items[#items + 1] = SheetUI.note(w, "hourglass",
            at and T(_("Reading the chapters and asking (%1). You can close this and keep reading."), at)
                or _("Reading the chapters and asking. You can close this and keep reading."), { lines = 3 })
    end
    if story.recap and story.recap.text then
        -- Cut short at 11 lines; a tap on it, or "Read all", shows it whole.
        local whole = require("aleph_text_pages").linesNeeded(story.recap.text, { s = 15 }, w) <= 11
        items[#items + 1] = BoardUI.hit(text(story.recap.text, { s = 15, w = w, lines = 11, data = true }), { kind = "recap" })
        local when = text(T(_("The story up to page %1 (%2%)"), story.recap.page or "?", story.recap.percent or 0), { s = 12, col = INK.g4 })
        if whole then
            items[#items + 1] = hstack({ w = w }, { when, flex(0) })
        else
            local more = BoardUI.hit(hstack({ h = px(32), gap = px(4) }, { text(_("Read all"), { s = 13, b = true }), BoardUI.icon("chevron-right", px(16), { sw = 2.5 }) }), { kind = "recap" })
            items[#items + 1] = hstack({ w = w }, { when, flex(px(8)), more })
        end
    elseif not Story.busy() then
        items[#items + 1] = SheetUI.note(w, "info",
            AI.ready() and _("What happened in each chapter you have read, and the story so far, written by the AI provider set in Settings.")
                or _("Needs a provider's key: Aleph's Settings > X-Ray."), { lines = 3 })
    end
    local rows = {}
    local prev = Story.previous(ui)
    if prev then
        rows[#rows + 1] = MenuUI.row(iw, { icon = "book-open", label = _("The book before"), sub = previousLabel(prev), sub_data = true, h = 58,
            chevron = true, action = { kind = "previous" } })
    end
    local pending = Story.pending(ui)
    local sub
    if Story.busy() then sub = _("Asking…")
    elseif not AI.ready() then sub = _("Needs a provider's key: Aleph's Settings > X-Ray")
    elseif #pending > 0 then sub = T(_("Sends the text of %1 chapters read to %2"), #pending, AI.config().label)
    else sub = _("Up to date with the page you are on") end
    rows[#rows + 1] = MenuUI.row(iw, { icon = "sparkles", label = _("Update the story"), sub = sub, h = 58,
        chevron = not Story.busy() and #pending > 0, action = { kind = "story-update" } })
    items[#items + 1] = MenuUI.group(w, rows)
    if #told > 0 then
        local per = math.max(2, math.min(4, floor(((max_body or px(600)) - px(470)) / px(76))))
        local pages = pagesOf(#told, per)
        -- The chapters read last are shown first.
        sheet.spage = math.max(1, math.min(sheet.spage or pages, pages))
        sheet.spages = pages
        local list = {}
        for i = (sheet.spage - 1) * per + 1, math.min(sheet.spage * per, #told) do
            local c = told[i]
            list[#list + 1] = MenuUI.row(iw, { label = c.title ~= "" and c.title or T(_("Chapter %1"), c.i), data = true, s = 14,
                sub = c.summary, sub_data = true, sublines = 2, chevron = true, action = { kind = "chapter", i = c.i } })
        end
        items[#items + 1] = MenuUI.group(w, list)
        local p = pager(w, sheet.spage, pages, "spage")
        if p then items[#items + 1] = p end
    end
    return items
end

-- The story so far, whole: in pages when it is longer than the sheet holds,
-- cut between sentences.
local function recapBody(sheet, w, max_body)
    local ui = sheet.ui
    local Story = require("aleph_xr_story")
    local TextPages = require("aleph_text_pages")
    local recap = Story.read(ui).recap
    if not (recap and recap.text) then return { SheetUI.titleRow(w, _("X-Ray"), nil) } end
    local title = SheetUI.titleRow(w, _("The story so far"), T(_("The story up to page %1 (%2%)"), recap.page or "?", recap.percent or 0))
    local pill_h = px(44)
    local room = (max_body or px(600)) - title:getSize().h - pill_h - px(48) - 3 * px(12)
    local per = math.max(4, math.floor(room / BoardMetrics.lh(15)))
    -- Sentences packed into pages of at most `per` lines.
    if sheet.recap_key ~= recap.text .. "#" .. w .. "#" .. per then
        local sentences, rest = {}, 1
        for sentence, after in recap.text:gmatch("(.-[%.!%?]+[\"')]*)%s+()") do
            sentences[#sentences + 1] = sentence
            rest = after
        end
        local tail = recap.text:sub(rest):gsub("^%s+", ""):gsub("%s+$", "")
        if tail ~= "" then sentences[#sentences + 1] = tail end
        if #sentences == 0 then sentences = { recap.text } end
        local pages, cur = {}, nil
        for _i, x in ipairs(sentences) do
            local try_ = cur and (cur .. " " .. x) or x
            if cur and TextPages.linesNeeded(try_, { s = 15 }, w) > per then
                pages[#pages + 1] = cur
                cur = x
            else
                cur = try_
            end
        end
        if cur then pages[#pages + 1] = cur end
        sheet.recap_pages, sheet.recap_key = pages, recap.text .. "#" .. w .. "#" .. per
        sheet.rpage = 1
    end
    local pages = sheet.recap_pages
    sheet.rpage = math.max(1, math.min(sheet.rpage or 1, #pages))
    return {
        title,
        text(pages[sheet.rpage], { s = 15, w = w, lines = per, data = true }),
        pager(w, sheet.rpage, #pages, "rpage") or false,
        SheetUI.pillRow(w, {
            { label = _("The story"), icon = "list", kind = "outline", action = { kind = "tab", view = "story" } },
        }),
    }
end

-- The chapters summarised just before and after chapter i, in book order.
local function neighbours(ui, i)
    local before, after
    for _j, c in ipairs(require("aleph_xr_story").told(ui)) do
        if c.i < i and (not before or c.i > before) then before = c.i end
        if c.i > i and (not after or c.i < after) then after = c.i end
    end
    return before, after
end

-- One chapter's summary, whole, with the summaries before and after it.
local function chapterBody(sheet, w)
    local ui = sheet.ui
    local Story = require("aleph_xr_story")
    local found
    for _i, c in ipairs(Story.told(ui)) do
        if c.i == sheet.chapter then found = c end
    end
    if not found then return { SheetUI.titleRow(w, _("X-Ray"), nil) } end
    local before, after = neighbours(ui, found.i)
    -- One row: ‹ The story · Go to chapter ›. The arrows are round
    -- buttons with only a chevron; one with nowhere to go is drawn faint
    -- and does nothing.
    local gap = px(10)
    local h = px(44)
    local function arrow(name, to)
        local b = math.max(1, px(1.5))
        local body = hstack({ w = h - 2 * b, h = h - 2 * b }, { flex(0), BoardUI.icon(name, px(20), { sw = 2.5, col = to and "black" or "gb" }), flex(0) })
        local circle = BoardUI.box({ w = h, h = h, radius = math.floor(h / 2), border = b, border_col = to and INK.black or INK.gb, bg = INK.white }, body)
        return to and BoardUI.hit(circle, { kind = "chapter", i = to }) or circle
    end
    local mid = w - 2 * h - 3 * gap
    local half = math.floor((mid - gap) / 2)
    -- Narrow: the words keep the room, the icons go.
    local icons = half >= px(170)
    local row = hstack({ w = w, gap = gap }, {
        arrow("chevron-left", before),
        MenuUI.pill(_("The story"), { icon = icons and "list" or nil, kind = "outline", w = half, pad_x = 12, action = { kind = "tab", view = "story" } }),
        MenuUI.pill(_("Go to chapter"), { icon = icons and "book-open" or nil, kind = "outline", w = mid - half, pad_x = 12, action = { kind = "chapter-go", page = found.page } }),
        arrow("chevron-right", after),
    })
    return {
        SheetUI.titleRow(w, found.title ~= "" and found.title or T(_("Chapter %1"), found.i),
            found.done and _("What happened") or _("What happened, as far as you read")),
        text(found.summary, { s = 15, w = w, lines = 14, data = true }),
        row,
    }
end

-- The book before this one in its series.
local function previousBody(sheet, w)
    local ui = sheet.ui
    local Story = require("aleph_xr_story")
    local AI = require("aleph_xr_ai")
    local prev = Story.previous(ui)
    if not prev then return { SheetUI.titleRow(w, _("X-Ray"), nil) } end
    local story = Story.read(ui)
    local kept = story.previous
    local items = { SheetUI.titleRow(w, previousLabel(prev), T(_("Before this book · %1"), prev.series)) }
    if Story.busy() then
        items[#items + 1] = SheetUI.note(w, "hourglass", _("Asking. You can close this and keep reading."), { lines = 2 })
    elseif kept and kept.text and kept.text ~= "" then
        items[#items + 1] = text(kept.text, { s = 15, w = w, lines = 15, data = true })
        if kept.partial then
            items[#items + 1] = SheetUI.note(w, "info", _("Only the first chapters of that book have a story on this device, so the AI model also said what it knows of the rest. It can be wrong."), { lines = 3 })
        elseif kept.known then
            items[#items + 1] = SheetUI.note(w, "info", _("From what the AI model itself knows of that book, by its title. It can be wrong."), { lines = 2 })
        end
    elseif kept then
        items[#items + 1] = SheetUI.note(w, "info", _("The AI model did not know that book well enough to say. Use X-Ray's Story on that book itself for a summary made from its text."), { lines = 4 })
    else
        items[#items + 1] = SheetUI.note(w, "info",
            prev.summaries and (prev.complete and _("Written from the chapter summaries kept for that book on this device.")
                or _("Only the first chapters of that book have a story on this device, so the AI model also says what it knows of the rest. It can be wrong."))
                or _("That book has no story kept on this device, so the AI model is asked what it knows of it by its title. Nothing of the book is sent, and the answer can be wrong."),
            { lines = 4 })
    end
    local pills = { { label = _("The story"), icon = "list", kind = "outline", action = { kind = "tab", view = "story" } } }
    if not Story.busy() and AI.ready() then
        pills[#pills + 1] = { label = kept and _("Ask again") or _("Ask"), icon = "sparkles", action = { kind = "previous-ask" } }
    end
    items[#items + 1] = SheetUI.pillRow(w, pills)
    return items
end

-- Asks for the story (o: see Story.update) and says how it went.
local function updateStory(sheet, o)
    local ui = sheet.ui
    local Story = require("aleph_xr_story")
    local AI = require("aleph_xr_ai")
    if Story.busy() then return end
    if not AI.ready() then
        return toast(_("Add a provider and its key in Aleph's Settings > X-Ray first."), { icon = "info", timeout = 4 })
    end
    require("ui/network/manager"):runWhenOnline(function()
        local started, why = Story.update(ui, o, function(n, stopped, more)
            if stopped then
                toast(T(_("X-Ray: the story stopped (%1)"), tostring(stopped)), { icon = "info", timeout = 5 })
            elseif more then
                toast(_("X-Ray: part of the story is written. Update again for the rest."), { timeout = 4 })
            else
                toast(_("X-Ray: the story is up to date"))
            end
            if not sheet.closed then sheet.spage = nil; sheet:refresh() end
        end)
        if started == false then
            if why == "nothing new" then toast(_("The story is up to date."))
            elseif why ~= "busy" then toast(_("X-Ray could not start."), { icon = "info" }) end
        end
        if not sheet.closed then sheet:refresh() end
    end)
end

-- --------------------------------------------------------------- actions
local function describe(sheet)
    local ui = sheet.ui
    local AI = require("aleph_xr_ai")
    if AI.busy() then return end
    if not AI.ready() then
        return toast(_("Add a provider and its key in Aleph's Settings > X-Ray first."), { icon = "info", timeout = 4 })
    end
    require("ui/network/manager"):runWhenOnline(function()
        local started, why = AI.describe(ui, function(n, reason)
            if n then toast(T(_("X-Ray: %1 names described"), n))
            else toast(T(_("X-Ray: no descriptions (%1)"), tostring(reason or "?")), { icon = "info", timeout = 5 }) end
            if not sheet.closed then sheet:refresh() end
        end)
        if started == false and why == "no names" then toast(_("No names in the pages read so far."), { icon = "info" }) end
        if not sheet.closed then sheet:refresh() end
    end)
end

local function scan(sheet, keep)
    local ui = sheet.ui
    local started = XR.scan(ui, function(ok)
        if ok then
            local data = XR.names(ui)
            toast(T(_("X-Ray: %1 names found"), data and #data.names or 0))
        else
            toast(_("X-Ray could not read this book."), { icon = "info", timeout = 4 })
        end
        if not sheet.closed then sheet.page = 1; sheet:refresh() end
    end, keep)
    if not started then toast(_("X-Ray could not start."), { icon = "info" }) end
    if not sheet.closed then sheet:refresh() end
end

local function onAction(sheet, action)
    local ui = sheet.ui
    local k = action.kind
    if k == "scan" then
        scan(sheet, false)
    elseif k == "rescan" then
        -- The names are found again; what was said about them is kept for
        -- the names that are found again.
        local old = XR.names(ui)
        local kept = {}
        for _i, entry in ipairs(old and old.names or {}) do
            kept[entry.name] = { kind = entry.kind, about = entry.about, hidden = entry.hidden }
        end
        local ai = old and old.ai
        local started = XR.scan(ui, function(ok)
            local data = ok and XR.names(ui) or nil
            if data then
                for _i, entry in ipairs(data.names) do
                    local was = kept[entry.name]
                    if was then entry.kind, entry.about, entry.hidden = was.kind, was.about, was.hidden end
                end
                data.ai = ai
                XR.save(ui)
                toast(T(_("X-Ray: %1 names found"), #data.names))
            else
                toast(_("X-Ray could not read this book."), { icon = "info", timeout = 4 })
            end
            if not sheet.closed then sheet.page = 1; sheet:refresh() end
        end)
        if not started then toast(_("X-Ray could not start."), { icon = "info" }) end
        sheet:refresh()
    elseif k == "filter" then
        sheet.filter, sheet.page = action.filter, 1
        sheet:refresh()
    elseif k == "page" then
        sheet.page = (sheet.page or 1) + action.delta
        sheet:refresh()
    elseif k == "mpage" then
        sheet.mpage = (sheet.mpage or 1) + action.delta
        sheet:refresh()
    elseif k == "entry" then
        sheet.view, sheet.entry, sheet.mpage = "entry", action.index, 1
        sheet:refresh()
    elseif k == "list" then
        sheet.view = "list"
        sheet:refresh()
    elseif k == "goto" then
        local m = XR.mention(ui, sheet.entry, action.nth)
        sheet:close()
        if m then UIManager:nextTick(function() XR.goTo(ui, m) end) end
    elseif k == "hide" then
        local data = XR.names(ui)
        local entry = data and data.names[sheet.entry]
        if entry then
            entry.hidden = true
            XR.save(ui)
            if ui._aleph_xr then ui._aleph_xr.boxes_key = nil end
        end
        sheet.view = "list"
        sheet:refresh()
    elseif k == "underline" then
        require("aleph_prefs").set("xray_underline", not XR.underlined())
        if XR.underlined() then XR.loadForPage(ui) end
        sheet:refresh()
    elseif k == "describe" then
        describe(sheet)
    elseif k == "tab" then
        sheet.view = action.view
        sheet:refresh()
    elseif k == "spage" then
        sheet.spage = (sheet.spage or 1) + action.delta
        sheet:refresh()
    elseif k == "recap" then
        sheet.view, sheet.rpage = "recap", 1
        sheet:refresh()
    elseif k == "rpage" then
        sheet.rpage = (sheet.rpage or 1) + action.delta
        sheet:refresh()
    elseif k == "chapter" then
        sheet.view, sheet.chapter = "chapter", action.i
        sheet:refresh()
    elseif k == "chapter-go" then
        sheet:close()
        UIManager:nextTick(function()
            try(function()
                if ui.link and ui.link.addCurrentLocationToStack then ui.link:addCurrentLocationToStack() end
                ui:handleEvent(require("ui/event"):new("GotoPage", action.page))
            end)
        end)
    elseif k == "previous" then
        sheet.view = "previous"
        sheet:refresh()
    elseif k == "previous-ask" then
        updateStory(sheet, { previous = true, only_previous = true })
    elseif k == "story-update" then
        updateStory(sheet, {})
    end
    return true
end

local function openSheet(ui, view, entry)
    local props = ui.doc_props or {}
    local sheet
    sheet = SheetUI.open{
        name = "aleph_xr",
        ui = ui,
        view = view,
        entry = entry,
        filter = "all",
        page = 1,
        mpage = 1,
        book_title = props.display_title or props.title,
        build = function(page, sw, sh)
            return SheetUI.sheet(page, sw, sh, function(w, max_body)
                if page.view == "entry" then return entryBody(page, w, max_body) end
                if page.view == "story" then return storyBody(page, w, max_body) end
                if page.view == "chapter" then return chapterBody(page, w) end
                if page.view == "recap" then return recapBody(page, w, max_body) end
                if page.view == "previous" then return previousBody(page, w) end
                return listBody(page, w, max_body)
            end, { pop_w = 540 })
        end,
        on_action = onAction,
        -- The page keys and a sideways swipe turn the list's pages.
        on_page_key = function(page, delta)
            if page.view == "entry" then
                local to = (page.mpage or 1) + delta
                if to >= 1 and to <= (page.mpages or 1) then page.mpage = to; page:refresh() end
            elseif page.view == "story" then
                local to = (page.spage or 1) + delta
                if to >= 1 and to <= (page.spages or 1) then page.spage = to; page:refresh() end
            elseif page.view == "recap" then
                local to = (page.rpage or 1) + delta
                if to >= 1 and to <= #(page.recap_pages or {}) then page.rpage = to; page:refresh() end
            elseif page.view == "chapter" then
                -- The summary before or after this one.
                local before, after = neighbours(page.ui, page.chapter or 0)
                local to = delta < 0 and before or after
                if to then page.chapter = to; page:refresh() end
            elseif page.view ~= "list" then
                return
            else
                local to = (page.page or 1) + delta
                if to >= 1 and to <= (page.pages or 1) then page.page = to; page:refresh() end
            end
        end,
        on_swipe = function(page, ges)
            local delta = ges.direction == "west" and 1 or ges.direction == "east" and -1 or nil
            if not delta then return false end
            page.on_page_key(page, delta)
            return true
        end,
    }
    return sheet
end

-- The story so far; with `update`, asked for at once (the question after a
-- break was answered yes).
function Page.openStory(ui, update)
    local sheet = openSheet(ui, "story")
    if update and sheet then updateStory(sheet, {}) end
    return sheet
end

function Page.openEntry(ui, index)
    return openSheet(ui, "entry", index)
end

-- text: a word or a selection; the sheet opens on its name when it is one.
function Page.open(ui, selected)
    if require("aleph_rerender").block("X-Ray") then return nil end
    if selected and selected ~= "" then
        local entry, index = XR.find(ui, selected)
        if entry and not entry.hidden then return openSheet(ui, "entry", index) end
        if XR.names(ui) then
            local shown = selected:gsub("%s+", " "):sub(1, 40)
            toast(T(_("No X-Ray entry for “%1”."), shown), { icon = "info" })
            return nil
        end
    end
    return openSheet(ui, "list")
end

return Page
