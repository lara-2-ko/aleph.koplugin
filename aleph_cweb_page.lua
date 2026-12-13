-- Aleph modification, 2026-11-21: browsing Calibre-Web (aleph_cweb.lua).
--[[--
One page with a stack of views: the catalogue's lists (Recently added,
Authors, Series, Categories… as the server offers them), their books, a
search, and a book's page with its cover, details and description, and
Download, or Open and Update for a book already on the device.

Opened from Aleph's menu (Go to > Calibre-Web, once a server is set in
Settings > Library > Calibre-Web) or from the Calibre-Web widget. Nothing is
asked of the server before, and nothing while Wi-Fi is off.
]]

local Device = require("device")
local UIManager = require("ui/uimanager")
local T = require("ffi/util").template
local _ = require("aleph_gettext")

local BoardMetrics = require("aleph_board_metrics")
local BoardUI = require("aleph_board_ui")
local CW = require("aleph_cweb")
local MenuPage = require("aleph_menu_page")
local MenuUI = require("aleph_menu_ui")

local INK = BoardMetrics.INK
local px = BoardMetrics.px
local text, vstack, hstack, space, flex, icon = BoardUI.text, BoardUI.vstack, BoardUI.hstack, BoardUI.space, BoardUI.flex, BoardUI.icon
local floor = math.floor

local Page = {}

local function toast(str, glyph)
    pcall(function() require("aleph_toast").show(str, { icon = glyph or "info", timeout = 3 }) end)
end

local WHY = {
    offline = function() return require("aleph_cweb").label(_("Turn on Wi-Fi to browse Calibre-Web.")) end,
    certificate = function() return require("aleph_cweb").label(_("The server's certificate was not accepted, so nothing was sent. Check the date on this e-reader. If your server uses its own certificate, see Settings → Library → Calibre-Web.")) end,
    login = function() return require("aleph_cweb").label(_("Calibre-Web did not accept the username or password. Check them in Settings → Library → Calibre-Web.")) end,
    notfound = function() return require("aleph_cweb").label(_("No catalogue was found at this address. Check it in Settings → Library → Calibre-Web.")) end,
    network = function() return require("aleph_cweb").label(_("Calibre-Web could not be reached. Check the address and that the server is on.")) end,
    server = function() return require("aleph_cweb").label(_("Calibre-Web answered with an error. Try again in a moment.")) end,
    folder = function() return _("The book could not be saved in the download folder.") end,
    -- 1.3.94: the file on the device is another book than the catalogue's entry.
    busy = function() return _("This book is already being downloaded.") end,
    working = function() return _("Aleph is busy with another task. Try again in a moment.") end,
    different = function() return _("Not replaced: the file on this device is a different book.") end,
    exists = function() return _("Already on this device: not downloaded again.") end,
    unchecked = function() return _("Not replaced: the new file could not be checked.") end,
    -- 1.3.940
    damaged = function() return _("The file received is damaged. Nothing was changed.") end,
    unreadable = function() return _("Not replaced: the file on this device could not be read. Delete it and download the book again.") end,
    taken = function() return _("Not downloaded: other files already use this book's name in the download folder.") end,
    write = function() return _("The new catalogue could not be saved. The earlier one is still shown.") end,
    -- 1.3.25: the catalogue is not read while memory is low.
    memory = function() return require("aleph_cweb").label(_("Not enough memory free to read Calibre-Web now. Close the book or restart KOReader, then try again.")) end,
    -- 1.3.32: the background read was stopped by the system.
    killed = function() return require("aleph_cweb").label(_("Calibre-Web could not be read: the e-reader ran short of memory. Restart KOReader, then check Calibre-Web again.")) end,
}
-- 1.4.4: a word in place of an answer is the connection's own error, not the
-- server's. "closed" (and a secure connection's "wrong version number" or
-- "unknown protocol"): something at that address hung up without answering,
-- most often http and https mixed up or another program's port; "refused",
-- "timeout", no route or no such name: nothing could be reached. Before, both
-- read "Calibre-Web answered with an error (closed)", which it had not.
local function connectionWhy(code)
    if type(code) ~= "string" then return nil end
    local c = code:lower()
    if c == "closed" or c:find("wrong version number", 1, true) or c:find("unknown protocol", 1, true)
            or c:find("handshake", 1, true) or c:find("connection reset", 1, true) then
        return "dropped"
    end
    if c:find("refused", 1, true) or c:find("timeout", 1, true) or c:find("timed out", 1, true)
            or c:find("no route", 1, true) or c:find("unreachable", 1, true) or c:find("host not found", 1, true)
            or c:find("name or service", 1, true) or c:find("not known", 1, true) then
        return "network"
    end
    return nil
end
Page.connectionWhy = connectionWhy

local function whyText(why, code)
    if why == "server" and code then
        local conn = connectionWhy(code)
        if conn == "dropped" then
            local CW = require("aleph_cweb")
            if CW.bookorbit() then
                return _("The connection was dropped. Check that the address starts with http:// (not https://, unless your server uses it) and has the right port.")
            end
            return _("The connection was dropped. Check that the address starts with http:// (not https://, unless your server uses it) and has the right port (Calibre-Web: 8083).")
        end
        if conn == "network" then return WHY.network() end
        return T(require("aleph_cweb").label(_("Calibre-Web answered with an error (%1). Try again in a moment.")), tostring(code))
    end
    return (WHY[why] or WHY.network)()
end

Page.whyText = whyText
-- 1.3.943: a new book kept although its contents could not be checked: said,
-- and left longer than the usual toast.
function Page.sayUnchecked()
    pcall(function() require("aleph_toast").show(_("Downloaded, but it could not be checked."), { icon = "info", timeout = 6 }) end)
end

local function sizeText(bytes)
    if not bytes or bytes <= 0 then return nil end
    if bytes >= 1048576 then return string.format("%.1f MB", bytes / 1048576) end
    return string.format("%d KB", math.max(1, floor(bytes / 1024)))
end

local function turn(page, delta)
    local v = page.stack[#page.stack]
    local to = math.max(1, math.min(v.count or 1, (v.index or 1) + delta))
    if to == v.index then return end
    v.index = to
    page:refresh(Device:hasEinkScreen() and "partial" or "ui")
    page:fetchCovers()
end

-- ------------------------------------------------------------- a list
local function coverBox(e, w, h)
    local file = CW.coverFile(e)
    if file then
        local ok, c = pcall(BoardUI.cover, nil, w, h, { path = file, border = math.max(1, px(1)), border_col = INK.gb })
        if ok and c then return c end
    end
    return BoardUI.box({ w = w, h = h, radius = px(3), border = math.max(1, px(1)), border_col = INK.gb, bg = INK.ge },
        hstack({ w = w - 2, h = h - 2 }, { flex(0), icon("book", floor(w * 0.45), { sw = 1.75, col = "gb" }), flex(0) }))
end

local function statusChip(m)
    if not m then return nil end
    if m.update then return MenuUI.chip(_("Update available"), { h = 22 }) end
    return MenuUI.chip(_("On this device"), { h = 22 })
end

local function bookRow(page, iw, e, n)
    local cw, ch = px(44), px(66)
    local tw = iw - cw - px(12) - px(24)
    local m = CW.match(e, page.index_local)
    local lines = {
        text(e.title, { s = 15, b = true, w = tw, lines = 2, data = true }),
        (e.authors and e.authors[1]) and text(table.concat(e.authors, ", "), { s = 13, col = INK.g4, w = tw, data = true }) or false,
    }
    local chip = statusChip(m)
    if chip then lines[#lines + 1] = space(nil, px(4)); lines[#lines + 1] = chip end
    local row = hstack({ w = iw, h = ch + px(14), gap = px(12) }, {
        coverBox(e, cw, ch),
        vstack({ w = tw }, lines),
        flex(0),
        icon("chevron-right", px(18), { sw = 2.25, col = "g6" }),
    })
    return BoardUI.hit(row, { kind = "entry", n = n })
end

local function listBody(page, v, w, avail)
    local iw = MenuUI.rowsIn(w)
    if v.err then
        return { MenuUI.card(w, { space(nil, px(12)), text(whyText(v.err, v.err_code), { s = 14, w = iw, lines = 4 }), space(nil, px(12)),
            MenuUI.pill(_("Try again"), { kind = "outline", h = 40, s = 14, action = { kind = "retry" } }), space(nil, px(12)) }) }
    end
    if not v.feed then
        return { vstack({ w = w, h = px(120) }, { flex(0), text(_("Loading…"), { s = 15, col = INK.g4, w = w, align = "center" }), flex(0) }) }
    end
    local entries = v.entries
    if #entries == 0 then
        return { vstack({ w = w, h = px(120) }, { flex(0), text(v.search and _("Nothing found.") or _("This list is empty."), { s = 15, col = INK.g4, w = w, align = "center" }), flex(0) }) }
    end
    local has_books = false
    for _i, e in ipairs(entries) do if not e.nav then has_books = true; break end end
    local row_h = has_books and (px(66) + px(14)) or px(56)
    local per = math.max(1, floor(avail / (row_h + MenuUI.hair())))
    -- The next page of the server's list, as a last row.
    local total = #entries + (v.feed.next and 1 or 0)
    v.count = math.max(1, math.ceil(total / per))
    v.index = math.max(1, math.min(v.index or 1, v.count))
    v.shown = {}
    local rows = {}
    for n = (v.index - 1) * per + 1, math.min(total, v.index * per) do
        local e = entries[n]
        if e then
            v.shown[#v.shown + 1] = e
            if e.nav then
                rows[#rows + 1] = MenuUI.row(iw, { icon = "folder-open", label = e.title, data = true, h = 56, chevron = true, action = { kind = "entry", n = n } })
            else
                rows[#rows + 1] = bookRow(page, iw, e, n)
            end
        else
            rows[#rows + 1] = MenuUI.row(iw, { icon = "plus", label = v.more_busy and _("Loading…") or _("Load more"), h = 56, action = { kind = "more" } })
        end
    end
    return { MenuUI.group(w, rows) }
end

-- --------------------------------------------------------- a book's page
local function bookBody(page, v, w, avail)
    local e = v.entry
    local m = CW.match(e, page.index_local)
    -- 1.3.942: the cover also by the height there is (on its side, at a large
    -- interface size, cover and buttons did not fit).
    local cw = math.min(floor(w * 0.34), px(150), floor(avail * 0.45 / 1.5))
    local chh = floor(cw * 1.5)
    local short = avail < px(420)
    local tw = w - cw - px(16)
    local facts = {}
    if e.series and e.series ~= "" then facts[#facts + 1] = e.series end
    local formats = {}
    for _i, f in ipairs(e.files) do
        local size = sizeText(f.size)
        formats[#formats + 1] = f.ext:upper() .. (size and (" · " .. size) or "")
    end
    local side = {
        text(e.title, { s = 20, b = true, w = tw, lines = short and 2 or 3, data = true }),
        space(nil, px(4)),
        (e.authors and e.authors[1]) and text(table.concat(e.authors, ", "), { s = 15, w = tw, lines = short and 1 or 2, data = true }) or false,
        #facts > 0 and text(table.concat(facts, " · "), { s = 13, col = INK.g4, w = tw, data = true }) or false,
        space(nil, px(8)),
        #formats > 0 and text(table.concat(formats, ", "), { s = 13, col = INK.g4, w = tw, lines = short and 1 or 2, data = true }) or false,
    }
    if m then
        side[#side + 1] = space(nil, px(8))
        side[#side + 1] = statusChip(m)
    end
    local top = hstack({ w = w, gap = px(16), valign = "top" }, { coverBox(e, cw, chh), vstack({ w = tw }, side) })
    local buttons = {}
    local pw = floor((w - px(10)) / 2)
    if v.busy then
        buttons[#buttons + 1] = MenuUI.pill(v.busy == "update" and _("Updating…") or _("Downloading…"), { kind = "outline", w = w, h = 48, s = 16 })
    elseif m then
        buttons[#buttons + 1] = MenuUI.pill(_("Open"), { kind = "dark", w = m.update and pw or w, h = 48, s = 16, icon = "book-open", action = { kind = "open" } })
        if m.update then
            buttons[#buttons + 1] = MenuUI.pill(_("Update"), { kind = "outline", w = pw, h = 48, s = 16, icon = "refresh-cw", action = { kind = "update" } })
        end
    elseif #e.files > 0 then
        local best = CW.bestFile(e, v.ext)
        buttons[#buttons + 1] = MenuUI.pill(T(_("Download %1"), best.ext:upper()), { kind = "dark", w = #e.files > 1 and pw or w, h = 48, s = 16, icon = "download", action = { kind = "download" } })
        if #e.files > 1 then
            buttons[#buttons + 1] = MenuUI.pill(_("Other format"), { kind = "outline", w = pw, h = 48, s = 16, action = { kind = "format" } })
        end
    end
    local items = { top, space(nil, px(16)), hstack({ w = w, gap = px(10) }, buttons) }
    -- 1.3.942: what follows only as far as there is room.
    local used = 0
    for _i, it in ipairs(items) do used = used + it:getSize().h end
    local function fits(gap, widget)
        local h = gap + widget:getSize().h
        if used + h > avail then return false end
        items[#items + 1] = space(nil, gap)
        items[#items + 1] = widget
        used = used + h
        return true
    end
    if m and m.update then
        fits(px(8), text(_("Changed in Calibre since it was put on this device. Update replaces the file; your reading position, highlights and notes stay."),
            { s = 12, col = INK.g4, w = w, lines = 3 }))
    end
    if e.tags and #e.tags > 0 then
        fits(px(12), text(table.concat(e.tags, " · "), { s = 13, col = INK.g4, w = w, lines = 2, data = true }))
    end
    if e.summary and e.summary ~= "" then
        local lines = floor((avail - used - px(16) - px(8)) / BoardMetrics.lh1(14))
        if not (lines >= 1 and fits(px(16), BoardUI.hit(text(e.summary, { s = 14, w = w, lines = lines, data = true }), { kind = "summary" }))) then
            -- No room: a tap on the cover or the title opens the description.
            items[1] = BoardUI.hit(top, { kind = "summary" })
        end
    end
    v.count, v.index = 1, 1
    return items
end

-- ------------------------------------------------------------- the page
local function build(page, sw, sh)
    local v = page.stack[#page.stack]
    local mx = MenuUI.mx()
    local w = sw - 2 * mx
    local top, bottom = px(6), px(8)
    local title = v.kind == "book" and require("aleph_cweb").label(_("Calibre-Web")) or (v.title or (v.feed and v.feed.title) or require("aleph_cweb").label(_("Calibre-Web")))
    local sub = v.kind == "book" and (v.from or nil) or (#page.stack > 1 and require("aleph_cweb").label(_("Calibre-Web")) or nil)
    local search = v.kind ~= "book" and MenuUI.iconButton("search", { kind = "search" }, { size = 22, sw = 2.25 }) or nil
    local header = MenuUI.pageHeader(w, title, { sub = sub, sub_data = true, right = search, right_inset = search and MenuUI.tapInset(22) or nil })
    local avail = sh - top - bottom - header:getSize().h - px(8) - px(48)
    local body = v.kind == "book" and bookBody(page, v, w, avail) or listBody(page, v, w, avail)
    local items = { header, space(nil, px(8)), vstack({ w = w, h = avail }, { vstack({ w = w }, body), flex(0) }) }
    items[#items + 1] = (v.count or 1) > 1 and require("aleph_text_pages").pager(w, v.index, v.count) or space(nil, px(40))
    return vstack({ w = sw, h = sh, pad = { top, mx, bottom, mx }, top = true }, items)
end

-- Loads view v's page from the server.
local function load(page, v, url, append)
    if append then v.more_busy = true else v.err = nil end
    CW.fetch(url, function(feed, why, code)
        if page.closed then return end
        if append then
            v.more_busy = false
            if feed then
                for _i, e in ipairs(feed.entries) do v.entries[#v.entries + 1] = e end
                v.feed.next = feed.next
            else
                toast(whyText(why, code))
            end
        elseif feed then
            v.feed, v.entries = feed, feed.entries
        else
            v.err, v.err_code = why, code
        end
        if page.stack[#page.stack] == v then page:refresh(); page:fetchCovers() end
    end)
end

local function push(page, v)
    page.stack[#page.stack + 1] = v
    page:refresh()
end

local function doDownload(page, v, file, target, mode)
    v.busy = mode
    page:refresh()
    CW.download(file, target, function(ok, why, code)
        v.busy = nil
        if ok then
            CW.forgetIndex()
            -- The library learns of it; a book updated in place keeps its entry.
            local browser = page.browser
            -- 1.3.939: one scan once downloads stop, not one after each.
            if browser and not browser.closed then require("aleph_cweb_library").scanSoon(browser) end
            page.index_local = CW.localIndex(page:books(), function() if not page.closed then page:refresh() end end)
            page.added = page.added or {}
            page.added[target] = true
            if why == "unchecked" then Page.sayUnchecked()
            else toast(mode == "update" and _("Updated.") or _("Downloaded."), "check") end
        else
            toast(whyText(why, code))
        end
        if not page.closed then page:refresh() end
    end, { title = v.entry and v.entry.title, author = v.entry and CW.creators(v.entry.authors),
        uuid = v.entry and v.entry.uuid, update = mode == "update" })
end

function Page.open(browser)
    if not CW.configured() then
        toast(require("aleph_cweb").label(_("Set up Calibre-Web first: Settings → Library → Calibre-Web.")))
        return nil
    end
    local root = CW.rootURL()
    local first = { kind = "feed", url = root, entries = {} }
    local function books()
        local lib = browser and browser.local_library
        return lib and lib.books or {}
    end
    local page
    page = MenuPage:new{
        name = "aleph_cweb",
        browser = browser,
        stack = { first },
        index_local = nil,
        build = build,
        on_action = function(p, action)
            local v = p.stack[#p.stack]
            local k = action.kind
            if k == "page" then turn(p, action.delta)
            elseif k == "retry" then
                v.err, v.feed = nil, nil
                p:refresh()
                load(p, v, v.url)
            elseif k == "more" then
                if v.feed and v.feed.next and not v.more_busy then load(p, v, v.feed.next, true); p:refresh() end
            elseif k == "entry" then
                local e = v.entries and v.entries[action.n]
                if not e then return true end
                if e.nav then
                    local nv = { kind = "feed", url = e.nav, title = e.title, entries = {} }
                    push(p, nv)
                    load(p, nv, e.nav)
                else
                    push(p, { kind = "book", entry = e, from = v.title or (v.feed and v.feed.title) })
                    p:fetchCovers()
                end
            elseif k == "search" then
                require("aleph_input").prompt{
                    title = require("aleph_cweb").label(_("Search Calibre-Web")), hint = _("Title, author or series"), ok_label = _("Search"),
                    on_ok = function(words)
                        words = tostring(words or ""):gsub("^%s+", ""):gsub("%s+$", "")
                        if words == "" then return end
                        local root = p.stack[1]
                        local url = CW.searchURL(root and root.feed, words)
                        if not url then return end
                        local nv = { kind = "feed", url = url, title = T(_("“%1”"), words), entries = {}, search = true }
                        push(p, nv)
                        load(p, nv, url)
                    end,
                }
            elseif k == "summary" and v.entry then
                UIManager:show(require("ui/widget/textviewer"):new{ title = v.entry.title, text = v.entry.summary })
            elseif k == "open" and v.entry then
                local m = CW.match(v.entry, p.index_local)
                if m then
                    p:close()
                    if browser and browser.openBook then browser:openBook({ path = m.path })
                    else require("apps/reader/readerui"):showReader(m.path) end
                end
            elseif k == "download" and v.entry then
                local file = CW.bestFile(v.entry, v.ext)
                local folder = CW.folder(browser)
                if not file then return true end
                if not folder then toast(whyText("folder")); return true end
                local target, there = CW.freeTarget(folder .. "/" .. CW.fileName(v.entry, file.ext),
                    { title = v.entry.title, author = CW.creators(v.entry.authors), uuid = v.entry.uuid, size = file.size })
                if not target then toast(whyText("taken")); return true end
                if there then toast(whyText("exists")); return true end
                doDownload(p, v, file, target, "download")
            elseif k == "format" and v.entry then
                local Menu = {}
                for _i, f in ipairs(v.entry.files) do
                    local size = sizeText(f.size)
                    Menu[#Menu + 1] = { f.ext:upper() .. (size and ("  ·  " .. size) or ""), function() v.ext = f.ext; p:refresh() end }
                end
                if browser and browser.choices then browser:choices(_("Format"), Menu) end
            elseif k == "update" and v.entry then
                local m = CW.match(v.entry, p.index_local)
                if not m then return true end
                local file = CW.bestFile(v.entry, m.ext)
                if not file or file.ext ~= m.ext then return true end
                require("aleph_confirm").show{
                    title = _("Update this book?"),
                    text = require("aleph_cweb").label(_("The file on this device is replaced with Calibre-Web's. Your reading position, highlights and notes stay, though a highlight can move if the text changed.")),
                    ok_label = _("Update"),
                    on_ok = function() doDownload(p, v, file, m.path, "update") end,
                }
            end
            return true
        end,
        on_back = function(p)
            if #p.stack > 1 then
                table.remove(p.stack)
                p:refresh()
                return true
            end
            return false
        end,
        on_swipe = function(p, ges)
            if ges.direction == "west" then turn(p, 1) return true end
            if ges.direction == "east" then turn(p, -1) return true end
            return false
        end,
        on_page_key = function(p, delta) turn(p, delta) end,
    }
    function page:books() return books() end
    -- What is on the device; Calibre's own record of it arrives a moment
    -- later, read in the background, and the page is redrawn with it.
    pcall(function() require("logger").info("Aleph: Calibre-Web opened,", #books(), "books on the device") end)
    page.index_local = CW.localIndex(books(), function() if not page.closed then page:refresh() end end)
    -- The covers of the books shown, fetched once each into the cache.
    function page:fetchCovers()
        local v = self.stack[#self.stack]
        local list = v.kind == "book" and { v.entry } or v.shown
        CW.covers(list, function() if not self.closed then self:refresh() end end)
    end
    UIManager:show(page, "ui")
    load(page, first, root)
    return page
end

return Page
