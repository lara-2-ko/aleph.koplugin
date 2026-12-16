-- Modified for Aleph, 2026-11-07. Unofficial local-only fork. See NOTICE.
local T = require("ffi/util").template
local _ = require("aleph_gettext")
local BoardUtil = {}
-- Aleph, 1.5.2: an ISO time as seconds, its zone heeded: "Z" is UTC, "+03:00"
-- / "-0500" that far from UTC; with no zone, UTC when `bare` is "utc", else
-- the e-reader's own time. KOReader's datetime.stringISO8601ToSeconds reads
-- every time as the e-reader's own, so Aleph's last-read times (saved as UTC,
-- "...Z") read as hours off east or west of UTC: "3 h ago" just after
-- closing a book at UTC+3 (GitHub issue 19).
function BoardUtil.isoToSeconds(value, bare)
    if type(value) ~= "string" then return nil end
    local year, month, day, hour, min, sec, rest = value:match("^%s*(%d%d%d%d)-(%d%d)-(%d%d)[T ](%d%d):(%d%d):(%d%d)(.*)$")
    if not year then return nil end
    local fields = { year = tonumber(year), month = tonumber(month), day = tonumber(day),
        hour = tonumber(hour), min = tonumber(min), sec = tonumber(sec) }
    rest = rest:gsub("^%.%d+", "")
    local sign, zh, zm = rest:match("^([%+%-])(%d%d):?(%d%d)")
    if rest:match("^[Zz]") then sign, zh, zm = "+", "00", "00" end
    if not sign and bare ~= "utc" then return os.time(fields) end
    local as_local = os.time(fields)
    if not as_local then return nil end
    -- The probe table must infer DST exactly like the parsed table above did
    -- (os.date("!*t") pins isdst=false), and is taken at that moment, so a
    -- time on the other side of a DST change gets its own offset.
    local probe = os.date("!*t", as_local)
    probe.isdst = nil
    local utc = as_local + (as_local - os.time(probe))
    if sign then
        local shift = tonumber(zh) * 3600 + tonumber(zm) * 60
        utc = sign == "+" and utc - shift or utc + shift
    end
    return utc
end

-- Times without a zone are UTC here, as before.
local function parseIsoTimestamp(value) return BoardUtil.isoToSeconds(value, "utc") end

-- A coarse relative label for a UTC timestamp: "just now", "12 min ago",
-- "3 h ago", "yesterday", "5 days ago". Nil when the value cannot be parsed.
function BoardUtil.formatRelativeTime(value, now)
    local timestamp = parseIsoTimestamp(value)
    if not timestamp then return nil end
    now = now or os.time()
    local delta = now - timestamp
    if delta < 0 then delta = 0 end
    if delta < 60 then
        return _("just now")
    end
    if delta < 3600 then
        return T(_("%1 min ago"), math.floor(delta / 60))
    end
    if delta < 86400 then
        return T(_("%1 h ago"), math.floor(delta / 3600))
    end
    local days = math.floor(delta / 86400)
    if days == 1 then
        return _("yesterday")
    end
    return T(_("%1 days ago"), days)
end

function BoardUtil.readingStreakDays(dashboard, fallback)
    local reading_streak = dashboard and dashboard.readingStreak
    local current_streak = reading_streak and tonumber(reading_streak.currentStreak)
    if current_streak then return current_streak end
    return tonumber(fallback) or 0
end


return BoardUtil
