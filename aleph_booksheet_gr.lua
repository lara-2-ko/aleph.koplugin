-- Aleph modification, 2026-12-07 (1.4.13): The Booksheet's "Want to read"
-- can also put the book on Goodreads' Want to read shelf.
--[[--
The Booksheet (booksheet.koplugin, by ironicsans) keeps its own Want to read
list. When it is installed and Aleph's Goodreads is signed in, Aleph wraps
the card's Want to read button (booksheet_card.lua's Card:toggleWant) while
KOReader runs; The Booksheet's files are not changed.

  - The book is saved to The Booksheet's list exactly as before (its own
    function runs first, untouched).
  - Only when that added the book: Aleph asks "Also add to Goodreads Want to
    read?", searches Goodreads by title and author, and offers the results
    to choose from (or a search with other words).
  - A book Goodreads already has on a shelf is left where it is (Read is
    never turned into Want to read).
  - Without Wi-Fi, Aleph says the Goodreads part was not sent.
  - Remove from list never touches Goodreads.
  - If The Booksheet's card has no toggleWant (another version), nothing is
    wrapped and The Booksheet works as it does on its own.

The wrapper goes in when The Booksheet first loads its card (a loader in
package.preload), so nothing of The Booksheet is loaded early.

  BG.install()        once, at startup
  BG.wrap(Card)       wraps a card module; false when its shape is unknown
  BG.afterWant(item)  what happens after a tap (tests call it directly)
]]

local try = require("aleph_try").call
local BG = {}

BG.MODULE = "booksheet_card"
BG.MAX_CHOICES = 8

local function gettext() return require("aleph_gettext") end

-- Goodreads with Aleph's sign-in, or nil when it is not signed in.
function BG.goodreads()
    local gr, has = nil, false
    try(function()
        gr = require("aleph_gr").host()
        has = gr and gr.settings and gr.settings:hasCookie() and true or false
    end)
    if not has then return nil end
    local Api = require("aleph_gr_api")
    Api.settings = gr.settings
    return gr, Api
end

function BG.online()
    local on = false
    try(function() on = require("ui/network/manager"):isConnected() and true or false end)
    return on
end

local function toast(text, icon)
    try(function() require("aleph_toast").show(text, { icon = icon or "check" }) end)
end

local function notice(text)
    try(function() require("aleph_bo_dialog_ui").notice{ title = gettext()("Goodreads"), text = text } end)
end

-- Runs fn with a "please wait" message (the network calls block).
function BG.busy(text, fn)
    local UIManager = require("ui/uimanager")
    local InfoMessage = require("ui/widget/infomessage")
    local msg = InfoMessage:new{ text = text }
    UIManager:show(msg)
    UIManager:forceRePaint()
    local ok, a, b = pcall(fn)
    UIManager:close(msg)
    if not ok then require("logger").warn("Aleph: Booksheet to Goodreads:", a) end
    return ok, a, b
end

function BG.query(item)
    local q = tostring(item.title or "")
    if item.author and item.author ~= "" then q = q .. " " .. item.author end
    return q
end

-- Puts a Goodreads book (a search result) on Want to read, unless Goodreads
-- has it on a shelf already. Returns "added", "already" (and the shelf) or
-- nil and the error.
function BG.addToRead(Api, data)
    local id = data and (data.edition_id or data.book_id)
    if not id then return nil, "no-id" end
    local state
    try(function() state = Api:get_review_state(id) end)
    if type(state) == "table" and state.ok and state.shelf and state.shelf ~= "" then
        return "already", state.shelf
    end
    local r = Api:set_status(id, 0, nil, nil, "to-read")
    if r and r.ok then return "added" end
    return nil, r and r.error_text or "status"
end

local SHELF_NAMES = { ["to-read"] = "Want to read", ["currently-reading"] = "Currently reading", read = "Read", ["did-not-finish"] = "Did not finish" }

function BG.send(Api, data)
    local _ = gettext()
    local T = require("ffi/util").template
    local ok, result, extra = BG.busy(_("Adding to Goodreads…"), function() return BG.addToRead(Api, data) end)
    if ok and result == "added" then
        return toast(_("Added to Goodreads Want to read"))
    elseif ok and result == "already" then
        local shelf = SHELF_NAMES[extra] and _(SHELF_NAMES[extra]) or tostring(extra)
        return toast(T(_("Already on Goodreads (%1): left as it is"), shelf), "info")
    end
    notice(T(_("Goodreads did not take it.\n%1"), tostring(ok and extra or result or "")))
end

-- The results to choose from, in Aleph's sheet style.
function BG.choose(Api, item, list, query)
    local _ = gettext()
    local UIManager = require("ui/uimanager")
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    local buttons = {}
    for i, c in ipairs(list or {}) do
        if i > BG.MAX_CHOICES then break end
        local by = (c.authors and c.authors ~= "") and (" · " .. c.authors) or ""
        buttons[#buttons + 1] = { { text = (c.title or "?") .. by, callback = function()
            UIManager:close(dialog)
            BG.send(Api, c)
        end } }
    end
    if #buttons == 0 then
        buttons[#buttons + 1] = { { text = _("Nothing found. Search with other words below."), enabled = false, callback = function() end } }
    end
    buttons[#buttons + 1] = { { text = _("Search with other words…"), callback = function()
        UIManager:close(dialog)
        require("aleph_input").prompt{ title = _("Search on Goodreads"), text = query, ok_label = _("Search"),
            on_ok = function(q)
                q = tostring(q or ""):gsub("^%s+", ""):gsub("%s+$", "")
                if q == "" then return end
                local ok, more = BG.busy(_("Searching Goodreads…"), function() return Api:search(q) end)
                BG.choose(Api, item, ok and more or {}, q)
            end }
    end } }
    local title = _("Which book is it on Goodreads?")
    local function show()
        dialog = ButtonDialog:new{ title = title, buttons = buttons }
        UIManager:show(dialog)
    end
    local shown = false
    try(function() require("aleph_dialog_sheet").capture(show, { title = title }); shown = true end)
    if not shown then show() end
end

-- After The Booksheet saved (or removed) a book. Only a book that is now on
-- its list goes further.
function BG.afterWant(item, now_wanted)
    if not now_wanted or type(item) ~= "table" or item.kind == "news" then return end
    local gr, Api = BG.goodreads()
    if not gr then return end -- Goodreads not signed in: The Booksheet only
    local _ = gettext()
    if not BG.online() then
        return toast(_("Saved in The Booksheet. Not sent to Goodreads: no Wi-Fi."), "info")
    end
    require("aleph_confirm").show{
        title = _("Goodreads"),
        text = require("ffi/util").template(_("Also add to Goodreads Want to read?\n\n%1"), BG.query(item)),
        ok_label = _("Add"), cancel_label = _("Not now"),
        on_ok = function()
            local q = BG.query(item)
            local ok, list = BG.busy(_("Searching Goodreads…"), function() return Api:search(q) end)
            if not ok or type(list) ~= "table" then
                return notice(_("Goodreads could not be reached. Check the connection and try again."))
            end
            BG.choose(Api, item, list, q)
        end,
    }
end

local function pack(...) return { n = select("#", ...), ... } end
local unpack = table.unpack or unpack -- luacheck: ignore

-- Whether The Booksheet now has the item on its list.
local function wanted(item)
    local now
    try(function() now = require("booksheet_store"):isWanted(item) and true or false end)
    return now
end

function BG.wrap(Card)
    if type(Card) ~= "table" or type(Card.toggleWant) ~= "function" then
        require("logger").info("Aleph: The Booksheet's card is not the one Aleph knows; Goodreads step not added")
        return false
    end
    if Card._aleph_goodreads then return true end
    local original = Card.toggleWant
    Card.toggleWant = function(self, ...)
        local item = self and self.item
        local results = pack(original(self, ...))
        local now = wanted(item)
        if now then
            require("ui/uimanager"):nextTick(function() try(function() BG.afterWant(item, true) end) end)
        end
        return unpack(results, 1, results.n)
    end
    Card._aleph_goodreads = true
    return true
end

-- The loader KOReader would use for the module, skipping package.preload.
local function findLoader(name)
    local searchers = package.searchers or package.loaders -- luacheck: ignore
    for i = 2, #searchers do
        local loader = searchers[i](name)
        if type(loader) == "function" then return loader end
    end
    return nil
end

function BG.install()
    if package.loaded[BG.MODULE] then
        return BG.wrap(package.loaded[BG.MODULE])
    end
    if package.preload[BG.MODULE] then return false end
    if not require("aleph_booksheet").installed() then return false end
    package.preload[BG.MODULE] = function(name, ...)
        package.preload[name] = nil
        local loader = findLoader(name)
        if not loader then error("module '" .. name .. "' not found") end
        local mod = loader(name, ...)
        try(function() BG.wrap(mod) end)
        return mod
    end
    return true
end

return BG
