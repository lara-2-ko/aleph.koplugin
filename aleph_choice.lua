-- Aleph modification, 2026-12-06 (1.3.965): a short list to pick one from, in
-- the board's style (a rounded panel, outline pills, the current one dark).
--[[--
  Choice.show{ title, entries = { { label, function } ... }, current = n }
  Tapping an entry closes the panel and runs its function; tapping outside,
  or Cancel, closes it. For long lists use KOReader's own menu (Choice.MAX).
]]

local Geom = require("ui/geometry")
local _ = require("aleph_gettext")

local BoardMetrics = require("aleph_board_metrics")
local BoardUI = require("aleph_board_ui")
local MenuUI = require("aleph_menu_ui")
local Panel = require("aleph_panel")

local INK = BoardMetrics.INK
local px = BoardMetrics.px
local floor = math.floor

local Choice = {}
Choice.MAX = 8

-- 1.3.969: the panel's height from its parts (title of up to two lines, a
-- pill and a gap for each entry, Cancel, padding, border), against the
-- screen's, so a short list on a small or large-print screen is not cut off.
function Choice.height(n, title_lines)
    local title = px(19) * 1.6 * (title_lines or 2)
    return 2 * px(18) + title + px(14) + n * (px(52) + px(10)) + px(4) + px(48) + 2 * math.max(1, px(1.5))
end
function Choice.fits(n, screen_h, title_lines)
    return Choice.height(n, title_lines) <= (screen_h or 0) - 2 * px(8)
end

-- The panel, or nil (nothing shown) when the list does not fit the screen:
-- the caller then uses KOReader's scrollable menu.
function Choice.show(o)
    local entries = o.entries or {}
    local ok_h, screen_h = pcall(function() return require("device").screen:getHeight() end)
    if not ok_h or not Choice.fits(#entries, screen_h, 2) then return nil end
    local panel
    panel = Panel:new{
        dismiss = true,
        build = function(p, sw, sh)
            local w = math.min(px(460), sw - 2 * px(16))
            local pad = px(18)
            local iw = w - 2 * pad
            local items = {
                BoardUI.text(o.title or "", { s = 19, b = true, w = iw, data = true }),
                BoardUI.space(nil, px(14)),
            }
            for i, e in ipairs(entries) do
                items[#items + 1] = MenuUI.pill(e[1], { kind = (i == o.current) and "dark" or "outline", w = iw, h = 52, s = 16,
                    action = { kind = "pick", i = i } })
                items[#items + 1] = BoardUI.space(nil, px(10))
            end
            items[#items + 1] = BoardUI.space(nil, px(4))
            items[#items + 1] = MenuUI.pill(_("Cancel"), { kind = "outline", w = iw, h = 48, s = 16, action = { kind = "close" } })
            local content = BoardUI.vstack({ w = w, pad = pad }, items)
            local border = math.max(1, px(1.5))
            local ph = content:getSize().h + 2 * border
            local widget = BoardUI.box({ w = w, h = ph, radius = px(16), bg = INK.white, border = border, border_col = INK.g6 }, content)
            local x, y = floor((sw - w) / 2), math.max(px(8), floor((sh - ph) / 2))
            p.panel_rect = Geom:new{ x = x, y = y, w = w, h = ph }
            return BoardUI.overlay(sw, sh, { { widget = widget, x = x, y = y } })
        end,
        on_action = function(p, action)
            if action.kind == "pick" then
                local e = entries[action.i]
                p:close()
                if e and e[2] then e[2]() end
            end
        end,
    }
    panel:show()
    return panel
end

return Choice
