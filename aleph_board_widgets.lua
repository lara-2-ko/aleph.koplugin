-- Modified for Aleph, 2026-11-07. Unofficial local-only fork. See NOTICE.
--[[--
The dashboard's widgets. Each takes the board context, a tile size in pixels
and the widget's props, and returns content of exactly that size.

A widget lays itself out for the box it gets: one with several layouts tries
them from richest to most compact and keeps the first that fits (see
BoardUI.pick), so every widget works at every size on every screen. The
dimensions and spacing are in dp and mirror the design mocks one for one.
]]

local datetime = require("datetime")
local T = require("ffi/util").template
local _ = require("aleph_gettext")

local BoardColour = require("aleph_board_colour")
local BoardData = require("aleph_board_data")
local BoardStore = require("aleph_board_store")
local BoardMetrics = require("aleph_board_metrics")
local BoardUI = require("aleph_board_ui")

local INK = BoardMetrics.INK
local px, lh1, lh = BoardMetrics.px, BoardMetrics.lh1, BoardMetrics.lh
local text, runs, vstack, hstack, flex, space = BoardUI.text, BoardUI.runs, BoardUI.vstack, BoardUI.hstack, BoardUI.flex, BoardUI.space
local icon, bar, rect, pick = BoardUI.icon, BoardUI.bar, BoardUI.rect, BoardUI.pick

local W = {}
local BoardWidgets = { W = W }

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function thin() return math.max(1, px(0.75)) end

local function firstAuthor(book)
    return book and type(book.authors) == "table" and book.authors[1] or nil
end

-- A font size that fills `room` px of height, as the mocks compute it.
local function fillSize(room, lo, hi)
    return clamp(math.floor(room / 1.36 / BoardMetrics.get().dp), lo, hi)
end

-- The label row every tile starts with: bold label left, an optional widget
-- right, at least 4dp between them. A label too long for a narrow tile steps
-- down a size or two before it is cut; a tile's layouts share it, so this
-- never changes which layout wins.
local function head(iw, label, right, o)
    o = o or {}
    local rw = right and right:getSize().w or 0
    local room = right and (iw - rw - px(4)) or iw
    local size = 13
    local lab = BoardUI.text(label, { s = size, b = true, col = o.col })
    while lab:getSize().w > room and size > 11 do
        size = size - 1
        lab = BoardUI.text(label, { s = size, b = true, col = o.col })
    end
    if lab:getSize().w > room then
        lab = BoardUI.text(label, { s = size, b = true, col = o.col, w = math.max(1, room) })
    end
    return BoardUI.spread(iw, lab, right, lh1(13))
end

-- An empty widget's hint in the lines it needs, at the largest of `sizes`
-- that fits `room`, so a short tile neither cuts it nor reserves lines it
-- leaves empty. o: sizes, i, serif, col.
local function hint(str, iw, room, o)
    o = o or {}
    local f = BoardUI.fitTitle(str, { i = o.i, serif = o.serif }, iw, o.sizes or { 13, 12, 11 }, 4, room)
    return text(str, { s = f.s, i = o.i, serif = o.serif, col = o.col or INK.g4, lines = f.lines > 1 and f.lines or nil, w = iw })
end

local function dots(flags, size, gap, o)
    local items = {}
    for i = 1, 7 do
        table.insert(items, BoardUI.dot(size, flags[i] == true, o))
    end
    return hstack({ gap = gap }, items)
end

local function cover(ctx, book, w, h, o)
    o = o or {}
    return BoardUI.cover(book, w, h, {
        path = book and book.cover_path,
        loading = book and book.cover_state == "loading",
        border = o.border or thin(),
        border_col = o.border_col or BoardColour.coverEdge(ctx, INK.gb),
        dim = o.dim,
    })
end

local function offlineDim(ctx, book)
    return not ctx.d.online and book and not book.on_device
end

-- ------------------------------------------------------- continue reading
-- disabled draws it like the full Download pill offline: gray, so it does
-- not look like a button that works.
local function roundButton(ctx, d, icon_name, filled, ink, disabled)
    local bg = disabled and INK.g4 or ink and INK.white or INK.black
    return BoardUI.circle(d, { bg = bg }, icon(icon_name, math.floor(d * (filled and 0.36 or 0.42) + 0.5), {
        col = disabled and "g6" or ink and "black" or "white", fill = filled, sw = 2.25,
    }))
end

-- A short tile (one row of the grid): the cover at the left, the title and
-- progress, a round button. The label and the line under the title give way
-- first as the tile narrows.
local function heroShort(book, ctx, d, hh, ih, pad, pct, play_icon, total, w)
    local ch = ih
    local btn_d = math.min(px(56), ch)
    -- The cover gives way before the title and progress: a tall, narrow
    -- tile keeps at least 110dp for them.
    local cw2 = math.min(math.floor(ch * 2 / 3 + 0.5), math.max(px(36), w - 2 * pad - btn_d - px(28) - px(110)))
    local cover_h = math.min(ch, math.floor(cw2 * 1.5 + 0.5))
    local tw2 = math.max(1, w - 2 * pad - cw2 - btn_d - px(28))
    local function label(lv)
        if lv == 2 then
            return total > 1 and T(_("Continue reading · %1 of %2"), 1, total) or _("Continue reading")
        end
        if lv == 1 then return _("Continue reading") end
    end
    local function meta(mv)
        local m = { { t = BoardData.pctLabel(book) or "0%", b = true, col = INK.white } }
        if mv == 2 and book.minutes_left then
            table.insert(m, { t = " · " .. T(_("%1 left"), BoardData.formatDuration(book.minutes_left)), col = BoardColour.onInk(ctx, INK.gc, "hero") })
        elseif mv == 1 and book.minutes_left then
            table.insert(m, { t = " · " .. T(_("%1 left"), BoardData.formatShortDuration(book.minutes_left)), col = BoardColour.onInk(ctx, INK.gc, "hero") })
        end
        return m
    end
    local variants = {}
    for _i, lm in ipairs({ { 2, 2 }, { 1, 2 }, { 2, 1 }, { 1, 1 }, { 1, 0 }, { 0, 1 }, { 0, 0 } }) do
        table.insert(variants, function()
            local lab = label(lm[1])
            local avail = ch - (lab and (lh1(11) + px(3)) or 0) - px(7) - lh1(12)
            local tf = BoardUI.fitTitle(book.title, { b = true }, tw2, { 18, 16, 15 }, 2, avail)
            local m = runs(meta(lm[2]), { s = 12 })
            local mw = math.min(math.floor(tw2 * 0.62 + 0.5), m:getSize().w + px(2), math.max(1, tw2 - px(30)))
            m = runs(meta(lm[2]), { s = 12, w = mw, data = true })
            return hstack({ w = w, h = hh }, {
                space(pad, 1),
                cover(ctx, book, cw2, cover_h, { border = math.max(1, px(1)), border_col = INK.g4 }),
                space(px(14), 1),
                vstack({ w = tw2, h = ch }, {
                    flex(0),
                    lab and text(lab, { s = 11, b = true, col = BoardColour.onInk(ctx, INK.gb, "hero"), w = tw2 }) or false,
                    lab and space(nil, px(3)) or false,
                    text(book.title, { s = tf.s, b = true, col = INK.white, lines = tf.lines, w = tw2, data = true }),
                    space(nil, px(7)),
                    hstack({ w = tw2, gap = px(10) },
                        { bar(math.max(px(20), tw2 - mw - px(10)), px(5), pct, { track = BoardColour.inkTrack(ctx, INK.g5, "hero"), fill = INK.white, r = px(2.5) }), m }),
                    flex(0),
                }),
                space(px(14), 1),
                BoardUI.hit(roundButton(ctx, btn_d, play_icon, book.on_device, true, not book.on_device and not d.online),
                    { kind = "book", book = book, resume = true, list = { label = _("Continue reading"), books = d.continue_reading } }),
                flex(0),
            })
        end)
    end
    return pick(variants)
end

-- Nothing being read: a few picks from the library to start one, fewer as
-- the tile narrows.
local function heroEmpty(ctx, d, hh, ih, iw, pad, tall, w)
    local variants = {}
    local copies = { _("Three picks from your library"), _("Pick a book to start"), _("Start here") }
    local picks = d.shelves["random"] or {}
    for n = 3, 0, -1 do
        for ci, copy in ipairs(copies) do
            table.insert(variants, function()
                local ch = tall and math.min(ih - px(4), px(150)) or ih
                local cw = math.floor(ch * 2 / 3 + 0.5)
                local g2 = px(8)
                local btn_d = math.min(px(tall and 48 or 52), ih)
                local covers = {}
                for i = 1, math.min(n, #picks) do
                    table.insert(covers, cover(ctx, picks[i], cw, ch, { border = math.max(1, px(1)), border_col = INK.g6 }))
                end
                local tw = math.max(1, iw - (n * cw + (n - 1) * g2) - btn_d - px(28))
                local label = (ci == 1 and n ~= 3) and _("Picks from your library") or copy
                return hstack({ w = w, h = hh }, {
                    space(pad, 1),
                    vstack({ w = tw }, {
                        text(_("Start reading"), { s = 11, b = true, col = BoardColour.onInk(ctx, INK.gb, "hero"), w = tw }),
                        space(nil, px(3)),
                        text(label, { s = 16, b = true, col = INK.white, lines = 2, w = tw }),
                    }),
                    space(px(14), 1),
                    hstack({ gap = g2, valign = "bottom" }, covers),
                    space(px(14), 1),
                    BoardUI.hit(roundButton(ctx, btn_d, "shuffle", false, true), { kind = "shuffle" }),
                    flex(0),
                })
            end)
        end
    end
    if tall then
        local function stacked(n)
            return function()
                local g2 = px(8)
                local btn_h = px(38)
                local ch = math.min(px(120), ih - lh1(11) - px(3) - 2 * lh(16) - px(10) - px(10) - btn_h)
                local cw = math.min(math.floor(ch * 2 / 3 + 0.5), math.floor((iw - (n - 1) * g2) / n))
                local covers = {}
                for i = 1, math.min(n, #picks) do
                    table.insert(covers, cover(ctx, picks[i], cw, math.floor(cw * 1.5 + 0.5), { border = math.max(1, px(1)), border_col = INK.g6 }))
                end
                local shuffle = BoardUI.box({ w = BoardUI.runs({ _("Shuffle") }, { s = 14 }):getSize().w + px(16) + px(13) + px(16) + px(8),
                    h = btn_h, radius = math.floor(btn_h / 2), bg = INK.white },
                    hstack({ h = btn_h, gap = px(8) }, { space(px(13), 1), icon("shuffle", px(16), { sw = 2.25 }), text(_("Shuffle"), { s = 14, b = true }) }))
                return vstack({ w = w, h = hh, pad = pad }, {
                    text(_("Start reading"), { s = 11, b = true, col = BoardColour.onInk(ctx, INK.gb, "hero"), w = iw }),
                    space(nil, px(3)),
                    text(_("Pick a book from your library to begin"), { s = 16, b = true, col = INK.white, lines = 2, w = iw }),
                    flex(px(10)),
                    hstack({ gap = g2, valign = "bottom" }, covers),
                    space(nil, px(10)),
                    shuffle,
                })
            end
        end
        table.insert(variants, 1, stacked(3))
        table.insert(variants, stacked(2))
    end
    return pick(variants)
end

-- The tile with a book being read, tall enough for more than one row, is laid
-- out from one table, `k`: ctx, d (Home's data), book (the one being read),
-- total (how many are), the tile (w, hh), its inside (iw, ih, pad), pct,
-- play_icon and offline. Each layout below is tried in turn (pick) until one fits.
local function heroButton(k, short)
    local d, book, play_icon, offline = k.d, k.book, k.play_icon, k.offline
    local disabled = not book.on_device and offline
    local fg = disabled and INK.g6 or INK.black
    local label = book.on_device and (short and _("Resume") or _("Resume reading")) or _("Download")
    local inner = hstack({ h = px(40), gap = px(8) }, {
        space(px(13) - px(8), 1),
        icon(play_icon, px(book.on_device and 14 or 16), { col = disabled and "g6" or "black", fill = book.on_device, sw = 2.25 }),
        text(label, { s = 14, b = true, col = fg }),
        space(px(16) - px(8), 1),
    })
    return BoardUI.hit(BoardUI.box({ w = inner:getSize().w, h = px(40), radius = px(20), bg = disabled and INK.g4 or INK.white }, inner),
        { kind = "book", book = book, resume = true, list = { label = _("Continue reading"), books = d.continue_reading } })
end

local function heroGhost(k)
    local book = k.book
    return BoardUI.hit(BoardUI.circle(px(40), { border = math.max(1, px(1.5)), border_col = INK.white }, icon("ellipsis", px(18), { col = "white", sw = 2.5 })),
        { kind = "book-actions", book = book })
end

local function heroPager(k)
    local ctx, total = k.ctx, k.total
    if total <= 1 then return nil end
    return hstack({ gap = px(2) },
        { text(T(_("%1 / %2"), 1, total), { s = 12, col = BoardColour.onInk(ctx, INK.gb, "hero") }), icon("chevron-right", px(15), { col = BoardColour.onInkHex(ctx, "gb", "hero"), sw = 2.5 }) })
end

local function heroMeta(k, full)
    local ctx, book, pct = k.ctx, k.book, k.pct
    local m = { { t = tostring(math.floor(pct + 0.5)) .. "%", b = true, col = INK.white } }
    if book.minutes_left then
        local dur = full and BoardData.formatDuration(book.minutes_left) or BoardData.formatShortDuration(book.minutes_left)
        table.insert(m, { t = " · " .. T(_("%1 left"), dur), col = BoardColour.onInk(ctx, INK.gc, "hero") })
    end
    return m
end

local function heroSide(k, opt)
    local ctx, book, pad, iw, ih, w, hh, pct = k.ctx, k.book, k.pad, k.iw, k.ih, k.w, k.hh, k.pct
    local cover_h = ih
    local cover_w = math.min(math.floor(cover_h * 2 / 3 + 0.5), math.floor(iw * 0.4 + 0.5))
    local gutter = px(16)
    local tw = iw - cover_w - gutter
    local label_gap = px(opt.compact and 4 or 8)
    local author_gap = px(opt.compact and 4 or 6)
    local progress_gap = px(opt.compact and 4 or 10)
    local meta_gap = px(opt.compact and 4 or 8)
    local action_gap = px(opt.compact and 8 or 12)
    local fixed = lh1(12) + label_gap + author_gap + lh1(15) + progress_gap + px(6) + meta_gap + lh1(13) + action_gap + px(40)
    local tf = BoardUI.fitTitle(book.title, { b = true }, tw, { 26, 23, 20, 18, 16 }, 3, cover_h - fixed)
    local actions = opt.ghost and hstack({ gap = px(8) }, { heroButton(k, opt.short), heroGhost(k) }) or heroButton(k, opt.short)
    local label = text(_("Continue reading"), { s = 12, b = true, col = BoardColour.onInk(ctx, INK.gb, "hero") })
    return hstack({ w = w, h = hh, valign = "top" }, {
        space(pad, 1),
        -- A cover narrower than the column's height is centred in it,
        -- not hung above a band of empty tile.
        vstack({ w = cover_w, h = hh, pad = { pad, 0, pad, 0 } },
            { flex(0), cover(ctx, book, cover_w, math.min(cover_h, math.floor(cover_w * 1.5 + 0.5)), { border = math.max(1, px(1)), border_col = INK.g4 }), flex(0) }),
        space(gutter, 1),
        vstack({ w = tw, h = hh, pad = { pad, 0, pad, 0 }, strict_padding = true }, {
            opt.pager and BoardUI.spread(tw, label, heroPager(k)) or label,
            space(nil, label_gap),
            text(book.title, { s = tf.s, b = true, col = INK.white, lines = tf.lines, w = tw, data = true }),
            space(nil, author_gap),
            text(firstAuthor(book) or "", { s = 15, col = BoardColour.onInk(ctx, INK.gd, "hero"), w = tw, data = true }),
            flex(progress_gap),
            bar(tw, px(6), pct, { track = BoardColour.inkTrack(ctx, INK.g5, "hero"), fill = INK.white, r = px(3) }),
            space(nil, meta_gap),
            runs(heroMeta(k, opt.full_meta), { s = 13, w = tw }),
            space(nil, action_gap),
            actions,
        }),
    })
end

-- Short and narrow (2x2 on a 6" reader): the cover keeps the full height,
-- and Resume becomes a round button beside the progress.
local function heroCompact(k, opt)
    local ctx, d, book, pad, iw, ih, w, hh, pct, play_icon = k.ctx, k.d, k.book, k.pad, k.iw, k.ih, k.w, k.hh, k.pct, k.play_icon
    local cover_h = ih
    local cover_w = math.min(math.floor(cover_h * 2 / 3 + 0.5), math.floor(iw * 0.42 + 0.5))
    local gutter = px(14)
    local tw = iw - cover_w - gutter
    local btn_d = px(40)
    local author_h = opt.author and (px(4) + lh1(13)) or 0
    local fixed = lh1(12) + px(6) + px(8) + btn_d
    local tf = BoardUI.fitTitle(book.title, { b = true }, tw, { 18, 16, 15 }, 3, cover_h - fixed - author_h)
    local bar_w = tw - btn_d - px(10)
    return hstack({ w = w, h = hh, valign = "top" }, {
        space(pad, 1),
        -- A cover narrower than the column's height is centred in it,
        -- not hung above a band of empty tile.
        vstack({ w = cover_w, h = hh, pad = { pad, 0, pad, 0 } },
            { flex(0), cover(ctx, book, cover_w, math.min(cover_h, math.floor(cover_w * 1.5 + 0.5)), { border = math.max(1, px(1)), border_col = INK.g4 }), flex(0) }),
        space(gutter, 1),
        vstack({ w = tw, h = hh, pad = { pad, 0, pad, 0 }, strict_padding = true }, {
            text(_("Continue reading"), { s = 12, b = true, col = BoardColour.onInk(ctx, INK.gb, "hero"), w = tw }),
            space(nil, px(6)),
            text(book.title, { s = tf.s, b = true, col = INK.white, lines = tf.lines, w = tw, data = true }),
            opt.author and space(nil, px(4)) or false,
            opt.author and text(firstAuthor(book) or "", { s = 13, col = BoardColour.onInk(ctx, INK.gd, "hero"), w = tw, data = true }) or false,
            flex(px(8)),
            hstack({ w = tw, gap = px(10) }, {
                vstack({ w = bar_w }, {
                    text(tostring(math.floor(pct + 0.5)) .. "%", { s = 13, b = true, col = INK.white, w = bar_w }),
                    space(nil, px(5)),
                    bar(bar_w, px(6), pct, { track = BoardColour.inkTrack(ctx, INK.g5, "hero"), fill = INK.white, r = px(3) }),
                }),
                BoardUI.hit(roundButton(ctx, btn_d, play_icon, book.on_device, true, not book.on_device and not d.online),
                    { kind = "book", book = book, resume = true, list = { label = _("Continue reading"), books = d.continue_reading } }),
            }),
        }),
    })
end

local function heroStacked(k, opt)
    local ctx, book, pad, iw, ih, w, hh, pct = k.ctx, k.book, k.pad, k.iw, k.ih, k.w, k.hh, k.pct
    local bottom_h = px(6) + px(8) + lh1(13) + px(12) + px(40)
    local top_h = ih - lh1(12) - px(8) - bottom_h - px(8)
    local cover_h = math.max(px(40), math.min(top_h, px(120)))
    local cover_w = math.floor(cover_h * 2 / 3 + 0.5)
    local tw = iw - cover_w - px(12)
    local tf = BoardUI.fitTitle(book.title, { b = true }, tw, { 20, 18, 16, 15 }, 3, cover_h - (opt.author and (lh1(13) + px(4)) or 0))
    local label = text(_("Continue reading"), { s = 12, b = true, col = BoardColour.onInk(ctx, INK.gb, "hero") })
    return vstack({ w = w, h = hh, pad = pad, strict_padding = true }, {
        opt.pager and BoardUI.spread(iw, label, heroPager(k)) or label,
        space(nil, px(8)),
        hstack({ gap = px(12), valign = "top" }, {
            cover(ctx, book, cover_w, cover_h, { border = math.max(1, px(1)), border_col = INK.g4 }),
            vstack({ w = tw }, {
                text(book.title, { s = tf.s, b = true, col = INK.white, lines = tf.lines, w = tw, data = true }),
                opt.author and space(nil, px(4)) or false,
                opt.author and text(firstAuthor(book) or "", { s = 13, col = BoardColour.onInk(ctx, INK.gd, "hero"), w = tw, data = true }) or false,
            }),
        }),
        flex(px(8)),
        bar(iw, px(6), pct, { track = BoardColour.inkTrack(ctx, INK.g5, "hero"), fill = INK.white, r = px(3) }),
        space(nil, px(8)),
        runs(heroMeta(k, opt.full_meta), { s = 13, w = iw }),
        space(nil, px(12)),
        opt.ghost and hstack({ gap = px(8) }, { heroButton(k, opt.short), heroGhost(k) }) or heroButton(k, opt.short),
    })
end

-- The last resort on a short tile: no cover, the title and the round
-- button beside the progress.
local function heroMini(k)
    local ctx, d, book, pad, iw, ih, w, hh, pct, play_icon = k.ctx, k.d, k.book, k.pad, k.iw, k.ih, k.w, k.hh, k.pct, k.play_icon
    local btn_d = px(40)
    local bar_w = iw - btn_d - px(10)
    local tf = BoardUI.fitTitle(book.title, { b = true }, iw, { 18, 16, 15 }, 2, ih - lh1(12) - px(6) - px(8) - btn_d)
    return vstack({ w = w, h = hh, pad = pad, strict_padding = true }, {
        text(_("Continue reading"), { s = 12, b = true, col = BoardColour.onInk(ctx, INK.gb, "hero"), w = iw }),
        space(nil, px(6)),
        text(book.title, { s = tf.s, b = true, col = INK.white, lines = tf.lines, w = iw, data = true }),
        flex(px(8)),
        hstack({ w = iw, gap = px(10) }, {
            vstack({ w = bar_w }, {
                text(tostring(math.floor(pct + 0.5)) .. "%", { s = 13, b = true, col = INK.white, w = bar_w }),
                space(nil, px(5)),
                bar(bar_w, px(6), pct, { track = BoardColour.inkTrack(ctx, INK.g5, "hero"), fill = INK.white, r = px(3) }),
            }),
            BoardUI.hit(roundButton(ctx, btn_d, play_icon, book.on_device, true, not book.on_device and not d.online),
                { kind = "book", book = book, resume = true, list = { label = _("Continue reading"), books = d.continue_reading } }),
        }),
    })
end

W.hero = function(ctx, w, hh)
    local d = ctx.d
    local book = d.continue_reading[1]
    local total = #d.continue_reading
    local tall = hh >= px(170)
    local pad = px(tall and 16 or 12)
    local iw, ih = w - 2 * pad, hh - 2 * pad

    if not book then
        return heroEmpty(ctx, d, hh, ih, iw, pad, tall, w)
    end

    local pct = tonumber(book.progressPercentage) or 0
    local play_icon = book.on_device and "play" or "download"

    if not tall then
        return heroShort(book, ctx, d, hh, ih, pad, pct, play_icon, total, w)
    end

    local offline = not d.online
    local k = { ctx = ctx, d = d, book = book, total = total, pad = pad, iw = iw, ih = ih, w = w, hh = hh,
        pct = pct, play_icon = play_icon, offline = offline, tall = tall }
    return pick({
        function() return heroSide(k, { pager = true, ghost = true, full_meta = true }) end,
        function() return heroSide(k, { pager = true, ghost = false, short = true, full_meta = true }) end,
        function() return heroSide(k, { pager = false, ghost = false, short = true, full_meta = false }) end,
        function() return heroSide(k, { pager = false, ghost = false, short = true, full_meta = false, compact = true }) end,
        function() return heroCompact(k, { author = true }) end,
        function() return heroCompact(k, { author = false }) end,
        function() return heroStacked(k, { pager = true, ghost = true, author = true, full_meta = true }) end,
        function() return heroStacked(k, { pager = true, ghost = false, author = true, full_meta = true }) end,
        function() return heroStacked(k, { pager = false, ghost = false, short = true, author = true, full_meta = false }) end,
        function() return heroStacked(k, { pager = false, ghost = false, short = true, author = false, full_meta = false }) end,
        function() return heroMini(k) end,
    })
end

-- -------------------------------------------------------------- statistics
W.streak = function(ctx, w, hh)
    local d = ctx.d
    local pad = px(12)
    local iw = w - 2 * pad
    local n = d.streak.current
    local wide = w > px(200)
    local val_s = fillSize(hh - 2 * pad - lh1(13) - px(18), 20, wide and 40 or 36)
    local function count(width)
        if n > 0 then
            return runs({ { t = tostring(n), b = true, s = val_s }, { t = " " .. (n == 1 and _("day") or _("days")), col = INK.g4 } }, { s = 13, w = width })
        end
        local rs = math.min(val_s, 18)
        if width then rs = BoardUI.fitSize(_("Read today"), { s = rs, b = true }, width, 12) end
        return runs({ { t = _("Read today"), b = true, s = rs } }, { s = 13, w = width })
    end
    local dot_size = px(wide and 11 or 9)
    local dot_gap = wide and px(7) or math.max(px(3), math.floor((iw - 7 * px(9)) / 6))
    return pick({
        function()
            local dot_row = dots(d.streak_week, dot_size, dot_gap, { col = BoardColour.ink(ctx, INK.black) })
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, _("Streak"), icon("flame", px(17), BoardColour.icon(ctx, 2.25))),
                flex(0),
                count(iw),
                flex(0),
                wide and BoardUI.spread(iw, dot_row, text(T(_("best %1"), d.streak.longest), { s = 12, col = INK.g4 })) or dot_row,
            })
        end,
        -- A short row: the week beside the count.
        function()
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, _("Streak"), icon("flame", px(17), BoardColour.icon(ctx, 2.25))),
                flex(0),
                BoardUI.spread(iw, count(nil), dots(d.streak_week, dot_size, dot_gap, { col = BoardColour.ink(ctx, INK.black) })),
            })
        end,
        function()
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, _("Streak"), icon("flame", px(17), BoardColour.icon(ctx, 2.25))),
                flex(0),
                count(iw),
            })
        end,
    })
end

W.week = function(ctx, w, hh)
    local d = ctx.d
    local pad = px(12)
    local iw = w - 2 * pad
    local max = 1
    for _i, v in ipairs(d.week) do max = math.max(max, v) end
    local bar_w = math.min(px(22), math.floor((iw - 6 * px(6)) / 7))
    local gap = math.floor((iw - 7 * bar_w) / 6)
    local base = math.max(1, px(1))
    local function chart(chart_h)
        local bars = {}
        for i, v in ipairs(d.week) do
            local h = v > 0 and math.max(px(3), math.floor((chart_h - px(2)) * v / max + 0.5)) or px(2)
            local col = v > 0 and (i == 7 and BoardColour.ink(ctx, INK.black) or BoardColour.mid(ctx, INK.g8)) or BoardColour.track(ctx, INK.gc)
            table.insert(bars, BoardUI.rect(bar_w, h, col))
        end
        return vstack({ w = iw }, {
            hstack({ w = iw, h = chart_h - base, gap = gap, valign = "bottom" }, bars),
            rect(iw, base, INK.black),
        })
    end
    local function initials()
        local cells = {}
        for i, t in ipairs(d.week_initials) do
            table.insert(cells, text(t, { s = 11, b = i == 7, col = i == 7 and INK.black or INK.g4, w = bar_w, align = "center" }))
        end
        return hstack({ gap = gap }, cells)
    end
    local long = d.week_min > 0 and BoardData.formatDuration(d.week_min) or _("Nothing yet")
    local short = d.week_min > 0 and BoardData.formatShortDuration(d.week_min) or _("Nothing yet")
    -- A layout only counts when its bars get at least this much height.
    local min_chart = px(12)
    local variants = {}
    -- The total beside the title, then the bars over their weekday initials.
    local beside_h = hh - 2 * pad - lh1(13) - px(8) - lh1(11) - px(4)
    for _i, total in ipairs(beside_h >= min_chart and { long, short } or {}) do
        table.insert(variants, function()
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, _("This week"), text(total, { s = 13, b = true })),
                space(nil, px(8)),
                chart(beside_h),
                space(nil, px(4)),
                initials(),
            })
        end)
    end
    -- A single column: the total under the title, initials only with room.
    for _i, with_initials in ipairs({ true, false }) do
        local chart_h = hh - 2 * pad - 2 * lh1(13) - px(6) - (with_initials and (px(4) + lh1(11)) or 0)
        if chart_h >= min_chart or not with_initials then
            table.insert(variants, function()
                return vstack({ w = w, h = hh, pad = pad }, {
                    head(iw, _("This week"), nil),
                    text(short, { s = 13, b = true, w = iw }),
                    space(nil, px(6)),
                    chart(chart_h),
                    with_initials and space(nil, px(4)) or false,
                    with_initials and initials() or false,
                })
            end)
        end
    end
    return pick(variants)
end

W.today = function(ctx, w, hh)
    local d = ctx.d
    local pad = px(12)
    local iw = w - 2 * pad
    local val_s = fillSize(hh - 2 * pad - lh1(13) - px(20), 18, 30)
    local function value()
        return d.today_min > 0
            and runs({ { t = tostring(d.today_min), b = true, s = val_s }, { t = " " .. _("min"), col = INK.g4 } }, { s = 14, w = iw })
            or runs({ { t = _("Not yet"), b = true, s = math.min(val_s, 20) } }, { s = 14, w = iw })
    end
    -- A short row drops the weekly average.
    return pick({
        function()
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, _("Today"), icon("clock", px(17), BoardColour.icon(ctx, 2.25))),
                flex(0),
                value(),
                flex(0),
                text(T(_("avg %1 min"), math.floor(d.week_min / 7 + 0.5)), { s = 12, col = INK.g4, w = iw }),
            })
        end,
        function()
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, _("Today"), icon("clock", px(17), BoardColour.icon(ctx, 2.25))),
                flex(0),
                value(),
            })
        end,
    })
end

-- No goal set: where to set one.
local function goalEmpty(ctx, g, hh, iw, pad, w)
    local function empty(str)
        return function()
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, T(_("%1 goal"), g.year), icon("target", px(16), BoardColour.icon(ctx, 2.25))),
                space(nil, px(6)),
                hint(str, iw, hh - 2 * pad - lh1(13) - px(6)),
            })
        end
    end
    return pick({ empty(_("Set a reading goal in BookOrbit to track your pace.")), empty(_("Set a goal in BookOrbit.")) })
end

-- How the year is going, said in several lengths, the longest first: the
-- tile uses the longest that fits.
local function goalStatuses(done, expected, goal, met, projected)
    local statuses
    if done == 0 then
        statuses = { _("First book starts it"), _("Starting out"), _("New") }
    elseif met then
        statuses = { T(_("Goal met · on pace for %1"), projected), T(_("on pace for %1"), projected), _("Goal met") }
    elseif done >= expected then
        -- Pace is where the goal says you should be by today (12 books a
        -- year: about 10 by mid-November); "to go" is what is left of it,
        -- so both are said, the second dropped first when room is short.
        local ahead = math.floor(done - expected + 0.5)
        local left = goal - done
        statuses = { T(_("%1 to go · %2 ahead of pace"), left, ahead), T(_("%1 to go · %2 ahead"), left, ahead),
            T(_("%1 ahead of pace"), ahead), T(_("%1 ahead"), ahead) }
    else
        local behind = math.floor(expected - done + 0.5)
        local left = goal - done
        statuses = { T(_("%1 to go · %2 behind pace"), left, behind), T(_("%1 to go · %2 behind"), left, behind),
            T(_("%1 behind pace"), behind), T(_("%1 behind"), behind) }
    end
    return statuses
end

-- Goal pace: how the year's goal is tracking, not only the count.
W.goalpace = function(ctx, w, hh)
    local d = ctx.d
    local g = d.goal
    local pad = px(12)
    local iw = w - 2 * pad
    local goal = g.books or 0
    local done = g.done or 0
    if goal <= 0 then
        return goalEmpty(ctx, g, hh, iw, pad, w)
    end
    local expected = goal * d.day_of_year / 365
    local projected = math.floor(done * 365 / math.max(1, d.day_of_year) + 0.5)
    local met = done >= goal
    local statuses = goalStatuses(done, expected, goal, met, projected)
    local behind = not met and done > 0 and done < expected
    local trophy = icon(met and "trophy" or "target", px(16), BoardColour.icon(ctx, 2.25))
    local function goalBar()
        local scale = math.max(goal, projected, done, 1)
        local goal_x = math.floor(iw * goal / scale + 0.5)
        local tick_w = math.max(1, px(2))
        local tick = met
            and BoardUI.box({ w = tick_w + 2 * math.max(1, px(1)), h = px(14) + 2 * math.max(1, px(1)), border = math.max(1, px(1)), bg = INK.white })
            or rect(tick_w, px(14), INK.black)
        return BoardUI.overlay(iw, px(14), {
            { widget = bar(iw, px(6), math.floor(100 * done / scale + 0.5), { track = BoardColour.track(ctx, INK.gd), fill = BoardColour.ink(ctx, INK.black), r = px(3) }), x = 0, y = px(4) },
            { widget = tick, x = math.min(iw - px(2), goal_x) - (met and math.max(1, px(1)) or 0), y = met and -math.max(1, px(1)) or 0 },
        })
    end
    local val_s = fillSize(hh - 2 * pad - lh1(13) - lh1(12) - px(10), 20, 32)
    local variants = {}
    for _i, st in ipairs(statuses) do
        for _i, unit in ipairs({ T(_(" of %1 books"), goal), T(_(" of %1"), goal) }) do
            table.insert(variants, function()
                return vstack({ w = w, h = hh, pad = pad }, {
                    head(iw, T(_("%1 goal"), g.year), trophy),
                    flex(0),
                    BoardUI.spread(iw, runs({ { t = tostring(done), b = true, s = 24 }, { t = unit, col = INK.g4 } }, { s = 13 }),
                        text(st, { s = 12, b = behind, col = behind and INK.black or INK.g4 })),
                    space(nil, px(4)),
                    goalBar(),
                })
            end)
        end
    end
    for _i, st in ipairs(statuses) do
        for _i, unit in ipairs({ T(_(" of %1 books"), goal), T(_(" of %1"), goal) }) do
            table.insert(variants, function()
                return vstack({ w = w, h = hh, pad = pad }, {
                    head(iw, T(_("%1 goal"), g.year), trophy),
                    flex(0),
                    runs({ { t = tostring(done), b = true, s = val_s }, { t = unit, col = INK.g4 } }, { s = 13, w = iw }),
                    space(nil, px(5)),
                    text(st, { s = 12, b = behind, col = behind and INK.black or INK.g4, w = iw }),
                })
            end)
        end
    end
    -- A short row: the count with its status beside it, then the count alone.
    for _i, st in ipairs(statuses) do
        table.insert(variants, function()
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, T(_("%1 goal"), g.year), trophy),
                flex(0),
                BoardUI.spread(iw, runs({ { t = tostring(done), b = true, s = 20 }, { t = T(_(" of %1"), goal), col = INK.g4 } }, { s = 13 }),
                    text(st, { s = 12, b = behind, col = behind and INK.black or INK.g4 })),
            })
        end)
    end
    table.insert(variants, function()
        return vstack({ w = w, h = hh, pad = pad }, {
            head(iw, T(_("%1 goal"), g.year), trophy),
            flex(0),
            runs({ { t = tostring(done), b = true, s = 20 }, { t = T(_(" of %1"), goal), col = INK.g4 } }, { s = 13, w = iw }),
        })
    end)
    return pick(variants)
end

-- The year of reading is drawn from one table, `k`: the tile (w, hh, pad, iw),
-- the grid (weeks, cell, g, grid_w, radius, offset, today_i), the day totals
-- (total, days_read, best, best_i), the greys (ramp) and the words (label, figs).
local function heatLevel(k, v)
    local ramp = k.ramp
    if v == nil then return nil end
    if v <= 0 then return ramp[1] end
    if v < 30 then return ramp[2] end
    if v < 60 then return ramp[3] end
    if v < 120 then return ramp[4] end
    return ramp[5]
end

local function heatGrid(k)
    local d, g, weeks, cell, offset, grid_w, radius, today_i = k.d, k.g, k.weeks, k.cell, k.offset, k.grid_w, k.radius, k.today_i
    local cells = {}
    for wk = 0, weeks - 1 do
        for day = 0, 6 do
            local i = offset + wk * 7 + day + 1
            local col = heatLevel(k, d.heatmap[i])
            if col then
                table.insert(cells, { x = wk * (cell + g), y = day * (cell + g), col = col, ring = i == today_i })
            end
        end
    end
    return BoardUI.cellGrid(grid_w, 7 * cell + 6 * g, cell, radius, cells)
end

local function heatMonths(k)
    local d, g, month_h, weeks, cell, offset, grid_w = k.d, k.g, k.month_h, k.weeks, k.cell, k.offset, k.grid_w
    local layers = {}
    local prev_m, prev_x = nil, -999
    for wk = 0, weeks - 1 do
        local t = d.heatmap_start + (offset + wk * 7) * 86400
        local m = tonumber(os.date("%m", t))
        local x = wk * (cell + g)
        if prev_m and m ~= prev_m and x - prev_x >= px(26) and x + px(24) <= grid_w then
            table.insert(layers, { widget = text(BoardData.shortMonth(t), { s = 11, col = INK.g4 }), x = x, y = 0 })
            prev_x = x
        end
        prev_m = m
    end
    return BoardUI.overlay(grid_w, month_h, layers)
end

local function heatSwatches(k, words)
    local radius, sw = k.radius, k.sw
    local items = {}
    if words then table.insert(items, text(_("Less"), { s = 11, col = INK.g4 })); table.insert(items, space(px(2), 1)) end
    for _i, v in ipairs({ 0, 20, 45, 90, 200 }) do table.insert(items, rect(sw, sw, heatLevel(k, v), radius)) end
    if words then table.insert(items, space(px(2), 1)); table.insert(items, text(_("More"), { s = 11, col = INK.g4 })) end
    return hstack({ gap = px(3) }, items)
end

local function heatBest(k)
    local d, best, best_i = k.d, k.best, k.best_i
    if not best_i then return text(_("Your reading days fill in here"), { s = 11, col = INK.g4 }) end
    local t = d.heatmap_start + (best_i - 1) * 86400
    return runs({ { t = _("Best day") .. " " }, { t = BoardData.formatShortDuration(best), b = true, col = INK.black },
        { t = ", " .. BoardData.shortWeekday(t) .. " " .. tonumber(os.date("%d", t)) .. " " .. BoardData.shortMonth(t) } }, { s = 11, col = INK.g4 })
end

local function heatLegend(k, lv)
    local legend_h, grid_w = k.legend_h, k.grid_w
    if lv == -1 then return space(grid_w, legend_h) end
    if lv == 0 then return hstack({ w = grid_w, h = legend_h }, { flex(0), heatSwatches(k, true) }) end
    return BoardUI.spread(grid_w, heatBest(k), heatSwatches(k, lv == 2), legend_h)
end

local function heatBuild(k, lv, nf, head_totals)
    local pad, iw, total, days_read, grid_w, label, figs, w, hh = k.pad, k.iw, k.total, k.days_read, k.grid_w, k.label, k.figs, k.w, k.hh
    local fig_row = nil
    if nf > 0 then
        local items = {}
        for i = 1, nf do
            if i > 1 then table.insert(items, flex(0)) end
            table.insert(items, vstack({}, { text(figs[i][1], { s = 20, b = true }), text(figs[i][2], { s = 11, col = INK.g4 }) }))
        end
        fig_row = hstack({ w = grid_w }, items)
    end
    local totals = nil
    if head_totals and total > 0 then
        totals = runs({ { t = T(_("%1 h"), math.floor(total / 60 + 0.5)), b = true }, { t = " · " .. T(_("%1 days"), days_read), col = INK.g4 } }, { s = 13 })
    end
    return vstack({ w = w, h = hh, pad = pad, align = "center" }, {
        head(iw, label, totals),
        space(nil, px(8)),
        heatMonths(k), space(nil, px(3)), heatGrid(k),
        flex(px(8)),
        fig_row or false,
        fig_row and flex(px(8)) or false,
        heatLegend(k, lv),
    })
end

-- A year of reading days, one square a day, shaded by minutes read.
W.heatmap = function(ctx, w, hh)
    local d = ctx.d
    local pad = px(12)
    local iw = w - 2 * pad
    local g = math.max(1, px(1.5))
    local legend_h = lh1(11)
    local month_h = lh1(11)
    local grid_h = hh - 2 * pad - lh1(13) - px(8) - month_h - px(3) - px(8) - legend_h
    local weeks = 52
    local cell = math.min(math.floor((iw - (weeks - 1) * g) / weeks), math.floor((grid_h - 6 * g) / 7))
    if cell < px(6.5) then
        cell = math.max(px(4), math.min(px(9), math.floor((grid_h - 6 * g) / 7)))
        weeks = math.min(52, math.floor((iw + g) / (cell + g)))
    end
    local offset = (52 - weeks) * 7
    local total, days_read, best, best_i = 0, 0, 0, nil
    for i = offset + 1, #d.heatmap do
        local v = d.heatmap[i] or 0
        total = total + v
        if v > 0 then days_read = days_read + 1 end
        if v > best then best, best_i = v, i end
    end
    local ramp = BoardColour.ramp(ctx, { INK.ge, INK.gb, INK.g8, INK.g4, INK.black })
    local grid_w = weeks * cell + (weeks - 1) * g
    local radius = math.max(1, px(1.5))
    local today_i = nil
    for i = 1, #d.heatmap do if d.heatmap[i] ~= nil then today_i = i end end
    local sw = math.max(px(8), math.min(cell, px(11)))
    local label = weeks >= 52 and _("Year in reading") or T(_("Past %1 months"), math.floor(weeks / 4.35 + 0.5))
    local used = lh1(13) + px(8) + month_h + px(3) + 7 * cell + 6 * g + px(8) + legend_h
    local figs = {
        { T(_("%1 h"), math.floor(total / 60 + 0.5)), _("read") },
        { tostring(days_read), _("days") },
        { tostring(d.streak.longest), _("best streak") },
        { T(_("%1 min"), math.floor(total / math.max(1, days_read) + 0.5)), _("a reading day") },
    }
    local room_for_figs = total > 0 and hh - 2 * pad - used >= lh1(20) + lh1(11) + px(6)
    local k = { ctx = ctx, d = d, pad = pad, iw = iw, g = g, legend_h = legend_h, month_h = month_h, grid_h = grid_h,
        weeks = weeks, cell = cell, offset = offset, total = total, days_read = days_read, best = best, best_i = best_i,
        ramp = ramp, grid_w = grid_w, radius = radius, today_i = today_i, sw = sw, label = label, used = used, figs = figs,
        w = w, hh = hh }
    local variants = {}
    for _i, nf in ipairs(room_for_figs and { 4, 3, 0 } or { 0 }) do
        for _i, lv in ipairs({ 2, 1, 0, -1 }) do table.insert(variants, function() return heatBuild(k, lv, nf, nf == 0) end) end
    end
    table.insert(variants, function() return heatBuild(k, -1, 0, false) end)
    return pick(variants)
end

W.calendar = function(ctx, w, hh)
    local d = ctx.d
    local pad = px(12)
    local iw = w - 2 * pad
    local now = d.now
    local t = os.date("*t", now)
    local first = os.time({ year = t.year, month = t.month, day = 1, hour = 12 })
    -- 1.3.36: the week from Settings > Home > Week starts on.
    local first_wd = BoardData.firstWeekday()
    local lead = (tonumber(os.date("%w", first)) - (first_wd - 1)) % 7
    local days = tonumber(os.date("%d", os.time({ year = t.year, month = t.month + 1, day = 0, hour = 12 })))
    local today = t.day
    -- Which days of this month had reading, from the heatmap's minutes.
    local read = {}
    for day = 1, today do
        local key_t = os.time({ year = t.year, month = t.month, day = day, hour = 12 })
        local idx = math.floor((key_t - d.heatmap_start) / 86400 + 0.5) + 1
        read[day] = (d.heatmap[idx] or 0) > 0
    end
    local read_count = 0
    for _i, v in pairs(read) do if v then read_count = read_count + 1 end end
    local gap = px(3)
    local month_rows = math.ceil((lead + days) / 7)
    local head_row_h = lh1(11) + px(3)
    local avail_h = hh - 2 * pad - lh1(13) - px(8)
    local month_cell = math.min(math.floor((avail_h - (month_rows - 1) * gap) / month_rows), math.floor((iw - 6 * gap) / 7))
    local numbered = month_cell >= px(24)
    if numbered then
        avail_h = avail_h - head_row_h
        month_cell = math.min(math.floor((avail_h - (month_rows - 1) * gap) / month_rows), math.floor((iw - 6 * gap) / 7))
    end
    local strip = month_cell < px(14)
    local per_row = strip and 16 or 7
    local rows = strip and 2 or month_rows
    local offset = strip and 0 or lead
    local cell = strip and math.min(math.floor((iw - 15 * gap) / 16), math.floor((avail_h - gap) / 2)) or month_cell
    local grid_w = per_row * cell + (per_row - 1) * gap
    local radius = px(numbered and 4 or 2)
    local cells = {}
    local labels = {}
    local outline = math.max(1, px(1))
    for i = 0, rows * per_row - 1 do
        local day = i - offset + 1
        if day >= 1 and day <= days then
            local x, y = (i % per_row) * (cell + gap), math.floor(i / per_row) * (cell + gap)
            local is_read = read[day] == true
            if is_read then
                table.insert(cells, { x = x, y = y, col = day == today and BoardColour.deep(ctx, INK.black) or BoardColour.ink(ctx, INK.g6) })
            else
                table.insert(cells, { x = x, y = y, col = day > today and INK.gd or INK.gb, border = outline })
            end
            if numbered and not strip then
                table.insert(labels, { widget = text(tostring(day), { s = 11, b = day == today, col = is_read and INK.white or (day > today and INK.g8 or INK.g4), w = cell, align = "center" }),
                    x = x, y = y + math.floor((cell - lh1(11)) / 2) })
            end
        end
    end
    local grid_h = rows * cell + (rows - 1) * gap
    table.insert(labels, 1, { widget = BoardUI.cellGrid(grid_w, grid_h, cell, radius, cells) })
    local grid = BoardUI.overlay(grid_w, grid_h, labels)
    local header = nil
    if numbered and not strip then
        local items = {}
        for i = 1, 7 do
            local wd_t = os.time({ year = 2026, month = 10, day = 2 + first_wd + i, hour = 12 }) -- 4 Oct 2026 a Sunday
            table.insert(items, text(BoardData.initial(BoardData.shortWeekday(wd_t)), { s = 11, col = INK.g4, w = cell, align = "center" }))
        end
        header = vstack({ w = grid_w, h = head_row_h }, { hstack({ gap = gap }, items) })
    end
    return vstack({ w = w, h = hh, pad = pad, align = "center" }, {
        head(iw, BoardData.longMonth(now), text(T(_("%1 days read"), read_count), { s = 12, col = INK.g4 })),
        space(nil, px(8)),
        header or false,
        grid,
        flex(0),
    })
end

-- ------------------------------------------------------------------- lists
W.also = function(ctx, w, hh)
    local d = ctx.d
    local pad = px(12)
    local iw = w - 2 * pad
    local books = {}
    for i = 2, #d.continue_reading do table.insert(books, d.continue_reading[i]) end
    local avail = hh - 2 * pad - lh1(13) - px(6)
    local n = math.max(0, math.min(#books, math.floor(avail / px(46))))
    local row_h = n > 0 and math.min(px(64), math.floor(avail / n)) or px(56)
    local cover_h = math.min(px(44), row_h - px(8))
    local cover_w = math.floor(cover_h * 2 / 3 + 0.5)
    local tw = iw - cover_w - px(10)
    local rows = {}
    for i = 1, n do
        local b = books[i]
        local pct = tonumber(b.progressPercentage) or 0
        local sep = i > 1 and rect(iw, math.max(1, px(0.75)), INK.gc) or nil
        local row_inner_h = row_h - (sep and math.max(1, px(0.75)) or 0)
        -- At least 38dp, wider when a cloud and "100%" need it; the bar gives way.
        local pct_text = text(BoardData.pctLabel(b) or "0%", { s = 12, b = true })
        local content_w = pct_text:getSize().w + ((not b.on_device) and (px(12) + px(3)) or 0)
        local right_w = math.max(px(38), content_w)
        local right = hstack({ w = right_w }, {
            flex(0),
            (not b.on_device) and icon("cloud", px(12), { col = "g4", sw = 2.25 }) or false,
            (not b.on_device) and space(px(3), 1) or false,
            pct_text,
        })
        table.insert(rows, sep or false)
        table.insert(rows, BoardUI.hit(hstack({ w = iw, h = row_inner_h, gap = px(10) }, {
            cover(ctx, b, cover_w, cover_h, { border = thin(), dim = offlineDim(ctx, b) }),
            vstack({ w = tw }, {
                text(b.title, { s = 14, b = true, w = tw, data = true }),
                space(nil, px(5)),
                hstack({ w = tw, gap = px(8) }, { bar(tw - right_w - px(8), px(4), pct, { track = BoardColour.track(ctx, INK.gc), fill = BoardColour.ink(ctx, INK.black), r = px(2) }), right }),
            }),
        }), { kind = "book", book = b, resume = ctx.tap_resumes, list = { label = _("Continue reading"), books = d.continue_reading } }))
    end
    local all = hstack({ gap = px(2) }, { text(T(_("All %1"), d.counts.in_progress or #d.continue_reading), { s = 13, b = true }), icon("chevron-right", px(15), { sw = 2.5 }) })
    local body = n > 0 and vstack({ w = iw }, rows) or text(_("Books you start show up here."), { s = 13, col = INK.g4, w = iw })
    return vstack({ w = w, h = hh, pad = pad }, {
        head(iw, _("Also reading"), all),
        space(nil, px(6)),
        body,
        flex(0),
    })
end

W.highlight = function(ctx, w, hh)
    local d = ctx.d
    local hl = d.highlight
    local pad = px(14)
    local iw = w - 2 * pad
    if not hl then
        local str = _("Your highlights come back here, one a day.")
        local o = { sizes = { 15, 14, 13, 12 }, i = true, serif = true, col = INK.g3 }
        return pick({
            function()
                return vstack({ w = w, h = hh, pad = pad }, {
                    icon("quote", px(20), { fill = true, sw = 1, col = BoardColour.artHex(ctx, "#000000", "deep") }),
                    space(nil, px(8)),
                    hint(str, iw, hh - 2 * pad - px(20) - px(8), o),
                })
            end,
            function() return vstack({ w = w, h = hh, pad = pad }, { hint(str, iw, hh - 2 * pad, o) }) end,
        })
    end
    local tall = hh > px(200)
    local p3 = hh < px(130) and px(12) or pad
    local iw3 = w - 2 * p3
    local attr_h = lh1(12) + (tall and (px(2) + lh1(12)) or 0)
    local qs = hh < px(130) and 14 or 15
    local function quote(budget)
        local lines = math.max(1, math.floor(budget / lh(qs)))
        return text(hl.text, { s = qs, i = true, serif = true, lines = lines > 1 and lines or nil, w = iw3, col = INK.g1, data = true })
    end
    local label = function()
        return hstack({ w = iw3, h = lh1(12), gap = px(6) },
            { icon("quote", px(14), { fill = true, sw = 1, col = BoardColour.artHex(ctx, "#000000", "deep") }), text(_("Highlight of the day"), { s = 12, b = true, col = INK.g4 }), flex(0) })
    end
    return pick({
        function()
            return vstack({ w = w, h = hh, pad = p3 }, {
                label(),
                space(nil, px(6)),
                quote(hh - 2 * p3 - lh1(12) - px(6) - px(6) - attr_h),
                flex(px(6)),
                text(hl.bookTitle or "", { s = 12, b = true, w = iw3, data = true }),
                tall and space(nil, px(2)) or false,
                tall and text(hl.chapterTitle or "", { s = 12, col = INK.g4, w = iw3, data = true }) or false,
            })
        end,
        -- A short row: the quote and its book, without the label.
        function()
            return vstack({ w = w, h = hh, pad = p3 }, {
                quote(hh - 2 * p3 - px(6) - lh1(12)),
                flex(px(6)),
                text(hl.bookTitle or "", { s = 12, b = true, w = iw3, data = true }),
            })
        end,
        function()
            return vstack({ w = w, h = hh, pad = p3 }, { flex(0), quote(hh - 2 * p3), flex(0) })
        end,
    })
end

-- ---------------------------------------------------------------- shelves
local SHELF_TITLES = {
    ["want-to-read"] = function() return _("Want to read") end,
    ["up-next-in-series"] = function() return _("Up next in series") end,
    ["random"] = function() return _("Discover") end,
    ["recently-added"] = function() return _("Recently added") end,
    ["in-progress"] = function() return _("Continue reading") end,
    ["pick-back-up"] = function() return _("Pick back up") end,
    ["finished"] = function() return _("Finished this year") end,
}
local SHELF_EMPTY = {
    ["want-to-read"] = function() return _("Unread books in your local library wait here.") end,
    ["pick-back-up"] = function() return _("Books you put down a while ago show up here.") end,
    ["finished"] = function() return _("Books you finish this year gather here.") end,
}
-- Shelves with no list to open: no See all.
local SHELF_NO_LIST = {}
BoardWidgets.shelfTitle = function(props)
    if props.title then return props.title end
    local f = SHELF_TITLES[props.source]
    return f and f() or _("Shelf")
end

W.shelf = function(ctx, w, hh, props, item)
    local d = ctx.d
    local pad = px(12)
    local iw = w - 2 * pad
    local key = BoardStore.shelfKey(props)
    local fetched = d.shelves[key]
    -- 1.3.951: a shelf of one collection, genre, series or author.
    if not fetched and type(props.params) == "table" and d.customShelf then
        fetched = d.customShelf(props)
        d.shelves[key] = fetched
        local menu = ctx.menu
        if menu and menu.prepareCover then
            for i = 1, math.min(8, #(fetched or {})) do menu:prepareCover(fetched[i]) end
        end
    end
    local books = fetched or {}
    local title_size = 11
    local cap_h = px(6) + lh1(title_size)
    local cover_h = math.max(1, hh - 2 * pad - lh1(13) - px(10) - cap_h)
    local cover_w = math.min(iw, math.floor(cover_h * 2 / 3 + 0.5))
    cover_h = math.min(cover_h, math.floor(cover_w * 1.5 + 0.5))
    local min_gap = px(12)
    -- A half-width shelf holds three covers; one as wide as the board takes
    -- as many as fit, so a two-column board does not spread three apart.
    local geometry = ctx.menu and ctx.menu._board_geometry
    local full_width = item and geometry and item.cw >= geometry.cols
    local max_books = (not full_width and (item and item.cw or 2) <= 2) and 3 or math.huge
    local n = math.min(max_books, math.max(1, math.floor((iw + min_gap) / (cover_w + min_gap))))
    -- A gap of a quarter of a cover takes one more, smaller cover instead.
    if n < max_books and iw - (n * cover_w + (n - 1) * min_gap) > cover_w * 0.25 then
        n = n + 1
        cover_w = math.floor((iw - (n - 1) * min_gap) / n)
        cover_h = math.min(cover_h, math.floor(cover_w * 1.5 + 0.5))
    end
    local gap = n > 1 and math.floor((iw - n * cover_w) / (n - 1)) or 0
    local finished = props.source == "finished" and not props.title
    local title = finished and T(_("Finished in %1"), d.goal.year) or BoardWidgets.shelfTitle(props)
    local right
    if props.shuffle then
        right = BoardUI.hit(hstack({ w = px(36), h = lh1(13) }, { flex(0), icon("shuffle", px(17), { sw = BoardColour.icon(ctx, 2.25).sw, col = BoardColour.artHex(ctx, "#000000") }) }),
            { kind = "shuffle" })
    elseif finished then
        right = hstack({ gap = px(2) }, { text(tostring(d.goal.done or 0), { s = 13, b = true }), icon("chevron-right", px(15), { sw = 2.5 }) })
    elseif not SHELF_NO_LIST[props.source] then
        right = hstack({ gap = px(2) }, { text(_("See all"), { s = 13, b = true }), icon("chevron-right", px(15), { sw = 2.5 }) })
    end
    if #books == 0 then
        -- A shelf added since the last refresh has no books yet, which is not
        -- the same as an empty one.
        local message
        if d.loading or (not fetched and d.online) then
            message = _("Loading…")
        elseif not fetched then
            message = _("Connect to Wi-Fi to fill this shelf.")
        else
            local empty = SHELF_EMPTY[props.source]
            message = empty and empty() or _("Nothing here yet.")
        end
        return vstack({ w = w, h = hh, pad = pad }, {
            head(iw, title, nil),
            space(nil, px(8)),
            text(message, { s = 13, col = INK.g4, lines = 3, w = iw }),
            flex(0),
        })
    end
    local cards = {}
    for i = 1, math.min(n, #books) do
        local b = books[i]
        table.insert(cards, BoardUI.hit(vstack({ w = cover_w }, {
            cover(ctx, b, cover_w, cover_h, { border = thin(), dim = offlineDim(ctx, b) }),
            space(nil, px(6)),
            text(b.title, { s = title_size, b = true, w = cover_w, data = true }),
        }), { kind = "detail", book_id = b.id, list = { label = title, books = books } }))
    end
    return vstack({ w = w, h = hh, pad = pad, strict_padding = true }, {
        head(iw, title, right),
        space(nil, px(10)),
        hstack({ gap = gap, valign = "top" }, cards),
        flex(0),
    })
end

-- --------------------------------------------------------------- shortcuts
local LINKS = {
    library = { "book-copy", function() return _("Library") end, function(d) return d.counts.library end, function() return _("books") end },
    series = { "layers-2", function() return _("Series") end, function(d) return d.counts.series end, function() return _("series") end },
    authors = { "feather", function() return _("Authors") end, function(d) return d.counts.authors end, function() return _("authors") end },
    collections = { "folder-open", function() return _("Collections") end, function(d) return d.counts.collections end,
        function(n) return n == 1 and _("collection") or _("collections") end },
    history = { "clock", function() return _("History") end, function(d) return d.counts.in_progress end, function() return _("in progress") end },
    scopes = { "aperture", function() return _("SmartScopes") end, function(d) return d.counts.scopes end, function() return _("scopes") end },
    device = { "tablet", function() return _("On device") end, function(d) return d.counts.device end,
        function(n) return _.ngettext("book here", "books here", n) end },
    search = { "search", function() return _("Search") end, function() return nil end, function() return "" end },
    -- How much of the library is finished: a percentage (BoardWidgets.readShare).
    read = { "book-check", function() return _.pgettext("Widget", "Read") end, function(d) return d.counts.read end, function() return _("of your books") end },
}
BoardWidgets.LINKS = LINKS

-- "37%": read of total, "<1%" for a start, 100% only when all are read.
function BoardWidgets.readShare(read, total)
    read, total = tonumber(read) or 0, tonumber(total) or 0
    if total <= 0 then return "0%" end
    local p = read / total * 100
    if read > 0 and p < 0.5 then return "<1%" end
    if read < total and p >= 99.5 then return "99%" end
    return tostring(math.floor(p + 0.5)) .. "%"
end

local function fanWidth(cover_h, count)
    local cw = math.floor(cover_h * 2 / 3 + 0.5)
    return cw + math.floor(cw * 0.6 + 0.5) * (math.min(3, count) - 1)
end

local function fan(ctx, books, cover_h)
    local cw = math.floor(cover_h * 2 / 3 + 0.5)
    local step = math.floor(cw * 0.6 + 0.5)
    local list = {}
    for i = 1, math.min(3, #books) do table.insert(list, books[i]) end
    if #list == 0 then return space(1, cover_h) end
    local ring = math.max(1, px(1.5))
    local width = cw + step * (#list - 1)
    -- The first book sits on top at the right. Each cover carries a white ring
    -- drawn outside its box, so the fan measures exactly its covers.
    local layers = {}
    for i = #list, 1, -1 do
        local x = (#list - i) * step
        table.insert(layers, { widget = rect(cw + 2 * ring, cover_h + 2 * ring, BoardColour.halo(ctx, INK.white)), x = x - ring, y = -ring })
        table.insert(layers, { widget = cover(ctx, list[i], cw, cover_h, { border = thin(), border_col = BoardColour.coverEdge(ctx, INK.g9) }), x = x, y = 0 })
    end
    return BoardUI.overlay(width, cover_h, layers)
end

local function formatCount(n)
    if not n then return "" end
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

-- The Search link: a search box, with the latest searches under it when
-- there is room.
local function linkSearch(d, headEl, hh, iw, pad, room, w)
    local recents = table.concat(d.recent_searches or {}, ", ")
    local border = math.max(1, px(1.25))
    local variants = {}
    -- Recent searches go first when the tile is short; the field keeps its
    -- placeholder only while it is tall enough to hold the text.
    for _i, with_recents in ipairs(recents ~= "" and { true, false } or { false }) do
        for _j, ph in ipairs({ _("Title, author"), _("Books"), false }) do
            table.insert(variants, function()
                local below = with_recents and (px(6) + lh1(11)) or 0
                local field_h = math.min(px(34), room - below - px(4))
                -- Below 28dp the field is a sliver, not a control.
                if field_h < px(28) then BoardUI.problem("short", "search field h=" .. field_h) end
                local field = BoardUI.box({ w = iw, h = field_h, radius = math.floor(field_h / 2), border = border, border_col = INK.g6 },
                    hstack({ w = iw - 2 * border, h = field_h - 2 * border, gap = px(6) }, {
                        space(px(10) - px(6), 1),
                        icon("search", math.min(px(14), field_h - 2 * border), { sw = 2.5, col = "g4" }),
                        ph and text(ph, { s = 12, col = INK.g4 }) or false,
                        flex(0),
                    }))
                return vstack({ w = w, h = hh, pad = pad }, {
                    headEl(), flex(0), field,
                    with_recents and space(nil, px(6)) or false,
                    with_recents and text(recents, { s = 11, i = true, col = INK.g4, w = iw, data = true }) or false,
                })
            end)
        end
    end
    -- A short row: the hint (or the recent searches) without a field.
    table.insert(variants, function()
        return vstack({ w = w, h = hh, pad = pad }, {
            headEl(), flex(0),
            text(recents ~= "" and recents or _("Title, author"), { s = 12, i = recents ~= "", col = INK.g4, w = iw, data = true }),
        })
    end)
    return pick(variants)
end

-- The names a link's tile lists, for the links that list any.
local function linkNameList(d, props)
    local names
    if props.link == "collections" then names = d.names.collections end
    if props.link == "scopes" then names = d.names.scopes end
    if props.link == "history" then
        names = {}
        for i = 1, math.min(3, #(d.continue_reading or {})) do table.insert(names, d.continue_reading[i].title) end
    end
    if props.link == "authors" then
        names = {}
        local seen = {}
        local pool = {}
        for _i, src in ipairs({ "recently-added", "random" }) do
            for _i, b in ipairs(d.shelves[src] or {}) do table.insert(pool, b) end
        end
        for _i, b in ipairs(pool) do
            local a = firstAuthor(b)
            if a then
                local last = a:match("(%S+)%s*$") or a
                if not seen[last] then seen[last] = true; table.insert(names, last) end
            end
            if #names >= 4 then break end
        end
    end
    return names
end

-- A link whose tile lists names (collections, scopes, recent books, authors):
-- the count, then as many names as fit.
local function linkNames(headEl, hh, iw, n, names, pad, unit, val_s, w)
    local function count()
        local cs = math.min(val_s, 24)
        local parts = function(size) return { { t = formatCount(n or 0), b = true, s = size }, { t = "  " .. unit, col = INK.g4 } } end
        while cs > 16 and runs(parts(cs), { s = 11 }):getSize().w > iw do cs = cs - 2 end
        return runs(parts(cs), { s = 11, w = iw })
    end
    -- The names only on a row with room for them.
    return pick({
        function()
            return vstack({ w = w, h = hh, pad = pad }, {
                headEl(), flex(0), count(),
                #names > 0 and space(nil, px(4)) or false,
                #names > 0 and text(table.concat(names, ", "), { s = 12, i = true, serif = true, col = INK.g3, w = iw, data = true }) or false,
            })
        end,
        function() return vstack({ w = w, h = hh, pad = pad }, { headEl(), flex(0), count() }) end,
    })
end

-- The On this device link: how many books are on the e-reader.
local function linkDevice(ctx, d, headEl, hh, iw, n, pad, unit, val_s, w)
    local storage = d.storage
    local function count()
        local cs = math.min(val_s, 24)
        local parts = function(size) return { { t = tostring(n or 0), b = true, s = size }, { t = "  " .. unit, col = INK.g4 } } end
        while cs > 16 and runs(parts(cs), { s = 11 }):getSize().w > iw do cs = cs - 2 end
        return runs(parts(cs), { s = 11, w = iw })
    end
    -- The storage bar only on a row with room for it.
    return pick({
        function()
            local items = { headEl(), flex(0), count() }
            if storage then
                local label2 = text(T(_("%1 GB free"), string.format("%.1f", storage.free_gb):gsub("%.0$", "")), { s = 11, col = INK.g4 })
                local used = math.floor(100 * (storage.total_gb - storage.free_gb) / storage.total_gb + 0.5)
                table.insert(items, space(nil, px(5)))
                table.insert(items,
                    hstack({ w = iw, gap = px(8) },
                        { bar(iw - label2:getSize().w - px(8), px(6), used, { track = BoardColour.track(ctx, INK.gd), fill = BoardColour.ink(ctx, INK.black), r = px(3) }), label2 }))
            end
            return vstack({ w = w, h = hh, pad = pad }, items)
        end,
        function() return vstack({ w = w, h = hh, pad = pad }, { headEl(), flex(0), count() }) end,
    })
end

W.link = function(ctx, w, hh, props)
    local d = ctx.d
    local spec = LINKS[props.link] or LINKS.library
    local pad = px(12)
    local iw = w - 2 * pad
    local ih = hh - 2 * pad
    local n = spec[3](d)
    local label = spec[2]()
    -- The name stays whole: the chevron gives way first, then the icon, then
    -- the name steps down a size or two.
    local function headEl()
        local need = text(label, { s = 13, b = true }):getSize().w
        local icon_w = px(15) + px(5)
        local chevron = w >= px(150) and icon("chevron-right", px(14), { sw = 2.5, col = "g6" }) or nil
        local cw = chevron and (chevron:getSize().w + px(5)) or 0
        if chevron and need > iw - icon_w - cw then chevron, cw = nil, 0 end
        local with_icon = need <= iw - icon_w
        local lab_w = iw - (with_icon and icon_w or 0) - cw
        local size = 13
        while need > lab_w and size > 11 do
            size = size - 1
            need = text(label, { s = size, b = true }):getSize().w
        end
        return hstack({ w = iw, h = lh1(13), gap = px(5) }, {
            with_icon and icon(spec[1], px(15), BoardColour.icon(ctx, 2.25)) or false,
            text(label, { s = size, b = true, w = lab_w }),
            chevron or false,
        })
    end
    local room = ih - lh1(13)
    local val_s = fillSize(room - lh1(11) - px(4), 18, 30)
    local unit = spec[4](n)
    if props.link == "device" then
        return linkDevice(ctx, d, headEl, hh, iw, n, pad, unit, val_s, w)
    end
    if props.link == "search" then
        return linkSearch(d, headEl, hh, iw, pad, room, w)
    end
    local names = linkNameList(d, props)
    if names then
        return linkNames(headEl, hh, iw, n, names, pad, unit, val_s, w)
    end
    local books = props.link == "series" and (d.shelves["up-next-in-series"] or {}) or (d.shelves["recently-added"] or d.shelves["random"] or {})
    local value = formatCount(n or 0)
    if props.link == "read" then
        -- The share of the library finished, with the finished books' covers.
        value = BoardWidgets.readShare(n, d.counts.library)
        books = d.shelves["read"] or d.shelves["finished"] or {}
    end
    local count_col = vstack({}, { text(value, { s = val_s, b = true }), text(unit, { s = 11, col = INK.g4 }) })
    local fan_room = iw - count_col:getSize().w - px(8)
    local fh = math.max(px(30), math.min(px(66), room - px(6), math.floor(fan_room / 2.2 * 1.5)))
    -- Rounding can make the fan a pixel wider than its room; past the
    -- smallest covers it holds fewer books, then none.
    local shown = {}
    for i = 1, math.min(3, #books) do shown[i] = books[i] end
    while fh > px(30) and #shown > 0 and fanWidth(fh, #shown) > fan_room do fh = fh - 1 end
    while #shown > 0 and fanWidth(fh, #shown) > fan_room do table.remove(shown) end
    books = shown
    return vstack({ w = w, h = hh, pad = pad }, {
        headEl(), flex(0),
        hstack({ w = iw, valign = "bottom" }, { count_col, flex(px(4)), fan(ctx, books, fh) }),
    })
end

-- ------------------------------------------------------------------ device
W.clock = function(ctx, w, hh)
    local d = ctx.d
    local pad = px(12)
    local iw = w - 2 * pad
    return pick({
        function()
            local val_s = fillSize(hh - 2 * pad - lh1(13) * 2 - px(6), 20, 40)
            while val_s > 20 and text(d.clock, { s = val_s, b = true }):getSize().w > iw do val_s = val_s - 2 end
            return vstack({ w = w, h = hh, pad = pad }, {
                text(d.clock, { s = val_s, b = true, w = iw, col = INK.white }),
                flex(0),
                text(d.weekday, { s = 13, b = true, w = iw, col = INK.white }),
                text(d.day_month, { s = 13, w = iw, col = BoardColour.onInk(ctx, INK.gc) }),
            })
        end,
        -- A short row: the time over the date.
        function()
            local val_s = fillSize(hh - 2 * pad - lh1(13) - px(4), 20, 40)
            while val_s > 20 and text(d.clock, { s = val_s, b = true }):getSize().w > iw do val_s = val_s - 2 end
            return vstack({ w = w, h = hh, pad = pad }, {
                text(d.clock, { s = val_s, b = true, w = iw, col = INK.white }),
                flex(0),
                text(d.day_month, { s = 13, b = true, w = iw, col = INK.white }),
            })
        end,
    })
end

local DAY_PARTS = {
    { function() return _("Mornings") end, 5, 12 },
    { function() return _("Afternoons") end, 12, 17 },
    { function() return _("Evenings") end, 17, 22 },
    { function() return _("Late nights") end, 22, 29 },
}
local function dayPart(hours)
    local best, best_min = nil, 0
    for _i, part in ipairs(DAY_PARTS) do
        local m = 0
        for hr = part[2], part[3] - 1 do m = m + (hours[hr % 24 + 1] or 0) end
        if m > best_min then best, best_min = part[1](), m end
    end
    return best
end

W.hours = function(ctx, w, hh)
    local d = ctx.d
    local pad = px(12)
    local iw = w - 2 * pad
    local hours = d.hours or {}
    local part = dayPart(hours)
    local function sunMoon() return icon("sun-moon", px(17), BoardColour.icon(ctx, 2.25)) end
    if not part then
        return vstack({ w = w, h = hh, pad = pad }, {
            head(iw, _("When you read"), sunMoon()),
            space(nil, px(6)),
            text(_("Read on this device and your hours show up here."), { s = 13, col = INK.g4, lines = 3, w = iw }),
        })
    end
    local max, peak = 1, 0
    for i = 1, 24 do max = math.max(max, hours[i] or 0) end
    for i = 2, 24 do
        if (hours[i] or 0) > (hours[peak + 1] or 0) then peak = i - 1 end
    end
    local gap = math.max(1, px(2))
    local bar_w = math.max(1, math.floor((iw - 23 * gap) / 24))
    local chart_w = 24 * bar_w + 23 * gap
    local cell_w = 6 * (bar_w + gap)
    local base = math.max(1, px(1))
    local function chart(chart_h)
        local bars = {}
        for i = 1, 24 do
            local v = hours[i] or 0
            if v > 0 then
                local h = math.max(px(2), math.floor((chart_h - px(2)) * v / max + 0.5))
                table.insert(bars, BoardUI.rect(bar_w, h, i - 1 == peak and BoardColour.ink(ctx, INK.black) or BoardColour.mid(ctx, INK.g8)))
            else
                table.insert(bars, space(bar_w, 0))
            end
        end
        return vstack({ w = chart_w }, {
            hstack({ w = chart_w, h = chart_h - base, gap = gap, valign = "bottom" }, bars),
            rect(chart_w, base, INK.black),
        })
    end
    local function axis()
        local cells = {}
        for i, t in ipairs({ "0", "6", "12", "18" }) do
            table.insert(cells, text(t, { s = 11, col = INK.g4, w = i < 4 and cell_w or chart_w - 3 * cell_w }))
        end
        return hstack({ w = chart_w }, cells)
    end
    local peak_label = T(_("Most at %1"), datetime.secondsToHour(BoardData.dayStart(d.now or os.time()) + peak * 3600,
        G_reader_settings:isTrue("twelve_hour_clock")))
    local min_chart = px(12)
    local box = { w = w, h = hh, pad = pad }
    local variants = {}
    -- Tall: the part of the day large, the peak hour under it, then the bars.
    local tall_h = hh - 2 * pad - lh1(13) - px(4) - lh1(20) - px(2) - lh1(12) - px(10) - px(4) - lh1(11)
    if tall_h >= px(40) then
        table.insert(variants, function()
            return vstack(box, {
                head(iw, _("When you read"), sunMoon()),
                space(nil, px(4)),
                text(part, { s = 20, b = true, w = iw }),
                space(nil, px(2)),
                text(peak_label, { s = 12, col = INK.g4, w = iw }),
                space(nil, px(10)),
                chart(tall_h),
                space(nil, px(4)),
                axis(),
            })
        end)
    end
    -- One row: the part of the day beside the title.
    local beside_h = hh - 2 * pad - lh1(13) - px(8) - px(4) - lh1(11)
    if beside_h >= min_chart then
        table.insert(variants, function()
            return vstack(box, {
                head(iw, _("When you read"), text(part, { s = 13, b = true })),
                space(nil, px(8)),
                chart(beside_h),
                space(nil, px(4)),
                axis(),
            })
        end)
    end
    table.insert(variants, function()
        return vstack(box, {
            head(iw, _("When you read"), text(part, { s = 13, b = true })),
            space(nil, px(8)),
            chart(math.max(min_chart, hh - 2 * pad - lh1(13) - px(8))),
        })
    end)
    return pick(variants)
end

-- Session records from this device's statistics.
W.records = function(ctx, w, hh)
    local d = ctx.d
    local r = d.records
    local pad = px(12)
    local iw = w - 2 * pad
    local function award() return icon("award", px(17), BoardColour.icon(ctx, 2.25)) end
    if not r then
        return vstack({ w = w, h = hh, pad = pad }, {
            head(iw, _("Reading records"), award()),
            space(nil, px(6)),
            hint(_("Your records appear as you read on this device."), iw, hh - 2 * pad - lh1(13) - px(6)),
        })
    end
    local function stats(short)
        local dur = short and BoardData.formatShortDuration or BoardData.formatDuration
        return {
            { dur(r.longest_min), _("longest session") },
            { tostring(r.pages_per_hour), _("pages an hour") },
            { dur(r.avg_min), _("average session") },
            { formatCount(r.sessions), _("sessions") },
        }
    end
    local function cell(st, cw, vs)
        return vstack({ w = cw }, {
            text(st[1], { s = vs, b = true, w = cw }),
            space(nil, px(2)),
            text(st[2], { s = 11, col = INK.g4, w = cw }),
        })
    end
    local g = px(12)
    local half = math.floor((iw - g) / 2)
    local variants = {}
    -- Two by two when the tile is tall enough, else one row of two.
    for _i, v in ipairs({ { 22, false }, { 20, true }, { 18, true } }) do
        table.insert(variants, function()
            local st = stats(v[2])
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, _("Reading records"), award()),
                flex(px(8)),
                hstack({ gap = g, valign = "top" }, { cell(st[1], half, v[1]), cell(st[2], iw - half - g, v[1]) }),
                flex(px(10)),
                hstack({ gap = g, valign = "top" }, { cell(st[3], half, v[1]), cell(st[4], iw - half - g, v[1]) }),
            })
        end)
    end
    for _i, v in ipairs({ { 20, false }, { 18, true }, { 16, true }, { 14, true }, { 13, true } }) do
        table.insert(variants, function()
            local st = stats(v[2])
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, _("Reading records"), award()),
                flex(px(v[1] <= 14 and 4 or 6)),
                hstack({ gap = g, valign = "top" }, { cell(st[1], half, v[1]), cell(st[2], iw - half - g, v[1]) }),
            })
        end)
    end
    return pick(variants)
end

-- Aleph modification, 2026-11-18: four goals together, like Reading
-- records: minutes today, days read this week, books finished this month and
-- this year (Settings > Profile; a goal set to 0 is left out). Each with how
-- far along it is, a bar, and a check once it is met.
local function goalRows(d)
    local g = d.goals
    if not g then return {} end
    local Dates = require("aleph_dates")
    local rows = {}
    local function add(e, label, unit, short)
        if e and e.goal and e.goal > 0 then
            rows[#rows + 1] = { done = e.done or 0, goal = e.goal, label = label, unit = unit, short = short }
        end
    end
    add(g.day, _("Today"), _("min"), _("Today"))
    add(g.pages, _("Pages today"), _.ngettext("page", "pages", g.pages and g.pages.goal or 2), _("Pages"))
    add(g.week, _("This week"), _.ngettext("day", "days", g.week and g.week.goal or 2), _("Week"))
    add(g.month, Dates.longMonth(d.now or os.time()), _.ngettext("book", "books", g.month and g.month.goal or 2), Dates.shortMonth(d.now or os.time()))
    add(g.year, tostring(g.year and g.year.year or os.date("%Y")), _.ngettext("book", "books", g.year and g.year.goal or 2), tostring(g.year and g.year.year or os.date("%Y")))
    return rows
end

-- Aleph modification, 2026-11-19: on a large tile, a ring for each goal
-- that fills as it is reached, done / goal inside it, its name centred above it
-- (a check beside the name once met). Two by two, or in one row on a
-- wide, short tile. A ring smaller than px(64) does not count as fitting.
local function goalRingArt(ctx, r, dia)
    local BoardArt = require("aleph_board_art")
    local n = BoardArt.n
    local sw = math.max(3, math.floor(dia * 0.09))
    local cx = dia / 2
    local rr = cx - sw / 2 - 1
    local track = BoardColour.on(ctx) and (BoardColour.tinted(ctx) and BoardColour.hex("#ffffff") or BoardColour.artHex(ctx, nil, "tint")) or "#dddddd"
    local fill = BoardColour.artHex(ctx, "#000000", "ink")
    local p = math.min(1, r.done / r.goal)
    local body = { '<circle cx="' .. n(cx) .. '" cy="' .. n(cx) .. '" r="' .. n(rr) .. '" fill="none" stroke="' .. track .. '" stroke-width="' .. n(sw) .. '"/>' }
    if p >= 0.999 then
        body[#body + 1] = '<circle cx="' .. n(cx) .. '" cy="' .. n(cx) .. '" r="' .. n(rr) .. '" fill="none" stroke="' .. fill .. '" stroke-width="' .. n(sw) .. '"/>'
    elseif p > 0.005 then
        local a = p * 2 * math.pi
        body[#body + 1] = '<path d="M' .. n(cx) .. ' ' .. n(cx - rr) .. ' A' .. n(rr) .. ' ' .. n(rr) .. ' 0 ' .. (p > 0.5 and 1 or 0) .. ' 1 '
            .. n(cx + rr * math.sin(a)) .. ' ' .. n(cx - rr * math.cos(a)) .. '" fill="none" stroke="' .. fill .. '" stroke-width="' .. n(sw) .. '" stroke-linecap="round"/>'
    end
    return BoardArt.svg(dia, dia, table.concat(body))
end
local function goalRing(ctx, r, cw, dia)
    -- Inside the ring, well clear of it: the count, and "/ goal unit"
    -- centred under it (smaller, or without the unit, when it is long).
    local sw = math.max(3, math.floor(dia * 0.09))
    local inner = math.floor((dia - 2 * sw) * 0.78)
    local vs = dia >= px(110) and 24 or dia >= px(84) and 20 or 16
    local function centred(node) return hstack({ w = inner }, { flex(0), node, flex(0) }) end
    local total
    for _i, t in ipairs({ { "/ " .. formatCount(r.goal) .. " " .. r.unit, 11 }, { "/ " .. formatCount(r.goal) .. " " .. r.unit, 10 },
            { "/ " .. formatCount(r.goal), 11 } }) do
        local node = text(t[1], { s = t[2], col = INK.g4, data = true })
        if node:getSize().w <= inner then total = node; break end
        if node.free then node:free() end
    end
    local mid = vstack({ w = inner }, {
        centred(text(formatCount(r.done), { s = vs, b = true })),
        total and centred(total) or false,
    })
    local mh = mid:getSize().h
    local disc = BoardUI.overlay(dia, dia, {
        { widget = goalRingArt(ctx, r, dia) },
        { widget = mid, x = math.floor((dia - inner) / 2), y = math.floor((dia - mh) / 2) },
    })
    -- Above the ring, centred over it: the goal's name, with its check
    -- right beside it once met.
    local met = r.done >= r.goal
    local tick = met and px(17) or 0
    local name = text(r.label, { s = 12, col = INK.g4, data = true })
    if name:getSize().w > cw - tick then
        if name.free then name:free() end
        name = text(r.label, { s = 12, col = INK.g4, data = true, w = cw - tick })
    end
    return vstack({ w = cw }, {
        hstack({ w = cw }, { flex(0), name, met and space(px(4), 1) or false, met and icon("check", px(13), BoardColour.icon(ctx, 3)) or false, flex(0) }),
        space(nil, px(6)),
        hstack({ w = cw }, { flex(0), disc, flex(0) }),
    })
end

-- One goal as a cell: its name (and a check when met), done of goal, a bar.
local function goalCell(ctx, r, cw, vs, with_bar, short)
    local met = r.done >= r.goal
    local name = text(short and r.short or r.label, { s = 11, col = INK.g4, w = cw - (met and px(16) or 0), data = true })
    local goal_bar = with_bar and bar(cw, px(5), math.floor(100 * math.min(1, r.done / r.goal) + 0.5),
        { track = BoardColour.track(ctx, INK.gd), fill = BoardColour.ink(ctx, INK.black), r = px(2.5) })
    return vstack({ w = cw }, {
        hstack({ w = cw }, { name, flex(0), met and icon("check", px(13), BoardColour.icon(ctx, 3)) or false }),
        space(nil, px(2)),
        runs({ { t = formatCount(r.done), b = true, s = vs }, { t = " / " .. formatCount(r.goal) .. " " .. r.unit, col = INK.g4 } }, { s = 12, w = cw, data = true }),
        with_bar and space(nil, px(4)) or false,
        goal_bar or false,
    })
end

W.goals = function(ctx, w, hh)
    local d = ctx.d
    local pad = px(12)
    local iw = w - 2 * pad
    local function target() return icon("target", px(16), BoardColour.icon(ctx, 2.25)) end
    local rows = goalRows(d)
    if #rows == 0 then
        return vstack({ w = w, h = hh, pad = pad }, {
            head(iw, _("Goals"), target()),
            space(nil, px(6)),
            hint(_("Set your daily, weekly, monthly and yearly goals in Settings > Profile."), iw, hh - 2 * pad - lh1(13) - px(6)),
        })
    end
    local function met(r) return r.done >= r.goal end
    local function check(size) return icon("check", size, BoardColour.icon(ctx, 3)) end
    local g = px(12)
    local half = math.floor((iw - g) / 2)
    local label_h = lh1(12) + px(6)
    local function rings2x2()
        local body_h = hh - 2 * pad - lh1(13) - px(10)
        local lines = math.ceil(#rows / 2)
        local dia = math.min(half - px(8), math.floor((body_h - (lines - 1) * px(10)) / lines) - label_h)
        if dia < px(64) then error("rings too small") end
        local items = { head(iw, _("Goals"), target()) }
        for i = 1, #rows, 2 do
            items[#items + 1] = flex(px(6))
            items[#items + 1] = hstack({ gap = g, valign = "top" }, {
                goalRing(ctx, rows[i], half, dia),
                rows[i + 1] and goalRing(ctx, rows[i + 1], iw - half - g, dia) or space(iw - half - g, 1),
            })
        end
        items[#items + 1] = flex(px(4))
        return vstack({ w = w, h = hh, pad = pad }, items)
    end
    local function ringsRow()
        local cw = math.floor((iw - (#rows - 1) * g) / #rows)
        local dia = math.min(cw - px(4), hh - 2 * pad - lh1(13) - px(16) - label_h)
        if dia < px(64) then error("rings too small") end
        local cells = {}
        for i, r in ipairs(rows) do cells[i] = goalRing(ctx, r, i == #rows and (iw - (#rows - 1) * (cw + g)) or cw, dia) end
        return vstack({ w = w, h = hh, pad = pad }, { head(iw, _("Goals"), target()), flex(px(6)), hstack({ gap = g, valign = "top" }, cells), flex(px(4)) })
    end
    local function grid(vs, with_bar, short, gap)
        local lines = {}
        for i = 1, #rows, 2 do
            if i > 1 then lines[#lines + 1] = flex(px(gap)) end
            lines[#lines + 1] = hstack({ gap = g, valign = "top" }, {
                goalCell(ctx, rows[i], half, vs, with_bar, short),
                rows[i + 1] and goalCell(ctx, rows[i + 1], iw - half - g, vs, with_bar, short) or space(iw - half - g, 1),
            })
        end
        return lines
    end
    local variants = {}
    -- A large tile: rings (two by two when it is tall, else one row).
    if hh >= px(220) and #rows >= 2 then
        table.insert(variants, function()
            local a, b = pcall(rings2x2)
            if a then return b end
            return ringsRow()
        end)
    end
    -- Two by two, with bars, then without, smaller.
    for _i, v in ipairs({ { 22, true, false, 10 }, { 20, true, true, 8 }, { 18, false, true, 8 }, { 16, false, true, 6 } }) do
        table.insert(variants, function()
            local items = { head(iw, _("Goals"), target()), flex(px(v[4])) }
            for _j, line in ipairs(grid(v[1], v[2], v[3], v[4])) do items[#items + 1] = line end
            return vstack({ w = w, h = hh, pad = pad }, items)
        end)
    end
    -- A short tile: one line a goal, name on the left, done / goal on the right.
    for _i, s in ipairs({ 13, 12, 11 }) do
        table.insert(variants, function()
            local items = { head(iw, _("Goals"), target()), flex(px(4)) }
            for _j, r in ipairs(rows) do
                if _j > 1 then items[#items + 1] = flex(0) end
                local right = runs({ { t = formatCount(r.done), b = true }, { t = " / " .. formatCount(r.goal) .. " " .. r.unit, col = INK.g4 } }, { s = s })
                if met(r) then right = hstack({ gap = px(4) }, { right, check(px(s)) }) end
                items[#items + 1] = BoardUI.spread(iw, text(r.short, { s = s, col = INK.g4 }), right, lh1(s))
            end
            return vstack({ w = w, h = hh, pad = pad }, items)
        end)
    end
    -- Smallest: the first two goals only.
    table.insert(variants, function()
        local two = { rows[1], rows[2] }
        local items = { head(iw, _("Goals"), target()), flex(px(4)) }
        items[#items + 1] = hstack({ gap = g, valign = "top" }, {
            goalCell(ctx, two[1], half, 14, false, true),
            two[2] and goalCell(ctx, two[2], iw - half - g, 14, false, true) or space(iw - half - g, 1),
        })
        return vstack({ w = w, h = hh, pad = pad }, items)
    end)
    return pick(variants)
end

-- Aleph modification, 2026-11-18: each goal of the Goals widget on its own
-- (the yearly one is Goal pace): today's minutes, this week's days (with
-- the week's days as dots), this month's books (with the days left).
local GOAL_ONE = {
    day = { label = function() return _("Today") end, unit = function() return _("min") end,
        off = function() return _("Set a daily goal in Settings > Profile.") end,
        left = function(n) return T(_("%1 min to go"), n) end },
    pages = { label = function() return _("Pages today") end, unit = function(g) return _.ngettext("page", "pages", g) end,
        off = function() return _("Set a daily pages goal in Settings > Profile.") end,
        left = function(n) return T(_.ngettext("%1 page to go", "%1 pages to go", n), n) end },
    week = { label = function() return _("This week") end, unit = function(g) return _.ngettext("day", "days", g) end,
        off = function() return _("Set a weekly goal in Settings > Profile.") end,
        left = function(n) return T(_.ngettext("%1 day to go", "%1 days to go", n), n) end },
    month = { label = function(d) return require("aleph_dates").longMonth(d.now or os.time()) end,
        unit = function(g) return _.ngettext("book", "books", g) end,
        off = function() return _("Set a monthly goal in Settings > Profile.") end,
        left = function(n) return T(_.ngettext("%1 book to go", "%1 books to go", n), n) end },
}

local function goalOne(key)
    return function(ctx, w, hh)
        local d = ctx.d
        local spec = GOAL_ONE[key]
        local e = d.goals and d.goals[key] or {}
        local pad = px(12)
        local iw = w - 2 * pad
        local label = spec.label(d)
        local goal = tonumber(e.goal) or 0
        if goal <= 0 then
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, label, icon("target", px(16), BoardColour.icon(ctx, 2.25))),
                space(nil, px(6)),
                hint(spec.off(), iw, hh - 2 * pad - lh1(13) - px(6)),
            })
        end
        local done = e.done or 0
        local met = done >= goal
        local mark = icon(met and "circle-check" or "target", px(16), BoardColour.icon(ctx, 2.25))
        local status = met and _("Goal met") or spec.left(goal - done)
        if key == "month" and not met then
            local t = os.date("*t", d.now or os.time())
            local last = tonumber(os.date("%d", os.time{ year = t.year, month = t.month + 1, day = 0, hour = 12 }))
            local left = last - t.day
            if left > 0 then status = status .. " · " .. T(_.ngettext("%1 day left", "%1 days left", left), left) end
        end
        local unit = " / " .. formatCount(goal) .. " " .. spec.unit(goal)
        local function value(vs) return runs({ { t = formatCount(done), b = true, s = vs }, { t = unit, col = INK.g4 } }, { s = 13, w = iw, data = true }) end
        local function goalBar()
            return bar(iw, px(6), math.floor(100 * math.min(1, done / goal) + 0.5),
                { track = BoardColour.track(ctx, INK.gd), fill = BoardColour.ink(ctx, INK.black), r = px(3) })
        end
        -- This week's days: filled read, ringed not, faint to come.
        local function weekDots()
            local flags, initials = e.flags or {}, e.initials or {}
            local cw = math.floor(iw / 7)
            local size = math.min(px(12), cw - px(4))
            local cols = {}
            -- Aleph modification, 2026-11-19: the days read in the widget's
            -- own colour (its icon's), black on a screen without colour.
            local fill = BoardColour.ink(ctx, INK.black)
            for i = 1, 7 do
                local f = flags[i]
                local dot = f == nil and BoardUI.dot(size, false, { off = INK.gd }) or BoardUI.dot(size, f == true, { off = INK.g8, col = fill })
                cols[i] = vstack({ w = cw, align = "center" }, {
                    text(initials[i] or "", { s = 10, b = i == e.today, col = f == nil and INK.g8 or INK.g4 }),
                    space(nil, px(2)),
                    dot,
                })
            end
            return hstack({ w = iw }, cols)
        end
        local room = hh - 2 * pad - lh1(13)
        local vs = fillSize(room - lh1(12) - px(20) - (key == "week" and (lh1(10) + px(14)) or 0), 20, 32)
        local variants = {}
        local function add(with_status, with_bar, with_dots, size)
            table.insert(variants, function()
                local items = { head(iw, label, mark), flex(px(4)), value(size) }
                if with_bar then items[#items + 1] = space(nil, px(5)); items[#items + 1] = goalBar() end
                if with_status then items[#items + 1] = space(nil, px(4)); items[#items + 1] = text(status, { s = 12, col = INK.g4, w = iw, data = true }) end
                if with_dots then items[#items + 1] = flex(px(6)); items[#items + 1] = weekDots() end
                return vstack({ w = w, h = hh, pad = pad }, items)
            end)
        end
        if key == "week" then add(true, true, true, vs); add(false, false, true, math.min(vs, 22)) end
        add(true, true, false, vs)
        add(false, true, false, math.min(vs, 22))
        add(false, false, false, math.min(vs, 20))
        return pick(variants)
    end
end
W.goal_day = goalOne("day")
W.goal_pages = goalOne("pages")
W.goal_week = goalOne("week")
W.goal_month = goalOne("month")

-- Aleph modification, 2026-11-18: Reading DNA, after BookOrbit's widget
-- (aleph_dna.lua): a name for how you read, five traits as bars between
-- their name and their word, and how many books it is based on.
local DNA_ROWS = {
    length = function() return _.pgettext("Reading DNA", "Length") end,
    variety = function() return _.pgettext("Reading DNA", "Variety") end,
    rhythm = function() return _.pgettext("Reading DNA", "Rhythm") end,
    time = function() return _.pgettext("Reading DNA", "Time") end,
    speed = function() return _.pgettext("Reading DNA", "Speed") end,
}
W.dna = function(ctx, w, hh)
    local d = ctx.d
    local dna = d.dna
    local pad = px(12)
    local iw = w - 2 * pad
    local DNA = require("aleph_dna")
    local function mark() return icon("dna", px(17), BoardColour.icon(ctx, 2.25)) end
    -- As in BookOrbit, five finished books at least.
    if not dna or (dna.books or 0) < 5 then
        local n = dna and dna.books or 0
        return vstack({ w = w, h = hh, pad = pad }, {
            head(iw, _("Reading DNA"), mark()),
            space(nil, px(6)),
            hint(T(_("Finish at least 5 books to see your reading DNA (%1 so far)."), n), iw, hh - 2 * pad - lh1(13) - px(6)),
        })
    end
    local name = DNA.word(dna.archetype)
    local footer = T(_.ngettext("Based on %1 book", "Based on %1 books", dna.books), dna.books)
    -- The widest name and word, so the bars line up.
    local function widest(list, s)
        local m = 0
        for _i, str in ipairs(list) do m = math.max(m, text(str, { s = s }):getSize().w) end
        return m
    end
    local function rows(s, gap, bar_h)
        local names, words = {}, {}
        for i, r in ipairs(dna.rows) do names[i] = DNA_ROWS[r.key](); words[i] = r.label and DNA.word(r.label) or "–" end
        local lw = math.min(widest(names, s), math.floor(iw * 0.3))
        local rw = math.min(widest(words, s), math.floor(iw * 0.34))
        local bw = iw - lw - rw - 2 * px(8)
        if bw < px(30) then error("narrow") end
        local out = {}
        for i, r in ipairs(dna.rows) do
            if i > 1 then out[#out + 1] = flex(px(gap)) end
            out[#out + 1] = hstack({ w = iw, gap = px(8) }, {
                text(names[i], { s = s, col = INK.g4, w = lw, align = "right", data = true }),
                bar(bw, px(bar_h), r.label and r.score or 0, { track = BoardColour.track(ctx, INK.gd), fill = BoardColour.ink(ctx, INK.black), r = math.floor(px(bar_h) / 2) }),
                text(words[i], { s = s, w = rw, data = true }),
            })
        end
        return out
    end
    local variants = {}
    for _i, v in ipairs({ { 16, 12, 6, 6, true }, { 15, 11, 5, 4, true }, { 14, 11, 5, 3, false }, { 13, 10, 4, 2, false }, { 12, 10, 4, 0, false } }) do
        table.insert(variants, function()
            local items = { head(iw, _("Reading DNA"), mark()), flex(px(4)),
                text("“" .. name .. "”", { s = v[1], b = true, w = iw, align = "center", data = true }), flex(px(v[4] + 2)) }
            for _j, row in ipairs(rows(v[2], v[4], v[3])) do items[#items + 1] = row end
            if v[5] then
                items[#items + 1] = flex(px(6))
                items[#items + 1] = text(footer, { s = 11, col = INK.g4, w = iw, align = "center" })
            end
            return vstack({ w = w, h = hh, pad = pad }, items)
        end)
    end
    -- A small tile: the name alone.
    table.insert(variants, function()
        return vstack({ w = w, h = hh, pad = pad }, {
            head(iw, _("Reading DNA"), mark()),
            flex(0),
            text(name, { s = 14, b = true, w = iw, lines = 2, data = true }),
            flex(0),
        })
    end)
    return pick(variants)
end

-- Aleph modification, 2026-11-18: Monthly challenge, Reading rhythm, Year
-- projection and Diversity score, after BookOrbit's (aleph_more_stats.lua).
local function emptyTile(ctx, w, hh, title, glyph, str)
    local pad = px(12)
    local iw = w - 2 * pad
    return vstack({ w = w, h = hh, pad = pad }, {
        head(iw, title, icon(glyph, px(16), BoardColour.icon(ctx, 2.25))),
        space(nil, px(6)),
        hint(str, iw, hh - 2 * pad - lh1(13) - px(6)),
    })
end

local function progressBar(ctx, bw, pct, h)
    h = h or px(6)
    return bar(bw, h, pct, { track = BoardColour.track(ctx, INK.gd), fill = BoardColour.ink(ctx, INK.black), r = math.floor(h / 2) })
end

W.challenge = function(ctx, w, hh)
    local c = ctx.d.challenge
    local title = _("Monthly challenge")
    if not c then return emptyTile(ctx, w, hh, title, "swords", _("Your challenge appears as you read on this device.")) end
    local pad = px(12)
    local iw = w - 2 * pad
    local mark = icon(c.done and "circle-check" or "swords", px(16), BoardColour.icon(ctx, 2.25))
    local count = c.done and _("Complete!") or (formatCount(c.progress) .. " / " .. formatCount(c.target))
    local variants = {}
    for _i, v in ipairs({ { 17, 3, true }, { 16, 2, true }, { 15, 2, false }, { 14, 1, false } }) do
        table.insert(variants, function()
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, title, mark),
                flex(px(4)),
                text(c.title, { s = v[1], b = true, w = iw, data = true }),
                v[3] and space(nil, px(2)) or false,
                v[3] and hint(c.desc, iw, lh1(12) * v[2] + px(2), { sizes = { 12, 11 } }) or false,
                flex(px(6)),
                progressBar(ctx, iw, math.floor(100 * c.progress / c.target + 0.5)),
                space(nil, px(4)),
                text(count, { s = 12, b = c.done, col = c.done and INK.black or INK.g4, w = iw }),
            })
        end)
    end
    table.insert(variants, function()
        return vstack({ w = w, h = hh, pad = pad }, {
            head(iw, title, mark), flex(0),
            BoardUI.spread(iw, text(c.title, { s = 13, b = true, w = iw - px(60), data = true }), text(count, { s = 12, col = INK.g4 })),
            space(nil, px(4)),
            progressBar(ctx, iw, math.floor(100 * c.progress / c.target + 0.5), px(4)),
        })
    end)
    return pick(variants)
end

W.rhythm = function(ctx, w, hh)
    local r = ctx.d.rhythm
    local title = _("Reading rhythm")
    if not r or r.active == 0 then
        return emptyTile(ctx, w, hh, title, "activity", _("Start reading to see your rhythm take shape."))
    end
    local pad = px(12)
    local iw = w - 2 * pad
    local days_str = T(_.ngettext("%1 active day", "%1 active days", r.active), r.active)
    local line = T(_("%1 · %2% consistency"), days_str, r.percent)
    local avg = T(_("avg %1/day"), BoardData.formatShortDuration(r.avg))
    local peak = 1
    for _i, m in ipairs(r.days) do peak = math.max(peak, m) end
    -- Fourteen bars, one a day, the tallest the busiest; a day without
    -- reading a short line.
    local function bars(bh, with_initials)
        local gap = px(3)
        local bw = math.floor((iw - 13 * gap) / 14)
        if bw < px(4) then error("narrow") end
        local cols = {}
        for i, m in ipairs(r.days) do
            local h = m > 0 and math.max(px(3), math.floor(bh * m / peak + 0.5)) or math.max(1, px(1.5))
            local col = m > 0 and BoardColour.ink(ctx, INK.black) or INK.gc
            local items = { flex(0), rect(bw, h, col, m > 0 and math.min(px(2), math.floor(bw / 2)) or 0) }
            if with_initials then
                items[#items + 1] = space(nil, px(2))
                items[#items + 1] = text(r.initials and r.initials[i] or "", { s = 9, col = i == #r.days and INK.black or INK.g4, b = i == #r.days, w = bw, align = "center" })
            end
            cols[i] = vstack({ w = bw, h = bh + (with_initials and (px(2) + lh1(9)) or 0) }, items)
        end
        return hstack({ w = iw, gap = gap, valign = "bottom" }, cols)
    end
    local variants = {}
    for _i, v in ipairs({ { true, true }, { true, false }, { false, false } }) do
        table.insert(variants, function()
            local fixed = lh1(13) + px(6) + lh1(12) + (v[2] and (lh1(12) + px(2)) or 0) + (v[1] and (px(2) + lh1(9)) or 0) + px(8)
            local bh = hh - 2 * pad - fixed
            if bh < px(24) then error("short") end
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, title, icon("activity", px(16), BoardColour.icon(ctx, 2.25))),
                flex(px(6)),
                bars(math.min(bh, px(90)), v[1]),
                flex(px(8)),
                text(line, { s = 12, w = iw, data = true }),
                v[2] and space(nil, px(2)) or false,
                v[2] and text(avg, { s = 12, col = INK.g4, w = iw, data = true }) or false,
            })
        end)
    end
    table.insert(variants, function()
        return vstack({ w = w, h = hh, pad = pad }, {
            head(iw, title, icon("activity", px(16), BoardColour.icon(ctx, 2.25))), flex(0),
            runs({ { t = tostring(r.percent) .. "%", b = true, s = 22 }, { t = " " .. _("consistency"), col = INK.g4 } }, { s = 12, w = iw }),
            text(days_str, { s = 12, col = INK.g4, w = iw }),
        })
    end)
    return pick(variants)
end

-- Aleph modification, 2026-11-20: all the hours read on this device: the
-- total, since when, this year's and the books read in.
local function hoursOf(seconds)
    local h = (seconds or 0) / 3600
    if h > 0 and h < 10 then return (string.format("%.1f", h):gsub("%.0$", "")) end
    return formatCount(math.floor(h + 0.5))
end
W.hours_total = function(ctx, w, hh)
    local t = ctx.d.hours_total
    local title = _("Hours read")
    local mark = icon("hourglass", px(16), BoardColour.icon(ctx, 2.25))
    if not t or (t.seconds or 0) < 60 then
        return emptyTile(ctx, w, hh, title, "hourglass", _("Your hours appear as you read on this device."))
    end
    local pad = px(12)
    local iw = w - 2 * pad
    local unit = " " .. _("hours")
    local since = t.first and T(_("since %1"), require("aleph_dates").monthYear(t.first)) or nil
    local year = T(_("%1 h this year"), hoursOf(t.year_seconds))
    local books = T(_.ngettext("%1 book", "%1 books", t.books), formatCount(t.books))
    -- Aleph modification, 2026-11-20: every line whole or not at all (a
    -- line too long for the tile, "124 h this year · 1…", made that layout
    -- not fit), and on a wide, short tile since when, this year and the books
    -- share one line, instead of being left out.
    local function line(str, s)
        local node = text(str, { s = s or 12, col = INK.g4, data = true })
        if node:getSize().w > iw then
            if node.free then node:free() end
            error("line too long")
        end
        return node
    end
    local function big(vs) return runs({ { t = hoursOf(t.seconds), b = true, s = vs }, { t = unit, col = INK.g4 } }, { s = 13, w = iw, data = true }) end
    local function tile(vs, lines)
        local items = { head(iw, title, mark), flex(px(4)), big(vs) }
        for i, l in ipairs(lines) do
            if i == #lines and #lines > 1 then items[#items + 1] = flex(px(6)) end
            items[#items + 1] = l
        end
        return vstack({ w = w, h = hh, pad = pad }, items)
    end
    local variants = {}
    for _i, vs in ipairs({ 34, 30, 26, 22 }) do
        -- since Aug 2026 / 124 h this year · 37 books
        table.insert(variants, function()
            return tile(vs, { since and line(since) or false, line(year .. " · " .. books) })
        end)
        -- since Aug 2026 / 124 h this year / 37 books
        table.insert(variants, function()
            return tile(vs, { since and line(since) or false, line(year), line(books) })
        end)
        -- since Aug 2026 / 124 h this year (a narrow tile: the books do not fit)
        table.insert(variants, function()
            return tile(vs, { since and line(since) or false, line(year) })
        end)
    end
    for _i, vs in ipairs({ 30, 26, 22, 18 }) do
        -- One line under the number: all three, or this year and the books.
        table.insert(variants, function()
            return tile(vs, { line((since and (since .. " · ") or "") .. year .. " · " .. books) })
        end)
        table.insert(variants, function() return tile(vs, { line(year .. " · " .. books) }) end)
    end
    for _i, vs in ipairs({ 22, 18 }) do
        table.insert(variants, function() return tile(vs, { line(year, 11) }) end)
    end
    -- Smallest: the number alone.
    table.insert(variants, function() return tile(18, {}) end)
    return pick(variants)
end

-- Aleph modification, 2026-11-20: Time read and Books and pages, after the
-- Reading Log plugin's charts of those names: this year month by month.
-- Drawn in SVG (BoardArt) with the board's own labels around it.
local function niceTop(max, lines)
    lines = lines or 4
    if max <= 0 then return lines, lines end
    local raw = max / lines
    local mag = 10 ^ math.floor(math.log10(raw))
    local step
    for _i, f in ipairs({ 1, 2, 2.5, 5, 10 }) do
        if f * mag >= raw then step = f * mag; break end
    end
    step = math.max(step, 1)
    return step * lines, step
end
local function axisCount(v)
    if v >= 10000 then return formatCount(math.floor(v / 1000 + 0.5)) .. "k" end
    return formatCount(math.floor(v + 0.5))
end
-- The months' labels under a chart: short names where they fit, else
-- initials; the current month bold.
local function monthAxis(slot, upto, current, offset, total_w)
    local names, fits = {}, true
    for m = 1, 12 do
        local n = BoardData.monthName(m)
        n = n:sub(1, 1):upper() .. n:sub(2)
        names[m] = n
        local probe = text(n, { s = 11 })
        if probe:getSize().w > slot - px(2) then fits = false end
        if probe.free then probe:free() end
    end
    local cells = { offset > 0 and space(offset, 1) or false }
    for m = 1, 12 do
        local label = fits and names[m] or (names[m]:match("^[%z\1-\127\194-\244][\128-\191]*") or names[m]):upper()
        local cw = math.floor(m * slot + 0.5) - math.floor((m - 1) * slot + 0.5)
        cells[#cells + 1] = text(label, { s = 11, b = m == current, col = m <= upto and INK.g4 or INK.g8, w = cw, align = "center" })
    end
    return hstack({ w = total_w }, cells)
end
local function fam(ctx)
    local on = BoardColour.on(ctx)
    local f = on and BoardColour.fam(ctx) or nil
    return {
        ink = on and BoardColour.hex(f.ink) or "#000000",
        mid = on and BoardColour.hex(BoardColour.mix(f.tint, f.ink, 0.5)) or "#9a9a9a",
        grid = on and BoardColour.hex(BoardColour.mix(f.tint, f.ink, 0.25)) or "#d6d6d6",
    }
end
-- Gridlines and y labels: { top, step, lines } on a chart of plot_h, the
-- left labels `fmt`, the right ones (if any) `fmt2` on `top2`.
local function gridLayers(layers, body, o)
    local N = require("aleph_board_art").n
    for k = 0, o.lines do
        local y = o.y0 + o.plot_h * (1 - k / o.lines)
        body[#body + 1] = '<rect x="0" y="' .. N(y - o.line / 2) .. '" width="' .. N(o.cw) .. '" height="' .. N(o.line) .. '" fill="' .. o.grid .. '"/>'
        local l = text(o.fmt(o.top * k / o.lines), { s = 11, col = INK.g4 })
        local lw, lh = l:getSize().w, l:getSize().h
        layers[#layers + 1] = { widget = l, x = o.lw - px(6) - lw, y = math.floor(y - lh / 2) }
        if o.fmt2 then
            local r = text(o.fmt2(o.top2 * k / o.lines), { s = 11, col = INK.g4 })
            layers[#layers + 1] = { widget = r, x = o.lw + o.cw + px(6), y = math.floor(y - r:getSize().h / 2) }
        end
    end
end

W.time_read = function(ctx, w, hh)
    local ym = ctx.d.year_months
    local title = _("Time read")
    local total = 0
    for m = 1, 12 do total = total + ((ym and ym.seconds[m]) or 0) end
    if not ym or total < 60 then
        return emptyTile(ctx, w, hh, title, "clock", _("Your hours appear as you read on this device."))
    end
    local pad = px(12)
    local iw = w - 2 * pad
    local hours = {}
    local max = 0
    for m = 1, 12 do hours[m] = ym.seconds[m] / 3600; max = math.max(max, hours[m]) end
    local right = runs({ { t = tostring(ym.year) .. "  ", col = INK.g4 }, { t = T(_("%1 h"), hoursOf(total)), b = true } }, { s = 13 })
    local c = fam(ctx)
    local BoardArt = require("aleph_board_art")
    local N = BoardArt.n
    local function chart(ch)
        local top, step = niceTop(max, 4)
        local lines = math.floor(top / step + 0.5)
        local probe = text(T(_("%1 h"), axisCount(top)), { s = 11 })
        local lw = probe:getSize().w + px(8)
        if probe.free then probe:free() end
        local cw = iw - lw
        local slot = cw / 12
        local y0 = lh1(11) + px(2)
        local plot_h = ch - y0 - px(2)
        if plot_h < px(24) then error("chart too small") end
        local body, layers = {}, {}
        gridLayers(layers, body, { y0 = y0, plot_h = plot_h, lines = lines, top = top, cw = cw, lw = lw, line = math.max(1, px(1)),
            grid = c.grid, fmt = function(v) return T(_("%1 h"), axisCount(v)) end })
        local bw = math.max(2, slot * 0.56)
        for m = 1, ym.month do
            local v = hours[m]
            if v > 0 then
                local bh = math.max(px(2), plot_h * v / top)
                local x = (m - 1) * slot + (slot - bw) / 2
                local y = y0 + plot_h - bh
                body[#body + 1] = '<rect x="' .. N(x) .. '" y="' .. N(y) .. '" width="' .. N(bw) .. '" height="' .. N(bh)
                    .. '" rx="' .. N(math.min(bw / 2, px(3))) .. '" fill="' .. (m == ym.month and c.ink or c.mid) .. '"/>'
                -- The square bottom corners: the bar stands on its line.
                body[#body + 1] = '<rect x="' .. N(x) .. '" y="' .. N(y + bh / 2) .. '" width="' .. N(bw) .. '" height="' .. N(bh / 2)
                    .. '" fill="' .. (m == ym.month and c.ink or c.mid) .. '"/>'
                if m == ym.month then
                    local vl = text(T(_("%1 h"), hoursOf(ym.seconds[m])), { s = 11, b = true, col = BoardColour.ink(ctx, INK.black) })
                    local vw = vl:getSize().w
                    local cx = lw + (m - 1) * slot + slot / 2
                    layers[#layers + 1] = { widget = vl, x = math.floor(math.max(lw, math.min(iw - vw, cx - vw / 2))), y = math.floor(y - vl:getSize().h - px(1)) }
                end
            end
        end
        table.insert(layers, 1, { widget = BoardArt.svg(cw, ch, table.concat(body)), x = lw, y = 0 })
        return BoardUI.overlay(iw, ch, layers), lw, slot
    end
    local variants = {}
    for _i, gap in ipairs({ px(10), px(6), px(3) }) do
        table.insert(variants, function()
            local ch = hh - 2 * pad - lh1(13) - gap - px(4) - lh1(11)
            local graph, lw, slot = chart(ch)
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, title, right),
                space(nil, gap),
                graph,
                space(nil, px(4)),
                monthAxis(slot, ym.month, ym.month, lw, iw),
            })
        end)
    end
    table.insert(variants, function()
        return vstack({ w = w, h = hh, pad = pad }, { head(iw, title, right), flex(0) })
    end)
    return pick(variants)
end

-- Aleph modification, 2026-11-28 (1.3.99): Month ring, after BookOrbit's
-- widget: each day of this month a bar round a ring (its length the minutes
-- read, a colour for each week), a dot for each day to come, a mark on today,
-- the share of the days so far that had reading in the middle, and at the
-- side the month's time, days read and best day.
local MONTH_WEEK_HUES = { "gold", "teal", "violet", "orange", "green" }
local function monthRingArt(ctx, dia, days, today, mins, max_min)
    local BoardArt = require("aleph_board_art")
    local N = BoardArt.n
    local on = BoardColour.on(ctx)
    local c = fam(ctx)
    local cx = dia / 2
    local r0 = dia * 0.31
    local room = cx - r0 - dia * 0.05
    local body = { '<circle cx="' .. N(cx) .. '" cy="' .. N(cx) .. '" r="' .. N(r0) .. '" fill="none" stroke="' .. c.grid
        .. '" stroke-width="' .. N(math.max(2, dia * 0.02)) .. '"/>' }
    local bw = math.max(2, 2 * math.pi * r0 / days * 0.58)
    local function pt(r, a, off)
        -- A point at radius r, angle a (0 = top, clockwise), sideways by off.
        local x = cx + r * math.sin(a) + off * math.cos(a)
        local y = cx - r * math.cos(a) + off * math.sin(a)
        return N(x) .. "," .. N(y)
    end
    for day = 1, days do
        local a = (day - 1) / days * 2 * math.pi
        if day > today then
            body[#body + 1] = '<circle cx="' .. N(cx + (r0 + dia * 0.045) * math.sin(a)) .. '" cy="' .. N(cx - (r0 + dia * 0.045) * math.cos(a))
                .. '" r="' .. N(math.max(1.5, dia * 0.012)) .. '" fill="' .. c.grid .. '"/>'
        else
            local m = mins[day] or 0
            local len = m > 0 and math.max(dia * 0.02, room * m / math.max(1, max_min)) or math.max(1.5, dia * 0.012)
            local fill = c.mid
            if m > 0 then
                if on then
                    local hue = BoardColour.FAM[MONTH_WEEK_HUES[(math.floor((day - 1) / 7) % #MONTH_WEEK_HUES) + 1]]
                    fill = BoardColour.hex(hue.ink)
                else
                    fill = "#000000"
                end
            end
            local r1 = r0 + dia * 0.03
            body[#body + 1] = '<polygon points="' .. pt(r1, a, -bw / 2) .. " " .. pt(r1, a, bw / 2) .. " "
                .. pt(r1 + len, a, bw / 2) .. " " .. pt(r1 + len, a, -bw / 2) .. '" fill="' .. fill .. '"/>'
        end
    end
    -- Today: a ring on the circle at today's place.
    local at = (today - 1) / days * 2 * math.pi
    local tx, ty = cx + r0 * math.sin(at), cx - r0 * math.cos(at)
    local rr = math.max(4, dia * 0.045)
    body[#body + 1] = '<circle cx="' .. N(tx) .. '" cy="' .. N(ty) .. '" r="' .. N(rr) .. '" fill="#ffffff" stroke="' .. c.ink
        .. '" stroke-width="' .. N(math.max(1.5, dia * 0.014)) .. '"/>'
    body[#body + 1] = '<circle cx="' .. N(tx) .. '" cy="' .. N(ty) .. '" r="' .. N(rr * 0.5) .. '" fill="' .. c.ink .. '"/>'
    return BoardArt.svg(dia, dia, table.concat(body))
end

local function monthRing(d)
    local now = d.now or os.time()
    local t = os.date("*t", now)
    local days = tonumber(os.date("%d", os.time({ year = t.year, month = t.month + 1, day = 0, hour = 12 })))
    local mins, total, read, best, best_day = {}, 0, 0, 0, nil
    for day = 1, t.day do
        local key_t = os.time({ year = t.year, month = t.month, day = day, hour = 12 })
        local idx = math.floor((key_t - d.heatmap_start) / 86400 + 0.5) + 1
        local m = d.heatmap[idx] or 0
        mins[day] = m
        total = total + m
        if m > 0 then read = read + 1 end
        if m > best then best, best_day = m, day end
    end
    return { days = days, today = t.day, mins = mins, total = total, read = read, best = best, best_day = best_day,
        percent = math.floor(100 * read / math.max(1, t.day) + 0.5), month_start = os.time({ year = t.year, month = t.month, day = 1, hour = 0 }) }
end

W.month_ring = function(ctx, w, hh)
    local d = ctx.d
    local Dates = require("aleph_dates")
    local R = monthRing(d)
    local title = _("This month")
    if R.total <= 0 then
        return emptyTile(ctx, w, hh, title, "calendar", _("Your days of reading this month appear here as you read on this device."))
    end
    local pages = BoardData.pagesMonth(d.now or os.time(), R.month_start)
    local pad = px(12)
    local iw = w - 2 * pad
    local month = Dates.longMonth(d.now or os.time())
    local label = pages > 0 and T(_.ngettext("%1 · %2 page", "%1 · %2 pages", pages), month, formatCount(pages)) or month
    local max_min = 1
    for day = 1, R.today do max_min = math.max(max_min, R.mins[day] or 0) end
    local variants = {}
    for _i, with_side in ipairs({ true, false }) do
        table.insert(variants, function()
            local dia = hh - 2 * pad - lh1(13) - px(8)
            if dia < px(90) then error("ring too small") end
            local side_w = with_side and (iw - dia - px(12)) or 0
            if with_side and side_w < px(80) then error("no room at the side") end
            local art = monthRingArt(ctx, dia, R.days, R.today, R.mins, max_min)
            local pct = text(R.percent .. "%", { s = dia >= px(130) and 22 or 18, b = true })
            local pw, ph = pct:getSize().w, pct:getSize().h
            local disc = BoardUI.overlay(dia, dia, {
                { widget = art },
                { widget = pct, x = math.floor((dia - pw) / 2), y = math.floor((dia - ph) / 2) },
            })
            local items
            if with_side then
                local best = R.best_day and T(_("best %1"), Dates.shortMonth(d.now or os.time()) .. " " .. R.best_day) or nil
                local side = vstack({ w = side_w }, {
                    flex(0),
                    text(BoardData.formatShortDuration(R.total), { s = 24, b = true, data = true }),
                    text(T(_.ngettext("%1 day read", "%1 days read", R.read), R.read), { s = 13, col = INK.g4, w = side_w, data = true }),
                    best and text(best, { s = 13, col = INK.g4, w = side_w, data = true }) or false,
                    flex(0),
                })
                items = hstack({ w = iw, h = dia, gap = px(12), valign = "center" }, { disc, side })
            else
                items = hstack({ w = iw, h = dia }, { flex(0), disc, flex(0) })
            end
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, label, icon("calendar", px(16), BoardColour.icon(ctx, 2.25))),
                space(nil, px(8)),
                items,
            })
        end)
    end
    -- Too short for a ring: the month and what was read.
    table.insert(variants, function()
        return vstack({ w = w, h = hh, pad = pad }, {
            head(iw, label, icon("calendar", px(16), BoardColour.icon(ctx, 2.25))),
            space(nil, px(6)),
            text(T(_.ngettext("%1 day read", "%1 days read", R.read), R.read) .. " · " .. BoardData.formatShortDuration(R.total), { s = 13, col = INK.g4, w = iw, data = true }),
        })
    end)
    return pick(variants)
end

W.books_pages = function(ctx, w, hh)
    local ym = ctx.d.year_months
    local title = _("Books and pages")
    local mark = icon("activity", px(16), BoardColour.icon(ctx, 2.25))
    local books_n, pages_n = 0, 0
    for m = 1, 12 do books_n = books_n + ((ym and ym.books[m]) or 0); pages_n = pages_n + ((ym and ym.pages[m]) or 0) end
    if not ym or (books_n == 0 and pages_n == 0) then
        return emptyTile(ctx, w, hh, title, "activity", _("Your books and pages appear as you read on this device."))
    end
    local pad = px(12)
    local iw = w - 2 * pad
    local c = fam(ctx)
    local BoardArt = require("aleph_board_art")
    local N = BoardArt.n
    local ink = BoardColour.ink(ctx, INK.black)
    local midc = BoardColour.on(ctx) and BoardColour.mid(ctx, INK.g8) or INK.g8
    local function legend(s)
        local dot = px(9)
        return hstack({ gap = px(5) }, {
            BoardUI.dot(dot, true, { col = ink }),
            text(T(_.ngettext("%1 book", "%1 books", books_n), formatCount(books_n)), { s = s, b = true }),
            space(px(8), 1),
            BoardUI.dot(dot, true, { col = midc }),
            text(T(_.ngettext("%1 page", "%1 pages", pages_n), formatCount(pages_n)), { s = s, b = true }),
        })
    end
    local max_b, max_p = 0, 0
    for m = 1, ym.month do max_b = math.max(max_b, ym.books[m]); max_p = math.max(max_p, ym.pages[m]) end
    local function chart(ch)
        local top_b = niceTop(math.max(max_b, 1), 4)
        top_b = math.max(4, math.ceil(top_b / 4) * 4)
        local top_p = niceTop(math.max(max_p, 1), 4)
        local lines = 4
        local pl = text(axisCount(top_b), { s = 11 })
        local pr = text(axisCount(top_p), { s = 11 })
        local lw, rw = pl:getSize().w + px(8), pr:getSize().w + px(8)
        if pl.free then pl:free() end
        if pr.free then pr:free() end
        local cw = iw - lw - rw
        local slot = cw / 12
        local y0 = px(6)
        local plot_h = ch - y0 - px(6)
        if plot_h < px(30) then error("chart too small") end
        local body, layers = {}, {}
        gridLayers(layers, body, { y0 = y0, plot_h = plot_h, lines = lines, top = top_b, cw = cw, lw = lw, line = math.max(1, px(1)),
            grid = c.grid, fmt = axisCount, fmt2 = axisCount, top2 = top_p })
        -- A smooth line through the months read so far (Catmull-Rom as
        -- cubic curves, kept inside the chart).
        local function curve(values, top, colour, width, r)
            local pts = {}
            for m = 1, ym.month do
                pts[m] = { (m - 1) * slot + slot / 2, y0 + plot_h * (1 - math.min(1, values[m] / top)) }
            end
            local lo, hi = y0, y0 + plot_h
            local function clampY(v) return math.max(lo, math.min(hi, v)) end
            local d = { "M" .. N(pts[1][1]) .. " " .. N(pts[1][2]) }
            for i = 1, #pts - 1 do
                local p0, p1, p2, p3 = pts[math.max(1, i - 1)], pts[i], pts[i + 1], pts[math.min(#pts, i + 2)]
                local c1x, c1y = p1[1] + (p2[1] - p0[1]) / 6, clampY(p1[2] + (p2[2] - p0[2]) / 6)
                local c2x, c2y = p2[1] - (p3[1] - p1[1]) / 6, clampY(p2[2] - (p3[2] - p1[2]) / 6)
                d[#d + 1] = "C" .. N(c1x) .. " " .. N(c1y) .. " " .. N(c2x) .. " " .. N(c2y) .. " " .. N(p2[1]) .. " " .. N(p2[2])
            end
            if #pts > 1 then
                body[#body + 1] = '<path d="' .. table.concat(d, " ") .. '" fill="none" stroke="' .. colour .. '" stroke-width="' .. N(width)
                    .. '" stroke-linecap="round" stroke-linejoin="round"/>'
            end
            for _i, p in ipairs(pts) do
                body[#body + 1] = '<circle cx="' .. N(p[1]) .. '" cy="' .. N(p[2]) .. '" r="' .. N(r) .. '" fill="' .. colour .. '"/>'
            end
        end
        curve(ym.pages, top_p, c.mid, math.max(2, px(2.5)), math.max(2, px(3.5)))
        curve(ym.books, top_b, c.ink, math.max(2, px(2.5)), math.max(2, px(3.5)))
        table.insert(layers, 1, { widget = BoardArt.svg(cw, ch, table.concat(body)), x = lw, y = 0 })
        return BoardUI.overlay(iw, ch, layers), lw, slot, cw
    end
    local function axisRow(lw, slot, cw)
        return hstack({ w = iw }, { monthAxis(slot, ym.month, ym.month, lw, lw + cw), flex(0) })
    end
    local variants = {}
    -- The legend beside the title, then under it.
    for _i, s in ipairs({ 13, 12 }) do
        table.insert(variants, function()
            local lg = legend(s)
            if lg:getSize().w > iw * 0.62 then error("legend too wide") end
            local ch = hh - 2 * pad - lh1(13) - px(8) - px(4) - lh1(11)
            local graph, lw, slot, cw = chart(ch)
            return vstack({ w = w, h = hh, pad = pad }, { head(iw, title, lg), space(nil, px(8)), graph, space(nil, px(4)), axisRow(lw, slot, cw) })
        end)
    end
    table.insert(variants, function()
        local lg = legend(12)
        local ch = hh - 2 * pad - lh1(13) - px(4) - lg:getSize().h - px(6) - px(4) - lh1(11)
        local graph, lw, slot, cw = chart(ch)
        return vstack({ w = w, h = hh, pad = pad }, { head(iw, title, mark), space(nil, px(4)), lg, space(nil, px(6)), graph, space(nil, px(4)), axisRow(lw, slot, cw) })
    end)
    table.insert(variants, function()
        return vstack({ w = w, h = hh, pad = pad }, { head(iw, title, mark), flex(px(4)), legend(12), flex(0) })
    end)
    return pick(variants)
end

W.projection = function(ctx, w, hh)
    local p = ctx.d.projection
    local title = _("Year projection")
    if not p then return emptyTile(ctx, w, hh, title, "telescope", _("Your projection appears as you read on this device.")) end
    local pad = px(12)
    local iw = w - 2 * pad
    local trend = p.trend == "up" and _("Trending up") or p.trend == "down" and _("Trending down") or _("Steady pace")
    local glyph = p.trend == "up" and "trending-up" or p.trend == "down" and "trending-down" or "move-right"
    local mark = icon(glyph, px(16), BoardColour.icon(ctx, 2.25))
    local books_unit = " " .. _.ngettext("book", "books", p.books)
    local foot = T(_("%1 read · %2 days left"), formatCount(p.ytd), p.days_left)
    local function stat(value, label, cw)
        return vstack({ w = cw }, {
            text(value, { s = 16, b = true, w = cw, data = true }),
            text(label, { s = 11, col = INK.g4, w = cw }),
        })
    end
    local g = px(12)
    local half = math.floor((iw - g) / 2)
    local variants = {}
    for _i, vs in ipairs({ 30, 26, 22 }) do
        table.insert(variants, function()
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, title, mark),
                flex(px(4)),
                runs({ { t = "~" .. formatCount(p.books), b = true, s = vs }, { t = books_unit, col = INK.g4 } }, { s = 13, w = iw, data = true }),
                text(trend, { s = 12, col = INK.g4, w = iw }),
                flex(px(8)),
                hstack({ gap = g, valign = "top" }, { stat(formatCount(p.pages), _("pages"), half), stat(formatCount(math.floor(p.hours + 0.5)), _("hours"), iw - half - g) }),
                flex(px(6)),
                text(foot, { s = 11, col = INK.g4, w = iw, data = true }),
            })
        end)
    end
    for _i, vs in ipairs({ 24, 20 }) do
        table.insert(variants, function()
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, title, mark), flex(0),
                runs({ { t = "~" .. formatCount(p.books), b = true, s = vs }, { t = books_unit, col = INK.g4 } }, { s = 13, w = iw, data = true }),
                text(trend .. " · " .. foot, { s = 11, col = INK.g4, w = iw, data = true }),
            })
        end)
    end
    return pick(variants)
end

local DIVERSITY_ROWS = {
    { "genre", function() return _.pgettext("Diversity", "Genre") end },
    { "author", function() return _.pgettext("Diversity", "Author") end },
    { "era", function() return _.pgettext("Diversity", "Era") end },
    { "language", function() return _.pgettext("Diversity", "Language") end },
}
W.diversity = function(ctx, w, hh)
    local dv = ctx.d.diversity
    local title = _("Diversity score")
    if not dv or dv.books < 3 then
        return emptyTile(ctx, w, hh, title, "compass", T(_("Finish at least 3 books to see your diversity score (%1 so far)."), dv and dv.books or 0))
    end
    local pad = px(12)
    local iw = w - 2 * pad
    local mark = icon("compass", px(16), BoardColour.icon(ctx, 2.25))
    local foot = T(_.ngettext("%1 book analyzed", "%1 books analyzed", dv.books), dv.books)
    local function rows(s, gap)
        local lw = 0
        for _i, r in ipairs(DIVERSITY_ROWS) do lw = math.max(lw, text(r[2](), { s = s }):getSize().w) end
        lw = math.min(lw, math.floor(iw * 0.32))
        local nw = text("100", { s = s, b = true }):getSize().w
        local bw = iw - lw - nw - 2 * px(8)
        local out = {}
        for i, r in ipairs(DIVERSITY_ROWS) do
            local v = dv[r[1]]
            if i > 1 then out[#out + 1] = flex(px(gap)) end
            out[#out + 1] = hstack({ w = iw, gap = px(8) }, {
                text(r[2](), { s = s, col = INK.g4, w = lw, align = "right", data = true }),
                progressBar(ctx, bw, v or 0, px(5)),
                text(v and tostring(v) or "–", { s = s, b = true, w = nw, align = "right" }),
            })
        end
        return out
    end
    local variants = {}
    for _i, v in ipairs({ { 30, 12, 6, true }, { 26, 11, 4, true }, { 24, 11, 3, false }, { 22, 10, 2, false } }) do
        table.insert(variants, function()
            local items = { head(iw, title, mark), flex(px(4)),
                hstack({ w = iw, gap = px(10) }, { text(tostring(dv.score), { s = v[1], b = true }), text(dv.label, { s = 13, b = true, w = iw - px(70), data = true }), flex(0) }),
                flex(px(v[3] + 2)) }
            for _j, row in ipairs(rows(v[2], v[3])) do items[#items + 1] = row end
            if v[4] then items[#items + 1] = flex(px(6)); items[#items + 1] = text(foot, { s = 11, col = INK.g4, w = iw, align = "center" }) end
            return vstack({ w = w, h = hh, pad = pad }, items)
        end)
    end
    table.insert(variants, function()
        return vstack({ w = w, h = hh, pad = pad }, {
            head(iw, title, mark), flex(0),
            text(tostring(dv.score), { s = 26, b = true, w = iw }),
            text(dv.label, { s = 12, col = INK.g4, w = iw, data = true }),
        })
    end)
    return pick(variants)
end

-- Aleph modification, 2026-11-18: Book bingo (aleph_bingo.lua): the card
-- in small, the books read and the bingos; a tap opens it full screen.
W.bingo = function(ctx, w, hh)
    local Bingo = require("aleph_bingo")
    local card = Bingo.card()
    local pad = px(12)
    local iw = w - 2 * pad
    local mark = icon("grid-3x3", px(16), BoardColour.icon(ctx, 2.25))
    if not card then
        return vstack({ w = w, h = hh, pad = pad }, {
            head(iw, _("Book bingo"), mark),
            space(nil, px(6)),
            hint(_("Tap to make a card of 12 or 24 reading challenges."), iw, hh - 2 * pad - lh1(13) - px(6)),
        })
    end
    local p = Bingo.progress(card)
    local right = T(_("%1/%2 read"), p.read, p.total) .. (p.bingos > 0 and (" · " .. T(_.ngettext("%1 bingo", "%1 bingos", p.bingos), p.bingos)) or "")
    local cols, rows = Bingo.shape(card.size)
    local variants = {}
    -- The squares with their words when there is room, else marks only.
    for _i, s in ipairs({ 10, 9, 0 }) do
        table.insert(variants, function()
            local room = hh - 2 * pad - lh1(13) - px(6)
            local gap = px(4)
            local cw = math.floor((iw - (cols - 1) * gap) / cols)
            local ch = math.min(cw, math.floor((room - (rows - 1) * gap) / rows))
            if ch < px(12) then error("short") end
            local grid
            if s > 0 then
                if ch < BoardMetrics.lh(s) * 2 + px(8) then error("tight") end
                grid = require("aleph_bingo_page").grid(card, iw, room, s, false)
            else
                local lines = {}
                for r = 1, rows do
                    if r > 1 then lines[#lines + 1] = space(nil, gap) end
                    local items = {}
                    for c = 1, cols do
                        local index = (r - 1) * cols + c
                        local cell = card.cells[index]
                        local on = cell.free or cell.path
                        local border = math.max(1, px(p.in_line[index] and 2 or 1))
                        items[#items + 1] = BoardUI.box({ w = cw, h = ch, radius = px(3), border = border,
                            border_col = (on or p.in_line[index]) and INK.black or INK.g8, bg = on and BoardColour.ink(ctx, INK.black) or INK.white },
                            on and hstack({ w = cw - 2 * border, h = ch - 2 * border }, { flex(0), icon(cell.free and "star" or "check", math.min(px(14), ch - px(6)), { col = "white", sw = 3 }), flex(0) }) or nil)
                    end
                    lines[#lines + 1] = hstack({ gap = gap }, items)
                end
                grid = vstack({ w = iw, align = "center" }, lines)
            end
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, _("Book bingo"), text(right, { s = 12, col = INK.g4 })),
                flex(px(6)),
                grid,
                flex(0),
            })
        end)
    end
    -- Aleph modification, 2026-11-19: a tile too short for the card (a
    -- 5 x 5 card in a medium tile drew "Could not draw this widget"): how
    -- many are read, a bar, and the bingos or the rule; at the smallest, the
    -- count beside the title.
    local bingos = p.bingos > 0 and T(_.ngettext("%1 bingo", "%1 bingos", p.bingos), p.bingos)
        or (card.size == 12 and _("A row or a column = Bingo!") or _("5 in a row = Bingo!"))
    for _i, vs in ipairs({ 26, 22, 18 }) do
        table.insert(variants, function()
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, _("Book bingo"), mark),
                flex(px(4)),
                runs({ { t = formatCount(p.read), b = true, s = vs }, { t = " / " .. formatCount(p.total) .. " " .. _.pgettext("Bingo", "read"), col = INK.g4 } }, { s = 13, w = iw }),
                space(nil, px(6)),
                bar(iw, px(5), math.floor(100 * p.read / math.max(1, p.total) + 0.5),
                    { track = BoardColour.track(ctx, INK.gd), fill = BoardColour.ink(ctx, INK.black), r = px(2.5) }),
                space(nil, px(6)),
                text(bingos, { s = 12, col = INK.g4, w = iw }),
                flex(0),
            })
        end)
    end
    table.insert(variants, function()
        return vstack({ w = w, h = hh, pad = pad }, {
            head(iw, _("Book bingo"), text(right, { s = 12, col = INK.g4 })),
            flex(0),
        })
    end)
    return pick(variants)
end

W.toggles = function(ctx, w, hh)
    local d = ctx.d
    local pad = px(10)
    local iw, ih = w - 2 * pad, hh - 2 * pad
    local small = w < px(200)
    -- The buttons are the reader's choice (Settings > Widget actions), or
    -- Wi-Fi, Light, Night, Rotate and Sync / Refresh. Lit: Wi-Fi while on,
    -- Night in night mode, Sync while Syncthing runs.
    local Integrations = require("aleph_integrations")
    local Actions = require("aleph_actions")
    local has_light = d.light ~= nil
    local buttons, custom = Actions.buttons(has_light)
    local function lit(id)
        if id == "aleph:wifi" then return d.online and true or false end
        if id == "aleph:night" then return G_reader_settings:isTrue("night_mode") end
        if id == "aleph:refresh" then return Integrations.syncthing() ~= nil and Integrations.syncthingRunning() or false end
        return false
    end
    local all = {}
    for _i, b in ipairs(buttons) do
        all[#all + 1] = { Actions.buttonIcon(b), Actions.buttonLabel(b), lit(b.action), Actions.boardAction(b.action) or { kind = "noop" }, id = b.action }
    end
    -- A row whose labels do not fit even at 10 is drawn as the grid.
    local label_s
    if not small then
        local cw5 = math.floor(iw / math.max(1, #all))
        for _i, size in ipairs({ 12, 11, 10 }) do
            local widest = 0
            for _j, it in ipairs(all) do
                local t = text(it[2], { s = size, b = true })
                widest = math.max(widest, t:getSize().w)
                if t.free then t:free() end
            end
            if widest <= cw5 - px(2) then label_s = size; break end
        end
        small = label_s == nil
    end
    local items = {}
    for _i, it in ipairs(all) do
        -- In the 2x2 grid the default Light takes Rotate's place, the least
        -- used of the five; a chosen set keeps its first four.
        if not (small and not custom and has_light and it.id == "aleph:rotate") then items[#items + 1] = it end
    end
    if small then while #items > 4 do table.remove(items) end end
    local function circleBtn(size, it)
        local on = it[3]
        return BoardUI.hit(BoardUI.circle(size, { bg = on and BoardColour.ink(ctx, INK.black) or INK.white, border = on and 0 or math.max(1, px(1.5)) },
            icon(it[1], math.floor(size * 0.46 + 0.5), { col = on and "white" or "black", sw = 2.25 })), it[4])
    end
    if small then
        local bd = math.min(math.floor((iw - px(8)) / 2), math.floor((ih - px(8)) / 2))
        local top, bottom = {}, {}
        for i, it in ipairs(items) do table.insert(i <= 2 and top or bottom, circleBtn(bd, it)) end
        return vstack({ w = w, h = hh, align = "center" }, {
            flex(0),
            hstack({ gap = px(8) }, top),
            #bottom > 0 and space(nil, px(8)) or false,
            #bottom > 0 and hstack({ gap = px(8) }, bottom) or false,
            flex(0),
        })
    end
    local cw = math.floor(iw / #items)
    local bd = math.min(px(44), ih - lh1(12) - px(6), cw - px(8))
    local cells = {}
    for _i, it in ipairs(items) do
        table.insert(cells, vstack({ w = cw, align = "center" }, {
            circleBtn(bd, it),
            space(nil, px(5)),
            text(it[2], { s = label_s, b = it[3], w = cw, align = "center" }),
        }))
    end
    return hstack({ w = w, h = hh }, { space(pad, 1), hstack({}, cells), flex(0) })
end

-- Aleph modification, 2026-11-21: a doorway to Calibre-Web (the Library
-- showing Calibre-Web's books since 1.3.17). It asks nothing of the server:
-- only what is set.
-- 1.3.951, after BookOrbit's: the book read longest around this day last
-- year, from this device's reading statistics.
W.yearago = function(ctx, w, hh)
    local pad = px(12)
    local iw, ih = w - 2 * pad, hh - 2 * pad
    local y = ctx.d.year_ago
    local top = head(iw, _("A year ago"), icon("calendar", px(16), BoardColour.icon(ctx, 2.25)))
    if not y then
        return vstack({ w = w, h = hh, pad = pad }, {
            top, space(nil, px(6)),
            hint(_("No reading on this device around this day last year."), iw, ih - top:getSize().h - px(6)),
        })
    end
    local room = ih - top:getSize().h - px(8)
    local cover_h = math.max(px(30), room)
    local cover_w = math.min(math.floor(cover_h * 2 / 3 + 0.5), math.floor(iw * 0.36))
    cover_h = math.min(cover_h, math.floor(cover_w * 1.5 + 0.5))
    local tw = iw - cover_w - px(10)
    if y.here and ctx.menu and ctx.menu.prepareCover then ctx.menu:prepareCover(y.book) end
    local lines = { { y.book.title or "?", { s = 14, b = true, lines = 2 } } }
    if y.when then lines[#lines + 1] = { y.when, { s = 12, col = INK.g3 } } end
    local read = BoardData.formatDuration(y.minutes)
    if y.days > 1 then read = T(_("%1 over %2 days"), read, y.days) end
    lines[#lines + 1] = { read, { s = 12, col = INK.g3 } }
    if y.stopped_at then lines[#lines + 1] = { T(_("Got to %1%"), y.stopped_at), { s = 12, col = INK.g3 } } end
    local col, used = {}, 0
    for _i, l in ipairs(lines) do
        l[2].w, l[2].data = tw, true
        local t = text(l[1], l[2])
        if #col > 0 and used + t:getSize().h > room then break end
        used = used + t:getSize().h
        col[#col + 1] = t
    end
    return vstack({ w = w, h = hh, pad = pad }, {
        top, space(nil, px(8)),
        hstack({ w = iw, gap = px(10), valign = "top" }, {
            cover(ctx, y.book, cover_w, cover_h, { border = thin() }),
            vstack({ w = tw }, col),
        }),
        flex(0),
    })
end

-- 1.3.951: when Aleph sync last ran and what waits, with Sync now. A tap
-- elsewhere on it opens the Sync status page.
W.sync = function(ctx, w, hh)
    local Status = require("aleph_sync_status")
    local s = Status.summary()
    local pad = px(12)
    local iw, ih = w - 2 * pad, hh - 2 * pad
    local top = head(iw, _("Sync"), icon("refresh-cw", px(16), BoardColour.icon(ctx, 2.25)))
    if not s.on then
        return vstack({ w = w, h = hh, pad = pad }, {
            top, space(nil, px(6)), hint(_("Aleph sync is off."), iw, ih - top:getSize().h - px(6)),
        })
    end
    local when = Status.when(s.at)
    local note = not s.ok and _("Did not finish") or (s.waiting > 0 and T(_("%1 waiting"), s.waiting)) or _("Up to date")
    if not s.at then note = s.waiting > 0 and T(_("%1 waiting"), s.waiting) or "" end
    local label = text(_("Sync now"), { s = 12, b = true })
    local bw, bh = math.min(iw, label:getSize().w + px(24)), px(28)
    local button = BoardUI.hit(BoardUI.box({ w = bw, h = bh, radius = math.floor(bh / 2), border = math.max(1, px(1.25)), border_col = INK.black },
        hstack({ w = bw - 2 * math.max(1, px(1.25)), h = bh - 2 * math.max(1, px(1.25)) }, { flex(0), label, flex(0) })), { kind = "sync-now" })
    local items = { top, flex(0),
        text(when, { s = BoardUI.fitSize(when, { s = 16, b = true }, iw, 12), b = true, w = iw }) }
    if note ~= "" and top:getSize().h + lh1(16) + lh1(12) + bh + px(8) <= ih then items[#items + 1] = text(note, { s = 12, col = INK.g4, w = iw }) end
    items[#items + 1] = flex(0)
    items[#items + 1] = button
    return vstack({ w = w, h = hh, pad = pad }, items)
end
W.cweb = function(ctx, w, hh)
    local CW = require("aleph_cweb")
    local title = require("aleph_cweb").label(_("Calibre-Web"))
    local pad = px(12)
    local iw, ih = w - 2 * pad, hh - 2 * pad
    local top = head(iw, title, icon("globe", px(16), BoardColour.icon(ctx, 2.25)))
    if not CW.configured() then
        return vstack({ w = w, h = hh, pad = pad }, {
            top, space(nil, px(6)),
            hint(require("aleph_cweb").label(_("Set it up in Settings → Library → Calibre-Web.")), iw, ih - top:getSize().h - px(6)),
        })
    end
    local host = tostring(CW.config().url or ""):gsub("^%a+://", ""):gsub("/.*$", "")
    local room = ih - top:getSize().h
    local big = math.max(px(24), math.min(px(44), room - lh1(12) - px(8)))
    return vstack({ w = w, h = hh, pad = pad }, {
        top,
        flex(0),
        hstack({ w = iw, gap = px(10) }, {
            icon("library-big", big, BoardColour.icon(ctx, 2)),
            vstack({ w = iw - big - px(10) }, {
                text(_("Browse and download"), { s = BoardUI.fitSize(_("Browse and download"), { s = 13, b = true }, iw - big - px(10), 11), b = true, w = iw - big - px(10) }),
                text(host, { s = 11, col = INK.g4, w = iw - big - px(10), data = true }),
            }),
        }),
        flex(0),
    })
end

-- Aleph modification, 2026-11-20: the installed games (aleph_games.lua),
-- each a circle with its icon and name; a tap opens it. Which games and
-- their icons: Settings > Home > Games.
-- Olympus (olympus.koplugin): today's companion, or the eggs, and how many
-- of the creatures have hatched. The sprites are painted in colour on a
-- colour screen (aleph_olympus.lua).
W.olympus = function(ctx, w, hh)
    local Olympus = require("aleph_olympus")
    local title = "Olympus"
    local mark = icon("gamepad-2", px(16), BoardColour.icon(ctx, 2.25))
    if not Olympus.installed() then
        return emptyTile(ctx, w, hh, title, "gamepad-2", _("Install the Olympus plugin to see your companion here."))
    end
    local o = Olympus.read()
    if not o then
        return emptyTile(ctx, w, hh, title, "gamepad-2", _("Open Olympus once and your companion appears here."))
    end
    local pad = px(12)
    local iw, ih = w - 2 * pad, hh - 2 * pad
    local top = head(iw, title, mark)
    local room = ih - top:getSize().h - px(6)
    local coloured = BoardColour.on(ctx)
    local d = math.max(px(40), math.min(room, math.floor(iw * 0.42), px(120)))
    local pic
    if o.char and o.char.key then
        pic = Olympus.widget(o.char.key, d, coloured)
    elseif #o.eggs > 0 then
        local n = math.min(#o.eggs, 3)
        local ed = math.max(px(28), math.min(d, math.floor((iw * 0.42) / n)))
        local cells = {}
        for i = 1, n do
            local e = o.eggs[i]
            local f = Olympus.eggFile(e.tier, e.stage, e.cold)
            cells[#cells + 1] = Olympus.widget(f, ed, coloured)
        end
        pic = hstack({}, cells)
        d = ed * n
    end
    local tw = iw - (pic and (d + px(10)) or 0)
    local lines = {}
    if o.char then
        lines[#lines + 1] = text(o.char.name, { s = 16, b = true, w = tw, data = true })
        lines[#lines + 1] = text(T(_("%1 of %2 pages today"), o.pages, o.goal), { s = 12, w = tw, data = true })
        local note
        if o.ember then note = _("The torch has gone out.")
        elseif o.met then note = _("Today's goal is done")
        elseif o.streak > 0 then note = T(_("%1-day streak"), o.streak) end
        if note then lines[#lines + 1] = text(note, { s = 12, w = tw, data = true }) end
    else
        lines[#lines + 1] = text(#o.eggs > 0 and _("Eggs to hatch") or _("No companion yet"), { s = 14, b = true, w = tw, data = true })
    end
    lines[#lines + 1] = text(T(_("%1 of %2 hatched"), o.hatched, o.total), { s = 12, w = tw, data = true })
    local body = pic and hstack({ w = iw }, { pic, space(px(10), 1), vstack({ w = tw }, lines) }) or vstack({ w = iw }, lines)
    return vstack({ w = w, h = hh, pad = pad }, { top, flex(0), body, flex(0) })
end

W.games = function(ctx, w, hh)
    local Games = require("aleph_games")
    local list = Games.shown()
    local title = _("Games")
    if #list == 0 then
        return emptyTile(ctx, w, hh, title, "gamepad-2", _("No games found. Add one in Settings → Home → Games."))
    end
    local pad = px(12)
    local iw, ih = w - 2 * pad, hh - 2 * pad
    local top = head(iw, title, icon("gamepad-2", px(16), BoardColour.icon(ctx, 2.25)))
    local room = ih - top:getSize().h - px(6)
    local look = BoardColour.icon(ctx, 2.25)
    -- As many columns as fit cells of 72 or more; rows as the height allows
    -- (a tall tile has two). Labels under the circles when there is room.
    local min_cell = px(72)
    local cols = math.max(1, math.min(#list, math.floor(iw / min_cell)))
    local with_labels = true
    -- A small tile: two by two, icons only.
    if cols < 2 and #list >= 2 then cols, with_labels = 2, false end
    local label_h = with_labels and (lh1(12) + px(4)) or 0
    local row_h = math.min(px(44), math.floor(iw / cols) - px(12)) + label_h
    local rows = math.max(1, math.min(math.ceil(#list / cols), math.floor((room + px(8)) / (row_h + px(8)))))
    if with_labels and rows == 1 and room < row_h then with_labels, label_h = false, 0 end
    local cw = math.floor(iw / cols)
    local lines = {}
    for r = 1, rows do
        local cells = {}
        for c = 1, cols do
            local p = list[(r - 1) * cols + c]
            if p then
                local avail_d = math.floor((room - (rows - 1) * px(8)) / rows) - label_h - px(4)
                local d = math.max(px(28), math.min(px(44), cw - px(12), avail_d))
                local circle = BoardUI.circle(d, { bg = INK.white, border = math.max(1, px(1.5)) },
                    icon(Games.icon(p), math.floor(d * 0.46 + 0.5), look))
                local parts = { hstack({ w = cw }, { flex(0), circle, flex(0) }) }
                if with_labels then
                    parts[#parts + 1] = space(nil, px(4))
                    parts[#parts + 1] = text(p.label, { s = BoardUI.fitSize(p.label, { s = 12 }, cw - px(4), 10), w = cw - px(4), align = "center", data = true })
                end
                cells[#cells + 1] = BoardUI.hit(vstack({ w = cw, align = "center" }, parts), { kind = "game", name = p.name })
            end
        end
        if #lines > 0 then lines[#lines + 1] = space(nil, px(8)) end
        lines[#lines + 1] = hstack({ w = iw }, cells)
    end
    return vstack({ w = w, h = hh, pad = pad }, {
        top,
        flex(0),
        vstack({ w = iw }, lines),
        flex(0),
    })
end

-- Frontlight and warmth, set without leaving the dashboard.
local function stepButton(d, name)
    return BoardUI.circle(d, { bg = INK.white, border = math.max(1, px(1.5)) }, icon(name, math.floor(d * 0.5 + 0.5), { sw = 2.75 }))
end
BoardWidgets.stepButton = stepButton

W.light = function(ctx, w, hh)
    local lt = ctx.d.light
    local pad = px(12)
    local iw, ih = w - 2 * pad, hh - 2 * pad
    if not lt then
        return vstack({ w = w, h = hh, pad = pad }, {
            head(iw, _.pgettext("Frontlight", "Light"), icon("sun", px(16), BoardColour.icon(ctx, 2.25))),
            space(nil, px(6)),
            hint(_("This device has no frontlight."), iw, hh - 2 * pad - lh1(13) - px(6), { sizes = { 12, 11 } }),
        })
    end
    local function compact(bd, s)
        return function()
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, _.pgettext("Frontlight", "Light"), icon("sun", px(16), BoardColour.icon(ctx, 2.25))),
                flex(0),
                hstack({ w = iw }, {
                    BoardUI.hit(stepButton(bd, "minus"), { kind = "light", what = "brightness", delta = -5 }),
                    flex(px(4)), text(lt.brightness .. "%", { s = s, b = true }), flex(px(4)),
                    BoardUI.hit(stepButton(bd, "plus"), { kind = "light", what = "brightness", delta = 5 }),
                }),
            })
        end
    end
    local function full(with_label)
        return function()
            local rows_n = lt.warmth and 2 or 1
            local avail = ih - lh1(13) - px(6)
            local rh = math.min(px(38), math.floor((avail - (rows_n - 1) * px(5)) / rows_n))
            local bd = math.min(px(32), rh)
            local function stepper(name, val, what, fam)
                local vw = px(36)
                local bw = iw - px(18) - 2 * bd - vw - 4 * px(8)
                return hstack({ w = iw, h = rh, gap = px(8) }, {
                    icon(name, px(18), BoardColour.icon(ctx, 2.25, fam)),
                    BoardUI.hit(stepButton(bd, "minus"), { kind = "light", what = what, delta = -5 }),
                    bar(math.max(px(16), bw), px(8), val, { track = BoardColour.track(ctx, INK.gd, fam), fill = BoardColour.ink(ctx, INK.black, fam), r = px(4) }),
                    BoardUI.hit(stepButton(bd, "plus"), { kind = "light", what = what, delta = 5 }),
                    text(tostring(val), { s = 13, b = true, w = vw, align = "right" }),
                })
            end
            local label = rows_n == 2 and _("Brightness · Warmth") or _("Brightness")
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, _.pgettext("Frontlight", "Light"), with_label and text(label, { s = 12, col = INK.g4 }) or nil),
                flex(0),
                stepper("sun", lt.brightness, "brightness", "gold"),
                rows_n == 2 and space(nil, px(5)) or false,
                rows_n == 2 and stepper("thermometer-sun", lt.warmth, "warmth", "orange") or false,
            })
        end
    end
    return pick({ full(true), full(false), compact(px(32), 20), compact(px(28), 17), compact(px(24), 15), compact(px(22), 13) })
end

-- The finish forecast is drawn from one table, `k`: ctx, d (Home's data), f
-- (the forecast), the tile (w, hh), its inside (pad, iw, ih) and tall.
local function forecastStrip(k, tw)
    local ctx, d, f = k.ctx, k.d, k.f
    local n = math.min(8, f.days_out + 1)
    local g = px(4)
    local cw = math.floor((tw - (n - 1) * g) / n)
    local cells = {}
    for i = 1, n do
        local is_end, is_today = i == n, i == 1
        local t = d.now + (i - 1) * 86400
        table.insert(cells, vstack({ w = cw, align = "center" }, {
            rect(cw, px(8), is_end and BoardColour.ink(ctx, INK.black) or (is_today and BoardColour.mid(ctx, INK.g6) or BoardColour.track(ctx, INK.gc)), px(4)),
            space(nil, px(3)),
            text(BoardData.initial(BoardData.shortWeekday(t)), { s = 11, b = is_end or is_today, col = (is_end or is_today) and INK.black or INK.g4, w = cw, align = "center" }),
        }))
    end
    return hstack({ gap = g }, cells)
end

local function forecastBottom(k, level)
    local f = k.f
    if level == 2 then return T(_("%1 left at ~%2 min a day"), BoardData.formatDuration(f.minutes_left), math.floor(f.per_day + 0.5)) end
    if level == 1 then return T(_("%1 left"), BoardData.formatDuration(f.minutes_left)) end
    if level == 0 then return T(_("%1 left"), BoardData.formatShortDuration(f.minutes_left)) end
end

local function forecastDay(k, fmt, tw)
    local f, tall = k.f, k.tall
    if fmt == "long" then
        return runs({ { t = f.day, b = true, s = tall and 26 or 22 }, { t = "  " .. f.date, col = INK.g4 } }, { s = 13, w = tw })
    elseif fmt == "mid" then
        return text(f.day, { s = 22, b = true, w = tw })
    end
    return text(f.short .. " " .. f.date:match("^(%d+)"), { s = 20, b = true, w = tw })
end

local function forecastBuild(k, cfg)
    local ctx, f, pad, iw, ih, w, hh = k.ctx, k.f, k.pad, k.iw, k.ih, k.w, k.hh
    local bottom = cfg.bottom >= 0 and text(forecastBottom(k, cfg.bottom), { s = 12, col = INK.g4, w = iw }) or nil
    if cfg.cover == "side" then
        local cover_w = math.floor(ih * 2 / 3 + 0.5)
        local tw = iw - cover_w - px(12)
        return hstack({ w = w, h = hh, valign = "top" }, {
            space(pad, 1),
            vstack({ w = tw, h = hh, pad = { pad, 0, pad, 0 } }, {
                head(tw, cfg.label, nil),
                flex(0),
                forecastDay(k, cfg.day, tw),
                cfg.strip and space(nil, px(8)) or false, cfg.strip and forecastStrip(k, tw) or false,
                cfg.bottom >= 0 and space(nil, px(4)) or false,
                cfg.bottom >= 0 and text(forecastBottom(k, cfg.bottom), { s = 12, col = INK.g4, w = tw }) or false,
            }),
            space(px(12), 1),
            vstack({ w = cover_w, h = hh, pad = { pad, 0, pad, 0 } }, { cover(ctx, f.book, cover_w, ih) }),
            flex(0),
        })
    end
    if cfg.cover == "stack" then
        local cover_h = math.min(px(96), math.floor(ih * 0.48 + 0.5))
        local cover_w = math.floor(cover_h * 2 / 3 + 0.5)
        local tw = iw - cover_w - px(12)
        return vstack({ w = w, h = hh, pad = pad }, {
            head(iw, cfg.label, icon("hourglass", px(16), BoardColour.icon(ctx, 2.25))),
            space(nil, px(8)),
            hstack({ gap = px(12), valign = "bottom" }, {
                cover(ctx, f.book, cover_w, cover_h),
                vstack({ w = tw }, { text(f.day, { s = 24, b = true, w = tw }), text(f.date, { s = 13, col = INK.g4, w = tw }) }),
            }),
            flex(px(6)),
            cfg.strip and forecastStrip(k, iw) or false,
            bottom and space(nil, px(6)) or false,
            bottom or false,
        })
    end
    return vstack({ w = w, h = hh, pad = pad }, {
        head(iw, cfg.label, icon("hourglass", px(16), BoardColour.icon(ctx, 2.25))),
        flex(0),
        forecastDay(k, cfg.day, iw),
        cfg.strip and space(nil, px(8)) or false, cfg.strip and forecastStrip(k, iw) or false,
        bottom and space(nil, px(4)) or false,
        bottom or false,
    })
end

-- No forecast yet: what will show here once there is reading to go on.
local function forecastEmpty(ctx, hh, iw, pad, w)
    local variants = {}
    for _i, long in ipairs({ true, false }) do
        table.insert(variants, function()
            return vstack({ w = w, h = hh, pad = pad }, {
                head(iw, long and _("Finish forecast") or _("Finish"), icon("hourglass", px(16), BoardColour.icon(ctx, 2.25))),
                space(nil, px(6)),
                text(long and _("Read a little on this device and a finish date shows up here.") or _("Read a little"), { s = 13, col = INK.g4, lines = 3, w = iw }),
            })
        end)
    end
    return pick(variants)
end

-- ------------------------------------------------------------ new widgets
-- Finish forecast: when the current book ends at the reader's own pace.
W.forecast = function(ctx, w, hh)
    local d = ctx.d
    local f = d.forecast
    local pad = px(12)
    local iw, ih = w - 2 * pad, hh - 2 * pad
    local tall = hh >= px(160)
    if not f then
        return forecastEmpty(ctx, hh, iw, pad, w)
    end
    local k = { ctx = ctx, d = d, f = f, pad = pad, iw = iw, ih = ih, tall = tall, w = w, hh = hh }
    local L1, L2 = _("Finish forecast"), _("Finish")
    local cfgs = {
        { cover = "side", strip = tall, day = "long", bottom = 2, label = L1 },
        { cover = "side", strip = tall, day = "long", bottom = 1, label = L1 },
        { cover = "stack", strip = tall, day = "long", bottom = 2, label = L1 },
        { cover = "stack", strip = tall, day = "long", bottom = 1, label = L1 },
        { cover = "none", strip = tall, day = "long", bottom = 2, label = L1 },
        { cover = "none", strip = tall, day = "long", bottom = 1, label = L1 },
        { cover = "side", strip = false, day = "mid", bottom = 1, label = L2 },
        { cover = "none", strip = tall, day = "mid", bottom = 0, label = L2 },
        { cover = "none", strip = false, day = "short", bottom = 0, label = L2 },
        { cover = "none", strip = false, day = "short", bottom = -1, label = L2 },
    }
    local variants = {}
    for _i, cfg in ipairs(cfgs) do
        if cfg.cover ~= "stack" or tall then table.insert(variants, function() return forecastBuild(k, cfg) end) end
    end
    return pick(variants)
end

-- A word looked up while reading, with the sentence it came from.
W.word = function(ctx, w, hh)
    local wd = ctx.d.word
    local pad = px(12)
    local iw = w - 2 * pad
    local word_icon = icon("whole-word", px(17), BoardColour.icon(ctx, 2.25))
    if not wd then
        local variants = {}
        for _i, long in ipairs({ true, false }) do
            table.insert(variants, function()
                return vstack({ w = w, h = hh, pad = pad }, {
                    head(iw, _("Word of the day"), word_icon),
                    space(nil, px(6)),
                    text(long and _("Look up a word while reading and one comes back here each day.") or _("Look up a word while reading."), { s = 13, col = INK.g4, lines = 3, w = iw }),
                })
            end)
        end
        return pick(variants)
    end
    local context = "\u{2026}" .. (wd.before or "") .. wd.word .. (wd.after or "") .. "\u{2026}"
    local tall = hh >= px(170)
    local function build(cfg)
        return function()
            local items = {
                head(iw, _("Word of the day"), word_icon),
                space(nil, px(cfg.big and 10 or 4)),
                text(wd.word, { s = cfg.ws, b = true, serif = true, w = iw, data = true, col = BoardColour.ink(ctx, INK.black) }),
            }
            if cfg.ctx_lines > 0 then
                table.insert(items, space(nil, px(4)))
                table.insert(items, text(context, { s = 14, i = true, serif = true, lines = cfg.ctx_lines, w = iw, col = INK.g2, data = true }))
            end
            table.insert(items, flex(px(cfg.source and 6 or 0)))
            if cfg.source and wd.book then
                table.insert(items, text(wd.book, { s = 11, col = INK.g4, w = iw, data = true }))
            end
            return vstack({ w = w, h = hh, pad = pad }, items)
        end
    end
    local cfgs = tall and {
        { big = true, ws = 28, ctx_lines = 5, source = true },
        { big = true, ws = 28, ctx_lines = 4, source = true },
        { big = false, ws = 24, ctx_lines = 3, source = true },
        { big = false, ws = 24, ctx_lines = 2, source = false },
        { big = false, ws = 22, ctx_lines = 0, source = false },
    } or {
        { ws = 22, ctx_lines = 2, source = false },
        { ws = 22, ctx_lines = 1, source = false },
        { ws = 20, ctx_lines = 1, source = false },
        { ws = 20, ctx_lines = 0, source = false },
    }
    local variants = {}
    for _i, cfg in ipairs(cfgs) do table.insert(variants, build(cfg)) end
    return pick(variants)
end

-- What you were reading this time last year.
function BoardWidgets.chrome(tiles, chrome)
    local r = px(12)
    if chrome == "ink" then return { bg = INK.black, radius = r, border = 0, fg = "white" } end
    if chrome == "fill" then return { bg = tiles == "soft" and INK.gd or INK.ge, radius = r, border = 0 } end
    if tiles == "soft" then return { bg = INK.ge, radius = r, border = 0 } end
    if tiles == "ink" then return { bg = INK.white, radius = r, border = math.max(1, px(1.5)), border_col = INK.black } end
    return { bg = INK.white, radius = r, border = math.max(1, px(1)), border_col = INK.g8 }
end

-- The tile: chrome around a widget's content, built at exactly w x h. The
-- content gets the whole tile and the outline is drawn over its padding, so
-- the outline never costs the content any room.
function BoardWidgets.tile(ctx, item, w, h)
    local fn = W[item.type]
    ctx.tile_key = BoardColour.tileKey(item)
    local ch = BoardColour.chrome(ctx, item.chrome, ctx.tile_key, BoardWidgets.chrome(ctx.tiles, item.chrome), math.max(1, px(1)), math.max(1, px(1.5)))
    local content
    if fn then
        BoardUI.debug_widget = item.type .. " " .. w .. "x" .. h
        local props = item.props or {}
        local sig = BoardWidgets.SIG[item.type]
        local sig_ok, extra = true, ""
        if sig and ctx.d then sig_ok, extra = pcall(sig, ctx) end
        BoardUI.pickScope(item.type .. ":" .. tostring(props.source or props.link or props.animal or "") .. ":" .. w .. "x" .. h .. ":" .. tostring(ch.bg)
            .. ":" .. (sig_ok and tostring(extra) or ""), ctx.d and ctx.d.fingerprint)
        local surface = BoardUI.surface
        BoardUI.surface = ch.bg
        local ok, result = pcall(fn, ctx, w, h, props, item)
        BoardUI.surface = surface
        BoardUI.pickScope(nil, ctx.d and ctx.d.fingerprint)
        content = ok and result or text(_("Could not draw this widget."), { s = 12, col = INK.g4, w = w - 2 * px(12) })
        if not ok then require("logger").warn("Aleph: widget", item.type, "failed:", result) end
    end
    local layers = {
        { widget = BoardUI.box({ w = w, h = h, radius = ch.radius, bg = ch.bg }) },
        { widget = content },
    }
    if ch.border > 0 then
        table.insert(layers, { widget = BoardUI.box({ w = w, h = h, radius = ch.radius, border = ch.border, border_col = ch.border_col }) })
    end
    return BoardUI.overlay(w, h, layers)
end

-- -------------------------------------------------------------- silverfish
-- The live Silverfish companion and its speech bubble, drawn by the
-- Silverfish plugin's own art. Shows a hint when Silverfish is not enabled.
W.silverfish = function(ctx, w, h)
    local pad = px(6)
    local card = require("aleph_integrations").silverfishCard(w - 2 * pad, h - 2 * pad)
    if card then return BoardUI.overlay(w, h, { { widget = card, x = pad, y = pad } }) end
    return vstack({ w = w, h = h, pad = pad, align = "center" }, {
        flex(0),
        text(_("Silverfish"), { s = 14, b = true, w = w - 2 * pad, align = "center" }),
        text(_("Enable Silverfish in KOReader."), { s = 12, col = INK.g4, w = w - 2 * pad, lines = 2, align = "center" }),
        flex(0),
    })
end

-- ------------------------------------------------------------------- decor
-- The decor widgets (aleph_board_decor) load the first time a board
-- draws or offers one.
local DECOR_TYPES = { buddy = true, analog = true, moon = true, odometer = true, glyph = true, rings = true, chapters = true, dust = true }
local function decor()
    local Decor = require("aleph_board_decor")
    if not rawget(W, "buddy") then Decor.install(W, { head = head, formatCount = formatCount }) end
    return Decor
end
setmetatable(W, { __index = function(t, k)
    if DECOR_TYPES[k] then
        decor()
        return rawget(t, k)
    end
end })
BoardWidgets.SIG = setmetatable({}, { __index = function(_t, k)
    if DECOR_TYPES[k] then return decor().SIG[k] end
end })

rawset(BoardWidgets.SIG, "sync", function()
    local s = require("aleph_sync_status").summary()
    return table.concat({ tostring(s.on), tostring(s.at), tostring(s.ok), s.waiting }, ":")
end)

-- The widgets that show the time to the minute: redrawn on their own each
-- minute (aleph_browser.lua's clock tick, aleph_board_host.lua).
BoardWidgets.MINUTE_TYPES = { clock = true, analog = true, litclock = true }

-- ------------------------------------------------------------ literary clock
-- The time told by a line from a book (aleph_literary_clock.lua), each minute.
rawset(W, "litclock", function(ctx, w, h, props) return require("aleph_literary_clock").tile(ctx, w, h, props) end)
rawset(BoardWidgets.SIG, "litclock", function(ctx) return require("aleph_literary_clock").sig(ctx) end)
-- Aleph modification, 2026-11-16: the weather, loaded only when it is on Home.
rawset(W, "weather", function(ctx, w, h, props) return require("aleph_weather").tile(ctx, w, h, props) end)
rawset(BoardWidgets.SIG, "weather", function(ctx) return require("aleph_weather").sig(ctx) end)
-- Aleph modification, 2026-11-18: the bingo card as it stands.
rawset(BoardWidgets.SIG, "bingo", function()
    local card = require("aleph_bingo").card()
    if not card then return "-" end
    local parts = { card.size, card.started }
    for _i, c in ipairs(card.cells) do parts[#parts + 1] = (c.id or "") .. (c.text or "") .. (c.path and "+" or "") end
    return table.concat(parts, "|")
end)

return BoardWidgets
