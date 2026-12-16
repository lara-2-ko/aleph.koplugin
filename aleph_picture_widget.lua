-- Aleph modification, 2026-12-12 (1.4.83): the Picture widget.
--[[--
A Decor widget that shows a picture of the reader's own (a Reddit reader
asked for "a simple widget that lets you display .png files"). Customize
Home > + Add widget > Decor > Picture opens a picture chooser (JPG, PNG,
WebP, GIF, BMP, SVG; it starts where the wallpaper's does); the picture is
copied to Aleph's settings, so it stays if the file is moved or deleted.
Each Picture widget keeps its own picture: there can be several.

A tap on the widget: Change picture, and Fill the tile / Show the whole
picture. A widget without a picture (its file gone) asks for one.

    item.props.id                 the widget's picture, by id
    settings.pictures[id]         { file = copy, fit = "fill"|"whole",
                                    name = original file name, at = time }
    settings/aleph_pictures/      the copies, <id>.<ext>

A picture is scaled once per tile size and kept (a few at most) while Home
is open; Home's close lets them go. Copies no widget uses any more go a day
after they were chosen (Picture.prune), so one being added is never taken.
]]

local Blitbuffer = require("ffi/blitbuffer")
local Geom = require("ui/geometry")
local Widget = require("ui/widget/widget")
local _ = require("aleph_gettext")

local Picture = {}

Picture.DIR_NAME = "aleph_pictures"
Picture.KEEP_UNUSED = 24 * 3600
Picture.CACHE_MAX = 4

local function lfs() return require("libs/libkoreader-lfs") end
local function settingsDir() return require("datastorage"):getSettingsDir() end
function Picture.dir() return settingsDir() .. "/" .. Picture.DIR_NAME end

local function stored(settings)
    settings = settings or require("aleph_prefs").get()
    local p = type(settings) == "table" and settings.pictures
    return type(p) == "table" and p or {}
end

-- The picture of widget `id`: { file, fit, name }, or nil when there is none
-- (or its copy is gone).
function Picture.config(id, settings)
    if type(id) ~= "string" then return nil end
    local c = stored(settings)[id]
    if type(c) ~= "table" or type(c.file) ~= "string" then return nil end
    if lfs().attributes(c.file, "mode") ~= "file" then return nil end
    return { file = c.file, fit = c.fit == "whole" and "whole" or "fill", name = c.name }
end

-- A new widget's id: 12 hex characters.
function Picture.newId()
    local f = io.open("/dev/urandom", "rb")
    local raw = f and f:read(6)
    if f then f:close() end
    if raw and #raw == 6 then
        return (raw:gsub(".", function(c) return string.format("%02x", c:byte()) end))
    end
    return string.format("%08x%04x", os.time() % 4294967296, math.random(0, 65535))
end

-- Copies `path` for widget `id` and returns the copy's path, or nil, why.
-- An earlier copy of another type goes.
-- 1.4.86: a picture is decoded whole before it is made
-- smaller (KOReader cannot decode a smaller copy), so a very large one could
-- take more memory than an e-reader has. Its size is read from the file's
-- first bytes (PNG, JPEG, GIF, BMP, WebP) and one too large is refused.
Picture.MAX_PIXELS = 16 * 1000 * 1000
Picture.MAX_PIXELS_SMALL = 8 * 1000 * 1000
Picture.MAX_FILE = 30 * 1024 * 1024
local function be16(s, i) return s:byte(i) * 256 + s:byte(i + 1) end
local function be32(s, i) return ((s:byte(i) * 256 + s:byte(i + 1)) * 256 + s:byte(i + 2)) * 256 + s:byte(i + 3) end
local function le16(s, i) return s:byte(i) + s:byte(i + 1) * 256 end
local function le24(s, i) return s:byte(i) + s:byte(i + 1) * 256 + s:byte(i + 2) * 65536 end
local function le32(s, i) return le16(s, i) + le16(s, i + 2) * 65536 end
-- Width and height from a picture's header, or nil.
function Picture.dimensions(head)
    head = tostring(head or "")
    if #head >= 24 and head:sub(1, 8) == "\137PNG\r\n\26\n" then return be32(head, 17), be32(head, 21) end
    if #head >= 10 and (head:sub(1, 6) == "GIF87a" or head:sub(1, 6) == "GIF89a") then return le16(head, 7), le16(head, 9) end
    if #head >= 26 and head:sub(1, 2) == "BM" then
        local h = le32(head, 23); if h >= 2147483648 then h = 4294967296 - h end
        return le32(head, 19), h
    end
    if #head >= 30 and head:sub(1, 4) == "RIFF" and head:sub(9, 12) == "WEBP" then
        local kind = head:sub(13, 16)
        if kind == "VP8X" then return le24(head, 25) + 1, le24(head, 28) + 1 end
        if kind == "VP8 " and #head >= 30 then return le16(head, 27) % 16384, le16(head, 29) % 16384 end
        if kind == "VP8L" and #head >= 25 then
            local b1, b2, b3, b4 = head:byte(22, 25)
            return 1 + b1 + (b2 % 64) * 256, 1 + math.floor(b2 / 64) + b3 * 4 + (b4 % 16) * 1024
        end
    end
    -- 1.4.87: SVG: its width and height, else its viewBox.
    local svg = head:match("<svg[^>]*>")
    if svg then
        local function num(attr)
            local v = svg:match("[%s]" .. attr .. '%s*=%s*"%s*([%d%.]+)%s*[pP]?[xX]?%s*"') or svg:match("[%s]" .. attr .. "%s*=%s*'%s*([%d%.]+)%s*[pP]?[xX]?%s*'")
            return tonumber(v)
        end
        local w, h = num("width"), num("height")
        if not (w and h) then
            local vb = svg:match('viewBox%s*=%s*"([^"]+)"') or svg:match("viewBox%s*=%s*'([^']+)'")
            if vb then
                local a = {}
                for n in vb:gmatch("[%-%d%.]+") do a[#a + 1] = tonumber(n) end
                w, h = a[3], a[4]
            end
        end
        if w and h and w > 0 and h > 0 then return math.ceil(w), math.ceil(h) end
        return nil
    end
    if #head >= 4 and head:sub(1, 2) == "\255\216" then
        local i = 3
        while i + 8 <= #head do
            if head:byte(i) ~= 255 then return nil end
            local m = head:byte(i + 1)
            if m == 216 or (m >= 208 and m <= 215) or m == 1 then i = i + 2
            else
                local len = be16(head, i + 2)
                if (m >= 192 and m <= 207) and m ~= 196 and m ~= 200 and m ~= 204 then
                    return be16(head, i + 7), be16(head, i + 5)
                end
                i = i + 2 + len
            end
        end
    end
    return nil
end
-- Too large to show: the reason, else nil. `small` and `size` are for tests.
function Picture.tooLarge(path, small, size)
    size = size or lfs().attributes(path, "size")
    if tonumber(size) and tonumber(size) > Picture.MAX_FILE then
        return _("This picture file is too large for an e-reader. Choose a smaller one.")
    end
    local f = io.open(path, "rb")
    if not f then return nil end
    -- (1.4.87: up to 512 KB, so a JPEG's size is found after a large EXIF block)
    local head = f:read(512 * 1024)
    f:close()
    local w, h = Picture.dimensions(head)
    if small == nil then pcall(function() small = require("aleph_mem").small() end) end
    local max = small and Picture.MAX_PIXELS_SMALL or Picture.MAX_PIXELS
    -- 1.4.87: a picture whose size cannot be read is not used.
    if not (w and h) then
        return _("Aleph could not read this picture's size, so it is not used. Try a PNG or JPEG.")
    end
    if w * h > max then
        return require("ffi/util").template(_("This picture is too large for this e-reader (%1 × %2). Choose one up to about %3 megapixels."), w, h, math.floor(max / 1000000))
    end
    return nil
end

-- 1.4.87: the new copy is made beside the old one
-- (<id>.<ext>.part), checked, and only then put in its place; the widget's
-- earlier copy (of another type) goes after that. A failed copy leaves the
-- widget's picture as it was.
function Picture.adopt(path, id)
    local WP = require("aleph_wallpaper")
    if not WP.isPicture(path) then return nil, _("This is not a picture Aleph can show.") end
    local big = Picture.tooLarge(path)
    if big then return nil, big end
    local ext = (tostring(path):match("%.([^%.]+)$") or "jpg"):lower()
    local dir = Picture.dir()
    pcall(function() require("util").makePath(dir) end)
    local dest = dir .. "/" .. id .. "." .. ext
    if path == dest then return dest end
    local part = dest .. ".part"
    os.remove(part)
    local ok, err = pcall(require("ffi/util").copyFile, path, part)
    local want = lfs().attributes(path, "size")
    local got = lfs().attributes(part, "size")
    if not ok or err == false or lfs().attributes(part, "mode") ~= "file" or (want and got ~= want) then
        os.remove(part)
        return nil, ok and err ~= false and _("The picture could not be copied.") or tostring(err)
    end
    if not os.rename(part, dest) then
        os.remove(part)
        return nil, _("The picture could not be copied.")
    end
    -- Now that the new one is in place: the widget's copies of other types.
    local okd, iter, st = pcall(lfs().dir, dir)
    if okd then
        for entry in iter, st do
            if entry:sub(1, #id + 1) == id .. "." and dir .. "/" .. entry ~= dest and Picture.ownCopy(dir .. "/" .. entry) then
                os.remove(dir .. "/" .. entry)
            end
        end
    end
    return dest
end

-- The picture ids the board uses, in every screen layout (and the layouts
-- kept from before free placement).
function Picture.usedIds(settings)
    local used = {}
    local board = type(settings) == "table" and settings[require("aleph_board_store").SETTING_KEY]
    local function walk(layouts)
        if type(layouts) ~= "table" then return end
        for _k, layout in pairs(layouts) do
            local pages = type(layout) == "table" and layout.pages
            if type(pages) == "table" then
                for _i, page in pairs(pages) do
                    for _j, it in ipairs(type(page) == "table" and type(page.items) == "table" and page.items or {}) do
                        if type(it) == "table" and it.type == "picture" and type(it.props) == "table" and type(it.props.id) == "string" then
                            used[it.props.id] = true
                        end
                    end
                end
            end
        end
    end
    if type(board) == "table" then
        walk(board.custom)
        walk(board.before_free)
    end
    return used
end

-- Whether `path` is one of Aleph's own copies: settings/aleph_pictures/<id>.<ext>.
function Picture.ownCopy(path)
    if type(path) ~= "string" then return false end
    local dir = Picture.dir()
    if path:sub(1, #dir + 1) ~= dir .. "/" then return false end
    return path:sub(#dir + 2):match("^%x+%.%w+$") ~= nil
end

-- Pictures no widget uses, chosen more than KEEP_UNUSED ago: their copies
-- and settings go. Returns the new settings table (or the same one when
-- nothing went) and how many went. `now` is for tests.
function Picture.prune(settings, now)
    now = now or os.time()
    local pics = stored(settings)
    local used = Picture.usedIds(settings)
    local keep, gone = {}, 0
    for id, c in pairs(pics) do
        local old = type(c) == "table" and (tonumber(c.at) or 0) or 0
        if used[id] or now - old < Picture.KEEP_UNUSED then
            keep[id] = c
        else
            gone = gone + 1
            -- 1.4.86: only a copy Aleph made, in its own
            -- folder and named as it names them, is deleted.
            if type(c) == "table" and Picture.ownCopy(c.file) then os.remove(c.file) end
        end
    end
    return keep, gone
end

-- ------------------------------------------------------------ the picture
local cache = {} -- { key, bb, w, h } newest last

local function screenType()
    local t
    pcall(function() t = require("device").screen.bb:getType() end)
    if t then return t end
    local colour = false
    pcall(function() colour = require("device").screen:isColorEnabled() end)
    return colour and Blitbuffer.TYPE_BBRGB32 or Blitbuffer.TYPE_BB8
end

function Picture.release()
    for _i, e in ipairs(cache) do pcall(e.bb.free, e.bb) end
    cache = {}
end
function Picture.cacheSize() return #cache end

-- Whether a decoded picture carries an alpha channel (grey + alpha, or
-- RGBA as MuPDF gives a PNG with transparency).
function Picture.hasAlpha(bb)
    local ok, t = pcall(function() return bb:getType() end)
    if not ok or t == nil then return false end
    return t == Blitbuffer.TYPE_BB8A or t == Blitbuffer.TYPE_BBRGB32
end

-- Where a picture iw x ih goes in a w x h space: its scaled size, the part
-- of it shown (sx, sy) and where it is drawn (dx, dy). fit: "fill" (the
-- whole space, edges trimmed) or "whole" (all of it, centred).
function Picture.place(iw, ih, w, h, fit)
    local scale = fit == "whole" and math.min(w / iw, h / ih) or math.max(w / iw, h / ih)
    local sw = math.max(1, math.floor(iw * scale + 0.5))
    local sh = math.max(1, math.floor(ih * scale + 0.5))
    if fit == "whole" then
        sw, sh = math.min(sw, w), math.min(sh, h)
        return { sw = sw, sh = sh, sx = 0, sy = 0, dx = math.floor((w - sw) / 2), dy = math.floor((h - sh) / 2), cw = sw, ch = sh }
    end
    return { sw = sw, sh = sh, sx = math.floor((sw - w) / 2), sy = math.floor((sh - h) / 2), dx = 0, dy = 0, cw = w, ch = h }
end

-- The picture at w x h as fitted: a blitbuffer of the part shown and where
-- it goes ({ bb, dx, dy }), or nil.
function Picture.image(c, w, h)
    local key = table.concat({ c.file, tostring(lfs().attributes(c.file, "modification")), w, h, c.fit }, "|")
    for i, e in ipairs(cache) do
        if e.key == key then
            table.remove(cache, i)
            table.insert(cache, e)
            return e
        end
    end
    -- 1.4.86: every picture made here is freed on the way
    -- out, also when a step fails (KOReader's scaling frees the original
    -- only when it succeeds). A copy too large is not decoded at all.
    if Picture.tooLarge(c.file) then return nil end
    local src, scaled, out
    local ok, made = pcall(function()
        local RenderImage = require("ui/renderimage")
        src = RenderImage:renderImageFile(c.file, false)
        if not src then return nil end
        local p = Picture.place(src:getWidth(), src:getHeight(), w, h, c.fit)
        scaled = RenderImage:scaleBlitBuffer(src, p.sw, p.sh, true)
        if scaled ~= src then src = nil end -- (freed by the scaling)
        -- 1.5.4: a picture with transparent parts (a PNG with an alpha
        -- channel) keeps them: it is copied with its alpha and painted
        -- blended over the Home screen. Copied onto white with a plain
        -- blit, the transparent pixels (black, alpha 0) showed black.
        local alpha = Picture.hasAlpha(scaled)
        out = Blitbuffer.new(p.cw, p.ch, alpha and scaled:getType() or screenType())
        if not alpha then out:fill(Blitbuffer.COLOR_WHITE) end
        out:blitFrom(scaled, 0, 0, p.sx, p.sy, p.cw, p.ch)
        return { key = key, bb = out, dx = p.dx, dy = p.dy, alpha = alpha }
    end)
    if scaled then pcall(scaled.free, scaled) end
    if src and src ~= scaled then pcall(src.free, src) end
    if not (ok and made) and out then pcall(out.free, out) end
    if not ok or not made then
        if not ok then require("logger").warn("Aleph: picture could not be drawn:", made) end
        return nil
    end
    table.insert(cache, made)
    while #cache > Picture.CACHE_MAX do
        local old = table.remove(cache, 1)
        pcall(old.bb.free, old.bb)
    end
    return made
end

local PictureView = Widget:extend{ w = 0, h = 0, pic = nil }
function PictureView:getSize() return Geom:new{ w = self.w, h = self.h } end
function PictureView:paintTo(bb, x, y)
    self.dimen = Geom:new{ x = x, y = y, w = self.w, h = self.h }
    local p = self.pic
    if p and p.bb then
        local w, h = p.bb:getWidth(), p.bb:getHeight()
        if p.alpha then
            -- MuPDF decodes with premultiplied alpha.
            local dither = false
            pcall(function() dither = require("device").screen.sw_dithering and true or false end)
            local name = dither and "ditherpmulalphablitFrom" or "pmulalphablitFrom"
            if not bb[name] then name = bb.pmulalphablitFrom and "pmulalphablitFrom" or "alphablitFrom" end
            bb[name](bb, p.bb, x + p.dx, y + p.dy, 0, 0, w, h)
        else
            bb:blitFrom(p.bb, x + p.dx, y + p.dy, 0, 0, w, h)
        end
    end
end
Picture.View = PictureView

-- ------------------------------------------------------------ the tile
-- Kept inside the tile's rounded outline.
function Picture.inset()
    return require("aleph_board_metrics").px(6)
end

function Picture.tile(ctx, w, h, props)
    local BoardUI = require("aleph_board_ui")
    local BoardMetrics = require("aleph_board_metrics")
    local px, INK = BoardMetrics.px, BoardMetrics.INK
    local c = Picture.config(props and props.id)
    if c then
        local pad = Picture.inset()
        local iw, ih = math.max(1, w - 2 * pad), math.max(1, h - 2 * pad)
        local pic = Picture.image(c, iw, ih)
        if pic then
            return BoardUI.overlay(w, h, { { widget = PictureView:new{ w = iw, h = ih, pic = pic }, x = pad, y = pad } })
        end
    end
    -- No picture yet (or it could not be drawn): ask for one.
    local small = h < px(110)
    local tw = w - 2 * px(10)
    local items = { BoardUI.flex(0), BoardUI.icon("image", px(small and 22 or 30), { col = "g4" }) }
    if not small or w > px(200) then
        items[#items + 1] = BoardUI.space(nil, px(6))
        items[#items + 1] = BoardUI.text(c and _("The picture could not be shown") or _("Tap to choose a picture"),
            { s = 13, col = INK.g4, w = tw, lines = 2, align = "center" })
    end
    items[#items + 1] = BoardUI.flex(0)
    return BoardUI.vstack({ w = w, h = h, align = "center" }, items)
end

-- What the tile depends on beyond its size.
function Picture.sig(ctx, props)
    local c = Picture.config(props and props.id)
    if not c then return "none" end
    return c.file .. ":" .. tostring(lfs().attributes(c.file, "modification")) .. ":" .. c.fit
end

-- ------------------------------------------------------------ choosing
local function save(browser, id, change)
    local all = {}
    for k, v in pairs(stored(browser.settings)) do all[k] = v end
    local c = {}
    for k, v in pairs(type(all[id]) == "table" and all[id] or {}) do c[k] = v end
    change(c)
    all[id] = c
    browser:persistSetting("pictures", all)
end

-- Opens the picture chooser; on_chosen(copy) after a picture was copied for `id`.
function Picture.choose(browser, id, on_chosen)
    local UIManager = require("ui/uimanager")
    local T = require("ffi/util").template
    local WP = require("aleph_wallpaper")
    local s = browser.settings or {}
    local start = WP.startFolder(s.picture_dir or s.wallpaper_dir)
    UIManager:show(require("ui/widget/pathchooser"):new{
        select_directory = false, select_file = true, path = start,
        title = _("Choose a picture"),
        file_filter = function(name) return WP.isPicture(name) end,
        onConfirm = function(path)
            local copy, err = Picture.adopt(path, id)
            if not copy then
                return browser:message(T(_("The picture could not be copied.\n%1"), tostring(err)))
            end
            Picture.release()
            local dir = tostring(path):match("^(.*)/[^/]*$")
            if dir and dir ~= "" then browser:persistSetting("picture_dir", dir) end
            save(browser, id, function(c)
                c.file = copy
                c.fit = c.fit or "fill"
                c.name = tostring(path):match("([^/]*)$")
                c.at = os.time()
            end)
            if on_chosen then on_chosen(copy) end
        end,
    })
end

local function tidy(browser)
    pcall(function()
        local keep, gone = Picture.prune(browser.settings)
        if gone > 0 then browser:persistSetting("pictures", next(keep) and keep or nil) end
    end)
end

-- Customize Home > + Add widget > Picture: the picture first, then the widget.
function Picture.chooseNew(browser, entry)
    tidy(browser)
    local id = Picture.newId()
    Picture.choose(browser, id, function()
        browser:boardEditRun({ kind = "sheet-add", entry = entry, props = { id = id } })
    end)
end

-- A tap on the widget.
function Picture.openMenu(browser, id)
    if type(id) ~= "string" then return end
    local function redraw() if not browser.closed then browser:updateItems(nil, true) end end
    local c = Picture.config(id, browser.settings)
    if not c then return Picture.choose(browser, id, redraw) end
    tidy(browser)
    browser:choices(_("Picture"), {
        { _("Change picture"), function() Picture.choose(browser, id, redraw) end },
        { c.fit == "fill" and _("Show the whole picture") or _("Fill the tile"), function()
            save(browser, id, function(x) x.fit = c.fit == "fill" and "whole" or "fill" end)
            redraw()
        end },
    })
end

return Picture
