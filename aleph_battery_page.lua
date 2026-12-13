-- Aleph modification, 2026-12-07 (1.4.15): the Battery widget's details
-- page (after mdgalati's breakdown, GitHub issue 14), in Aleph's page style.
--[[--
The sections of aleph_battery.lua's Battery.sections: now, since the last
charge (with bars), how fast it drops, and what costs extra, then a note on
how the numbers are made. Sections that do not fit go to the next page
(the pager at the foot, swipes and the page keys turn).
]]

local Device = require("device")
local UIManager = require("ui/uimanager")
local _ = require("aleph_gettext")

local BoardMetrics = require("aleph_board_metrics")
local BoardUI = require("aleph_board_ui")
local MenuPage = require("aleph_menu_page")
local MenuUI = require("aleph_menu_ui")

local INK = BoardMetrics.INK
local px = BoardMetrics.px
local text, vstack, space, flex = BoardUI.text, BoardUI.vstack, BoardUI.space, BoardUI.flex

local Page = {}

local function turn(page, delta)
    local to = math.max(1, math.min(page.count or 1, (page.index or 1) + delta))
    if to == page.index then return end
    page.index = to
    page:refresh(Device:hasEinkScreen() and "partial" or "ui")
end

local function sectionWidget(w, sec)
    local iw = MenuUI.rowsIn(w)
    local rows = {}
    for _i, r in ipairs(sec.rows) do
        local row = MenuUI.row(iw, { label = r.label, value = r.value, value_bold = r.value ~= nil and r.value ~= "",
            sub = r.sub, sub_data = true, data = r.data, h = r.sub and 56 or 44 })
        if r.share then
            row = vstack({ w = iw }, { row, BoardUI.bar(iw, px(6), r.share * 100, { r = px(3), track = INK.gc, fill = INK.black }), space(nil, px(8)) })
        end
        rows[#rows + 1] = row
    end
    return MenuUI.section(w, sec.title, MenuUI.group(w, rows))
end

-- Sections packed into pages of height `room`: a list of lists of indexes.
function Page.pack(heights, room, gap)
    local pages, cur, used = {}, {}, 0
    for i, h in ipairs(heights) do
        local need = h + (#cur > 0 and gap or 0)
        if #cur > 0 and used + need > room then
            pages[#pages + 1] = cur
            cur, used = {}, 0
            need = h
        end
        cur[#cur + 1] = i
        used = used + need
    end
    if #cur > 0 then pages[#pages + 1] = cur end
    return pages
end

local function build(page, sw, sh)
    local Battery = require("aleph_battery")
    local st = Battery.stats()
    local mx = MenuUI.mx()
    local w = sw - 2 * mx
    local top, bottom, gap = px(6), px(8), px(14)
    local header = MenuUI.pageHeader(w, _("Battery"), { sub = Battery.left(st) })
    local blocks = {}
    for _i, sec in ipairs(Battery.sections(st)) do blocks[#blocks + 1] = sectionWidget(w, sec) end
    blocks[#blocks + 1] = text(Battery.note(st), { s = 13, col = INK.g4, w = w, lines = 5 })
    local heights = {}
    for i, b in ipairs(blocks) do heights[i] = b:getSize().h end
    local room = sh - top - bottom - header:getSize().h - px(10) - px(8) - px(40)
    local pages = Page.pack(heights, room, gap)
    page.count = #pages
    page.index = math.max(1, math.min(page.index or 1, page.count))
    local items = {}
    for k, i in ipairs(pages[page.index] or {}) do
        if k > 1 then items[#items + 1] = space(nil, gap) end
        items[#items + 1] = blocks[i]
    end
    items[#items + 1] = flex(0)
    local pager = page.count > 1 and require("aleph_text_pages").pager(w, page.index, page.count) or space(nil, px(40))
    return vstack({ w = sw, h = sh, pad = { top, mx, bottom, mx }, top = true }, {
        header, space(nil, px(10)),
        vstack({ w = w, h = room }, items),
        space(nil, px(8)), pager,
    })
end

function Page.open()
    local page = MenuPage:new{
        name = "aleph_battery",
        index = 1,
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

return Page
