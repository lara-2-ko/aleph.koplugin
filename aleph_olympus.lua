-- Aleph modification, 2026-11-28: the Olympus widget and its colours.
--[[--
Olympus (olympus.koplugin, a reading game by gapmagic, AGPL-3.0) keeps its
state in settings/olympus.lua and draws its creatures, food and eggs in four
greys. Aleph copies nothing of it: it reads the state, the roster and the
sprites from the Olympus folder the reader installed. A coloured copy of
Olympus brings its sprites ready painted (.rgb); the original's are shown in
grey (1.3.937: Aleph no longer paints them).

  Olympus.installed()          whether the plugin folder is there
  Olympus.read()               the summary below, or nil when there is no save
  Olympus.sprite(file, size, colour)   a scaled image to paint: a coloured
                               copy's in colour when `colour`; or nil
  Olympus.widget(file, size, colour)   the same as a widget

The summary: { char = { id, key, name, tier, tier_name } | nil, pages, goal,
met, streak, ember, hatched, total, eggs = { { tier, stage, cold } … },
food }.
]]

local Geom = require("ui/geometry")
local Widget = require("ui/widget/widget")
local logger = require("logger")

local Olympus = {}

local PER_TIER = 30
local GOALS = { 5, 10, 20 }
local PAGES_PER_FOOD = 5
local TIER_NAMES = { "Creature", "Olympian", "Titan" }
local EGG_NAMES = { "clay", "silver", "gold" }

local function fileExists(p)
    local ok, lfs = pcall(require, "libs/libkoreader-lfs")
    return ok and lfs and lfs.attributes(p, "mode") == "file" or false
end

-- Where the plugin is installed, or nil.
function Olympus.dir()
    local ok, DataStorage = pcall(require, "datastorage")
    if not ok or not DataStorage then return nil end
    local base = DataStorage:getDataDir() .. "/plugins/olympus.koplugin"
    if fileExists(base .. "/olympus_rules.lua") then return base end
    return nil
end

function Olympus.installed()
    return Olympus.dir() ~= nil
end

local roster_cache
local function roster()
    if roster_cache then return roster_cache end
    local dir = Olympus.dir()
    if not dir then return {} end
    local ok, r = pcall(dofile, dir .. "/olympus_roster_en.lua")
    roster_cache = ok and type(r) == "table" and r or {}
    return roster_cache
end

local function rawState()
    local ok, DataStorage = pcall(require, "datastorage")
    local ok2, LuaSettings = pcall(require, "luasettings")
    if not ok or not ok2 then return nil end
    local p = DataStorage:getSettingsDir() .. "/olympus.lua"
    if not fileExists(p) then return nil end
    local ok3, settings = pcall(LuaSettings.open, LuaSettings, p)
    if not ok3 or not settings then return nil end
    local state = settings:readSetting("state")
    return type(state) == "table" and state or nil
end

local function crackStage(read, pages)
    if not pages or pages <= 0 then return 0 end
    local pct = math.floor((read or 0) * 100 / pages)
    if pct >= 75 then return 3 end
    if pct >= 50 then return 2 end
    if pct >= 25 then return 1 end
    return 0
end

-- The summary of a saved state; `names` is the roster (id → { key, name }).
function Olympus.summarise(state, names)
    if type(state) ~= "table" then return nil end
    names = names or {}
    local out = { hatched = 0, total = #names > 0 and #names or 3 * PER_TIER, eggs = {}, pages = 0, goal = GOALS[1], streak = 0 }
    for id, yes in pairs(type(state.hatched) == "table" and state.hatched or {}) do
        if yes and type(id) == "number" then out.hatched = out.hatched + 1 end
    end
    local c = type(state.companion) == "table" and state.companion or {}
    if type(c.char) == "number" then
        local tier = math.floor((c.char - 1) / PER_TIER) + 1
        local r = names[c.char] or {}
        out.char = { id = c.char, key = r.key, name = r.name or ("#" .. c.char), tier = tier, tier_name = TIER_NAMES[tier] }
        out.goal = GOALS[tier] or GOALS[1]
    end
    out.pages = tonumber(c.today_pages) or 0
    out.met = c.goal_met == true
    out.streak = tonumber(c.streak) or 0
    out.ember = c.ember == true
    out.food = math.min(4, math.floor(out.pages / PAGES_PER_FOOD))
    local today
    pcall(function()
        local t = os.date("*t")
        today = math.floor(os.time({ year = t.year, month = t.month, day = t.day, hour = 12 }) / 86400)
    end)
    for _i, sl in ipairs(type(state.slots) == "table" and state.slots or {}) do
        if type(sl) == "table" and sl.used then
            local last = tonumber(sl.last_read_day)
            local cold = (today and last and last >= 0 and today - last >= 7) and true or false
            out.eggs[#out.eggs + 1] = { tier = tonumber(sl.tier) or 1, stage = crackStage(sl.read_pages, sl.pages), cold = cold }
        end
    end
    return out
end

function Olympus.read()
    if not Olympus.dir() then return nil end
    local state = rawState()
    if not state then return nil end
    return Olympus.summarise(state, roster())
end

---------------------------------------------------------------------------
-- Sprites
---------------------------------------------------------------------------

local cache_key, cache_bb

local function spritePath(file)
    local dir = Olympus.dir()
    if not dir then return nil end
    local nm = tostring(file):gsub("[^%w_]", "")
    -- The creatures' big sprites are in sprites/240; the rest in sprites.
    local big = dir .. "/sprites/240/" .. nm .. ".png"
    if fileExists(big) then return big end
    return dir .. "/sprites/" .. nm .. ".png"
end

-- Aleph modification, 2026-11-30 (1.3.523): the coloured copy of Olympus ships its
-- sprites already painted, as raw RGB files (sprites/name.rgb and sprites/240/name.rgb,
-- width x height x 3 bytes) and no PNGs. They are read here as they are, with no painting.
local function rgbPath(file)
    local dir = Olympus.dir()
    if not dir then return nil end
    local nm = tostring(file):gsub("[^%w_]", "")
    local big = dir .. "/sprites/240/" .. nm .. ".rgb"
    if fileExists(big) then return big end
    local small = dir .. "/sprites/" .. nm .. ".rgb"
    if fileExists(small) then return small end
    return nil
end

-- The picture of a ready-painted sprite as an RGB32 buffer (grey when not `colour`).
local function rgbImage(path, colour)
    local Blitbuffer = require("ffi/blitbuffer")
    if not Blitbuffer.TYPE_BBRGB32 then return nil end
    local f = io.open(path, "rb")
    if not f then return nil end
    local data = f:read("*a")
    f:close()
    local side = math.floor(math.sqrt(#data / 3) + 0.5)
    if side <= 0 or side * side * 3 ~= #data then return nil end
    local out = Blitbuffer.new(side, side, Blitbuffer.TYPE_BBRGB32)
    out:fill(Blitbuffer.COLOR_WHITE)
    local byte = string.byte
    for i = 0, side * side - 1 do
        local r, g, b = byte(data, i * 3 + 1, i * 3 + 3)
        if not (r == 255 and g == 255 and b == 255) then
            if not colour then
                local l = math.floor(0.299 * r + 0.587 * g + 0.114 * b + 0.5)
                r, g, b = l, l, l
            end
            out:setPixel(i % side, math.floor(i / side), Blitbuffer.ColorRGB32(r, g, b, 0xFF))
        end
    end
    return out
end

-- Aleph modification, 2026-11-30 (1.3.524): the white square round a sprite must not show
-- against the colour of an accented widget. The near-white pixels joined to the border of
-- the picture (flood fill, so the white inside an egg is kept) are found once per sprite and
-- size, and the picture is then painted only where it is opaque, in horizontal runs. No
-- alpha channel is used. Any error gives nil and the picture is painted whole, as before.
local spans_cache = {}

local function findSpans(bb)
    local w, h = bb:getWidth(), bb:getHeight()
    local LIMIT = 235
    local white = {}
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local c = bb:getPixel(x, y):getColorRGB32()
            white[y * w + x] = c.r >= LIMIT and c.g >= LIMIT and c.b >= LIMIT
        end
    end
    local bg, stack, n = {}, {}, 0
    local function push(x, y)
        if x < 0 or y < 0 or x >= w or y >= h then return end
        local i = y * w + x
        if bg[i] or not white[i] then return end
        bg[i] = true
        n = n + 1
        stack[n] = i
    end
    for x = 0, w - 1 do push(x, 0); push(x, h - 1) end
    for y = 0, h - 1 do push(0, y); push(w - 1, y) end
    -- Holes inside a sprite (between the body and an arm, say) are painted
    -- #feffff by the colour art; they are transparent like the outside.
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local c = bb:getPixel(x, y):getColorRGB32()
            if c.r == 254 and c.g == 255 and c.b == 255 then push(x, y) end
        end
    end
    while n > 0 do
        local i = stack[n]
        stack[n] = nil
        n = n - 1
        local x, y = i % w, (i - i % w) / w
        push(x + 1, y); push(x - 1, y); push(x, y + 1); push(x, y - 1)
    end
    local rows = {}
    for y = 0, h - 1 do
        local runs, x = {}, 0
        while x < w do
            if bg[y * w + x] then
                x = x + 1
            else
                local x0 = x
                while x < w and not bg[y * w + x] do x = x + 1 end
                runs[#runs + 1] = { x0, x - x0 }
            end
        end
        rows[y] = runs
    end
    return rows
end

local function spansFor(key, bb)
    local rows = spans_cache[key]
    if rows == nil then
        local ok, r = pcall(findSpans, bb)
        rows = ok and r or false
        if not ok then logger.info("Aleph: Olympus background not cleared:", r) end
        spans_cache[key] = rows
    end
    return rows
end

-- A sprite scaled to `size` square. 1.3.937: Aleph paints nothing itself: the
-- coloured copy of Olympus brings its sprites in colour (grey when not
-- `colour`), and the original Olympus's are shown as drawn. One image is kept.
function Olympus.sprite(file, size, colour)
    local ready = rgbPath(file)
    local p = ready or spritePath(file)
    if not p then return nil end
    local key = table.concat({ file, size, ready and (colour and "ready" or "ready-grey") or "grey" }, "|")
    if cache_key == key and cache_bb then return cache_bb end
    local ok, RenderImage = pcall(require, "ui/renderimage")
    if not ok then return nil end
    local native
    if ready then
        native = rgbImage(ready, colour)
    else
        local ok2
        ok2, native = pcall(RenderImage.renderImageFile, RenderImage, p, false)
        if not ok2 then native = nil end
    end
    if not native then
        logger.info("Aleph: Olympus sprite not read:", p)
        return nil
    end
    local bb = native
    local scaled = RenderImage:scaleBlitBuffer(bb, size, size, true)
    if cache_bb and cache_bb ~= scaled then pcall(function() cache_bb:free() end) end
    cache_key, cache_bb = key, scaled
    return scaled
end

function Olympus.clear()
    if cache_bb then pcall(function() cache_bb:free() end) end
    cache_key, cache_bb = nil, nil
    spans_cache = {}
    roster_cache = nil
end

local Sprite = Widget:extend{ file = nil, size = 0, colour = false }

function Sprite:getSize() return self.dimen end

function Sprite:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local img = Olympus.sprite(self.file, self.size, self.colour)
    if not img then return end
    local rows
    if self.colour then
        local ok, Blitbuffer = pcall(require, "ffi/blitbuffer")
        if ok and Blitbuffer.TYPE_BBRGB32 and img:getType() == Blitbuffer.TYPE_BBRGB32 then
            rows = spansFor(table.concat({ self.file, self.size }, "|"), img)
        end
    end
    if rows and #rows + 1 == img:getHeight() and img:getWidth() == self.size then
        for yy = 0, self.size - 1 do
            for _, r in ipairs(rows[yy]) do
                bb:blitFrom(img, x + r[1], y + yy, r[1], yy, r[2], 1)
            end
        end
    else
        bb:blitFrom(img, x, y, 0, 0, self.size, self.size)
    end
end

function Olympus.widget(file, size, colour)
    return Sprite:new{ file = file, size = size, colour = colour and true or false, dimen = Geom:new{ w = size, h = size } }
end

function Olympus.eggFile(tier, stage, cold)
    local t = EGG_NAMES[tier] or "clay"
    if cold then return "egg_" .. t .. "_cold" end
    return "egg_" .. t .. "_" .. (stage or 0)
end

return Olympus
