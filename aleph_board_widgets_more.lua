-- Aleph modification, 2026-12-13 (1.4.103): the device widgets moved here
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
local fillSize, head, hint, cover, emptyTile, stepButton = Kit.fillSize, Kit.head, Kit.hint, Kit.cover, Kit.emptyTile, Kit.stepButton

local W = {}

W.battery = function(ctx, w, hh)
    local Battery = require("aleph_battery")
    pcall(Battery.start)
    local pad = px(12)
    local iw, ih = w - 2 * pad, hh - 2 * pad
    local ok, st = pcall(Battery.stats)
    if not ok or type(st) ~= "table" then
        st = { percent = Battery.percent(), charging = Battery.charging(), drains = {}, used = { sleep = 0, reading = 0, home = 0, games = 0 } }
    end
    local line1 = Battery.left(st)
    local line2 = Battery.headline(st)
    local right = BoardUI.battery(st.percent, { col = BoardColour.ink(ctx, INK.black) })
    local title = _("Battery")
    local small = w < px(200)
    -- 1.4.16: the room for the line under the percent is kept in every size
    -- (it ran over the tile at S and M on a normal row height).
    local pct_s = fillSize(ih - lh1(13) - px(4) - lh1(11) - px(6), 18, small and 34 or 40)
    local pct_text = tostring(st.percent) .. "%"
    if small then
        return vstack({ w = w, h = hh, pad = pad }, {
            head(iw, title, right),
            flex(0),
            text(pct_text, { s = pct_s, b = true, w = iw, data = true }),
            space(nil, px(4)),
            text(line1, { s = 11, w = iw, col = INK.g4 }),
        })
    end
    local u = st.used or {}
    local parts = {
        { "reading", _("Reading") }, { "home", _("Home and menus") }, { "games", _("Games") }, { "sleep", _("Asleep") },
    }
    local total = 0
    for _i, k in ipairs(parts) do total = total + (u[k[1]] or 0) end
    -- Tall (two rows): the whole picture.
    if ih >= px(190) then
        local rows = {}
        local function add(x) rows[#rows + 1] = x end
        local function section(label)
            add(space(nil, px(8)))
            add(text(label, { s = 11, b = true, w = iw, col = INK.g4 }))
            add(space(nil, px(3)))
        end
        local big_s = math.min(44, pct_s + 6)
        local big = text(pct_text, { s = big_s, b = true, data = true })
        local side_w = math.max(1, iw - big:getSize().w - px(10))
        add(hstack({ w = iw }, {
            big, space(px(10), 1),
            vstack({ w = side_w }, {
                text(line1, { s = 12, b = true, w = side_w }),
                line2 and text(line2, { s = 12, w = side_w, col = BoardColour.deep(ctx, INK.black) }) or false,
            }),
        }))
        if total > 0 then
            section(_("Since the last charge"))
            local label_w, num_w = math.floor(iw * 0.36), px(40)
            local bar_w = math.max(px(20), iw - label_w - num_w - px(8))
            for _i, k in ipairs(parts) do
                local n = u[k[1]] or 0
                if n > 0 or k[1] ~= "games" then
                    add(hstack({ w = iw, h = lh1(12) + px(4) }, {
                        text(k[2], { s = 12, w = label_w }),
                        BoardUI.bar(bar_w, px(8), math.floor(100 * n / math.max(1, total) + 0.5),
                            { r = px(4), track = BoardColour.tint(ctx, INK.gd), fill = BoardColour.ink(ctx, INK.black) }),
                        space(px(8), 1),
                        text(n .. "%", { s = 12, b = true, w = num_w, align = "right", data = true }),
                    }))
                end
            end
        end
        local drains = st.drains or {}
        if #drains > 0 and ih >= px(260) then
            section(_("What costs extra"))
            for i = 1, math.min(3, #drains) do
                local dr = drains[i]
                add(text(Battery.drainLabel(dr.key) .. "  " .. string.format("%+.1f%%/h", dr.extra), { s = 12, w = iw, data = true }))
            end
        end
        if st.reading_rate or st.sleep_rate then
            local pace = {}
            if st.reading_rate then pace[#pace + 1] = T(_("reading %1%/h"), string.format("%.1f", st.reading_rate)) end
            if st.sleep_rate then pace[#pace + 1] = T(_("asleep %1%/day"), string.format("%.1f", st.sleep_rate * 24)) end
            section(_("Pace"))
            add(text(table.concat(pace, " · "), { s = 12, w = iw }))
        end
        add(flex(0))
        add(text(_("Tap for the full breakdown"), { s = 10, w = iw, col = INK.g4 }))
        return vstack({ w = w, h = hh, pad = pad }, { head(iw, title, right), space(nil, px(6)), vstack({ w = iw, h = ih - lh1(13) - px(6) }, rows) })
    end
    local where
    if total > 0 then
        local bits = {}
        for _i, k in ipairs(parts) do
            local n = u[k[1]] or 0
            if n > 0 then bits[#bits + 1] = n .. "% " .. k[2]:lower() end
        end
        where = T(_("Since the last charge: %1"), table.concat(bits, ", "))
    end
    local lw = math.floor(iw * 0.42)
    local rw = iw - lw - px(8)
    local col_left = vstack({ w = lw }, {
        text(pct_text, { s = pct_s, b = true, w = lw, data = true }),
        space(nil, px(2)),
        text(line1, { s = 11, w = lw, col = INK.g4 }),
    })
    local col_right = vstack({ w = rw }, {
        line2 and text(line2, { s = 12, b = true, w = rw, col = BoardColour.deep(ctx, INK.black) }) or false,
        line2 and space(nil, px(4)) or false,
        where and text(where, { s = 11, w = rw, col = INK.g4, lines = 2 }) or false,
    })
    return vstack({ w = w, h = hh, pad = pad }, {
        head(iw, title, right),
        flex(0),
        hstack({ w = iw }, { col_left, space(px(8), 1), col_right }),
        flex(0),
    })
end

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

return W
