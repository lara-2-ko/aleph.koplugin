-- Aleph modification, 2026-11-08: the highlight's Details dialog in the
-- board's style.
--[[--
KOReader shows a highlight's details (chapter, date, page, style, color, the
text and the note) in a text viewer with a row of arrows and rows of buttons.
That viewer is kept, with its scrolling and its text selection, and restyled in
place: the board's font and rounded frame, a header with the "2 / 2" counter
and a close icon, and the buttons as rounded cells with icons (the four arrows
are icons only). Only the viewer made for a highlight's details is touched.
]]


local BoardMetrics = require("aleph_board_metrics")
local BoardUI = require("aleph_board_ui")
local Cell = require("aleph_cell")

local INK = BoardMetrics.INK
local px = BoardMetrics.px
local floor = math.floor

local Details = {}

local depth = 0

local function iconFor(text, arrows)
    -- KOReader's own words, as on its buttons.
    local _ = require("gettext")
    if text == arrows.first then return "chevrons-left", true end
    if text == arrows.prev then return "chevron-left", true end
    if text == arrows.next then return "chevron-right", true end
    if text == arrows.last then return "chevrons-right", true end
    local by_text = {
        [_("Reset text")] = "rotate-ccw", [_("Edit text")] = "pen-line", [_("Remove bookmark")] = "trash",
        [_("Add note")] = "pen-line", [_("Edit note")] = "pen-line", [_("Go to bookmark")] = "bookmark", [_("Close")] = "x",
        -- 1.3.79: the note's own buttons.
        [_("Delete note")] = "trash", [_("Delete highlight")] = "trash", [_("Highlight menu")] = "highlighter",
    }
    return by_text[text], false
end

function Details.restyle(self)
    local VerticalSpan = require("ui/widget/verticalspan")
    local frame = self.frame
    local group = frame[1]
    local old_h = frame:getSize().h
    local w = self.width
    local pad = px(10)

    frame.radius = px(16)
    frame.bordersize = math.max(1, px(1.5))
    frame.color = INK.g6

    -- Header: the counter and a close icon.
    local close = Cell:new{ w = px(44), h = px(44), icon_name = "x", bare = true, source = {
        enabled = true, callback = function() self:onClose() end,
    } }
    local header = BoardUI.hstack({ w = w, h = px(52) }, {
        BoardUI.space(px(16), 1),
        BoardUI.text(self.title or "", { s = 19, b = true, w = w - px(44) - px(16) - px(8) - px(8), data = true }),
        BoardUI.flex(0), close, BoardUI.space(px(8), 1),
    })
    group[1] = BoardUI.vstack({ w = w }, { header, BoardUI.rect(w, math.max(1, px(1)), INK.gc) })

    -- Buttons: KOReader's own rows as cells.
    local layout = self.button_table and self.button_table.buttons_layout
    if layout then
        local BD = require("ui/bidi")
        local prev, nxt, first, last = BD.getArrowLabels()
        local arrows = { prev = prev, next = nxt, first = first, last = last }
        local gap = px(8)
        local rows = {}
        -- 1.3.87: the note pop-up's four buttons in one row (two rows left much
        -- empty space, photo 25 Nov); other dialogs keep KOReader's rows.
        if Details.isNoteViewer and Details.isNoteViewer(self) then
            local all = {}
            for _i, row_buttons in ipairs(layout) do
                for _j, button in ipairs(row_buttons) do all[#all + 1] = button end
            end
            if #all > 0 and #all <= 4 then layout = { all } end
        end
        for _i, row_buttons in ipairs(layout) do
            local n = #row_buttons
            if n > 0 then
                local cw = floor((w - 2 * pad - (n - 1) * gap) / n)
                local cells = {}
                for _j, button in ipairs(row_buttons) do
                    local name, only_icon = iconFor(button.text, arrows)
                    -- 1.3.79: icon over a small label, as in the highlight menu.
                    local stacked = name ~= nil and not only_icon
                    cells[#cells + 1] = Cell:new{ w = cw, h = stacked and px(58) or px(46), icon_name = name, show_label = name ~= nil and not only_icon,
                        source = button, label_size = stacked and 12 or 14, icon_size = 20, stacked = stacked }
                end
                if #rows > 0 then table.insert(rows, BoardUI.space(nil, gap)) end
                table.insert(rows, BoardUI.hstack({ gap = gap }, cells))
            end
        end
        if #rows > 0 then
            group[#group] = BoardUI.vstack({ w = w, pad = { px(8), pad, pad, pad } }, rows)
        end
    end

    -- Same overall height as KOReader made it: what is left over goes above the buttons.
    group._size, group._offsets = nil, nil
    local delta = old_h - frame:getSize().h
    if delta > 0 then
        table.insert(group, #group, VerticalSpan:new{ width = delta })
        group._size, group._offsets = nil, nil
    end
end

local wanted = require("aleph_prefs").styleDialogs

-- 1.3.79: the pop-up shown when a highlight with a note is tapped (ReaderHighlight:
-- showHighlightNoteOrDialog) is a TextViewer too, but not made through
-- showBookmarkDetails, so the restyle did not reach it (photo 25 Nov: it stayed
-- as KOReader makes it). It is told by its buttons: "Delete note" and
-- "Highlight menu".
local function isNoteViewer(viewer)
    local rows = viewer.buttons_table
    if type(rows) ~= "table" then return false end
    local gt = require("gettext")
    local delete, menu = gt("Delete note"), gt("Highlight menu")
    local has_delete, has_menu = false, false
    for _i, row in ipairs(rows) do
        for _j, b in ipairs(type(row) == "table" and row or {}) do
            if type(b) == "table" and b.text == delete then has_delete = true end
            if type(b) == "table" and b.text == menu then has_menu = true end
        end
    end
    return has_delete and has_menu
end
Details.isNoteViewer = isNoteViewer

function Details.install()
    local TextViewer = require("ui/widget/textviewer")
    if TextViewer._aleph_hooked then return end
    TextViewer._aleph_hooked = true
    local original_init = TextViewer.init
    function TextViewer:init(...)
        local details = depth > 0 and self.text_type == "bookmark"
        if not (details or isNoteViewer(self)) or not wanted() then return original_init(self, ...) end
        require("aleph_override").fonts({ x_smallinfofont = true, smallinfont = true }, nil, original_init, self, ...)
        BoardMetrics.refresh()
        local styled, why = pcall(Details.restyle, self)
        if not styled then require("logger").warn("Aleph: details restyle failed:", why) end
    end

    local Bookmark = require("apps/reader/modules/readerbookmark")
    local original_show = Bookmark.showBookmarkDetails
    function Bookmark:showBookmarkDetails(...)
        depth = depth + 1
        local ok, result = pcall(original_show, self, ...)
        depth = depth - 1
        if not ok then error(result, 0) end
        return result
    end
end

return Details
