-- Aleph modification, 2026-11-25 (1.3.75): find books that are on the device
-- more than once (same title and first author) and remove the extra copies.
-- Tools > "Find duplicate books". Nothing is moved without a
-- confirmation that names the files, and nothing is deleted for good until the
-- trash is emptied; the copy kept is the one read furthest
-- (then the one opened last, then the largest).
local Dup = {}

local function ext(path) return (path:match("%.([%w]+)$") or ""):lower() end
local function nameOf(path) return path:match("([^/]+)$") or path end

local function firstAuthor(authors)
    if type(authors) == "table" then return authors[1] or "" end
    return (tostring(authors or ""):match("[^\n]+")) or ""
end
local function allAuthors(authors)
    if type(authors) == "table" then return table.concat(authors, "\n") end
    return tostring(authors or "")
end

-- 1.3.933: a "Title - Author.epub" (or "Author - Title.epub") file whose
-- content is another book.
local function otherInside(path, title, authors)
    local Repair = require("aleph_repair")
    if not Repair.holdsOther(path, title, authors) then return false end
    local ft, fa = Repair.nameParts(path)
    return not require("aleph_bookcheck").sameBook(title, authors, fa, ft)
end

-- Groups of books sharing a title and first author, each sorted best first.
-- Pure: takes the list of books (title, authors, path, size, readStatus,
-- progressPercentage, last_open), returns { {title=, authors=, copies={...}} }
-- and the books left out because their file holds another book than its name.
-- 1.3.933: the library's saved titles only say which files to look at; each
-- of those is then judged by readProps(path), the file's own title and author
-- (the saved ones can be from a file since replaced).
-- 1.4.27: idOf(path), when given, is the Calibre or Goodreads id Aleph sync
-- knows the file by: copies with the same id are one book too, whatever their
-- titles (sync sends only the one read last). Such a group whose titles
-- differ is marked by_id and never cleared in bulk.
function Dup.find(books, norm, authorKey, readProps, idOf)
    local Check = require("aleph_bookcheck")
    local Repair = require("aleph_repair")
    local seen, order = {}, {}
    local function mark(key, b)
        local first = seen[key]
        if first == nil then seen[key] = b; return end
        if first ~= true then order[first] = true; seen[key] = true end
        order[b] = true
    end
    for _i, b in ipairs(books or {}) do
        if type(b.path) == "string" and b.title and b.title ~= "" then
            mark(norm(b.title) .. "\1" .. authorKey(firstAuthor(b.authors)), b)
            local ft, fa = Repair.nameParts(b.path)
            if ft then mark("\2" .. norm(ft) .. "\1" .. authorKey(fa), b) end
        end
    end
    local ids = {}
    if idOf then
        local count = {}
        for _i, b in ipairs(books or {}) do
            if type(b.path) == "string" then
                local id = idOf(b.path)
                if type(id) == "string" and id ~= "" then ids[b] = id; count[id] = (count[id] or 0) + 1 end
            end
        end
        for b, id in pairs(ids) do if count[id] > 1 then order[b] = true end end
    end
    local by, left, reads = {}, {}, 0
    for _i, b in ipairs(books or {}) do
        if order[b] then
            local title, authors, unread = b.title, b.authors, false
            if readProps and b.path:lower():match("%.epub$") then
                local p = readProps(b.path)
                if p and p.title and p.title ~= "" then title, authors = p.title, p.authors
                else unread = true end
                reads = reads + 1
                if reads % 15 == 0 then collectgarbage() end
            end
            if unread then
                -- 1.3.940: what it holds is unknown: never offered for removal.
                pcall(function() require("logger").warn("Aleph: duplicates: could not read, left alone:", b.path) end)
            elseif otherInside(b.path, title, allAuthors(authors)) then
                left[#left + 1] = { path = b.path, saved = b.title, holds = title }
            elseif norm(title) ~= "" then
                local first = firstAuthor(authors)
                local key = norm(title) .. "\1" .. authorKey(first) .. "\1" .. tostring(Check.volume(title) or "")
                -- 1.3.940: the key has one word of the author's name; the whole
                -- names must agree too.
                local full = allAuthors(authors)
                by[key] = by[key] or {}
                local g
                for _j, other in ipairs(by[key]) do
                    if (other.full == "") == (full == "") and Check.sameAuthor(other.full, full) then g = other; break end
                end
                if not g then
                    g = { title = title, authors = first, full = full, copies = {} }
                    table.insert(by[key], g)
                end
                table.insert(g.copies, b)
            end
        end
    end
    local groups = {}
    local all = {}
    for _k, list in pairs(by) do for _i, g in ipairs(list) do all[#all + 1] = g end end
    -- 1.4.27: groups holding copies with one id become one (same author only:
    -- a template's id shared by two books of different authors is not a copy).
    local owner = {}
    for _i, g in ipairs(all) do
        local into
        for _j, b in ipairs(g.copies) do
            local h = ids[b] and owner[ids[b]]
            while h and h.into do h = h.into end
            if h and h ~= g and Check.sameAuthor(h.full, g.full) then into = h; break end
        end
        if into then
            for _j, b in ipairs(g.copies) do table.insert(into.copies, b) end
            into.by_id = true
            g.into, g.copies = into, {}
        end
        for _j, b in ipairs(into and into.copies or g.copies) do
            if ids[b] and not owner[ids[b]] then owner[ids[b]] = into or g end
        end
    end
    for _i, g in ipairs(all) do
        -- 1.3.935: when one copy is named exactly after this title, a file
        -- named after another ("Captive Prince" holding its second volume)
        -- is not offered either.
        local exact, rest = {}, {}
        for _i, b in ipairs(g.copies) do
            local _ft, fa = Repair.nameParts(b.path)
            -- (or "Author - Title": the title after the dash)
            if not fa or Repair.namesExactly(b.path, g.title)
                or require("aleph_bookcheck").keys(fa) == require("aleph_bookcheck").keys(g.title) then exact[#exact + 1] = b
            else rest[#rest + 1] = b end
        end
        local named = false
        for _i, b in ipairs(exact) do named = named or Repair.nameParts(b.path) ~= nil end
        if named and #rest > 0 and not g.by_id then
            for _i, b in ipairs(rest) do left[#left + 1] = { path = b.path, saved = b.title, holds = g.title } end
            g.copies = exact
        end
        if #g.copies > 1 then
            table.sort(g.copies, function(a, b)
                local pa, pb = a.progressPercentage or 0, b.progressPercentage or 0
                if pa ~= pb then return pa > pb end
                local la, lb = a.last_open or 0, b.last_open or 0
                if la ~= lb then return la > lb end
                local sa, sb = a.size or 0, b.size or 0
                if sa ~= sb then return sa > sb end
                return a.path < b.path
            end)
            groups[#groups + 1] = g
        end
    end
    table.sort(groups, function(a, b) return a.title:lower() < b.title:lower() end)
    return groups, left
end

-- The copies of a group that may go in bulk: those of the kept copy's format
-- (another format of the same book is left for the reader to judge).
function Dup.extras(group)
    local keep, out = group.copies[1], {}
    if group.by_id then return out end -- 1.4.27: titles differ: one at a time
    for i = 2, #group.copies do
        if ext(group.copies[i].path) == ext(keep.path) then out[#out + 1] = group.copies[i] end
    end
    return out
end

-- 1.3.81: a removed copy is not deleted but moved to ".aleph-trash" beside it
-- (a folder starting with a dot, which the library scan skips) and noted in
-- the settings, until the reader empties the trash from this menu. Its
-- sidecar (highlights, notes, position) is copied to aleph-backup first.
-- 1.3.969: the list is a journal of its own (settings/aleph_dup_trash.lua,
-- written whole and moved into place, and checked). A move is written down
-- BEFORE the file is moved (state "moving") and confirmed after ("done"), so
-- a stop between the two leaves a record: on the next reading a "moving"
-- entry whose file is in the trash is confirmed, and one whose file never
-- left is dropped. (Before, the list lived in KOReader's settings, whose
-- flush does not say whether it wrote.) The list that was kept there is taken
-- over once.
local journal
local function journalPath()
    return require("datastorage"):getSettingsDir() .. "/aleph_dup_trash.lua"
end
local function saveTrash(l)
    local ok, res = pcall(function() return require("aleph_file").write(journalPath(), { v = 2, list = l }) end)
    if ok and res then journal = l; return true end
    return false
end
local function trashList()
    if journal then return journal end
    local File = require("aleph_file")
    local kept = File.read(journalPath())
    local l
    if type(kept) == "table" and type(kept.list) == "table" then
        l = kept.list
    else
        local old = G_reader_settings:readSetting("aleph_dup_trash")
        l = type(old) == "table" and old or {}
        if #l > 0 then saveTrash(l) end
    end
    journal = l
    return l
end
-- Puts the journal right with what is on the disk (once a session, and when
-- the trash is looked at): "moving" entries are confirmed or dropped, and a
-- file lying in a trash folder the list knows but not listed is listed.
local function reconcile()
    local lfs = require("libs/libkoreader-lfs")
    local l, out, changed = trashList(), {}, false
    local listed, dirs = {}, {}
    for _i, e in ipairs(l) do
        if type(e) == "table" and e.trash and e.orig then
            listed[e.trash] = true
            dirs[e.trash:match("^(.*)/[^/]*$") or ""] = true
            if e.state == "moving" then
                if lfs.attributes(e.trash, "mode") == "file" then
                    e.state = nil; changed = true; out[#out + 1] = e
                elseif lfs.attributes(e.orig, "mode") == "file" then
                    changed = true  -- never moved: no record
                else
                    out[#out + 1] = e
                end
            else
                out[#out + 1] = e
            end
        else
            changed = true
        end
    end
    for dir in pairs(dirs) do
        if dir ~= "" and lfs.attributes(dir, "mode") == "directory" then
            local ok, iter, state = pcall(lfs.dir, dir)
            if ok then
                for name in iter, state do
                    local path = dir .. "/" .. name
                    if name ~= "." and name ~= ".." and not listed[path] and lfs.attributes(path, "mode") == "file" then
                        local parent = dir:match("^(.*)/[^/]*$") or "."
                        out[#out + 1] = { orig = parent .. "/" .. name, trash = path, time = os.time(), size = lfs.attributes(path, "size") or 0 }
                        changed = true
                    end
                end
            end
        end
    end
    if changed then
        if saveTrash(out) then return out end
        journal = out
    end
    return l
end

function Dup.remove(book, library)
    local lfs = require("libs/libkoreader-lfs")
    if lfs.attributes(book.path, "mode") ~= "file" then return false end
    -- 1.3.963: not the book that is open in the reader.
    local ok_r, RUI = pcall(require, "apps/reader/readerui")
    local inst = ok_r and type(RUI) == "table" and RUI.instance
    if inst and inst.document and inst.document.file == book.path then return false end
    local dir = book.path:match("^(.*)/[^/]*$") or "."
    local trash = dir .. "/.aleph-trash"
    pcall(function() require("util").makePath(trash) end)
    local dest = trash .. "/" .. nameOf(book.path)
    -- 1.3.959: never over an older trashed file: a free name is looked for.
    if lfs.attributes(dest, "mode") then
        local base, n = trash .. "/" .. os.time() .. "-", 0
        dest = base .. nameOf(book.path)
        while lfs.attributes(dest, "mode") do
            n = n + 1
            dest = base .. n .. "-" .. nameOf(book.path)
        end
    end
    -- 1.3.931: no copy of the highlights and notes, no removal.
    local ok_b, kept = pcall(function() return require("aleph_safety").backupSidecar(book.path, true) end)
    if not ok_b or kept == false then return false end
    -- 1.3.969: written down first; not written, not moved.
    local l = trashList()
    local entry = { orig = book.path, trash = dest, time = os.time(), size = book.size or 0, state = "moving" }
    local before = #l
    l[#l + 1] = entry
    if not saveTrash(l) then
        for i = #l, before + 1, -1 do table.remove(l, i) end
        return false
    end
    if not os.rename(book.path, dest) then
        for i = #l, 1, -1 do if l[i] == entry then table.remove(l, i) end end
        saveTrash(l)  -- (if this is not written either, reading it again drops the entry)
        return false
    end
    entry.state = nil
    saveTrash(l)  -- (not written: the entry still says "moving" and is confirmed when read)
    -- 1.3.931: the book's data stays until the trash is emptied, so that
    -- "Put back" brings back its highlights and position too.
    pcall(function() require("readhistory"):removeItemByPath(book.path) end)
    if library and library.books then
        for i = #library.books, 1, -1 do
            if library.books[i].path == book.path then table.remove(library.books, i) end
        end
        library.revision = (library.revision or 0) + 1
        pcall(function() library:markDirty() end)
    end
    return true
end

-- What is in the trash now: { {orig=, trash=, size=} }.
function Dup.trash()
    local lfs = require("libs/libkoreader-lfs")
    local out = {}
    for _i, e in ipairs(reconcile()) do
        if lfs.attributes(e.trash, "mode") == "file" then out[#out + 1] = e end
    end
    return out
end

-- Deletes what is in the trash for good. Returns how many files.
function Dup.emptyTrash()
    local n, left = 0, {}
    for _i, e in ipairs(Dup.trash()) do
        if not os.remove(e.trash) then
            left[#left + 1] = e  -- 1.3.959: a file that stays is still listed
        else
            n = n + 1
            pcall(function()
                if require("libs/libkoreader-lfs").attributes(e.orig, "mode") then return end
                local DocSettings = require("docsettings")
                local ds = DocSettings.open and DocSettings:open(e.orig)
                if ds and ds.purge then ds:purge() end
            end)
        end
        os.remove((e.trash:match("^(.*)/[^/]*$") or ""))  -- the folder, when empty
    end
    saveTrash(left)
    return n
end

-- Puts one file back where it was (not over a file that is there now).
function Dup.restore(entry)
    local lfs = require("libs/libkoreader-lfs")
    if lfs.attributes(entry.orig, "mode") then return false, "exists" end
    if not os.rename(entry.trash, entry.orig) then return false, "failed" end
    local keep = {}
    for _i, e in ipairs(trashList()) do if e.trash ~= entry.trash then keep[#keep + 1] = e end end
    saveTrash(keep)
    return true
end

local function describe(b, i)
    local mb = string.format("%.1f MB", (b.size or 0) / 1048576)
    local pct = string.format("%d%%", math.floor((b.progressPercentage or 0) * 100 + 0.5))
    return (i == 1 and "★ " or "") .. nameOf(b.path) .. "  ·  " .. mb .. "  ·  " .. pct
end

function Dup.open(plugin)
    local _ = require("aleph_gettext")
    local T = require("ffi/util").template
    local UIManager = require("ui/uimanager")
    local Menu = require("ui/widget/menu")
    local ConfirmBox = require("ui/widget/confirmbox")
    local InfoMessage = require("ui/widget/infomessage")
    local Device = require("device")
    local CW = require("aleph_cweb")
    local library = plugin.browser and not plugin.browser.closed and plugin.browser.local_library
        or require("aleph_local").new(plugin.settings, plugin.ui)
    local menu
    local function close() if menu then UIManager:close(menu); menu = nil end end
    local function rescan()
        pcall(function()
            if plugin.browser and not plugin.browser.closed then
                plugin.browser:refreshData("duplicates removed"); plugin.browser:startScan()
            end
        end)
    end
    local show, showTrash
    local function removeList(list, back)
        local names = {}
        for i, b in ipairs(list) do if i <= 8 then names[#names + 1] = nameOf(b.path) end end
        if #list > 8 then names[#names + 1] = T(_("… and %1 more"), #list - 8) end
        UIManager:show(ConfirmBox:new{
            text = T(_("Move %1 file(s) to the duplicate trash? They stay on the device until you empty the trash (menu: Duplicate trash).\n\n%2"), #list, table.concat(names, "\n")),
            ok_text = _("Move"),
            ok_callback = function()
                local done = 0
                for _i, b in ipairs(list) do if Dup.remove(b, library) then done = done + 1 end end
                rescan()
                UIManager:show(InfoMessage:new{ text = T(_("Moved %1 file(s) to the trash."), done), timeout = 3 })
                back()
            end })
    end
    local function showGroup(g)
        close()
        local items = {}
        local extras = Dup.extras(g)
        if #extras > 0 then
            items[#items + 1] = { text = T(_("Move the %1 extra copy(ies) to the trash (keep ★)"), #extras),
                callback = function() removeList(extras, function() show() end) end }
        end
        for i, b in ipairs(g.copies) do
            items[#items + 1] = { text = describe(b, i), callback = function()
                removeList({ b }, function() show() end) end }
        end
        menu = Menu:new{ title = g.title, item_table = items, width = Device.screen:getWidth(),
            is_popout = false, is_borderless = true, close_callback = function() menu = nil; show() end }
        UIManager:show(menu)
    end
    showTrash = function()
        close()
        local items = { { text = _("Empty the trash for good"), callback = function()
            UIManager:show(ConfirmBox:new{ text = T(_("Delete %1 file(s) for good? This cannot be undone."), #Dup.trash()), ok_text = _("Delete"),
                ok_callback = function()
                    local n = Dup.emptyTrash()
                    UIManager:show(InfoMessage:new{ text = T(_("Deleted %1 file(s)."), n), timeout = 3 })
                    show()
                end })
        end } }
        for _i, e in ipairs(Dup.trash()) do
            items[#items + 1] = { text = T(_("Put back: %1"), nameOf(e.orig)), callback = function()
                local ok, why = Dup.restore(e)
                if ok then rescan() end
                UIManager:show(InfoMessage:new{ text = ok and _("Put back.") or (why == "exists" and _("A file with that name is already there.") or _("Could not put it back.")), timeout = 3 })
                showTrash()
            end }
        end
        menu = Menu:new{ title = _("Duplicate trash"), item_table = items, width = Device.screen:getWidth(),
            is_popout = false, is_borderless = true, close_callback = function() menu = nil; show() end }
        UIManager:show(menu)
    end
    show = function()
        close()
        local groups, left = Dup.find(library.books, CW.norm, CW.authorKey, function(path)
            local ok, p = pcall(function()
                local Pages = require("aleph_pages")
                return Pages.propsFromOpf(Pages.epubOpf(path))
            end)
            if ok then return p end
        end, function(path)
            local ok, key = pcall(function() return require("aleph_cloud_sync").keptKey(path) end)
            return ok and key or nil
        end)
        local trashed = Dup.trash()
        -- 1.3.94: crash.log shows what the tool found (first 25 groups, every file).
        pcall(function()
            local lfs = require("libs/libkoreader-lfs")
            require("logger").info("Aleph: duplicates tool:", #groups, "group(s),", #left, "left out")
            for i = 1, math.min(25, #left) do
                require("logger").info("Aleph: not offered as a duplicate:", left[i].path, "- saved title:", left[i].saved, "- the file holds:", left[i].holds)
            end
            for i = 1, math.min(25, #groups) do
                local parts = {}
                for _j, c in ipairs(groups[i].copies) do
                    parts[#parts + 1] = tostring(c.path) .. " [" .. tostring(c.title) .. "; " .. os.date("%d %b %H:%M", lfs.attributes(c.path, "modification") or 0) .. "; " .. tostring(c.size) .. " B]"
                end
                require("logger").info("Aleph: duplicate:", groups[i].title, groups[i].by_id and "(same Calibre/Goodreads id)" or "", "=", table.concat(parts, " | "))
            end
        end)
        -- 1.3.935: said on screen, with what to do about it.
        local note = #left > 0 and T(_("%1 file(s) hold another book than their name says: run \"Fix wrongly updated books\"."), #left)
        if #groups == 0 and #trashed == 0 then
            UIManager:show(InfoMessage:new{ text = note and (_("No duplicate books found.") .. "\n\n" .. note) or _("No duplicate books found.") })
            return
        end
        local items, all = {}, {}
        if note then
            items[#items + 1] = { text = note, callback = function() UIManager:show(InfoMessage:new{ text = note }) end }
        end
        if #trashed > 0 then
            items[#items + 1] = { text = T(_("Duplicate trash: %1 file(s)"), #trashed), callback = function() showTrash() end }
        end
        for _i, g in ipairs(groups) do for _j, b in ipairs(Dup.extras(g)) do all[#all + 1] = b end end
        if #all > 0 then
            items[#items + 1] = { text = T(_("Move every extra copy to the trash (%1 files, keeps the ★ of each)"), #all),
                callback = function() removeList(all, function() show() end) end }
        end
        for _i, g in ipairs(groups) do
            local label = g.by_id and _("%1 — %2 (%3 copies with the same Calibre or Goodreads id: check which to keep)") or _("%1 — %2 (%3 copies)")
            items[#items + 1] = { text = T(label, g.title, g.authors ~= "" and g.authors or "?", #g.copies),
                callback = function() showGroup(g) end }
        end
        menu = Menu:new{ title = T(_("Duplicate books: %1"), #groups), item_table = items,
            width = Device.screen:getWidth(), is_popout = false, is_borderless = true,
            close_callback = function() menu = nil end }
        UIManager:show(menu)
    end
    show()
end

return Dup
