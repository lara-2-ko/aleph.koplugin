-- Aleph 1.4.6: the progress of BookOrbit's library sync (aleph_bo_sweep.lua),
-- shown with Aleph's pills instead of BookOrbit's sync sheet: a loading pill
-- while it runs, then how it ended.
local T = require("ffi/util").template
local _ = require("aleph_gettext")
local Toast = require("aleph_toast")

local SyncSheet = {}

function SyncSheet.open(o)
    o = o or {}
    local sheet = { closed = false }
    local pill
    function sheet:progressed(status, done, total)
        if self.closed or self.result then return end
        local text = tostring(status or "")
        if tonumber(done) and tonumber(total) and total > 0 then
            text = T(_("BookOrbit: %1 (%2 of %3)"), text, done, total)
        else
            text = T(_("BookOrbit: %1"), text)
        end
        -- A tap hides the pill; the sync carries on (it resumes where it
        -- stopped anyway) and says how it ended.
        pill = Toast.loading(text)
    end
    -- result: title, sub, stats ({ value, label }), notes, error.
    function sheet:finished(result)
        if self.closed then return end
        self.result = result or {}
        self.closed = true
        if pill and pill.close and not pill.closed then pcall(pill.close, pill) end
        local text = tostring(self.result.title or "")
        if self.result.sub and self.result.sub ~= "" then text = text .. " · " .. tostring(self.result.sub) end
        if self.result.error then Toast.error(text) else Toast.show(text, { timeout = 4 }) end
    end
    return sheet
end

return SyncSheet
