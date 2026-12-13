-- Aleph modification, 2026-11-25 (1.3.95): books whose file holds another book.
--[[--
Update all of 1.3.92 and before put each book's Calibre-Web file over its
neighbour's (about 1,000 books: "1Q84 - Haruki Murakami.epub" held "2 A.M. In
Little America"). Tools > "Fix wrongly updated books" finds the files whose
name says one book and whose content is another (the name is
"Title - Author.epub" as Calibre made it), and downloads the right file from
Calibre-Web over each, after a confirmation that names them. Each download is
checked against the book it should be (CW.download's expect), so a wrong one
is never put in place.
]]

local Repair = {}

local function words(s)
    local t = {}
    for w in tostring(s or ""):gmatch("%S+") do t[#t + 1] = w end
    table.sort(t)
    return table.concat(t, " ")
end

-- "Title - Author" from a path, or nil.
function Repair.nameParts(path)
    local base = (path:match("([^/]+)$") or ""):gsub("%.kepub%.epub$", ""):gsub("%.epub$", "")
    if base == path or not path:lower():match("%.epub$") then return nil end
    -- 1.3.935: split at the last " - ". An author with a hyphen ("Chang-Rae
    -- Lee") was not taken, so those files were never judged or repaired.
    local t, a = base:match("^(.*) %- (.+)$")
    if t and t ~= "" and a and a ~= "" then return t, a end
end

-- 1.3.924, for Aleph sync. Pure. True only when it is clear that this file
-- holds another book than its "Title - Author.epub" name says. Letters that
-- cannot be compared with a file name (other alphabets) are never judged.
-- 1.3.926: another book by the same author counts too.
function Repair.holdsOther(path, title, authors)
    local ft, fa = Repair.nameParts(path)
    if not ft or type(title) ~= "string" or title == "" then return false end
    if type(authors) ~= "string" or authors == "" then return false end
    local Check = require("aleph_bookcheck")
    if Check.fold(title .. authors):find("[\128-\255]") then return false end
    return not Check.sameBook(title, authors, ft, fa)
end

-- 1.3.935: whether the file name gives this whole title ("(2)" aside), not
-- only the part before its subtitle.
function Repair.namesExactly(path, title)
    local ft = Repair.nameParts(path)
    if not ft or type(title) ~= "string" then return false end
    local Check = require("aleph_bookcheck")
    local nf, np = Check.keys(ft)
    local tf, tp = Check.keys(title)
    -- (shortened only a long name: "Alice's Adventures in Wonderland" is
    -- itself a title, not a cut "... & Through the Looking-Glass")
    return nf ~= "" and (nf == tf or np == tp or (#nf >= 40 and Check.shortened(nf, tf)))
end

-- Pure. The titles that have a file named exactly after them.
function Repair.exactNames(books)
    local Check = require("aleph_bookcheck")
    local set = {}
    for _i, b in ipairs(books or {}) do
        if type(b.path) == "string" and type(b.title) == "string" and Repair.namesExactly(b.path, b.title) then
            local _ft, fa = Repair.nameParts(b.path)
            local full, plain = Check.keys(b.title)
            for _j, key in ipairs({ full, plain ~= full and plain or nil }) do
                set[key] = set[key] or {}
                table.insert(set[key], { path = b.path, author = fa })
            end
        end
    end
    return set
end

-- 1.3.935: "Captive Prince - C. S. Pacat" holding "Captive Prince: Volume
-- Two" while "Captive Prince_ Volume Two - ..." is also there: the name fits
-- only by the subtitle rule, and the content is that other file's book.
-- 1.3.938: any author in common ("Newt Scamander & J. K. Rowling" and
-- "J. K. Rowling"), not the same first one only.
local function twinOf(exact, path, title)
    if not exact or Repair.namesExactly(path, title) then return false end
    local Check = require("aleph_bookcheck")
    local _ft, fa = Repair.nameParts(path)
    local full, plain = Check.keys(title)
    for _i, key in ipairs({ full, plain }) do
        for _j, other in ipairs(exact[key] or {}) do
            if other.path ~= path and Check.sameAuthor(other.author, fa) then return true end
        end
    end
    return false
end

-- Pure. books: the device's books (path, title, authors). CW: aleph_cweb
-- (norm, authorKey, sameBook). readProps(path) -> { title, authors } or nil
-- (the file's own OPF; nil keeps the library's own title). Returns a list of
-- { path, ftitle, fauthor, title }.
-- 1.4.26: suspect, a set of paths Aleph sync found holding another book: their
-- file is read even when the library's title fits the name (KOReader keeps the
-- title it read before the file was overwritten with another book).
-- 1.4.29: force, a set of paths to download again even when the file holds
-- the book its name says (it carries an id other books carry too: Aleph sync
-- cannot tell them apart); found with their name's own title.
function Repair.find(books, _CW, readProps, exact, suspect, force)
    exact = exact or Repair.exactNames(books)
    suspect = suspect or {}
    force = force or {}
    local Check = require("aleph_bookcheck")
    local out = {}
    for _i, b in ipairs(books or {}) do
        local path = b.path
        if type(path) == "string" then
            local ft, fa = Repair.nameParts(path)
            if ft and force[path] then
                out[#out + 1] = { path = path, ftitle = ft, fauthor = fa, title = b.title or ft, shared_id = true }
            elseif ft then
                local title, authors = b.title, b.authors
                if suspect[path] or (title and (not Check.sameBook(title, authors, ft, fa) or twinOf(exact, path, title))) then
                    local p = readProps and readProps(path)
                    if p then title, authors = p.title, p.authors end
                    if title and (not Check.sameBook(title, authors, ft, fa) or twinOf(exact, path, title)) then
                        out[#out + 1] = { path = path, ftitle = ft, fauthor = fa, title = title }
                    end
                end
            end
        end
    end
    return out
end

-- Same as find, but in small batches so the screen and the memory get a turn
-- (1.3.96: crash.log 97f23ec1 - the Paperwhite was killed, 334 MB free, in the
-- one long loop that opened every mismatching book's file). Every BATCH books
-- it collects garbage, logs how far it is and gives control back; it stops
-- when memory is short (cb(nil, "memory")). Nothing is changed by the search,
-- so running the tool again starts the search over, now on fewer wrong books.
Repair.BATCH = 15
function Repair.findAsync(books, CW, readProps, cb, env)
    env = env or {}
    local schedule = env.schedule or function(f) f() end
    local low = env.low or function() return false end
    local log = env.log or function() end
    local out, at, total = {}, 0, #(books or {})
    -- (over all the books, not one batch)
    local exact = env.exact or Repair.exactNames(books)
    local function batch()
        if low() then
            pcall(collectgarbage)
            if low() then return cb(nil, "memory", out, at, total) end
        end
        local stop = math.min(at + Repair.BATCH, total)
        local part = {}
        for i = at + 1, stop do part[#part + 1] = books[i] end
        at = stop
        for _i, f in ipairs(Repair.find(part, CW, readProps, exact, env.suspect, env.force)) do out[#out + 1] = f end
        pcall(collectgarbage)
        log(at, total, #out)
        if at >= total then return cb(out) end
        schedule(batch)
    end
    batch()
end

-- Pure. The catalogue entry for a file's name: the same whole title and an
-- author in common. 1.3.929: accents aside, as file names have none ("Bolano"
-- is Calibre-Web's "Bolaño"), with any of the authors the name gives, and a
-- long title as Calibre shortened it. A title with a subtitle the name lacks,
-- or the other way round, is not taken.
function Repair.entryFor(index, CW, ftitle, fauthor)
    local e = index[words(CW.norm(ftitle)) .. "|" .. CW.authorKey(fauthor)]
    if e then return e end
    local Check = require("aleph_bookcheck")
    local full, plain = Check.keys(ftitle)
    if full == "" then return nil end
    for _i, key in ipairs({ plain, full }) do
        for _j, c in ipairs(index.titles[key] or {}) do
            if Check.sameAuthor(c.authors, fauthor) then return c end
        end
    end
    -- Shortened: only when one book fits.
    local one, name
    if #full >= 25 then
        for key, list in pairs(index.titles) do
            if Check.shortened(full, key) then
                for _j, c in ipairs(list) do
                    if Check.sameAuthor(c.authors, fauthor) then
                        if one and name ~= key then return nil end
                        one, name = one or c, key
                    end
                end
            end
        end
    end
    return one
end

function Repair.index(entries, CW)
    local Check = require("aleph_bookcheck")
    local index = { titles = {} }
    local function under(key, e)
        if key == "" then return end
        local list = index.titles[key]
        if not list then list = {}; index.titles[key] = list end
        if list[#list] ~= e then list[#list + 1] = e end
    end
    for _i, e in ipairs(entries or {}) do
        if e.title and e.files and #e.files > 0 then
            local k = words(CW.norm(e.title)) .. "|" .. CW.authorKey(e.authors and e.authors[1] or "")
            index[k] = index[k] or e
            local full, plain = Check.keys(e.title)
            under(full, e); under(plain, e)
        end
    end
    return index
end

-- 1.3.924: one repair at a time (several ran at once on the Paperwhite, 26
-- Nov: 2,019 downloads for 737 files), and the list the search found is kept,
-- so the next run goes on from it without looking at every book again.
Repair.STALE = 10 * 60
local active -- time of the last step of the repair now running
local function pendingFile() return require("datastorage"):getSettingsDir() .. "/aleph_repair_pending.lua" end
function Repair.busy(now) return active ~= nil and (now or os.time()) - active < Repair.STALE end
local function touch() active = os.time() end
local function release() active = nil end

-- Pure. The books of the kept list, or all of them when there is no list.
function Repair.toLookAt(books, pending)
    if type(pending) ~= "table" or not next(pending) then return books, false end
    local out = {}
    for _i, b in ipairs(books or {}) do
        if pending[b.path] then out[#out + 1] = b end
    end
    return out, true
end

function Repair.keep(found)
    local File = require("aleph_file")
    if not found or #found == 0 then os.remove(pendingFile()); return end
    local set = {}
    for _i, f in ipairs(found) do set[f.path] = true end
    File.write(pendingFile(), set)
end

function Repair.open(plugin)
    local _ = require("aleph_gettext")
    local T = require("ffi/util").template
    local UIManager = require("ui/uimanager")
    local ConfirmBox = require("ui/widget/confirmbox")
    local InfoMessage = require("ui/widget/infomessage")
    local CW = require("aleph_cweb")
    local CL = require("aleph_cweb_library")
    local logger = require("logger")
    local function say(text, timeout) UIManager:show(InfoMessage:new{ text = text, timeout = timeout }) end
    if not CW.configured() then say(require("aleph_cweb").label(_("Set up Calibre-Web first: Settings → Library → Calibre-Web."))); return end
    if Repair.busy() then say(_("The repair is already running. It says when it is done.")); return end
    touch()
    local library = plugin.browser and not plugin.browser.closed and plugin.browser.local_library
        or require("aleph_local").new(plugin.settings, plugin.ui)
    say(_("Looking for books whose file holds another book…"), 2)
    CL.loadSoon(function()
        local entries = CL.entries()
        if not entries then
            release()
            say(require("aleph_cweb").label(_("Calibre-Web's list of books is not read yet. Open the Calibre-Web library once, then try again.")))
            return
        end
        local Pages = require("aleph_pages")
        local Mem0 = require("aleph_mem")
        local shown_at = 0
        local ok_p, pending = pcall(function() return require("aleph_file").read(pendingFile()) end)
        local ok_s, suspect = pcall(function() return require("aleph_cloud_sync").wrongPaths() end)
        suspect = ok_s and suspect or {}
        -- (1.4.26: the kept list from the last run, and what sync found since)
        -- 1.4.29: files sharing an id with books of other authors
        local ok_f, force = pcall(function()
            local Cloud = require("aleph_cloud_sync")
            local set = {}
            for _k, list in pairs(Cloud.sharedIds(Cloud.keptIds())) do
                for _i, e in ipairs(list) do set[e.path] = true end
            end
            return set
        end)
        force = ok_f and force or {}
        local keep_list = ok_p and type(pending) == "table" and next(pending) and pending or nil
        if keep_list then
            for path in pairs(suspect) do keep_list[path] = true end
            for path in pairs(force) do keep_list[path] = true end
        end
        local books, resumed = Repair.toLookAt(library.books, keep_list)
        local exact = Repair.exactNames(library.books)
        local look
        look = function()
        Repair.findAsync(books, CW, function(path)
            local props = Pages.propsFromOpf(Pages.epubOpf(path))
            return props and { title = props.title, authors = props.authors } or nil
        end, function(found, why, partial, at, total)
            touch()
            if not found then
                release()
                pcall(function() logger.info("Aleph: repair: search stopped, memory low, after", at, "of", total, "books;", #partial, "wrong so far") end)
                say(_("Stopped: the device is short of memory. Run it again in a moment."))
                return
            end
            -- (the kept list is all fixed: every book looked at again)
            if resumed and #found == 0 then
                Repair.keep(nil)
                books, resumed = library.books, false
                touch()
                return UIManager:scheduleIn(0.1, look)
            end
            Repair.keep(found)
            Repair.afterFind(plugin, found, entries, CW, T, _, say, logger, UIManager, ConfirmBox)
        end, {
            exact = exact,
            suspect = suspect,
            force = force,
            schedule = function(f) UIManager:scheduleIn(0.1, f) end,
            low = function() return Mem0.low(Mem0.need(110 * 1024, 150 * 1024)) end,
            log = function(at, total, n)
                touch()
                pcall(function() logger.info("Aleph: repair: looked at", at, "of", total, "books,", n, "wrong so far") end)
                if at - shown_at >= 600 and at < total then
                    shown_at = at
                    say(T(_("Looking… %1 of %2 books"), at, total), 2)
                end
            end,
        })
        end
        look()
    end)
end

function Repair.afterFind(plugin, found, entries, CW, T, _, say, logger, UIManager, ConfirmBox)
    do
        if #found == 0 then release(); say(_("No wrongly updated books found.")); return end
        local index = Repair.index(entries, CW)
        local jobs, missing = {}, 0
        for _i, f in ipairs(found) do
            local e = Repair.entryFor(index, CW, f.ftitle, f.fauthor)
            if e and CW.bestFile(e, "epub") and CW.bestFile(e, "epub").ext == "epub" then
                pcall(function() logger.info("Aleph: repair: to fix:", f.path, f.shared_id and "- shares its id with other books" or ("- holds: " .. tostring(f.title))) end)
                jobs[#jobs + 1] = { path = f.path, entry = e, file = CW.bestFile(e, "epub"), shared_id = f.shared_id }
            else
                missing = missing + 1
                pcall(function() logger.info("Aleph: repair: not in Calibre-Web (left as it is):", f.path, "- holds:", f.title) end)
            end
        end
        if #jobs == 0 then
            release()
            say(T(require("aleph_cweb").label(_("%1 book(s) hold another book, but Calibre-Web has none of them under that name. Nothing changed.")), #found))
            return
        end
        local names = {}
        for i, j in ipairs(jobs) do if i <= 8 then names[#names + 1] = j.path:match("([^/]+)$") end end
        if #jobs > 8 then names[#names + 1] = T(_("… and %1 more"), #jobs - 8) end
        local any_shared = false
        for _i, j in ipairs(jobs) do any_shared = any_shared or j.shared_id end
        local ask = any_shared
            and _("%1 book(s) need a fresh copy: their file holds another book, or carries the same id as other books. Download the right file from Calibre-Web over each? Reading positions and notes stay.\n\n%2")
            or _("%1 book(s) hold another book's file. Download the right file from Calibre-Web over each? Reading positions and notes stay.\n\n%2")
        UIManager:show(ConfirmBox:new{
            text = T(require("aleph_cweb").label(ask), #jobs, table.concat(names, "\n")),
            ok_text = _("Fix"),
            cancel_callback = release,
            ok_callback = function()
                local done, failed, at = 0, 0, 0
                local Mem = require("aleph_mem")
                local function finish(why)
                    release()
                    pcall(function() logger.info("Aleph: repair:", done, "fixed,", failed, "failed of", #jobs, why or "") end)
                    pcall(function()
                        if plugin.browser and not plugin.browser.closed then
                            plugin.browser:refreshData("books repaired"); plugin.browser:startScan()
                        end
                    end)
                    local msg = T(_("%1 book(s) fixed."), done)
                    if failed > 0 then msg = msg .. " " .. T(_("%1 could not be fixed."), failed) end
                    if why == "memory" then msg = msg .. " " .. _("Stopped: the device is short of memory. Run it again in a moment.") end
                    if why == "offline" then msg = msg .. " " .. _("Stopped: no Wi-Fi.") end
                    say(msg)
                end
                local step
                step = function()
                    touch()
                    at = at + 1
                    local j = jobs[at]
                    if not j then return finish() end
                    if not CW.online() then return finish("offline") end
                    local waited = 0
                    local function go()
                        if Mem.low(Mem.need(130 * 1024, 170 * 1024)) then
                            pcall(Mem.relieve, "repair")
                            waited = waited + 4
                            if waited > 60 then return finish("memory") end
                            return UIManager:scheduleIn(4, go)
                        end
                        pcall(function() logger.info("Aleph: repair: downloading", j.entry.title, "over", j.path) end)
                        CW.download(j.file, j.path, function(ok, why)
                            if ok then done = done + 1 else
                                failed = failed + 1
                                pcall(function() logger.warn("Aleph: repair: not replaced:", j.path, tostring(why)) end)
                                if why == "offline" then return finish("offline") end
                            end
                            UIManager:scheduleIn(0.2, step)
                        end, { title = j.entry.title, author = CW.creators(j.entry.authors), uuid = j.entry.uuid, repair = true })
                    end
                    go()
                end
                step()
            end })
    end
end

return Repair
