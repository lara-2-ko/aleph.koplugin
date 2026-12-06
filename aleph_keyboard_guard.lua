-- Aleph modification, 2026-11-24 (1.3.66): KOReader stopped (crash.log 24 Nov
-- 20:31) when a finger touched the on-screen keyboard in the instant it was
-- shown, before its keys had a place on screen:
--
--   frontend/ui/widget/virtualkeyboard.lua:380: attempt to index field
--   'dimen' (a nil value)   (update_keyboard < invert < handleEvent)
--
-- It came a moment after tapping Search in the library, with a second tap
-- landing as the keyboard opened. The error is in KOReader's own keyboard,
-- not in Aleph; an error in a touch handler ends the whole program. This
-- catches only that one error, in the keyboard's handleEvent (the touch is
-- lost, nothing else), writes it once to crash.log and lets every other
-- error go on as before.
local Guard = {}

Guard.PATTERN = "attempt to index field 'dimen'"

-- The wrapper around `original` (for tests).
function Guard.wrap(original, log)
    return function(self, ...)
        -- (an event handler gives back one value; no table.pack, LuaJIT may lack it)
        local ok, res = pcall(original, self, ...)
        if ok then return res end
        local err = tostring(res)
        if err:find(Guard.PATTERN, 1, true) then
            if log then pcall(log, err) end
            return true
        end
        error(res, 0)
    end
end

local installed
function Guard.install()
    if installed then return false end
    local ok, VK = pcall(require, "ui/widget/virtualkeyboard")
    if not ok or type(VK) ~= "table" or type(VK.handleEvent) ~= "function" then return false end
    local logged
    VK.handleEvent = Guard.wrap(VK.handleEvent, function(err)
        if logged then return end
        logged = true
        require("logger").warn("Aleph: a touch on the keyboard before it was drawn was ignored (KOReader's keyboard):", err)
    end)
    installed = true
    return true
end

return Guard
