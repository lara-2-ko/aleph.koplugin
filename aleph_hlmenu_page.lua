-- Aleph modification, 2026-11-21: Settings > Reader > Highlight menu.
--[[--
What a highlight's menu shows (aleph_highlight.lua): in Colours, a switch
for each highlight colour (4 to 9 shown, in KOReader's order); in Buttons,
a switch for each button (4 to 7, always with More, which has the rest).
Reset goes back to every colour and Style, Dictionary, Search, Note, Pin,
Delete and More.
]]

local Device = require("device")
local UIManager = require("ui/uimanager")
local T = require("ffi/util").template
local _ = require("aleph_gettext")

local BoardMetrics = require("aleph_board_metrics")
local BoardUI = require("aleph_board_ui")
local Highlight = require("aleph_highlight")
local MenuPage = require("aleph_menu_page")
local MenuUI = require("aleph_menu_ui")

local INK = BoardMetrics.INK
local px = BoardMetrics.px
local text, vstack, space, flex = BoardUI.text, BoardUI.vstack, BoardUI.space, BoardUI.flex
local floor = math.floor

local Page = {}

local function turn(page, delta)
    local to = math.max(1, math.min(page.count or 1, (page.index or 1) + delta))
    if to == page.index then return end
    page.index = to
    page:refresh(Device:hasEinkScreen() and "partial" or "ui")
end

local function readerClass()
    local ok, class = pcall(require, "apps/reader/modules/readerhighlight")
    if not ok then return nil end
    pcall(Highlight.palette.apply, class)
    return class
end

local function say(str)
    pcall(function() require("aleph_toast").show(str, { icon = "info", timeout = 2 }) end)
end

local function swatch(hex)
    return BoardUI.circle(px(30), { bg = Highlight.colorOf(hex), border = math.max(1, px(1.25)), border_col = INK.g6 }, space(1, 1))
end

local function rowsFor(page, iw, class)
    local rows = {}
    if page.tab == "colours" then
        local names = require("aleph_prefs").is("hl_menu_colour_names")
        rows[#rows + 1] = MenuUI.row(iw, { icon = "type", label = _("Names of the colours"),
            sub = _("Under each colour; smaller when long, left out when they do not fit"), h = 64,
            toggle = names, action = { kind = "names", on = not names } })
        -- 1.4.40: the names under the colour circles of Bookmarks (on by
        -- default on black-and-white screens).
        local bm_names = require("aleph_bookmarks").colourNamesShown()
        rows[#rows + 1] = MenuUI.row(iw, { icon = "bookmark", label = _("Colour names in Bookmarks"),
            sub = _("Under the colour circles; on by default on black-and-white screens"), h = 64,
            toggle = bm_names, action = { kind = "bm-names", on = not bm_names } })
        local shown = {}
        for _i, id in ipairs(Highlight.menuColours(class)) do shown[id] = true end
        for _i, entry in ipairs(class and class.highlight_colors or {}) do
            local id = entry[2]
            rows[#rows + 1] = MenuUI.row(iw, { icon = swatch(Highlight.palette.hex(id)), label = Highlight.palette.name(class, id), data = true, h = 56,
                toggle = shown[id] == true, action = { kind = "colour", id = id, on = not shown[id] } })
        end
    else
        local shown = {}
        for _i, id in ipairs(Highlight.menuButtons()) do shown[id] = true end
        for _i, b in ipairs(Highlight.MENU_BUTTONS) do
            rows[#rows + 1] = MenuUI.row(iw, { icon = b.icon, label = b.label(), h = 56,
                sub = b.fixed and _("Always there: it has everything else") or nil,
                toggle = shown[b.id] == true, action = (not b.fixed) and { kind = "button", id = b.id, on = not shown[b.id] } or nil })
        end
    end
    return rows
end

local function build(page, sw, sh)
    local class = readerClass()
    local mx = MenuUI.mx()
    local w = sw - 2 * mx
    local iw = MenuUI.rowsIn(w)
    local top, bottom = px(6), px(8)
    local header = MenuUI.pageHeader(w, _("Highlight menu"), { sub = _("Reader") })
    local tabs = MenuUI.segmented(w, { _("Colours"), _("Buttons") }, page.tab == "buttons" and 2 or 1,
        function(i) return { kind = "tab", tab = i == 2 and "buttons" or "colours" } end)
    local note
    if page.tab == "buttons" then
        note = T(_("%1 of 4 to 7 shown, in this order. Buttons KOReader does not have for a highlight are left out."), #Highlight.menuButtons())
    else
        note = T(_("%1 of 4 to 9 shown, on colour screens. Rename a colour or change it in a highlight's Style."), #Highlight.menuColours(class))
    end
    local note_w = text(note, { s = 13, col = INK.g4, w = w, lines = 3 })
    local reset = MenuUI.group(w, { MenuUI.row(iw, { icon = "rotate-ccw", label = _("Reset"), h = 52, action = { kind = "reset" } }) })
    local fixed = top + bottom + header:getSize().h + px(8) + tabs:getSize().h + px(10) + note_w:getSize().h + px(10)
        + px(12) + reset:getSize().h + px(8) + px(40)
    local avail = sh - fixed
    local rows = rowsFor(page, iw, class)
    local per = math.max(1, floor((avail - px(8)) / (px(56) + MenuUI.hair())))
    page.count = math.max(1, math.ceil(#rows / per))
    page.index = math.max(1, math.min(page.index or 1, page.count))
    local shown = {}
    for i = (page.index - 1) * per + 1, math.min(#rows, page.index * per) do shown[#shown + 1] = rows[i] end
    local pager = (page.count or 1) > 1 and require("aleph_text_pages").pager(w, page.index, page.count) or space(nil, px(40))
    return vstack({ w = sw, h = sh, pad = { top, mx, bottom, mx }, top = true }, {
        header, space(nil, px(8)), tabs, space(nil, px(10)), note_w, space(nil, px(10)),
        vstack({ w = w, h = avail }, { MenuUI.group(w, shown), flex(0) }),
        space(nil, px(12)), reset, space(nil, px(8)), pager,
    })
end

function Page.open(on_close)
    local page = MenuPage:new{
        name = "aleph_hlmenu_page",
        tab = "buttons", index = 1,
        on_close = on_close,
        build = build,
        on_action = function(p, action)
            local k = action.kind
            if k == "tab" then p.tab, p.index = action.tab, 1; p:refresh()
            elseif k == "page" then turn(p, action.delta)
            elseif k == "button" or k == "colour" then
                local ok, why
                if k == "button" then ok, why = Highlight.setMenuButton(action.id, action.on)
                else ok, why = Highlight.setMenuColour(readerClass(), action.id, action.on) end
                if not ok and why == "min" then say(_("At least four are shown."))
                elseif not ok and why == "max" then
                    say(k == "button" and _("Up to seven buttons. Turn one off first.") or _("Up to nine colours. Turn one off first."))
                end
                p:refresh()
            elseif k == "names" then
                require("aleph_prefs").set("hl_menu_colour_names", action.on and true or nil)
                p:refresh()
            elseif k == "bm-names" then
                require("aleph_prefs").set("bm_colour_names", action.on and true or false)
                p:refresh()
            elseif k == "reset" then
                Highlight.resetMenu()
                p:refresh()
            end
            return true
        end,
        on_swipe = function(p, ges)
            if ges.direction == "west" then turn(p, 1) return true end
            if ges.direction == "east" then turn(p, -1) return true end
            return false
        end,
        on_page_key = function(p, delta) turn(p, delta) end,
    }
    UIManager:show(page, "ui")
    return page
end

return Page
