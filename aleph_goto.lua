-- Aleph modification, 2026-12-16. Unofficial local-only fork. See NOTICE.
--[[--
1.5.13: Open in book (Highlight of the day). Opens a book at a highlight:
the place it was made, as KOReader saved it (pos0: an xpointer in EPUBs and
the like, a page in PDFs and comics). The place the book was at stays in
KOReader's "Go back" list, so the reader can return to it.
]]

local UIManager = require("ui/uimanager")
local logger = require("logger")

local Goto = { pending = nil }

-- Where to go: { xp = xpointer } or { page = number }, or nil.
function Goto.target(hl)
    if type(hl) ~= "table" then return nil end
    local pos, page = hl.pos, hl.page
    if type(pos) == "string" and pos ~= "" then return { xp = pos } end
    if type(pos) == "table" and tonumber(pos.page) then return { page = tonumber(pos.page) } end
    if type(page) == "string" and page:sub(1, 1) == "/" then return { xp = page } end
    if tonumber(page) then return { page = tonumber(page) } end
    return nil
end

function Goto.jump(ui, hl)
    local t = Goto.target(hl)
    if not (t and ui and ui.document) then return false end
    local Event = require("ui/event")
    if ui.link and ui.link.addCurrentLocationToStack then pcall(ui.link.addCurrentLocationToStack, ui.link) end
    if t.xp and ui.rolling then
        ui:handleEvent(Event:new("GotoXPointer", t.xp, t.xp))
        return true
    end
    if t.page and ui.paging then
        ui:handleEvent(Event:new("GotoPage", t.page))
        return true
    end
    -- An EPUB highlight saved as a page number (very old KOReader).
    if t.page and ui.rolling then
        ui:handleEvent(Event:new("GotoPage", t.page))
        return true
    end
    return false
end

-- Opens path at hl (or jumps there when it is the book open now).
function Goto.open(path, hl)
    local ReaderUI = require("apps/reader/readerui")
    local ui = ReaderUI.instance
    if ui and ui.document and ui.document.file == path then
        UIManager:nextTick(function() Goto.jump(ui, hl) end)
        return
    end
    Goto.pending = { path = path, pos = hl and hl.pos, page = hl and hl.page }
    ReaderUI:showReader(path)
end

-- From the plugin's onReaderReady: the jump asked for this book, once.
function Goto.readerReady(ui)
    local p = Goto.pending
    if not p then return end
    Goto.pending = nil
    if not (ui and ui.document and ui.document.file == p.path) then return end
    UIManager:nextTick(function()
        local ok, err = pcall(Goto.jump, ui, p)
        if not ok then logger.warn("Aleph: open at highlight failed:", err) end
    end)
end

return Goto
