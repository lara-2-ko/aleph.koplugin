-- Aleph modification, 2026-12-08 (1.4.62): Goodreads' new review edit page.
--[[--
Goodreads rebuilt /review/edit/<book id> (December 2026) as a Next.js page:
the old HTML form (readingSessionsCount, readingSessionDatePicker…, the CSRF
form) is gone, so Aleph could tell neither the shelf nor how many readings a
book has, and sent no finished date (the user's Tusk Love, 8 Dec: "reading
session count unknown; refusing to add a session").

What the page holds now is in its React Server Components stream
(self.__next_f.push([1,"…"]) strings): the book's shelving
("viewerShelving": shelf, review text, stars, private notes) and its readings
("initialReadingSessions": id, startedDate, endedDate, state). The form is
saved by a Next.js server action: POST /review/edit/<book id> with the header
Next-Action: <the action's id>, body [form, "/review/edit/[id]"] where form is
{ bookId, reviewText, spoilerStatus, isOwnedEdition, privateNotes,
postToBlog, addToUpdateFeed, readingSessions, initialReadingSessions,
hadSavedText } (seen in the user's browser, 8 Dec). The action's id changes
whenever Goodreads publishes its site again; it is found in the page's own
script files ("submitReviewFormAction") and kept until it stops working.

Aleph only ever fills in the finished day of a reading that has none (the one
Goodreads makes when a book is put on Read): it adds no reading, changes no
other date, and leaves a book with a written review alone (its text would be
sent back as Goodreads gave it, which could change its formatting).

    Page.parse(html)            { shelf, rating, review_id, book, sessions, review_text, notes, owned, spoiler } or nil
    Page.actionId(js)           the submit action's id in a script file, or nil
    Page.scripts(html)          the page's script files (paths)
    Page.fillDate(sessions, t, today)   copy with the day set, and its index; nil when none fits
    Page.body(page, sessions)   the request body
    Page.decode / Page.encode   JSON (null kept as Page.NULL)
]]

local Page = {}

Page.NULL = setmetatable({}, { __tostring = function() return "null" end })
local NULL = Page.NULL

-- ---------------------------------------------------------------- JSON
-- A small JSON reader and writer: null stays null (Page.NULL), arrays stay
-- arrays (marked), key order is kept when writing objects read here.
local ARRAY = {}
Page.ARRAY = ARRAY

local function utf8char(n)
    if n < 0x80 then return string.char(n) end
    if n < 0x800 then return string.char(0xC0 + math.floor(n / 0x40), 0x80 + n % 0x40) end
    if n < 0x10000 then
        return string.char(0xE0 + math.floor(n / 0x1000), 0x80 + math.floor(n / 0x40) % 0x40, 0x80 + n % 0x40)
    end
    return string.char(0xF0 + math.floor(n / 0x40000), 0x80 + math.floor(n / 0x1000) % 0x40,
        0x80 + math.floor(n / 0x40) % 0x40, 0x80 + n % 0x40)
end

function Page.decode(s, pos)
    pos = pos or 1
    local function ws() pos = s:find("[^ \t\r\n]", pos) or (#s + 1) end
    local value
    local function str()
        pos = pos + 1
        local out = {}
        while true do
            local c = s:sub(pos, pos)
            if c == "" then error("unterminated string") end
            if c == '"' then pos = pos + 1; break end
            if c == "\\" then
                local e = s:sub(pos + 1, pos + 1)
                if e == "u" then
                    local n = tonumber(s:sub(pos + 2, pos + 5), 16) or 63
                    pos = pos + 6
                    if n >= 0xD800 and n <= 0xDBFF and s:sub(pos, pos + 1) == "\\u" then
                        local lo = tonumber(s:sub(pos + 2, pos + 5), 16)
                        if lo and lo >= 0xDC00 and lo <= 0xDFFF then
                            n = 0x10000 + (n - 0xD800) * 0x400 + (lo - 0xDC00)
                            pos = pos + 6
                        end
                    end
                    out[#out + 1] = utf8char(n)
                else
                    local map = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }
                    out[#out + 1] = map[e] or e
                    pos = pos + 2
                end
            else
                local j = s:find('["\\]', pos)
                if not j then error("unterminated string") end
                out[#out + 1] = s:sub(pos, j - 1)
                pos = j
            end
        end
        return table.concat(out)
    end
    function value()
        ws()
        local c = s:sub(pos, pos)
        if c == "{" then
            pos = pos + 1
            local obj, keys = {}, {}
            ws()
            if s:sub(pos, pos) == "}" then pos = pos + 1; return setmetatable(obj, { __keys = keys }) end
            while true do
                ws()
                if s:sub(pos, pos) ~= '"' then error("key expected at " .. pos) end
                local k = str()
                ws()
                if s:sub(pos, pos) ~= ":" then error("colon expected at " .. pos) end
                pos = pos + 1
                obj[k] = value()
                keys[#keys + 1] = k
                ws()
                local d = s:sub(pos, pos)
                pos = pos + 1
                if d == "}" then break end
                if d ~= "," then error("comma expected at " .. (pos - 1)) end
            end
            return setmetatable(obj, { __keys = keys })
        elseif c == "[" then
            pos = pos + 1
            local arr = setmetatable({}, ARRAY)
            ws()
            if s:sub(pos, pos) == "]" then pos = pos + 1; return arr end
            while true do
                arr[#arr + 1] = value()
                ws()
                local d = s:sub(pos, pos)
                pos = pos + 1
                if d == "]" then break end
                if d ~= "," then error("comma expected at " .. (pos - 1)) end
            end
            return arr
        elseif c == '"' then return str()
        elseif s:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif s:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif s:sub(pos, pos + 3) == "null" then pos = pos + 4; return NULL
        else
            local num = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
            if not num or num == "" then error("bad value at " .. pos) end
            pos = pos + #num
            return tonumber(num)
        end
    end
    local v = value()
    return v, pos
end

local function encstr(s)
    return '"' .. s:gsub('[%c"\\]', function(c)
        local map = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
        return map[c] or string.format("\\u%04x", c:byte())
    end) .. '"'
end

function Page.encode(v)
    if v == NULL or v == nil then return "null" end
    local t = type(v)
    if t == "boolean" then return v and "true" or "false" end
    if t == "number" then
        if v == math.floor(v) then return string.format("%d", v) end
        return tostring(v)
    end
    if t == "string" then return encstr(v) end
    if t == "table" then
        if getmetatable(v) == ARRAY or (v[1] ~= nil and next(v, #v) == nil) then
            local out = {}
            for i = 1, #v do out[i] = Page.encode(v[i]) end
            return "[" .. table.concat(out, ",") .. "]"
        end
        local mt = getmetatable(v)
        local keys = mt and mt.__keys or nil
        local order, seen = {}, {}
        for _i, k in ipairs(keys or {}) do if v[k] ~= nil then order[#order + 1] = k; seen[k] = true end end
        local rest = {}
        for k in pairs(v) do if not seen[k] then rest[#rest + 1] = k end end
        table.sort(rest)
        for _i, k in ipairs(rest) do order[#order + 1] = k end
        local out = {}
        for _i, k in ipairs(order) do out[#out + 1] = encstr(tostring(k)) .. ":" .. Page.encode(v[k]) end
        return "{" .. table.concat(out, ",") .. "}"
    end
    return "null"
end

-- ---------------------------------------------------------------- the page
-- The page's RSC stream as one text.
function Page.stream(html)
    local parts = {}
    for lit in html:gmatch('self%.__next_f%.push%(%[1,(".-")%]%)</script>') do
        local ok, s = pcall(Page.decode, lit)
        if ok and type(s) == "string" then parts[#parts + 1] = s end
    end
    return table.concat(parts)
end

-- The JSON value after `"key":` in text (the first one), decoded.
local function after(text, key)
    local i = text:find('"' .. key .. '":', 1, true)
    if not i then return nil end
    local ok, v = pcall(Page.decode, text, i + #key + 3)
    if ok then return v end
    return nil
end

local function isnull(v) return v == nil or v == NULL end

function Page.parse(html)
    if type(html) ~= "string" or html == "" then return nil end
    local text = Page.stream(html)
    if text == "" or not text:find('"initialReadingSessions":', 1, true) then return nil end
    local sessions = after(text, "initialReadingSessions")
    if type(sessions) ~= "table" then return nil end
    local shelving = after(text, "viewerShelving")
    local page = { sessions = sessions, session_count = #sessions }
    local shelf_name = after(text, "initialShelfName")
    if type(shelf_name) == "string" and shelf_name ~= "" then page.shelf = shelf_name end
    if type(shelving) == "table" then
        if not page.shelf and type(shelving.shelf) == "table" and type(shelving.shelf.name) == "string" then page.shelf = shelving.shelf.name end
        if type(shelving.legacyId) == "string" or type(shelving.legacyId) == "number" then page.review_id = tostring(shelving.legacyId) end
        local review = type(shelving.review) == "table" and shelving.review or {}
        page.rating = tonumber(review.rating) or 0
        page.review_text = (type(review.text) == "string") and review.text or ""
        page.spoiler = review.spoilerStatus == true
        local priv = type(shelving.privateData) == "table" and shelving.privateData or {}
        page.owned = priv.isOwnedEdition == true
        page.notes = type(priv.privateNotes) == "string" and priv.privateNotes or ""
        if type(shelving.book) == "table" and type(shelving.book.id) == "string" then page.book = shelving.book.id end
    end
    if not page.book then
        for _i, s in ipairs(sessions) do if type(s) == "table" and type(s.bookId) == "string" then page.book = s.bookId; break end end
    end
    if not page.book then
        local b = text:match('"book":{"id":"(kca://book/[^"]+)"')
        page.book = b
    end
    page.rating = page.rating or 0
    return page
end

-- The page's own script files: their paths, as written in it.
function Page.scripts(html)
    local out, seen = {}, {}
    local function add(path)
        if path and not seen[path] then seen[path] = true; out[#out + 1] = path end
    end
    for src in html:gmatch('<script[^>]-src="([^"]+%.js)"') do
        add(src:match("(/_next/static/chunks/.+%.js)$") or src:match("^(/_next/.+%.js)$"))
    end
    -- (and the ones the page's data names: its route's chunks)
    for path in html:gmatch('(static/chunks/[^"\\%s]+%.js)') do add("/_next/" .. path) end
    return out
end

function Page.actionId(js)
    if type(js) ~= "string" then return nil end
    return js:match('createServerReference%)%("(%x+)",[^"]-"submitReviewFormAction"%)')
        or js:match('"(%x%x%x%x%x%x%x%x%x%x+)"[^"]-"submitReviewFormAction"')
end

-- A copy of `sessions` with the finished day `t` ({year, month, day}) put on
-- the latest reading that has none; when every reading has one, on the
-- latest if its day is `today` (a reading Goodreads just closed with today's
-- date) and `t` is another day. Returns the copy and the index, or nil.
function Page.fillDate(sessions, t, today)
    if type(sessions) ~= "table" or #sessions == 0 or type(t) ~= "table" then return nil end
    local function copy(x)
        if type(x) ~= "table" or x == NULL then return x end
        local c = setmetatable({}, getmetatable(x))
        for k, v in pairs(x) do c[k] = copy(v) end
        return c
    end
    local function same(d, u)
        return type(d) == "table" and d ~= NULL and tonumber(d.year) == u.year and tonumber(d.month) == u.month and tonumber(d.day) == u.day
    end
    local index
    for i = #sessions, 1, -1 do
        local s = sessions[i]
        if type(s) == "table" and isnull(s.endedDate) then index = i; break end
    end
    if not index and today then
        local last = sessions[#sessions]
        if type(last) == "table" and same(last.endedDate, today) and not same(last.endedDate, t) then index = #sessions end
    end
    if not index then return nil end
    local out = copy(sessions)
    local target = out[index]
    local date = setmetatable({ year = t.year, month = t.month, day = t.day, __typename = "NullableDate" },
        { __keys = { "year", "month", "day", "__typename" } })
    target.endedDate = date
    -- (a start after the finish would be refused: left as it is otherwise)
    if type(target.startedDate) == "table" and target.startedDate ~= NULL then
        local s = target.startedDate
        local sv = (tonumber(s.year) or 0) * 10000 + (tonumber(s.month) or 0) * 100 + (tonumber(s.day) or 0)
        if sv > t.year * 10000 + t.month * 100 + t.day then target.startedDate = NULL end
    end
    return out, index
end

function Page.body(page, sessions)
    local form = setmetatable({
        bookId = page.book,
        reviewText = page.review_text or "",
        spoilerStatus = page.spoiler == true,
        isOwnedEdition = page.owned == true,
        privateNotes = page.notes or "",
        postToBlog = false,
        addToUpdateFeed = false,
        readingSessions = sessions,
        initialReadingSessions = page.sessions,
        hadSavedText = (page.review_text or "") ~= "",
    }, { __keys = { "bookId", "reviewText", "spoilerStatus", "isOwnedEdition", "privateNotes", "postToBlog",
        "addToUpdateFeed", "readingSessions", "initialReadingSessions", "hadSavedText" } })
    return Page.encode(setmetatable({ form, "/review/edit/[id]" }, ARRAY))
end

-- The Next-Router-State-Tree header for /review/edit/<id>, as the browser sent it.
function Page.routerTree(id)
    local tree = '["",{"children":["review",{"children":["edit",{"children":[["id","' .. tostring(id)
        .. '","d"],{"children":["__PAGE__",{},null,null]},null,null]},null,null]},null,null]},null,null,true]'
    return (tree:gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end))
end

return Page
