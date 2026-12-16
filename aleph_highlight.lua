-- Aleph modification, 2026-11-08: one sheet for a highlight's style and
-- color, in the board's style.
--[[--
KOReader edits a highlight in two plain pop-ups, a list of four styles and a
list of nine colors. This replaces both with one panel:

  Style  four tiles that show what each does, drawn in the highlight's own
         color: Lighten, Underline, Strikethrough, Invert
  Color  nine swatches, each with its name (the name is what tells colors
         apart on a black and white screen)

Hold a color's name to rename it. Hold its swatch to pick a new color on a
wheel. Names and colors are saved and apply in the whole of KOReader:
the colors are KOReader's own highlight colors, only their definition changes.

The highlight dialog's Style and Color buttons become one, which opens this.
The prompts shown while making a new highlight are left as KOReader's.
]]

local Prefs = require("aleph_prefs")
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local T = require("ffi/util").template
local _ = require("aleph_gettext")

local BoardMetrics = require("aleph_board_metrics")
local BoardUI = require("aleph_board_ui")
local MenuUI = require("aleph_menu_ui")
local Panel = require("aleph_panel")
local try = require("aleph_try").call

local INK = BoardMetrics.INK
local px = BoardMetrics.px
local floor = math.floor

local Highlight = {}
local Handles = require("aleph_handles") -- the drag posts
local placeAway -- where to put a menu beside a highlight, defined below

-- ------------------------------------------------------------- palette
local Palette = {}
local defaults

local function saved()
    local stored = Prefs.table()
    stored.highlight_palette = stored.highlight_palette or {}
    return stored.highlight_palette
end

local function capture(class)
    if defaults then return end
    defaults = { hex = {}, name = {} }
    for id, hex in pairs(Blitbuffer.HIGHLIGHT_COLORS) do defaults.hex[id] = hex end
    for _i, entry in ipairs(class.highlight_colors) do defaults.name[entry[2]] = entry[1] end
end

-- Puts the saved names and colors into KOReader's own tables.
function Palette.apply(class)
    capture(class)
    local custom = saved()
    for _i, entry in ipairs(class.highlight_colors) do
        local id = entry[2]
        local mine = custom[id]
        entry[1] = (mine and mine.name) or defaults.name[id]
        Blitbuffer.HIGHLIGHT_COLORS[id] = (mine and mine.hex) or defaults.hex[id]
    end
end

function Palette.name(class, id)
    for _i, entry in ipairs(class.highlight_colors) do
        if entry[2] == id then return entry[1] end
    end
    return id
end

function Palette.hex(id)
    -- Gray has no entry of its own: KOReader draws it as a plain gray.
    return Blitbuffer.HIGHLIGHT_COLORS[id] or "#CCCCCC"
end

local function update(class, id, change)
    local custom = saved()
    local mine = custom[id] or {}
    change(mine)
    custom[id] = (mine.name or mine.hex) and mine or nil
    Palette.apply(class)
    try(function() G_reader_settings:flush() end)
end

function Palette.setName(class, id, name)
    name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    update(class, id, function(mine) mine.name = (name ~= "" and name ~= defaults.name[id]) and name or nil end)
end

function Palette.setHex(class, id, hex)
    update(class, id, function(mine) mine.hex = hex ~= defaults.hex[id] and hex or nil end)
end

function Palette.resetHex(class, id)
    update(class, id, function(mine) mine.hex = nil end)
end

-- Night mode turns the whole screen negative, colours too: a colour drawn
-- for a swatch is turned negative first, so it shows as itself (issue #20).
-- Only on colour screens; the hex itself (saved, edited) never changes.
local function shown(hex)
    local screen = Device.screen
    if not (screen and screen.night_mode and screen.isColorEnabled and screen:isColorEnabled()) then return hex end
    local r, g, b = tostring(hex):match("#?(%x%x)(%x%x)(%x%x)")
    if not r then return hex end
    return string.format("#%02X%02X%02X", 255 - tonumber(r, 16), 255 - tonumber(g, 16), 255 - tonumber(b, 16))
end

local function colorOf(hex)
    return Blitbuffer.colorFromString(shown(hex))
end

-- Dark swatches get a white check, light ones a black one (as drawn).
local function luminance(hex)
    hex = shown(hex)
    local r, g, b = tostring(hex):match("#?(%x%x)(%x%x)(%x%x)")
    if not r then return 1 end
    return (0.299 * tonumber(r, 16) + 0.587 * tonumber(g, 16) + 0.114 * tonumber(b, 16)) / 255
end

-- ----------------------------------------------------------- change it
local function applyChange(hl, index, field, value)
    local item = hl.ui.annotation.annotations[index]
    if not item then return end
    hl:writePdfAnnotation("delete", item)
    item[field] = value
    if hl.ui.paging then
        hl:writePdfAnnotation("save", item)
        if item.note then hl:writePdfAnnotation("content", item, item.note) end
    end
    UIManager:setDirty(hl.dialog, "ui")
    hl.ui:handleEvent(Event:new("AnnotationsModified", { item }))
end

-- ---------------------------------------------------------- the pieces
-- What a style does, shown on a word: Lighten a tinted band, Underline and
-- Strikethrough a line in the color, Invert white on black.
-- Styles added by patches or modified KOReader files (Wavy underline,
-- Crosshatch, Outline thick…) are guessed from their id and name: an
-- underline of the right kind (double, dashed, thick, fine), a strike, an
-- outline, or else a tinted band for the fills.
local function guessKind(id, name)
    local key = (tostring(id or "") .. " " .. tostring(name or "")):lower()
    if key:find("under") then return "underline", key end
    if key:find("strike") then return "strike", key end
    if key:find("outline") or key:find("frame") or key:find("box") then return "outline", key end
    return "band", key
end

local function lineWidgets(layers, kind_key, x, y, len, line, tint)
    if kind_key:find("thick") or kind_key:find("bold") then line = line * 2
    elseif kind_key:find("fine") or kind_key:find("thin") then line = math.max(1, floor(line / 2)) end
    local dashed = kind_key:find("dot") or kind_key:find("dash") or kind_key:find("wav")
    local function one(ly)
        if not dashed then
            table.insert(layers, { widget = BoardUI.rect(len, line, tint), x = x, y = ly })
            return
        end
        local seg = kind_key:find("dot") and line or px(5)
        local step = seg + math.max(2, px(3))
        local wave = kind_key:find("wav") and line or 0
        local i, at = 0, 0
        while at < len do
            table.insert(layers, { widget = BoardUI.rect(math.min(seg, len - at), line, tint), x = x + at, y = ly - ((i % 2 == 1) and wave or 0) })
            at, i = at + step, i + 1
        end
    end
    one(y)
    if kind_key:find("double") then one(y - line - math.max(2, px(2))) end
    return line
end

local function styleSample(id, w, h, hex, name)
    local invert = id == "invert"
    local word = BoardUI.text("Abc", { s = 20, b = true, col = invert and INK.white or INK.black })
    local tw, th = word:getSize().w, word:getSize().h
    local x, y = floor((w - tw) / 2), floor((h - th) / 2)
    local tint = colorOf(hex)
    local line = math.max(2, px(2.5))
    local layers = {}
    local kind, key = "stock", ""
    if not (invert or id == "lighten" or id == "underscore" or id == "strikeout") then
        kind, key = guessKind(id, name)
    end
    if invert then
        table.insert(layers, { widget = BoardUI.rect(tw + px(12), th, INK.black, px(3)), x = x - px(6), y = y })
    elseif id == "lighten" or kind == "band" then
        local light = key:find("hatch") or key:find("dot") or key:find("grid") or key:find("cross") or key:find("diag") or key:find("wav")
        table.insert(layers, { widget = BoardUI.rect(tw + px(10), th - px(2), tint, px(3)), x = x - px(5), y = y + px(1) })
        if kind == "band" and light then
            -- A pattern fill: the band, crossed by thin white lines.
            local gap_ = px(5)
            for ly = y + px(3), y + th - px(3), gap_ do
                table.insert(layers, { widget = BoardUI.rect(tw + px(10), 1, INK.white), x = x - px(5), y = ly })
            end
        end
    elseif kind == "outline" then
        local b = key:find("thick") and math.max(2, px(3)) or math.max(1, px(1.5))
        local ow, oh = tw + px(10), th
        local ox, oy = x - px(5), y
        table.insert(layers, { widget = BoardUI.rect(ow, b, tint), x = ox, y = oy })
        table.insert(layers, { widget = BoardUI.rect(ow, b, tint), x = ox, y = oy + oh - b })
        table.insert(layers, { widget = BoardUI.rect(b, oh, tint), x = ox, y = oy })
        table.insert(layers, { widget = BoardUI.rect(b, oh, tint), x = ox + ow - b, y = oy })
    end
    table.insert(layers, { widget = word, x = x, y = y })
    if id == "underscore" then
        table.insert(layers, { widget = BoardUI.rect(tw + px(4), line, tint), x = x - px(2), y = y + th - line - px(1) })
    elseif id == "strikeout" then
        table.insert(layers, { widget = BoardUI.rect(tw + px(8), line, tint), x = x - px(4), y = y + floor(th / 2) })
    elseif kind == "underline" then
        lineWidgets(layers, key, x - px(2), y + th - line - px(1), tw + px(4), line, tint)
    elseif kind == "strike" then
        lineWidgets(layers, key, x - px(4), y + floor(th / 2), tw + px(8), line, tint)
    end
    return BoardUI.overlay(w, h, layers)
end

local function styleTile(style, tw, th, selected, hex)
    local border = selected and math.max(2, px(2.5)) or math.max(1, px(1))
    local sample = styleSample(style[2], tw - 2 * border, px(42), hex, style[1])
    local name = BoardUI.text(style[1], { s = 12, b = selected, w = tw - px(8), align = "center", data = true })
    local inner = BoardUI.vstack({ w = tw - 2 * border, h = th - 2 * border, pad = { px(6), 0, px(4), 0 }, align = "center" },
        { sample, BoardUI.flex(px(2)), name })
    local box = BoardUI.box({ w = tw, h = th, radius = px(10), border = border, border_col = selected and INK.black or INK.g9, bg = INK.white }, inner)
    return BoardUI.hit(box, { kind = "style", id = style[2] })
end

-- The last slot of a style strip that does not hold every style: opens the
-- full list (Highlight.openStylePicker).
local function moreTile(tw, th, hidden, action, compact)
    local border = math.max(1, px(1))
    local glyph = BoardUI.icon("ellipsis", compact and px(20) or px(26), { sw = 3 })
    local items
    if compact then
        items = { BoardUI.flex(0), glyph, BoardUI.flex(0) }
    else
        local name = BoardUI.text(_("More…"), { s = 12, b = true, w = tw - px(8), align = "center" })
        local count = BoardUI.text("+" .. hidden, { s = 11, col = INK.g4, w = tw - px(8), align = "center" })
        items = { BoardUI.flex(0), glyph, BoardUI.space(nil, px(2)), name, count, BoardUI.flex(0) }
    end
    local inner = BoardUI.vstack({ w = tw - 2 * border, h = th - 2 * border, align = "center" }, items)
    local box = BoardUI.box({ w = tw, h = th, radius = px(10), border = border, border_col = INK.g6, bg = INK.white }, inner)
    return BoardUI.hit(box, action)
end
Highlight.moreTile = moreTile

-- Which styles a strip of `slots` shows, starting `offset` styles in. Every
-- style fits: all of them, no More. Else slots - 1 styles and a More tile.
-- `selected` (an index) is kept in view when the offset is nil.
-- Returns first, last, offset, more (true when there is a More tile), step.
function Highlight.styleWindow(count, slots, offset, selected)
    slots = math.max(2, slots)
    if count <= slots then return 1, count, 0, false, 0 end
    local shown = slots - 1
    local max_off = count - shown
    if offset == nil then
        offset = selected and (math.floor((selected - 1) / shown) * shown) or 0
    end
    offset = math.max(0, math.min(max_off, offset))
    return offset + 1, offset + shown, offset, true, shown
end

-- Every style, in a grid of tiles, paged with swipes or ‹ › when they do not
-- fit: what a strip's More tile opens.
--   o.styles    KOReader's list ({ name, id } each)
--   o.selected  the id marked, if any
--   o.hex       the color the samples are drawn in
--   o.title     the heading
--   o.on_pick   called with the id tapped (the picker closes first)
function Highlight.openStylePicker(o)
    local styles = o.styles or {}
    local page_index
    local picker
    picker = Panel:new{
        build = function(p, sw, sh)
            local w = math.min(px(520), sw - 2 * px(12))
            local pad = px(16)
            local iw = w - 2 * pad
            local cols = 4
            local gap = px(8)
            local tile_w = floor((iw - (cols - 1) * gap) / cols)
            local tile_h = px(78)
            local head_h, pager_h = px(44), px(44)
            local room = sh - 2 * px(24) - 2 * pad - head_h - px(10) - pager_h
            local rows_fit = math.max(1, floor((room + gap) / (tile_h + gap)))
            local per_page = rows_fit * cols
            local pages = math.max(1, math.ceil(#styles / per_page))
            if not page_index then
                page_index = 1
                for i, st in ipairs(styles) do
                    if st[2] == o.selected then page_index = floor((i - 1) / per_page) + 1 end
                end
            end
            page_index = math.max(1, math.min(pages, page_index))
            p.pages = pages
            local header = BoardUI.hstack({ w = iw, h = head_h }, {
                BoardUI.text(o.title or _("Style"), { s = 20, b = true }), BoardUI.flex(0),
                BoardUI.text(T(_("%1 styles"), #styles), { s = 13, col = INK.g4 }), BoardUI.space(px(8), 1),
                MenuUI.iconButton("x", { kind = "close" }),
            })
            local items = { header, BoardUI.space(nil, px(10)) }
            local first = (page_index - 1) * per_page + 1
            local last = math.min(#styles, page_index * per_page)
            local row = {}
            for i = first, last do
                local st = styles[i]
                table.insert(row, styleTile(st, tile_w, tile_h, st[2] == o.selected, o.hex))
                if #row == cols or i == last then
                    table.insert(items, BoardUI.hstack({ w = iw, gap = gap }, row))
                    if i ~= last then table.insert(items, BoardUI.space(nil, gap)) end
                    row = {}
                end
            end
            if pages > 1 then
                local function arrow(name, delta, on)
                    local glyph = BoardUI.icon(name, px(22), { sw = 2.5, col = on and "black" or "gb" })
                    local cell = BoardUI.hstack({ w = px(44), h = pager_h }, { BoardUI.flex(0), glyph, BoardUI.flex(0) })
                    return on and BoardUI.hit(cell, { kind = "page", delta = delta }) or cell
                end
                table.insert(items, BoardUI.hstack({ w = iw, h = pager_h }, {
                    BoardUI.flex(0), arrow("chevron-left", -1, page_index > 1),
                    BoardUI.text(T(_("%1 of %2"), page_index, pages), { s = 13, b = true }),
                    arrow("chevron-right", 1, page_index < pages), BoardUI.flex(0),
                }))
            else
                table.insert(items, BoardUI.space(nil, px(6)))
            end
            local content = BoardUI.vstack({ w = w, pad = pad }, items)
            local border = math.max(1, px(1.5))
            local ph = content:getSize().h + 2 * border
            local widget = BoardUI.box({ w = w, h = ph, radius = px(16), bg = INK.white, border = border, border_col = INK.g6 }, content)
            local x, y = floor((sw - w) / 2), floor((sh - ph) / 2)
            p.panel_rect = Geom:new{ x = x, y = y, w = w, h = ph }
            return BoardUI.overlay(sw, sh, { { widget = widget, x = x, y = y } })
        end,
        on_action = function(p, action)
            if action.kind == "style" then
                p:close()
                if o.on_pick then o.on_pick(action.id) end
            elseif action.kind == "page" then
                page_index = page_index + (action.delta or 0)
                p:refresh()
            end
        end,
        on_gesture = function(p, ges)
            if ges.ges ~= "swipe" or (p.pages or 1) < 2 then return end
            local before = page_index
            if ges.direction == "west" then page_index = math.min(p.pages, page_index + 1)
            elseif ges.direction == "east" then page_index = math.max(1, page_index - 1) end
            if page_index ~= before then p:refresh() end
            return true
        end,
    }
    picker:show()
    return picker
end

local function colorCell(class, id, cw, chh, selected, muted)
    local hex = Palette.hex(id)
    local d = px(32)
    local mark = selected and BoardUI.icon("check", px(18), { col = luminance(hex) > 0.6 and "black" or "white", sw = 3 }) or BoardUI.space(1, 1)
    local swatch = BoardUI.circle(d, { bg = colorOf(hex), border = math.max(1, px(1.25)), border_col = INK.black }, mark)
    local touch_w = px(46)
    local swatch_box = BoardUI.hit(BoardUI.hstack({ w = touch_w, h = chh }, { BoardUI.flex(0), swatch, BoardUI.flex(0) }),
        { kind = "color", id = id, hold = "wheel" })
    local name_w = cw - touch_w - px(8)
    local name = BoardUI.text(Palette.name(class, id), { s = 14, b = selected, col = muted and INK.g6 or INK.black, w = name_w, data = true })
    local name_box = BoardUI.hit(BoardUI.hstack({ w = name_w, h = chh }, { name, BoardUI.flex(0) }),
        { kind = "color", id = id, hold = "rename" })
    local border = selected and math.max(2, px(2.5)) or math.max(1, px(1))
    return BoardUI.box({ w = cw, h = chh, radius = px(10), border = border, border_col = selected and INK.black or INK.g9, bg = INK.white },
        BoardUI.hstack({ w = cw - 2 * border, h = chh - 2 * border, gap = 0 }, { BoardUI.space(px(4), 1), swatch_box, name_box }))
end

-- --------------------------------------------------------------- sheet
local function sheetPosition(hl, index, ph)
    local sh = Device.screen:getHeight()
    local where = G_reader_settings:readSetting("highlight_dialog_position", "center")
    local pad = px(8)
    if where == "top" then return pad end
    if where == "bottom" then return sh - ph - pad end
    if where == "gesture" then
        local fake = { getContentSize = function() return { h = ph } end }
        local ok, anchor, pop_down = pcall(hl._getDialogAnchor, hl, fake, index)
        if ok and anchor and anchor.y then
            local y = pop_down and anchor.y or (anchor.y - ph)
            return math.max(pad, math.min(sh - ph - pad, y))
        end
    end
    return floor((sh - ph) / 2)
end

-- Saves the selection as a highlight in the style and colour chosen for it.
-- KOReader's saveHighlight(true) first stretches the selection to whole
-- words and sentence ends, and does it by replacing the selection with the
-- stretched one, which has no style or colour: whenever the stretch changed
-- something (a selection starting or ending inside a word), the highlight
-- was saved in the default colour (yellow), whatever was picked. Here the
-- stretch is done first and keeps what was chosen; then the highlight is
-- saved as it is.
local KEEP = { "color", "drawer", "note", "datetime", "is_extended" }
function Highlight.saveChosen(hl)
    local sel = hl.selected_text
    if not (sel and sel.pos0 and sel.pos1) then return hl:saveHighlight(true) end
    local chosen = {}
    for _i, k in ipairs(KEEP) do chosen[k] = sel[k] end
    local stretched = false
    if hl.ui.rolling then
        local ok, ext = pcall(hl.ui.document.extendXPointersToSentenceSegment, hl.ui.document, sel.pos0, sel.pos1)
        if ok and type(ext) == "table" and ext.pos0 and ext.pos1 then
            for _i, k in ipairs(KEEP) do if ext[k] == nil then ext[k] = chosen[k] end end
            hl.selected_text = ext
            stretched = true
        end
    end
    local index = hl:saveHighlight(false)
    -- Whatever happened inside, the saved highlight carries the choice.
    local item = index and hl.ui.annotation.annotations[index]
    if item and ((chosen.color and item.color ~= chosen.color) or (chosen.drawer and item.drawer ~= chosen.drawer)) then
        item.color = chosen.color or item.color
        item.drawer = chosen.drawer or item.drawer
        UIManager:setDirty(hl.dialog, "ui")
    end
    require("logger").dbg("Aleph: new highlight", chosen.drawer, chosen.color, stretched and "(stretched)" or "",
        "saved as", item and item.drawer, item and item.color)
    return index
end

-- The sheet is kept in one table, `c`: hl (the reader's highlight module),
-- index (which highlight), opts, class and styles (KOReader's), what is shown
-- (show_style, show_color), the window on the styles when there are more than
-- four (style_offset, style_step), and finished (a new highlight was saved).
local function sheetItem(c)
    local hl, index, opts = c.hl, c.index, c.opts
    if opts.new then return hl.selected_text end
    return hl.ui.annotation.annotations[index]
end

local function sheetFinish(c)
    local hl, opts = c.hl, c.opts
    if c.finished then return end
    c.finished = true
    local made = Highlight.saveChosen(hl)
    hl:clear()
    if opts.caller_callback then opts.caller_callback(made) end
end

local function sheetChange(c, field, value)
    local hl, index, opts = c.hl, c.index, c.opts
    if opts.new then sheetItem(c)[field] = value else applyChange(hl, index, field, value) end
end

local function sheetBuild(c, p, sw, sh)
    local hl, index, opts, class, styles, show_style, show_color = c.hl, c.index, c.opts, c.class, c.styles, c.show_style, c.show_color
    local it = sheetItem(c)
    if not it then p:close(); return BoardUI.overlay(sw, sh, {}) end
    local w = math.min(px(500), sw - 2 * px(12))
    local pad = px(16)
    local iw = w - 2 * pad
    local drawer = it.drawer or hl.view.highlight.saved_drawer
    local color_id = it.color or hl.view.highlight.saved_color
    local muted = drawer == "invert"
    local header = BoardUI.hstack({ w = iw, h = px(44) }, {
        BoardUI.text(opts.new and _("New highlight") or _("Highlight"), { s = 20, b = true }), BoardUI.flex(0), MenuUI.iconButton("x", { kind = "close" }),
    })
    local function label(str) return BoardUI.text(str, { s = 13, b = true, col = INK.g4, w = iw }) end
    -- Styles.
    -- Four slots. More styles than that (a patch or a modified
    -- KOReader adds them): three at a time, swipe the sheet sideways
    -- for the next ones, the fourth slot opens them all.
    local gap = px(8)
    local tile_w = floor((iw - 3 * gap) / 4)
    local tiles = {}
    local selected_at
    for i, style in ipairs(styles) do if style[2] == drawer then selected_at = i end end
    local first, last, off, more, step = Highlight.styleWindow(#styles, 4, c.style_offset, selected_at)
    c.style_offset, c.style_step = off, step
    for i = first, last do
        local style = styles[i]
        table.insert(tiles, styleTile(style, tile_w, px(78), drawer == style[2], Palette.hex(color_id)))
    end
    if more then
        table.insert(tiles, moreTile(tile_w, px(78), #styles - (last - first + 1), { kind = "style-more" }))
    end
    -- Colors, three to a row.
    local cols = 3
    local cgap = px(8)
    local cw = floor((iw - (cols - 1) * cgap) / cols)
    local rows = {}
    local row = {}
    for _i, entry in ipairs(class.highlight_colors) do
        table.insert(row, colorCell(class, entry[2], cw, px(50), entry[2] == color_id, muted))
        if #row == cols then
            table.insert(rows, BoardUI.hstack({ w = iw, gap = cgap }, row))
            row = {}
        end
    end
    if #row > 0 then table.insert(rows, BoardUI.hstack({ w = iw, gap = cgap }, row)) end
    local items = { header, BoardUI.space(nil, px(6)) }
    if show_style then
        if c.style_step > 0 then
            table.insert(items, BoardUI.hstack({ w = iw }, {
                BoardUI.text(_("Style"), { s = 13, b = true, col = INK.g4 }), BoardUI.flex(px(8)),
                BoardUI.text(T(_("%1–%2 of %3 · swipe for more"), first, last, #styles), { s = 12, col = INK.g4 }),
            }))
        else
            table.insert(items, label(_("Style")))
        end
        table.insert(items, BoardUI.space(nil, px(6)))
        table.insert(items, BoardUI.hstack({ w = iw, gap = gap }, tiles))
    end
    if show_color then
        if show_style then table.insert(items, BoardUI.space(nil, px(14))) end
        table.insert(items, label(_("Color")))
        for _i, r in ipairs(rows) do
            table.insert(items, BoardUI.space(nil, px(8)))
            table.insert(items, r)
        end
        table.insert(items, BoardUI.space(nil, px(12)))
        table.insert(items, BoardUI.text(
            (muted and show_style) and _("Invert has no color. Hold a name to rename it, a swatch to change it.")
                or _("Hold a name to rename it. Hold a swatch to change the color."),
            { s = 12, col = INK.g4, w = iw, lines = 2 }))
    end
    if opts.new then
        table.insert(items, BoardUI.space(nil, px(12)))
        table.insert(items, MenuUI.pill(_("Highlight"), { kind = "dark", w = iw, h = 48, s = 16, action = { kind = "done" } }))
    end
    local content = BoardUI.vstack({ w = w, pad = pad }, items)
    local border = math.max(1, px(1.5))
    local ph = content:getSize().h + 2 * border
    local widget = BoardUI.box({ w = w, h = ph, radius = px(16), bg = INK.white, border = border, border_col = INK.g6 }, content)
    local x, y = floor((sw - w) / 2), sheetPosition(hl, index, ph)
    p.panel_rect = Geom:new{ x = x, y = y, w = w, h = ph }
    return BoardUI.overlay(sw, sh, { { widget = widget, x = x, y = y } })
end

local function sheetAction(c, p, action)
    local hl, styles = c.hl, c.styles
    if action.kind == "style" then
        sheetChange(c, "drawer", action.id)
        p:refresh()
    elseif action.kind == "style-more" then
        local it = sheetItem(c)
        Highlight.openStylePicker{
            styles = styles,
            selected = it and (it.drawer or hl.view.highlight.saved_drawer),
            hex = Palette.hex(it and it.color or hl.view.highlight.saved_color),
            title = _("Highlight style"),
            on_pick = function(id)
                sheetChange(c, "drawer", id)
                c.style_offset = nil -- show the one picked
                p:refresh()
            end,
        }
    elseif action.kind == "color" then
        sheetChange(c, "color", action.id)
        p:refresh()
    elseif action.kind == "done" then
        p:close()
    end
end

-- A swipe across the sheet: the next or the previous styles.
local function sheetSwipe(c, p, ges)
    local styles, show_style = c.styles, c.show_style
    if not show_style or c.style_step == 0 or ges.ges ~= "swipe" then return end
    local max_off = #styles - c.style_step
    local before = c.style_offset
    if ges.direction == "west" then c.style_offset = math.min(max_off, c.style_offset + c.style_step)
    elseif ges.direction == "east" then c.style_offset = math.max(0, c.style_offset - c.style_step)
    else return end
    if c.style_offset ~= before then p:refresh() end
    return true
end

-- A hold on a colour: its name to rename it, its swatch to change it.
local function sheetHold(c, p, action)
    local hl, class = c.hl, c.class
    if action.kind ~= "color" then return end
    local id = action.id
    if action.hold == "rename" then
        require("aleph_input").prompt{
            title = _("Rename color"), text = Palette.name(class, id), ok_label = _("Save"),
            on_ok = function(text)
                Palette.setName(class, id, text)
                p:refresh()
            end,
        }
    else
        require("aleph_color_wheel").open{
            title = Palette.name(class, id), hex = Palette.hex(id),
            on_use = function(hex)
                Palette.setHex(class, id, hex)
                UIManager:setDirty(hl.dialog, "ui")
                p:refresh()
            end,
            on_reset = function()
                Palette.resetHex(class, id)
                UIManager:setDirty(hl.dialog, "ui")
                p:refresh()
            end,
        }
    end
end

-- opts.new: the highlight is being made (KOReader's "Highlight prompt" setting):
-- the sheet edits the selection, and closing it makes the highlight, as
-- KOReader's own prompts do. opts.only: "style" or "color" to show just that.
function Highlight.openSheet(hl, index, opts)
    if require("aleph_rerender").block("highlight") then return nil end
    opts = opts or {}
    local class = require("apps/reader/modules/readerhighlight")
    local c = { hl = hl, index = index, opts = opts, class = class, style_step = 0, finished = false }
    if not sheetItem(c) then return end
    c.styles = class.getHighlightStyles()
    c.show_style, c.show_color = opts.only ~= "color", opts.only ~= "style"
    local panel = Panel:new{
        build = function(p, sw, sh) return sheetBuild(c, p, sw, sh) end,
        on_action = function(p, action) return sheetAction(c, p, action) end,
        on_gesture = function(p, ges) return sheetSwipe(c, p, ges) end,
        on_close = function()
            if opts.new then sheetFinish(c) end
        end,
        on_hold = function(p, action) return sheetHold(c, p, action) end,
    }
    panel:show()
    return panel
end


-- ------------------------------------------------------ the highlight menu
-- KOReader's menu for an existing highlight (tap one in the text): delete,
-- style and color, note, details, more, and the four arrows that move the
-- ends of the highlight. Same actions, in the board's style. Tap an arrow to
-- move by the current step (a word or a letter); hold one to switch the step
-- and move a letter, as KOReader does.
-- The Pin button the pins add to KOReader's text menu, if they did.
function Highlight.pinButton(hl)
    local buttons = hl._highlight_buttons
    return type(buttons) == "table" and buttons["13_aleph_pin"] or nil
end

-- "Pin" or "Unpin" for the page a highlight is on, as that button says.
function Highlight.pinLabel(hl, it)
    local make = Highlight.pinButton(hl)
    local saved = hl.selected_text
    hl.selected_text = it
    local ok, button = pcall(make, hl)
    hl.selected_text = saved
    return ok and type(button) == "table" and button.text or _("Pin")
end

-- Pins (or unpins) the page of a highlight, through that same button.
function Highlight.pin(hl, it)
    local make = Highlight.pinButton(hl)
    if not make then return end
    hl.selected_text = require("util").tableDeepCopy(it)
    local ok, button = pcall(make, hl)
    if ok and type(button) == "table" and button.callback then
        local done, err = pcall(button.callback)
        if not done then require("logger").warn("Aleph: pin from highlight failed:", err) end
    end
    hl.selected_text = nil
end

-- Aleph modification, 2026-11-21: what a highlight's menu shows is the
-- reader's choice (Settings > Reader > Highlight menu; aleph_hlmenu_page.lua):
-- 4 to 7 buttons, always with More, in this order, and 4 to 9 colours.
-- A tool is one of KOReader's text buttons (by its name, without the number
-- KOReader sorts them by), shown only when KOReader has it; `koreader` names
-- KOReader's button a built-in one stands for, left out of More with it.
local MENU_BUTTONS = {
    { id = "style", icon = "palette", label = function() return _("Style") end },
    { id = "dictionary", icon = "book-open-text", tool = true, label = function() return _("Dictionary") end },
    { id = "search", icon = "search", tool = true, label = function() return _("Search") end },
    { id = "note", icon = "pen-line", koreader = "add_note", label = function() return _("Note") end },
    { id = "pin", icon = "pin", koreader = "aleph_pin", label = function() return _("Pin") end },
    { id = "details", icon = "info", label = function() return _("Details") end },
    { id = "copy", icon = "files", tool = true, label = function() return _("Copy") end },
    { id = "wikipedia", icon = "wikipedia", tool = true, label = function() return _("Wikipedia") end },
    { id = "translate", icon = "arrow-left-right", tool = true, label = function() return _("Translate") end },
    { id = "aleph_xray", icon = "sparkles", tool = true, label = function() return _("X-Ray") end },
    { id = "delete", icon = "trash", label = function() return _("Delete") end },
    { id = "more", icon = "ellipsis", fixed = true, label = function() return _("More") end },
}
local MENU_BY_ID = {}
for _i, b in ipairs(MENU_BUTTONS) do MENU_BY_ID[b.id] = b end
Highlight.MENU_BUTTONS = MENU_BUTTONS
Highlight.MENU_MIN, Highlight.MENU_MAX_BUTTONS, Highlight.MENU_MAX_COLOURS = 4, 7, 9
local DEFAULT_MENU = { "style", "dictionary", "search", "note", "pin", "delete", "more" }

-- The buttons chosen, in MENU_BUTTONS' order, More always among them.
function Highlight.menuButtons()
    local stored = Prefs.get().hl_menu_buttons
    local on = {}
    if type(stored) == "table" and #stored > 0 then
        for _i, id in ipairs(stored) do if MENU_BY_ID[id] then on[id] = true end end
    else
        for _i, id in ipairs(DEFAULT_MENU) do on[id] = true end
    end
    on.more = true
    local out = {}
    for _i, b in ipairs(MENU_BUTTONS) do
        if on[b.id] and #out < Highlight.MENU_MAX_BUTTONS then out[#out + 1] = b.id end
    end
    if out[#out] ~= "more" then out[#out] = "more" end
    return out
end

-- Turns a button on or off; false and why when the limits forbid it.
function Highlight.setMenuButton(id, on)
    local def = MENU_BY_ID[id]
    if not def or def.fixed then return false end
    local list = Highlight.menuButtons()
    local has = {}
    for _i, x in ipairs(list) do has[x] = true end
    if on and not has[id] then
        if #list >= Highlight.MENU_MAX_BUTTONS then return false, "max" end
        has[id] = true
    elseif not on and has[id] then
        if #list <= Highlight.MENU_MIN then return false, "min" end
        has[id] = nil
    end
    local out = {}
    for _i, b in ipairs(MENU_BUTTONS) do if has[b.id] then out[#out + 1] = b.id end end
    Prefs.set("hl_menu_buttons", out)
    return true
end

-- The colours shown, in KOReader's order (up to nine).
function Highlight.menuColours(class)
    local off = Prefs.get().hl_menu_colours_off
    off = type(off) == "table" and off or {}
    local out = {}
    for _i, entry in ipairs(class and class.highlight_colors or {}) do
        if not off[entry[2]] and #out < Highlight.MENU_MAX_COLOURS then out[#out + 1] = entry[2] end
    end
    return out
end

function Highlight.setMenuColour(class, id, on)
    local off = {}
    local stored = Prefs.get().hl_menu_colours_off
    for k, v in pairs(type(stored) == "table" and stored or {}) do off[k] = v end
    local shown = #Highlight.menuColours(class)
    local is_on = not off[id]
    if on and not is_on then
        if shown >= Highlight.MENU_MAX_COLOURS then return false, "max" end
        off[id] = nil
    elseif not on and is_on then
        if shown <= Highlight.MENU_MIN then return false, "min" end
        off[id] = true
    end
    Prefs.set("hl_menu_colours_off", next(off) and off or nil)
    return true
end

function Highlight.resetMenu()
    Prefs.set("hl_menu_buttons", nil)
    Prefs.set("hl_menu_colours_off", nil)
    Prefs.set("hl_menu_colour_names", nil)
    Prefs.set("bm_colour_names", nil) -- 1.4.40: back to "on for black-and-white screens"
end

local function toolName(key) return (tostring(key):gsub("^[%d_]+", "")) end

local function findTool(hl, name)
    local buttons = hl._highlight_buttons
    if type(buttons) ~= "table" then return nil end
    for key, make in pairs(buttons) do
        if toolName(key) == name then return make end
    end
end

-- The button KOReader would show for this highlight, made as its menu
-- makes it (with the highlight as the selected text).
local function makeTool(hl, it, index, name)
    local make = findTool(hl, name)
    if not make then return nil end
    local before = hl.selected_text
    hl.selected_text = require("util").tableDeepCopy(it)
    local ok, button = pcall(make, hl, index)
    hl.selected_text = before
    if ok and type(button) == "table" then return button end
end

function Highlight.toolLabel(hl, it, name)
    local button = makeTool(hl, it, nil, name)
    if not button then return nil end
    if button.show_in_highlight_dialog_func and not button.show_in_highlight_dialog_func() then return nil end
    return button.text or (button.text_func and button.text_func()) or nil
end

function Highlight.runTool(hl, it, index, name)
    hl.selected_text = require("util").tableDeepCopy(it)
    local make = findTool(hl, name)
    if not make then return end
    local ok, button = pcall(make, hl, index)
    if ok and type(button) == "table" and button.callback then
        local done, err = pcall(button.callback)
        if not done then require("logger").warn("Aleph: highlight " .. tostring(name) .. " failed:", err) end
    end
end

-- Left out of More from a highlight: what its row has already.
Highlight.inRow = function(key)
    local name = toolName(key)
    for _i, id in ipairs(Highlight.menuButtons()) do
        local def = MENU_BY_ID[id]
        if (def.tool and def.id == name) or def.koreader == name then return true end
    end
    return false
end

local function colourScreen()
    local ok, on = pcall(function() return Device.screen:isColorEnabled() end)
    return ok and on
end

-- The menu is kept in one table, `c`: hl (the reader's highlight module),
-- index (which highlight), and by_letter (the arrows move by a letter, not a word).
-- c.selection: text selected, not yet a highlight (Aleph 1.4.2); then the
-- item is the selection itself.
local function actionsItem(c)
    if c.selection then return c.hl.selected_text end
    return c.hl.ui.annotation.annotations[c.index]
end

-- Aleph 1.4.2: the buttons for selected text are the highlight menu's own
-- (Settings > Reader > Highlight menu), with Highlight in place of Delete,
-- Details left out (there is nothing saved yet), Highlight first and More
-- last, at most seven.
function Highlight.selectionButtons()
    local out = { "highlight" }
    for _i, id in ipairs(Highlight.menuButtons()) do
        if id ~= "delete" and id ~= "details" and id ~= "more" then out[#out + 1] = id end
    end
    while #out > Highlight.MENU_MAX_BUTTONS - 1 do table.remove(out) end
    out[#out + 1] = "more"
    return out
end

local function actionsBuild(c, p, sw, sh)
    local hl, index = c.hl, c.index
    local it = actionsItem(c)
    if not it then p:close(); return BoardUI.overlay(sw, sh, {}) end
    local pad = px(12)
    local movable = not it.text_edited
    -- The actions chosen (Settings > Reader > Highlight menu), each an icon
    -- over its name. KOReader's own buttons (Dictionary, Search, Copy…) and
    -- Pin are shown only when there; More has everything else.
    local actions = {}
    local ids = c.selection and Highlight.selectionButtons() or Highlight.menuButtons()
    for _i, id in ipairs(ids) do
        local def = MENU_BY_ID[id]
        if id == "highlight" then
            actions[#actions + 1] = { "highlighter", _("Highlight"), "highlight" }
        elseif def.tool then
            local label = Highlight.toolLabel(hl, it, id)
            if label then actions[#actions + 1] = { def.icon, label, "tool", id } end
        elseif id == "pin" then
            if Highlight.pinButton(hl) then actions[#actions + 1] = { "pin", c.selection and _("Pin") or Highlight.pinLabel(hl, it), "pin" } end
        else
            actions[#actions + 1] = { def.icon, def.label(), id }
        end
    end
    local colours = colourScreen() and Highlight.menuColours(hl) or {}
    -- As wide as its rows need (a button 76 wide, a colour 54), within the
    -- screen.
    local names = Prefs.is("hl_menu_colour_names")
    local need = math.max(px(360), #actions * px(76), #colours * (names and px(64) or px(54)))
    local w = math.min(need + 2 * pad, sw - 2 * px(12))
    local iw = w - 2 * pad
    local n = #actions
    local gap = px(6)
    local cw = floor((iw - (n - 1) * gap) / n)
    local ch = px(58)
    local fs = n >= 7 and 11 or 12
    local border = math.max(1, px(1.25))
    local cells = {}
    for i, a in ipairs(actions) do
        local this_w = i == n and (iw - (n - 1) * (cw + gap)) or cw
        local inner = BoardUI.vstack({ w = this_w - 2 * border, h = ch - 2 * border, align = "center" }, {
            BoardUI.flex(0), BoardUI.icon(a[1], px(20), { sw = 2.25 }), BoardUI.space(nil, px(4)),
            BoardUI.text(a[2], { s = BoardUI.fitSize(a[2], { s = fs, b = true }, this_w - px(6), 9), b = true, w = this_w - px(4), align = "center", data = true }), BoardUI.flex(0),
        })
        table.insert(cells, BoardUI.hit(BoardUI.box({ w = this_w, h = ch, radius = px(12), border = border, border_col = INK.g6, bg = INK.white }, inner),
            { kind = a[3], key = a[4] }))
    end
    local items = {}
    -- On a colour screen: every highlight colour, in KOReader's order, as
    -- circles without names (the current one checked); a tap recolours it.
    if #colours > 0 then
        local colw = floor(iw / math.max(1, #colours))
        local d = math.min(px(40), colw - px(8))
        local circles = {}
        for _i, id in ipairs(colours) do
            local hex = Palette.hex(id)
            local on = it.color == id
            local mark = on and BoardUI.icon("check", px(18), { col = luminance(hex) > 0.6 and "black" or "white", sw = 3 }) or BoardUI.space(1, 1)
            local circ = BoardUI.circle(d, { bg = colorOf(hex), border = on and math.max(2, px(2.5)) or border,
                border_col = on and INK.black or INK.g6 }, mark)
            local cell = BoardUI.hstack({ w = colw, h = d + px(8) }, { BoardUI.flex(0), circ, BoardUI.flex(0) })
            -- Its name under it (Settings > Reader > Highlight menu > Names
            -- of the colours): smaller when long, down to 9; left out when
            -- even that does not fit.
            if names then
                local name = Palette.name(hl, id)
                local room = colw - px(4)
                local size = BoardUI.fitSize(name, { s = 11, b = on }, room, 9)
                local label = BoardUI.text(name, { s = size, b = on, data = true })
                local fits = label:getSize().w <= room
                if label.free then label:free() end
                cell = BoardUI.vstack({ w = colw, align = "center" }, {
                    cell,
                    fits and BoardUI.text(name, { s = size, b = on, w = room, align = "center", data = true }) or BoardUI.space(nil, px(14)),
                })
            end
            table.insert(circles, BoardUI.hit(cell, { kind = "color", id = id }))
        end
        table.insert(items, BoardUI.hstack({ w = iw }, circles))
        table.insert(items, BoardUI.space(nil, px(10)))
    end
    table.insert(items, BoardUI.hstack({ w = iw, gap = gap }, cells))
    -- The arrows (Settings > Reader > Arrows in the highlight menu, off
    -- unless turned on; the posts at the ends move a highlight too): start
    -- and end, each earlier or later, with the step (a word or a letter)
    -- between them, all on one line.
    if Prefs.is("highlight_arrows") and not c.selection then
        local function arrow(side, dir)
            local name = dir < 0 and "chevron-left" or "chevron-right"
            local aw, ah = px(42), px(36)
            local box = BoardUI.box({ w = aw, h = ah, radius = px(10), border = border, border_col = movable and INK.g6 or INK.gd, bg = INK.white },
                BoardUI.hstack({ w = aw - 2 * border, h = ah - 2 * border }, { BoardUI.flex(0),
                    BoardUI.icon(name, px(18), { col = movable and "black" or "gb", sw = 2.5 }), BoardUI.flex(0) }))
            return movable and BoardUI.hit(box, { kind = "move", side = side, dir = dir }) or box
        end
        local function lab(str) return BoardUI.text(str, { s = 12, b = true, col = INK.g4 }) end
        table.insert(items, BoardUI.space(nil, px(10)))
        table.insert(items, BoardUI.hstack({ w = iw, gap = px(6) }, {
            lab(_("Start")), arrow(0, -1), arrow(0, 1), BoardUI.flex(0),
            MenuUI.pill(c.by_letter and _("Letter") or _("Word"), { kind = "outline", h = 32, s = 12, pad_x = 12, action = { kind = "step" } }),
            BoardUI.flex(0),
            arrow(1, -1), arrow(1, 1), lab(_("End")),
        }))
        if not movable then
            table.insert(items, BoardUI.space(nil, px(8)))
            table.insert(items, BoardUI.text(_("The text of this highlight was edited, so its ends cannot be moved."), { s = 12, col = INK.g4, w = iw, lines = 2 }))
        end
    end
    local content = BoardUI.vstack({ w = w, pad = pad }, items)
    local b2 = math.max(1, px(1.5))
    local ph = content:getSize().h + 2 * b2
    local widget = BoardUI.box({ w = w, h = ph, radius = px(16), bg = INK.white, border = b2, border_col = INK.g6 }, content)
    local x, y = floor((sw - w) / 2), placeAway(hl, index, ph) or sheetPosition(hl, index, ph)
    p.panel_rect = Geom:new{ x = x, y = y, w = w, h = ph }
    return BoardUI.overlay(sw, sh, { { widget = widget, x = x, y = y } })
end

-- Aleph 1.4.2: the buttons of the menu for selected text. A colour saves the
-- highlight in it (in the style used last) and opens the new highlight's
-- menu, where its colour and style can still be changed; Highlight saves it
-- as KOReader's Highlight does; Style opens the style and colour sheet,
-- which saves it when closed; the rest are KOReader's own buttons.
local function selectionSave(c, p, color)
    local hl = c.hl
    local sel = hl.selected_text
    if not (sel and sel.pos0 and sel.pos1) then p:close(); return end
    p:closeQuiet()
    if hl.highlight_dialog == p then hl.highlight_dialog = nil end
    if color then
        sel.color = color
        sel.drawer = sel.drawer or hl.view.highlight.saved_drawer
    end
    local ok, index = pcall(Highlight.saveChosen, hl)
    if not ok then require("logger").warn("Aleph: saving the highlight failed:", index); index = nil end
    pcall(hl.clear, hl)
    if color and index and hl.ui.annotation.annotations[index] then
        UIManager:nextTick(function() Highlight.openActions(hl, index) end)
    end
end

local function selectionAction(c, p, action)
    local hl = c.hl
    local k = action.kind
    if k == "color" then
        if action.id then selectionSave(c, p, action.id) end
    elseif k == "highlight" then
        -- KOReader's own Highlight button when there (it follows the
        -- Highlight prompt setting); otherwise saved here.
        local make = findTool(hl, "highlight")
        local ok, button = false, nil
        if make then ok, button = pcall(make, hl) end
        if ok and type(button) == "table" and button.callback then
            local done, err = pcall(button.callback)
            if not done then require("logger").warn("Aleph: highlight failed:", err) end
        else
            selectionSave(c, p, nil)
        end
    elseif k == "style" then
        p:closeQuiet()
        if hl.highlight_dialog == p then hl.highlight_dialog = nil end
        Highlight.openSheet(hl, nil, { new = true })
    elseif k == "more" then
        p:closeQuiet()
        if hl.highlight_dialog == p then hl.highlight_dialog = nil end
        Highlight.openSelectionMore(hl)
    else
        -- KOReader's buttons close the menu themselves (it is their
        -- highlight_dialog), as in its own menu.
        local name = k == "tool" and action.key or k == "note" and "add_note" or k == "pin" and "aleph_pin" or nil
        local make = name and findTool(hl, name)
        if not make then return end
        local ok, button = pcall(make, hl)
        if ok and type(button) == "table" and button.callback then
            local done, err = pcall(button.callback)
            if not done then require("logger").warn("Aleph: " .. tostring(name) .. " failed:", err) end
        end
    end
end

local function actionsAction(c, p, action)
    if c.selection then return selectionAction(c, p, action) end
    local hl, index, util = c.hl, c.index, c.util
    local k = action.kind
    if k == "delete" then p:close(); hl:deleteHighlight(index)
    elseif k == "style" then p:close(); Highlight.openSheet(hl, index)
    elseif k == "note" then p:close(); hl:editNote(index)
    elseif k == "details" then p:close(); hl.ui.bookmark:showBookmarkDetails(index)
    elseif k == "pin" then
        local it = actionsItem(c)
        p:close()
        if it then Highlight.pin(hl, it) end
    elseif k == "more" then
        local it = actionsItem(c)
        p:close()
        if it then
            hl.selected_text = util.tableDeepCopy(it)
            hl:onShowHighlightMenu(index)
        end
    elseif k == "tool" then
        local it = actionsItem(c)
        p:close()
        if it then Highlight.runTool(hl, it, index, action.key) end
    elseif k == "color" then
        if action.id then applyChange(hl, index, "color", action.id); p:refresh() end
    elseif k == "move" then hl:updateHighlight(index, action.side, action.dir, c.by_letter)
    elseif k == "step" then c.by_letter = not c.by_letter; p:refresh()
    end
end

-- A hold on an arrow moves that end by one letter.
local function actionsHold(c, p, action)
    local hl, index = c.hl, c.index
    if action.kind == "move" and not c.selection then
        c.by_letter = not c.by_letter
        hl:updateHighlight(index, action.side, action.dir, true)
        p:refresh()
    end
end

function Highlight.openActions(hl, index)
    local c = { hl = hl, index = index, util = require("util"), by_letter = false }
    if not actionsItem(c) then return end
    local panel = Panel:new{
        build = function(p, sw, sh) return actionsBuild(c, p, sw, sh) end,
        on_action = function(p, action) return actionsAction(c, p, action) end,
        on_hold = function(p, action) return actionsHold(c, p, action) end,
    }
    -- Posts at both ends of the highlight; dragging one hides this menu so
    -- the text is in view, and the menu returns when the finger lifts.
    Handles.attach(hl, panel, index, function() Highlight.openActions(hl, index) end)
    panel:show()
    return panel
end


-- Aleph 1.4.2: the menu for selected text, like a highlight's: the colours
-- (on colour screens), then a row of buttons with Highlight and Style. More
-- opens the full list of KOReader's buttons (with Back to this menu).
function Highlight.openSelection(hl)
    -- 1.5.8: not while the book re-renders; the selection is let go (KOReader
    -- does not reload the book while text is selected).
    if require("aleph_rerender").block("selection") then
        pcall(function() if hl.hold_pos or hl.selected_text then hl:clear() end end)
        return nil
    end
    local c = { hl = hl, selection = true, util = require("util"), by_letter = false }
    if not (hl.selected_text and hl.selected_text.pos0 and hl.selected_text.pos1) then return false end
    local panel = Panel:new{
        build = function(p, sw, sh) return actionsBuild(c, p, sw, sh) end,
        on_action = function(p, action) return actionsAction(c, p, action) end,
        on_hold = function(p, action) return actionsHold(c, p, action) end,
        -- A tap outside: KOReader's own behaviour for this dialog.
        on_close = function()
            if hl.highlight_dialog then hl.highlight_dialog = nil end
            if hl.hold_pos then hl:clear() end
        end,
    }
    hl.highlight_dialog = panel
    Handles.attach(hl, panel, nil, function() Highlight.openSelection(hl) end)
    panel:show()
    return panel
end

-- The full list for selected text, from the menu's More.
function Highlight.openSelectionMore(hl)
    hl._aleph_full_menu = true
    local ok, err = pcall(hl.onShowHighlightMenu, hl, nil)
    hl._aleph_full_menu = nil
    if not ok then require("logger").warn("Aleph: selection menu failed:", err) end
end

-- ------------------------------------------------- the selection / More menu
-- KOReader's menu for selected text and, from a highlight's More, the same
-- list: Extend, Highlight, Copy, Add note, Wikipedia, Dictionary, Translate,
-- Search and whatever plugins add. Same buttons, two to a row, each with an
-- icon.
local MENU_ICONS = {
    ["01_select"] = "arrow-right", ["02_highlight"] = "highlighter", ["03_copy"] = "files", ["04_add_note"] = "pen-line",
    ["05_wikipedia"] = "wikipedia", ["06_dictionary"] = "book-open-text", ["07_translate"] = "arrow-left-right",
    ["08_share_text"] = "corner-up-right", ["09_view_html"] = "scroll-text", ["10_user_dict"] = "book-marked",
    ["11_follow_link"] = "arrow-up-right", ["12_search"] = "search", ["12_generate_qr_code"] = "layout-grid",
    ["12_0_make_handmade_toc_item"] = "list-ordered", ["13_aleph_pin"] = "pin", ["14_aleph_xray"] = "sparkles",
    ["aleph_details"] = "info",
}

local function buttonEnabled(b)
    if b.enabled_func then return b.enabled_func() ~= false end
    return b.enabled ~= false
end

function Highlight.openMenu(hl, index, entries, opts)
    local panel
    panel = Panel:new{
        build = function(p, sw, sh)
            local w = math.min(px(500), sw - 2 * px(12))
            local pad = px(14)
            local iw = w - 2 * pad
            local gap = px(8)
            local cw = floor((iw - gap) / 2)
            local ch = px(52)
            local border = math.max(1, px(1.25))
            local rows, row = {}, {}
            local function flush()
                if #row == 0 then return end
                if #row == 1 then table.insert(row, BoardUI.space(cw, ch)) end
                if #rows > 0 then table.insert(rows, BoardUI.space(nil, gap)) end
                table.insert(rows, BoardUI.hstack({ w = iw, gap = gap }, row))
                row = {}
            end
            for i, e in ipairs(entries) do
                local b = e.button
                local on = buttonEnabled(b)
                local label = b.text or (b.text_func and b.text_func()) or ""
                local name = MENU_ICONS[e.id]
                local items = {}
                if name then table.insert(items, BoardUI.icon(name, px(20), { col = on and "black" or "gb", sw = 2.25 })) end
                table.insert(items, BoardUI.text(label, { s = 14, b = true, col = on and INK.black or INK.gb, w = cw - 2 * px(10) - (name and px(28) or 0), data = true }))
                local inner = BoardUI.hstack({ w = cw - 2 * border, h = ch - 2 * border }, {
                    BoardUI.flex(0), BoardUI.hstack({ gap = px(8) }, items), BoardUI.flex(0) })
                local box = BoardUI.box({ w = cw, h = ch, radius = px(12), border = border, border_col = on and INK.g6 or INK.gd, bg = INK.white }, inner)
                table.insert(row, on and BoardUI.hit(box, { kind = "button", i = i }) or box)
                if #row == 2 then flush() end
            end
            flush()
            -- From a highlight's More (or, 1.4.2, the selection menu's): a
            -- way back to that menu.
            if (index and hl.ui.annotation.annotations[index]) or (not index and opts and opts.back) then
                local back = BoardUI.hstack({ h = px(32), gap = px(4) }, {
                    BoardUI.icon("chevron-left", px(18), { sw = 2.5 }),
                    BoardUI.text(_("Back"), { s = 14, b = true }),
                })
                table.insert(rows, 1, BoardUI.space(nil, px(6)))
                table.insert(rows, 1, BoardUI.hstack({ w = iw }, { BoardUI.hit(back, { kind = "back" }), BoardUI.flex(0) }))
            end
            local content = BoardUI.vstack({ w = w, pad = pad }, rows)
            local b2 = math.max(1, px(1.5))
            local ph = content:getSize().h + 2 * b2
            local widget = BoardUI.box({ w = w, h = ph, radius = px(16), bg = INK.white, border = b2, border_col = INK.g6 }, content)
            local x, y = floor((sw - w) / 2), sheetPosition(hl, index, ph)
            p.panel_rect = Geom:new{ x = x, y = y, w = w, h = ph }
            return BoardUI.overlay(sw, sh, { { widget = widget, x = x, y = y } })
        end,
        on_action = function(p, action)
            if action.kind == "back" then
                if not index then
                    p:closeQuiet()
                    hl.highlight_dialog = nil
                    Highlight.openSelection(hl)
                    return
                end
                p:close()
                hl.highlight_dialog = nil
                hl.selected_text = nil
                Highlight.openActions(hl, index)
                return
            end
            local e = entries[action.i]
            if e and e.button.callback then e.button.callback() end
        end,
        on_hold = function(p, action)
            local e = entries[action.i]
            if e and e.button.hold_callback then e.button.hold_callback() end
        end,
        -- A tap outside: KOReader's own behaviour for this dialog.
        on_close = function()
            if hl.hold_pos then hl:clear() end
        end,
    }
    hl.highlight_dialog = panel
    Handles.attach(hl, panel, index, function() hl:onShowHighlightMenu(index) end)
    panel:show()
    return panel
end


local wanted -- defined with the install code below
-- The screen boxes of a highlight's text, for placing a menu beside it.
local function highlightBoxes(hl, item)
    if not hl.ui.rolling or type(item.pos0) ~= "string" then return nil end
    local ok, boxes = pcall(hl.ui.document.getScreenBoxesFromPositions, hl.ui.document, item.pos0, item.pos1, true)
    if ok and type(boxes) == "table" and #boxes > 0 then return boxes end
end

-- Next to the highlight, not over it, so the posts stay in view.
placeAway = function(hl, index, ph)
    if not hl.ui.rolling then return nil end
    local item = hl.ui.annotation.annotations[index]
    local boxes = item and highlightBoxes(hl, item)
    if not boxes then return nil end
    local top, bottom = math.huge, 0
    for _i, b in ipairs(boxes) do
        top, bottom = math.min(top, b.y), math.max(bottom, b.y + b.h)
    end
    local screen_h = Device.screen:getHeight()
    local gap = px(36)
    if screen_h - bottom - gap >= ph then return bottom + gap end
    if top - gap - ph >= px(8) then return top - gap - ph end
    return nil
end

-- -------------------------------------------------------------- install
wanted = function()
    return Prefs.on("style_dialogs")
end

-- One button where there were Style and Color.
local function mergeButtons(buttons)
    local row = buttons and buttons[1]
    if not row then return end
    -- KOReader's own words, as on its buttons.
    local C_ = require("gettext").pgettext
    local style_text, color_text = C_("Highlight", "Style"), C_("Highlight", "Color")
    local style_at, color_at
    for i, button in ipairs(row) do
        if button.text == style_text then style_at = i elseif button.text == color_text then color_at = i end
    end
    if style_at and color_at then
        row[style_at].text = _("Style & color")
        table.remove(row, color_at)
    end
end

-- For the other restyled screens (the bookmark filters, the page background).
Highlight.palette = Palette
Highlight.colorOf = colorOf
Highlight.shown = shown
Highlight.styleSample = styleSample
Highlight.styleTile = styleTile

-- What the drag posts need from the rest of the reader (adapted from ZenOS):
-- the page margins in scroll mode, a short pause on page taps after a drag
-- or a menu so the finger that let go does not also turn the page, and
-- closing the posts with the selection or the document.
function Highlight.installHandles(class)
    local time = require("ui/time")
    local Viewport = require("aleph_viewport")
    -- (One hook on the reader's paint for all of Aleph: aleph_reader_paint.lua.)
    require("aleph_reader_paint").add("margins", 10, function(view, bb, x, y)
        if wanted() then Viewport.paintMargins(view, bb, x, y) end
    end)
    local ReaderUI = require("apps/reader/readerui")
    if not ReaderUI._aleph_tap_guard then
        ReaderUI._aleph_tap_guard = true
        local handle = ReaderUI.handleEvent
        ReaderUI.handleEvent = function(self, event)
            if event.handler == "onGesture" and wanted() then
                local highlight = self.highlight
                local deadline = highlight and highlight._aleph_highlight_tap_until
                if deadline then
                    local ges = event.args and event.args[1]
                    if time.now() >= deadline then
                        highlight._aleph_highlight_tap_until = nil
                    elseif ges and (ges.ges == "tap" or ges.ges == "double_tap") then
                        return true
                    end
                end
            end
            return handle(self, event)
        end
    end
    local hold_release = class.onHoldRelease
    if hold_release then
        class.onHoldRelease = function(self, ...)
            if wanted() and self.selected_text then Handles.suppressReaderTaps(self) end
            return hold_release(self, ...)
        end
    end
    for _i, method in ipairs({ "clear", "onClose", "onCloseDocument", "onSetDimensions", "onSuspend" }) do
        local original = class[method]
        class[method] = function(self, ...)
            self._aleph_highlight_viewport = nil
            local controller = self._aleph_highlight_handles
            if (method == "clear" or method == "onClose") and wanted()
                    and (self.hold_pos or self.highlight_dialog or controller) then
                Handles.suppressReaderTaps(self)
            end
            if controller then
                controller:close()
                if controller.dialog and controller.dialog.closeQuiet then controller.dialog:closeQuiet() end
            end
            if original then return original(self, ...) end
        end
    end
end

function Highlight.install()
    local class = require("apps/reader/modules/readerhighlight")
    if class._aleph_hooked then return end
    class._aleph_hooked = true
    Palette.apply(class)
    Highlight.installHandles(class)

    local function reroute(name)
        local original = class[name]
        class[name] = function(self, index)
            if not wanted() then return original(self, index) end
            local ok, err = pcall(Highlight.openSheet, self, index)
            if not ok then
                require("logger").warn("Aleph: highlight sheet failed:", err)
                return original(self, index)
            end
        end
    end
    reroute("editHighlightStyle")
    reroute("editHighlightColor")

    -- The highlight prompt setting (Gear > Taps and gestures > Long-press on
    -- text > Highlight prompt: style, color, or both) opens the same sheet.
    local original_prompt = class.showHighlightPrompt
    function class:showHighlightPrompt(caller_callback, prompt)
        local chosen = prompt or G_reader_settings:readSetting("highlight_prompt")
        if not wanted() or not chosen then return original_prompt(self, caller_callback, prompt) end
        if self.highlight_dialog then
            UIManager:close(self.highlight_dialog)
            self.highlight_dialog = nil
        end
        if self.hold_pos and not self.selected_text then self:highlightFromHoldPos() end
        if not (self.selected_text and self.selected_text.pos0 and self.selected_text.pos1) then return end
        local only = chosen == "style" and "style" or chosen == "color" and "color" or nil
        local ok, err = pcall(Highlight.openSheet, self, nil, { new = true, only = only, caller_callback = caller_callback })
        if not ok then
            require("logger").warn("Aleph: highlight prompt failed:", err)
            return original_prompt(self, caller_callback, prompt)
        end
    end

    local original_menu = class.onShowHighlightMenu
    function class:onShowHighlightMenu(index)
        if not wanted() then return original_menu(self, index) end
        if not self.selected_text then return end
        -- 1.4.2: selected text gets a menu like a highlight's (its More
        -- comes back here with _aleph_full_menu for the full list).
        local full = self._aleph_full_menu
        if not index and not full then
            local shown, why = pcall(Highlight.openSelection, self)
            if shown and why then return end
            if not shown then require("logger").warn("Aleph: selection menu failed:", why) end
        end
        local entries = {}
        for idx, fn_button in require("ffi/util").orderedPairs(self._highlight_buttons) do
            local button = fn_button(self, index)
            -- From a highlight's More: what is not in its row already.
            local shown = not (index and Highlight.inRow(idx))
            if shown and (not button.show_in_highlight_dialog_func or button.show_in_highlight_dialog_func()) then
                table.insert(entries, { id = idx, button = button })
            end
        end
        -- Details, when the highlight's row does not have it.
        local details_in_row = false
        for _i, id in ipairs(Highlight.menuButtons()) do if id == "details" then details_in_row = true end end
        if index and not details_in_row and self.ui.annotation.annotations[index] then
            local this = self
            table.insert(entries, { id = "aleph_details", button = { text = _("Details"), callback = function()
                this:onClose()
                this.ui.bookmark:showBookmarkDetails(index)
            end } })
        end
        local ok, err = pcall(Highlight.openMenu, self, index, entries, { back = full and not index })
        if not ok then
            require("logger").warn("Aleph: highlight menu failed:", err)
            return original_menu(self, index)
        end
    end

    local original_dialog = class.showHighlightDialog
    function class:showHighlightDialog(index)
        if not wanted() then return original_dialog(self, index) end
        local shown, why = pcall(Highlight.openActions, self, index)
        if shown then return end
        require("logger").warn("Aleph: highlight menu failed:", why)
        local ButtonDialog = require("ui/widget/buttondialog")
        local own_new = rawget(ButtonDialog, "new")
        ButtonDialog.new = function(cls, o)
            ButtonDialog.new = own_new
            if type(o) == "table" then pcall(mergeButtons, o.buttons) end
            return ButtonDialog:new(o)
        end
        local ok, err = pcall(original_dialog, self, index)
        ButtonDialog.new = own_new
        if not ok then error(err, 0) end
    end
end

return Highlight
