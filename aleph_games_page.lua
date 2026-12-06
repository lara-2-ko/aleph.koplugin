-- Aleph modification, 2026-11-20: Settings > Home > Games.
--[[--
Every installed plugin, the games first (aleph_games.lua). The switch puts a
plugin on the Games widget or takes it off; the pencil changes the icon it
has there, from Aleph's icons (choosing its usual icon goes back to it).
]]

local Device = require("device")
local UIManager = require("ui/uimanager")
local T = require("ffi/util").template
local _ = require("aleph_gettext")

local BoardMetrics = require("aleph_board_metrics")
local BoardUI = require("aleph_board_ui")
local Games = require("aleph_games")
local MenuPage = require("aleph_menu_page")
local MenuUI = require("aleph_menu_ui")

local INK = BoardMetrics.INK
local px = BoardMetrics.px
local text, vstack, space, flex, icon = BoardUI.text, BoardUI.vstack, BoardUI.space, BoardUI.flex, BoardUI.icon
local floor = math.floor

local GamesPage = {}

local function turn(page, delta)
    local to = math.max(1, math.min(page.count or 1, (page.index or 1) + delta))
    if to == page.index then return end
    page.index = to
    page:refresh(Device:hasEinkScreen() and "partial" or "ui")
end

local function glyph(name, size)
    return BoardUI.circle(px(size), { bg = INK.white, border = math.max(1, px(1.5)) },
        icon(name, floor(px(size) * 0.46 + 0.5), { sw = 2.25 }))
end

local function build(page, sw, sh)
    local list = Games.plugins()
    local shown = #Games.shown()
    local mx = MenuUI.mx()
    local w = sw - 2 * mx
    local iw = MenuUI.rowsIn(w)
    local top, bottom = px(6), px(8)
    local header = MenuUI.pageHeader(w, _("Games"), { sub = T(_("Games widget · %1 shown"), shown) })
    local note = text(_("The switch puts a game on the Games widget. The pencil changes its icon. Plugins that are not games can be added too."),
        { s = 13, col = INK.g4, w = w, lines = 3 })
    local fixed = top + bottom + header:getSize().h + px(8) + note:getSize().h + px(10) + px(8) + px(40)
    local avail = sh - fixed
    local row_h = px(64)
    local per = math.max(1, floor((avail - px(8)) / (row_h + MenuUI.hair())))
    page.count = math.max(1, math.ceil(#list / per))
    page.index = math.max(1, math.min(page.index or 1, page.count))
    local rows = {}
    local first = (page.index - 1) * per + 1
    for n = first, math.min(#list, first + per - 1) do
        local p = list[n]
        rows[#rows + 1] = MenuUI.row(iw, {
            icon = glyph(Games.icon(p), 40), label = p.label, data = true, h = 64,
            sub = p.guessed and _("Game") or nil,
            trail = MenuUI.iconButton("pencil", { kind = "icon", name = p.name }, { size = 19, sw = 2.25 }),
            toggle = Games.isShown(p), action = { kind = "toggle", name = p.name },
        })
    end
    -- The hairlines start past the 40dp circles (1.3.28).
    local body = #rows > 0 and MenuUI.group(w, rows, { inset = px(40) + px(14) })
        or MenuUI.card(w, { space(nil, px(12)), text(_("No plugins are installed."), { s = 14, w = iw }), space(nil, px(12)) })
    local pager = (page.count or 1) > 1 and require("aleph_text_pages").pager(w, page.index, page.count) or space(nil, px(40))
    return vstack({ w = sw, h = sh, pad = { top, mx, bottom, mx }, top = true }, {
        header, space(nil, px(8)), note, space(nil, px(10)),
        vstack({ w = w, h = avail }, { body, flex(0) }),
        space(nil, px(8)), pager,
    })
end

-- on_change(): after a game was shown, hidden or given an icon.
function GamesPage.open(on_change)
    Games.forget()
    local page = MenuPage:new{
        name = "aleph_games",
        index = 1,
        build = build,
        on_action = function(page, action)
            local k = action.kind
            local p = action.name and Games.find(action.name)
            if k == "page" then turn(page, action.delta)
            elseif k == "toggle" and p then
                Games.setShown(p, not Games.isShown(p))
                page.changed = true
                page:refresh()
            elseif k == "icon" and p then
                require("aleph_actions_page").pickIcon(p.label, Games.icon(p), function(name)
                    Games.setIcon(p, name)
                    page.changed = true
                    if not page.closed then page:refresh() end
                end)
            end
            return true
        end,
        on_swipe = function(page, ges)
            if ges.direction == "west" then turn(page, 1) return true end
            if ges.direction == "east" then turn(page, -1) return true end
            return false
        end,
        on_page_key = function(page, delta) turn(page, delta) end,
        on_close = function(page)
            if page.changed and on_change then on_change() end
        end,
    }
    UIManager:show(page, "ui")
    return page
end

return GamesPage
