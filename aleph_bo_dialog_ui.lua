-- Aleph 1.4.6: the one dialog BookOrbit's sync code opens itself (a notice
-- with a title and a text), as KOReader's message, which "Aleph dialogs"
-- restyles.
local DialogUI = {}

function DialogUI.notice(o)
    o = o or {}
    local text = tostring(o.title or "")
    if o.text and o.text ~= "" then text = text .. "\n\n" .. tostring(o.text) end
    local UIManager = require("ui/uimanager")
    local box = require("ui/widget/infomessage"):new{ text = text }
    UIManager:show(box)
    return box
end

return DialogUI
