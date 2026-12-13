-- Aleph modification, 2026-12-13 (1.4.103): the statistics widgets moved here
-- from aleph_board_widgets.lua word for word, so this code is loaded only
-- when Home shows one of them (aleph_board_widgets.lua: LAZY). The
-- helpers they share come from there (BoardWidgets.kit).
local T = require("ffi/util").template
local _ = require("aleph_gettext")
local BoardColour = require("aleph_board_colour")
local BoardData = require("aleph_board_data")
local BoardMetrics = require("aleph_board_metrics")
local BoardUI = require("aleph_board_ui")
local INK = BoardMetrics.INK
local px, lh1 = BoardMetrics.px, BoardMetrics.lh1
local text, runs, vstack, hstack, flex, space = BoardUI.text, BoardUI.runs, BoardUI.vstack, BoardUI.hstack, BoardUI.flex, BoardUI.space
local icon, bar, rect, pick = BoardUI.icon, BoardUI.bar, BoardUI.rect, BoardUI.pick
local Kit = require("aleph_board_widgets").kit
local thin, fillSize, head, hint, cover, formatCount, emptyTile, fam = Kit.thin, Kit.fillSize, Kit.head, Kit.hint, Kit.cover, Kit.formatCount, Kit.emptyTile, Kit.fam

local W = {}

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
-- 1.4.5: The Booksheet (booksheet.koplugin): its latest headlines, each
-- with the site it comes from, as many as fit, and when the edition was
-- made. A tap opens The Booksheet, which updates itself when due.
-- 1.4.12: a thin double rule under the title, like The Booksheet's masthead,
-- and every headline in bold (only the first was).
-- 1.4.60: and Book Marks' reviews (aleph_book_marks.lua), one in turn with
-- The Booksheet's headlines; a tap on one of them opens the review.
W.booksheet = function(ctx, w, hh)
    local Booksheet = require("aleph_booksheet")
    local BookMarks = require("aleph_book_marks")
    local title = "The Booksheet"
    local host = ctx.menu
    local marks = BookMarks.enabled(host and host.settings) and BookMarks.items(host) or {}
    local installed = Booksheet.installed()
    if not installed and #marks == 0 then
        return emptyTile(ctx, w, hh, title, "newspaper", _("Install The Booksheet plugin to see book news here."))
    end
    local ed = installed and Booksheet.read() or nil
    if (not ed or #ed.stories == 0) and #marks == 0 then
        return emptyTile(ctx, w, hh, title, "newspaper", _("Open The Booksheet once and its headlines appear here."))
    end
    ed = { updated_at = ed and ed.updated_at, stories = BookMarks.merge(ed and ed.stories or {}, marks) }
    local pad = px(12)
    local iw, ih = w - 2 * pad, hh - 2 * pad
    local wide = iw >= px(260)
    local when = ed.updated_at and require("aleph_sync_status").when(ed.updated_at) or nil
    -- 1.4.14: the edition's date under the title (grey, like the sources),
    -- then the double rule, and more room between headlines. A tile one row
    -- high (M) has neither date nor rule, so the first headline fits.
    local function build(compact)
        local top = head(iw, title, icon("newspaper", px(16), BoardColour.icon(ctx, 2.25)))
        local items = { top }
        local above = top:getSize().h
        if not compact then
            local D = require("aleph_dates")
            local t = ed.updated_at or os.time()
            local date = text(D.longWeekday(t) .. ", " .. D.dayMonthYear(t), { s = 11, col = INK.g4, w = iw, data = true })
            local thin, gap = math.max(1, px(1)), math.max(2, px(2))
            local rule = vstack({ w = iw }, { rect(iw, thin, INK.black), space(nil, gap), rect(iw, thin, INK.black) })
            items[#items + 1] = space(nil, px(2))
            items[#items + 1] = date
            items[#items + 1] = space(nil, px(6))
            items[#items + 1] = rule
            items[#items + 1] = space(nil, px(10))
            above = above + px(2) + date:getSize().h + px(6) + rule:getSize().h + px(10)
        else
            items[#items + 1] = space(nil, px(6))
            above = above + px(6)
        end
        local foot = (when and not compact) and text(when, { s = 11, col = INK.g4, w = iw, data = true }) or nil
        local room = ih - above - (foot and (foot:getSize().h + px(4)) or 0)
        -- 1.4.54: as many headlines as fit with the gaps as small as
        -- MIN_GAP; the room left is then shared out between them (up to
        -- MAX_GAP each), and what is still left goes half above, half below,
        -- so no band of blank tile is left under the last headline.
        local min_gap = compact and px(4) or px(6)
        local max_gap = compact and px(10) or px(24)
        local blocks, sum = {}, 0
        for _i, story in ipairs(ed.stories) do
            local line = text(story.title, { s = 13, b = true, w = iw, lines = wide and 1 or 2, data = true })
            local source = story.domain and wide and text(story.domain, { s = 11, col = INK.g4, w = iw, data = true }) or nil
            local h = line:getSize().h + (source and source:getSize().h or 0)
            if sum + h + #blocks * min_gap > room then
                if line.free then line:free() end
                if source and source.free then source:free() end
                break
            end
            blocks[#blocks + 1] = { line = line, source = source, book_marks = story.book_marks }
            sum = sum + h
        end
        local shown = #blocks
        local gap = 0
        if shown > 1 then gap = math.max(min_gap, math.min(max_gap, math.floor((room - sum) / (shown - 1)))) end
        local spare = math.max(0, room - sum - math.max(0, shown - 1) * gap)
        local lead = math.floor(spare / 2)
        if shown > 0 and lead > 0 then items[#items + 1] = space(nil, lead) end
        for i, b in ipairs(blocks) do
            if i > 1 then items[#items + 1] = space(nil, gap) end
            if b.book_marks then
                -- (1.4.60: a Book Marks review: its own tap)
                items[#items + 1] = BoardUI.hit(vstack({ w = iw }, { b.line, b.source or false }), { kind = "book-marks", index = b.book_marks })
            else
                items[#items + 1] = b.line
                if b.source then items[#items + 1] = b.source end
            end
        end
        items[#items + 1] = flex(0)
        if foot then items[#items + 1] = foot end
        return items, shown
    end
    local items, shown = build(false)
    -- Fewer than two headlines under the date and rule: a short tile.
    if shown < 2 then items = build(true) end
    return vstack({ w = w, h = hh, pad = pad }, items)
end

-- 1.4.15: Battery (after mdgalati's widget, GitHub issue 14): the percent,
-- the time left at this week's pace and what drains it most, from Aleph's
-- battery log (aleph_battery.lua), which runs only while this widget is on
-- Home. A taller tile adds where the battery went since the last charge,
-- what costs extra and the pace. A tap opens the details page.

return W
