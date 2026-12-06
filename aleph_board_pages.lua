-- Aleph modification, 2026-11-24 (1.3.45): Customize Home's Pages, in the
-- board's style, with the pages' order.
--[[--
Was a plain KOReader list (Rename this page, Reset this page, Reset all
pages) with its own pager, unlike the rest of Aleph. Now a panel like
Aleph's other pop-ups:

    Pages                                            ×
    ┌───────────────────────────────────────────────┐
    │ (1) Home            7 widgets · On screen   ↑ ↓ │
    │ (2) Insights        6 widgets               ↑ ↓ │
    │ ...                                              │
    └───────────────────────────────────────────────┘
    This page: Home
    [ Rename ]  [ Reset ]
    [        Reset all pages        ]

Tapping a page goes to it; the arrows move it up or down (Home's pages in
that order, kept when Customize is closed with Done, as any other change).

    BoardPages.show(host)   host: the board (aleph_browser.lua, with BoardEdit)
    BoardPages.model(host)  what the panel shows (tests)
]]

local Geom = require("ui/geometry")
local T = require("ffi/util").template
local _ = require("aleph_gettext")

local BoardMetrics = require("aleph_board_metrics")
local BoardStore = require("aleph_board_store")
local BoardUI = require("aleph_board_ui")
local MenuUI = require("aleph_menu_ui")

local INK = BoardMetrics.INK
local px = BoardMetrics.px
local floor = math.floor

local BoardPages = {}

function BoardPages.model(host)
    local edit = host.board_edit
    local pages = edit and edit.pages or {}
    local names = BoardStore.pageNames(pages)
    local current = host:boardPage()
    local rows = {}
    for index = 1, BoardStore.PAGE_COUNT do
        local page = pages[index] or {}
        local n = #(page.items or {}) + #(page.hidden or {})
        rows[index] = {
            index = index, name = names[index], current = index == current,
            sub = n == 0 and _("Empty") or T(_.ngettext("%1 widget", "%1 widgets", n), n),
            up = index > 1, down = index < BoardStore.PAGE_COUNT,
        }
    end
    return { rows = rows, current = current, name = names[current] }
end

local function arrow(name, on, action)
    local box = px(44)
    local b = BoardUI.hstack({ w = box, h = box }, { BoardUI.flex(0),
        BoardUI.icon(name, px(20), { sw = 2.25, col = on and "black" or "gc" }), BoardUI.flex(0) })
    return on and BoardUI.hit(b, action) or b
end

function BoardPages.show(host)
    local Panel = require("aleph_panel")
    local panel
    panel = Panel:new{
        build = function(p, sw, sh)
            local m = BoardPages.model(host)
            local w = math.min(px(480), sw - 2 * px(16))
            local pad = px(18)
            local iw = w - 2 * pad
            local close = BoardUI.hit(BoardUI.hstack({ w = px(44), h = px(44) }, { BoardUI.flex(0),
                BoardUI.icon("x", px(22), { sw = 2.25 }), BoardUI.flex(0) }), { kind = "close" })
            local head = BoardUI.hstack({ w = iw, h = px(44) }, {
                BoardUI.text(_("Pages"), { s = 19, b = true }), BoardUI.flex(px(8)), close })
            local rw = MenuUI.rowsIn(iw)
            local rows = {}
            for _i, r in ipairs(m.rows) do
                local d = px(28)
                local badge = BoardUI.circle(d, { border = math.max(1, px(1.5)), border_col = INK.black, bg = r.current and INK.black or INK.white },
                    BoardUI.text(tostring(r.index), { s = 14, b = true, col = r.current and INK.white or INK.black }))
                local sub = r.current and (r.sub .. " · " .. _("On screen")) or r.sub
                local arrows = BoardUI.hstack({}, {
                    arrow("arrow-up", r.up, { kind = "move", index = r.index, delta = -1 }),
                    arrow("arrow-down", r.down, { kind = "move", index = r.index, delta = 1 }),
                })
                -- The row goes to the page; the arrows sit beside it, apart.
                local body = MenuUI.row(rw - arrows:getSize().w, { icon = badge, label = r.name, sub = sub, bold = r.current, data = true,
                    action = { kind = "go", index = r.index } })
                rows[#rows + 1] = BoardUI.hstack({ w = rw }, { body, arrows })
            end
            local gap = px(10)
            local half = floor((iw - gap) / 2)
            local items = {
                head,
                BoardUI.space(nil, px(4)),
                BoardUI.text(_("Tap a page to go to it. The arrows change the order of Home's pages."), { s = 14, col = INK.g4, w = iw, lines = 3 }),
                BoardUI.space(nil, px(12)),
                MenuUI.group(iw, rows, { inset = 0 }),
                BoardUI.space(nil, px(18)),
                MenuUI.label(iw, T(_("This page: %1"), m.name)),
                BoardUI.space(nil, px(8)),
                BoardUI.hstack({ w = iw, gap = gap }, {
                    MenuUI.pill(_("Rename"), { kind = "outline", w = half, h = 48, s = 16, icon = "pen-line", action = { kind = "rename" } }),
                    MenuUI.pill(_("Reset"), { kind = "outline", w = half, h = 48, s = 16, icon = "rotate-ccw", action = { kind = "reset" } }),
                }),
                BoardUI.space(nil, px(10)),
                MenuUI.pill(_("Reset all pages"), { kind = "outline", w = iw, h = 48, s = 16, action = { kind = "reset-all" } }),
            }
            local content = BoardUI.vstack({ w = w, pad = pad }, items)
            local border = math.max(1, px(1.5))
            local ph = content:getSize().h + 2 * border
            local widget = BoardUI.box({ w = w, h = ph, radius = px(16), bg = INK.white, border = border, border_col = INK.g6 }, content)
            local x, y = floor((sw - w) / 2), math.max(px(8), floor((sh - ph) / 2))
            p.panel_rect = Geom:new{ x = x, y = y, w = w, h = ph }
            return BoardUI.overlay(sw, sh, { { widget = widget, x = x, y = y } })
        end,
        on_action = function(p, a)
            local k = a.kind
            if k == "close" then p:close()
            elseif k == "go" then
                p:close()
                host:boardGoToPage(a.index)
            elseif k == "move" then
                if host:boardMovePage(a.index, a.index + a.delta) then p:refresh() end
            elseif k == "rename" then
                p:close()
                host:boardRenameCurrentPage()
            elseif k == "reset" then
                p:close()
                host:boardResetPage(host:boardPage())
            elseif k == "reset-all" then
                p:close()
                require("aleph_confirm").show{
                    title = _("Reset all pages?"),
                    text = _("Every page goes back to its starting layout."),
                    ok_label = _("Reset"),
                    on_ok = function() host:boardResetAll() end,
                }
            end
        end,
    }
    panel:show()
    return panel
end

return BoardPages
