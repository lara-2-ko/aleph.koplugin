-- Aleph 1.4.6: BookOrbit's question when its place for the open book differs
-- from this one (Jump or Stay), as a KOReader question box, worded like
-- Aleph's Dropbox sync question.
local T = require("ffi/util").template
local _ = require("aleph_gettext")

local BookSheet = {}

local function pct(value)
    value = tonumber(value)
    if not value then return "?" end
    return tostring(math.floor(value * 100 + 0.5))
end

-- prompt: remote ({ percentage, device, device_name, timestamp }), newer,
-- before_upload, on_jump, on_stay.
function BookSheet.openPrompt(plugin, prompt)
    local UIManager = require("ui/uimanager")
    local remote = prompt.remote or {}
    local who = require("aleph_bo_device_names").label(remote.device, remote.device_name)
    who = who and T(_("BookOrbit (%1)"), who) or "BookOrbit"
    local here = 0
    pcall(function() here = plugin:getLastPercent() end)
    local resolved = false
    local function once(fn)
        return function()
            if resolved then return end
            resolved = true
            if fn then fn() end
        end
    end
    UIManager:show(require("ui/widget/confirmbox"):new{
        text = T(_("%1 is at %2%.\nYou are at %3%.\n\nGo there?"), who, pct(remote.percentage), pct(here)),
        ok_text = _("Go"),
        cancel_text = _("Stay here"),
        ok_callback = once(prompt.on_jump),
        cancel_callback = once(prompt.on_stay),
    })
end

-- BookOrbit's "This book" sheet: Aleph has its own reader sheet, so nothing.
function BookSheet.open() end

return BookSheet
