-- Aleph modification, 2026-12-04 (1.3.926): is this file the book it should
-- be, and is it whole? Pure Lua (no KOReader modules).
local Check = {}

-- Accented Latin letters as plain ones (Calibre writes file names so).
local FOLD = {}
for plain, list in pairs({ a = "á à â ä ã å Á À Â Ä Ã Å ā Ā ą Ą", e = "é è ê ë É È Ê Ë ē Ē ę Ę ě Ě ẽ Ẽ", i = "í ì î ï Í Ì Î Ï ī Ī ĩ Ĩ",
    o = "ó ò ô ö õ ø Ó Ò Ô Ö Õ Ø ō Ō ő Ő", u = "ú ù û ü Ú Ù Û Ü ū Ū ű Ű ů Ů ũ Ũ", n = "ñ Ñ ń Ń ň Ň", c = "ç Ç ć Ć č Č",
    s = "ś Ś š Š ş Ş", z = "ź Ź ż Ż ž Ž", y = "ý ÿ Ý", l = "ł Ł", r = "ř Ř", d = "ď Ď đ Đ", t = "ť Ť ţ Ţ", g = "ğ Ğ" }) do
    for ch in list:gmatch("%S+") do FOLD[ch] = plain end
end
-- 1.3.930: dotted and doubly accented letters (Yoruba, Vietnamese: "Adébáyọ̀").
for plain, list in pairs({ a = "Ḁ ḁ Ạ ạ Ả ả Ấ ấ Ầ ầ Ẩ ẩ Ẫ ẫ Ậ ậ Ắ ắ Ằ ằ Ẳ ẳ Ẵ ẵ Ặ ặ", b = "Ḃ ḃ Ḅ ḅ Ḇ ḇ", c = "Ḉ ḉ", d = "Ḋ ḋ Ḍ ḍ Ḏ ḏ Ḑ ḑ Ḓ ḓ", e = "Ḕ ḕ Ḗ ḗ Ḙ ḙ Ḛ ḛ Ḝ ḝ Ẹ ẹ Ẻ ẻ Ẽ ẽ Ế ế Ề ề Ể ể Ễ ễ Ệ ệ", f = "Ḟ ḟ", g = "Ḡ ḡ", h = "Ḣ ḣ Ḥ ḥ Ḧ ḧ Ḩ ḩ Ḫ ḫ ẖ", i = "Ḭ ḭ Ḯ ḯ Ỉ ỉ Ị ị", k = "Ḱ ḱ Ḳ ḳ Ḵ ḵ", l = "Ḷ ḷ Ḹ ḹ Ḻ ḻ Ḽ ḽ", m = "Ḿ ḿ Ṁ ṁ Ṃ ṃ", n = "Ṅ ṅ Ṇ ṇ Ṉ ṉ Ṋ ṋ", o = "Ṍ ṍ Ṏ ṏ Ṑ ṑ Ṓ ṓ Ọ ọ Ỏ ỏ Ố ố Ồ ồ Ổ ổ Ỗ ỗ Ộ ộ Ớ ớ Ờ ờ Ở ở Ỡ ỡ Ợ ợ", p = "Ṕ ṕ Ṗ ṗ", r = "Ṙ ṙ Ṛ ṛ Ṝ ṝ Ṟ ṟ", s = "Ṡ ṡ Ṣ ṣ Ṥ ṥ Ṧ ṧ Ṩ ṩ", t = "Ṫ ṫ Ṭ ṭ Ṯ ṯ Ṱ ṱ ẗ", u = "Ṳ ṳ Ṵ ṵ Ṷ ṷ Ṹ ṹ Ṻ ṻ Ụ ụ Ủ ủ Ứ ứ Ừ ừ Ử ử Ữ ữ Ự ự", v = "Ṽ ṽ Ṿ ṿ", w = "Ẁ ẁ Ẃ ẃ Ẅ ẅ Ẇ ẇ Ẉ ẉ ẘ", x = "Ẋ ẋ Ẍ ẍ", y = "Ẏ ẏ ẙ Ỳ ỳ Ỵ ỵ Ỷ ỷ Ỹ ỹ", z = "Ẑ ẑ Ẓ ẓ Ẕ ẕ" }) do
    for ch in list:gmatch("%S+") do FOLD[ch] = plain end
end
-- Calibre writes these in file names as "1_2".
FOLD["½"], FOLD["¼"], FOLD["¾"] = " 1/2", " 1/4", " 3/4"
-- An accent written after its letter (U+0300-U+036F) is dropped.
for second = 128, 191 do FOLD["\204" .. string.char(second)] = "" end
for second = 128, 175 do FOLD["\205" .. string.char(second)] = "" end
-- 1.3.931: every accented Latin letter (the stricter author rule needs them).
for plain, list in pairs({ a = "À Á Â Ã Ä Å à á â ã ä å Ā ā Ă ă Ą ą Ǎ ǎ Ǟ ǟ Ǡ ǡ Ǻ ǻ Ȁ ȁ Ȃ ȃ Ȧ ȧ", c = "Ç ç Ć ć Ĉ ĉ Ċ ċ Č č", d = "Ď ď", e = "È É Ê Ë è é ê ë Ē ē Ĕ ĕ Ė ė Ę ę Ě ě Ȅ ȅ Ȇ ȇ Ȩ ȩ", g = "Ĝ ĝ Ğ ğ Ġ ġ Ģ ģ Ǧ ǧ Ǵ ǵ", h = "Ĥ ĥ Ȟ ȟ", i = "Ì Í Î Ï ì í î ï Ĩ ĩ Ī ī Ĭ ĭ Į į İ Ǐ ǐ Ȉ ȉ Ȋ ȋ", j = "Ĵ ĵ ǰ", k = "Ķ ķ Ǩ ǩ", l = "Ĺ ĺ Ļ ļ Ľ ľ", n = "Ñ ñ Ń ń Ņ ņ Ň ň Ǹ ǹ", o = "Ò Ó Ô Õ Ö ò ó ô õ ö Ō ō Ŏ ŏ Ő ő Ơ ơ Ǒ ǒ Ǫ ǫ Ǭ ǭ Ȍ ȍ Ȏ ȏ Ȫ ȫ Ȭ ȭ Ȯ ȯ Ȱ ȱ", r = "Ŕ ŕ Ŗ ŗ Ř ř Ȑ ȑ Ȓ ȓ", s = "Ś ś Ŝ ŝ Ş ş Š š Ș ș", t = "Ţ ţ Ť ť Ț ț", u = "Ù Ú Û Ü ù ú û ü Ũ ũ Ū ū Ŭ ŭ Ů ů Ű ű Ų ų Ư ư Ǔ ǔ Ǖ ǖ Ǘ ǘ Ǚ ǚ Ǜ ǜ Ȕ ȕ Ȗ ȗ", w = "Ŵ ŵ", y = "Ý ý ÿ Ŷ ŷ Ÿ Ȳ ȳ", z = "Ź ź Ż ż Ž ž" }) do
    for ch in list:gmatch("%S+") do FOLD[ch] = plain end
end
FOLD["ð"] = "d"
FOLD["Ð"] = "d"
FOLD["þ"] = "th"
FOLD["Þ"] = "th"
FOLD["æ"] = "ae"
FOLD["Æ"] = "ae"
FOLD["œ"] = "oe"
FOLD["Œ"] = "oe"
FOLD["ß"] = "ss"
FOLD["ø"] = "o"
FOLD["Ø"] = "o"
FOLD["đ"] = "d"
FOLD["Đ"] = "d"
FOLD["ł"] = "l"
FOLD["Ł"] = "l"
FOLD["ħ"] = "h"
FOLD["Ħ"] = "h"
FOLD["ı"] = "i"
FOLD["‘"] = "'"
FOLD["’"] = "'"
FOLD["ʼ"] = "'"
local function fold(s)
    s = tostring(s or ""):gsub("[\194-\244][\128-\191]+", FOLD)
    -- curly quotes, dashes, the ellipsis: punctuation like any other
    return (s:gsub("\226\128[\128-\191]", " "))
end
Check.fold = fold

local function clean(s)
    s = fold(s):lower():gsub("%b()", " "):gsub("%b[]", " "):gsub("&", " and ")
    -- (an apostrophe joins its word: "Handmaid's" is "handmaids" or "handmaid s")
    s = s:gsub("'", ""):gsub("[%p%s]+", " "):gsub("^ +", ""):gsub(" +$", "")
    return s
end

local ARTICLES = { the = true, a = true, an = true, el = true, la = true, los = true, las = true, le = true, les = true,
    il = true, o = true, os = true, as = true, un = true, una = true }
-- Without spaces, without a leading or a moved ("Title, The") article.
local function squash(s)
    local words = {}
    for w in s:gmatch("%S+") do words[#words + 1] = w end
    if #words > 1 and ARTICLES[words[1]] then table.remove(words, 1)
    elseif #words > 1 and ARTICLES[words[#words]] then table.remove(words) end
    return table.concat(words)
end

-- The whole title, and the title without its subtitle.
local function forms(title)
    local t = fold(title)
    -- (a file name with no spaces, underscores for them, "_apple" at the end)
    if not t:find(" ", 1, true) then t = t:gsub("_[Aa][Pp][Pp][Ll][Ee]$", "") end
    local main = t:match("^(.-)%s*:%s") or t:match("^(.-)_%s") or t:match("^(.-)%s+%-%s")
    -- "Memory of Love, The": the article moved back before the comparison
    local function one(s)
        local head, art = s:match("^(.*),%s*(%a+)%s*$")
        if head and ARTICLES[art:lower()] then s = head end
        return squash(clean(s))
    end
    -- the last: nothing taken off ("The A.B.C. Murders": that "A" is no article)
    return one(t), main and one(main) or nil, (clean(t):gsub(" ", ""))
end

-- For looking a title up (1.3.929): the whole title, as compared above and
-- with nothing taken off.
function Check.keys(title)
    local full, _main, plain = forms(title)
    return full, plain
end

-- Calibre shortens a long file name by cutting a piece out of its middle.
local function cutInTheMiddle(short, long)
    if #short < 40 or #long <= #short then return false end
    local head = 0
    while head < #short and short:byte(head + 1) == long:byte(head + 1) do head = head + 1 end
    local tail = 0
    while tail < #short and short:byte(#short - tail) == long:byte(#long - tail) do tail = tail + 1 end
    return head >= 15 and tail >= 15 and head + tail >= #short
end

-- Whether `short` (a whole title from Check.keys) can be `long` as Calibre
-- cuts it for a file name.
function Check.shortened(short, long)
    return #short >= 25 and #long > #short and (long:sub(1, #short) == short or cutInTheMiddle(short, long))
end

-- 1.3.931: "Volume 1" and "Volume 2" are two books, in brackets or not.
local VOLUME = { "volumen", "volume", "vol", "book", "part", "tome", "tomo", "libro", "parte" }
local ROMAN = { i = 1, ii = 2, iii = 3, iv = 4, v = 5, vi = 6, vii = 7, viii = 8, ix = 9, x = 10 }
-- 1.3.940: "Volume Two" and "Title (2)" as well.
local SPELLED = { one = 1, two = 2, three = 3, four = 4, five = 5, six = 6, seven = 7, eight = 8, nine = 9, ten = 10,
    eleven = 11, twelve = 12, uno = 1, dos = 2, tres = 3, cuatro = 4, cinco = 5, seis = 6, siete = 7, ocho = 8, nueve = 9, diez = 10 }
local function volume(title)
    local t = fold(title):lower()
    for _i, word in ipairs(VOLUME) do
        local n = t:match("%f[%a]" .. word .. "%f[%A]%.?[%s_#]*(%d+)")
        if n then return tonumber(n) end
        local r = t:match("%f[%a]" .. word .. "%f[%A]%.?[%s_#]+([ivx]+)%f[%A]")
        if r and ROMAN[r] then return ROMAN[r] end
        local s = t:match("%f[%a]" .. word .. "%f[%A]%.?[%s_]+(%a+)")
        if s and SPELLED[s] then return SPELLED[s] end
    end
    -- (a number alone in brackets at the end; not a year)
    return tonumber(t:match("[%(%[]%s*#?(%d%d?)%s*[%)%]]%s*$") or t:match("#(%d%d?)%s*[%)%]]"))
end
Check.volume = volume
function Check.sameVolume(a, b)
    local va, vb = volume(a), volume(b)
    return not (va and vb and va ~= vb)
end

-- Two titles of one book: equal, or one is the other without its subtitle, or
-- a long file name cut short. "Dune" is not "Dune Messiah", and two books of a
-- series with the same first part are not each other.
function Check.sameTitle(a, b)
    local fa, ma, pa = forms(a)
    local fb, mb, pb = forms(b)
    if fa == "" or fb == "" then return false end
    if not Check.sameVolume(a, b) then return false end
    if fa == fb or fa == mb or ma == fb then return true end
    -- one has the article moved to its end, the other not
    local function unmoved(s)
        local head, art = fold(s):match("^(.*),%s*(%a+)%s*$")
        if head and ARTICLES[art:lower()] then return (clean(art .. " " .. head):gsub(" ", "")) end
    end
    if unmoved(a) == pb or unmoved(b) == pa then return true end
    local short, long = fa, fb
    if #short > #long then short, long = long, short end
    if #short >= 25 and long:sub(1, #short) == short then return true end
    return cutInTheMiddle(short, long)
end

local function authorWords(name)
    local out = {}
    for w in clean(name):gmatch("%S+") do if #w > 1 and w ~= "and" then out[w] = true end end
    return out
end

-- true when one of the names is the same person's, or one of the two is
-- unknown. 1.3.940: all the words of the shorter name must be in the longer
-- ("John Michael Smith" and "John Michael Brown" share two).
local function onePerson(a, b)
    local shared, na, nb = 0, 0, 0
    for w in pairs(a) do na = na + 1; if b[w] then shared = shared + 1 end end
    for _w in pairs(b) do nb = nb + 1 end
    return shared > 0 and shared == math.min(na, nb)
end
local function names(authors)
    local out = {}
    local function add(s)
        for one in tostring(s):gsub("&", "\n"):gmatch("[^\n]+") do
            local w = authorWords(one)
            if next(w) then out[#out + 1] = w end
        end
    end
    if type(authors) == "table" then for _i, a in ipairs(authors) do add(a) end
    elseif type(authors) == "string" then add(authors) end
    return out
end
-- 1.3.969: ONE shared name is no longer enough (Codex, 1.3.968 review, R1:
-- "Home" by Alice Writer + Pat Translator and "Home" by Bob Novelist + Pat
-- Translator shared the translator and counted as one book, which could let
-- an update replace the wrong file). Every name of the shorter list must be a
-- name of the longer one: "Hiro Arikawa" is in "Philip Gabriel, Hiro
-- Arikawa" (the translator listed too), but "Alice, Pat" and "Bob, Pat" are
-- not each other. Two co-author lists that each hold a name the other lacks
-- ("A, B" and "A, C") are not told to be the same either: a book left unmatched
-- is downloaded apart, a wrong match can replace a book.
function Check.sameAuthor(authors, eauthor)
    local have, want = names(authors), names(eauthor or "")
    if #have == 0 or #want == 0 then return true end
    local small, big = have, want
    if #small > #big then small, big = big, small end
    for _i, a in ipairs(small) do
        local found = false
        for _j, b in ipairs(big) do if onePerson(a, b) then found = true; break end end
        if not found then return false end
    end
    return true
end

-- 1.3.970: the same PEOPLE, for overwriting a file (Codex, 1.3.969 review): each
-- list is covered by the other. sameAuthor (above) finds candidates: a
-- catalogue entry naming only "Pat Translator" is inside "Pat Translator,
-- Alice Writer", which tells nothing about whether Pat wrote the book or
-- translated it. A file is only replaced on a matching Calibre identifier or
-- on equal people. An unknown author on either side is not equal people.
function Check.sameAuthorStrict(authors, eauthor)
    local have, want = names(authors), names(eauthor or "")
    if #have == 0 or #want == 0 then return false end
    local function covered(small, big)
        for _i, a in ipairs(small) do
            local found = false
            for _j, b in ipairs(big) do if onePerson(a, b) then found = true; break end end
            if not found then return false end
        end
        return true
    end
    return covered(have, want) and covered(want, have)
end
function Check.sameBookStrict(title, authors, etitle, eauthor)
    return Check.sameTitle(title, etitle) and Check.sameAuthorStrict(authors, eauthor)
end

-- The title AND the author: an author alone never says it is the same book.
function Check.sameBook(title, authors, etitle, eauthor)
    return Check.sameTitle(title, etitle) and Check.sameAuthor(authors, eauthor)
end

-- ------------------------------------------------------------ zip

local function le(s, at, n)
    local v = 0
    for i = n - 1, 0, -1 do v = v * 256 + (s:byte(at + i) or 0) end
    return v
end

-- name -> { crc, size, csize, offset } from the zip's central directory, with
-- every entry's data checked to be there. nil, reason when the file is not a
-- whole zip. max_dir (1.3.956): a list of files bigger than this many bytes
-- is not read: nil, "directory too big".
-- 1.3.963: a zip directory bigger than this is refused (about 100,000 entries).
Check.MAX_DIR = 8 * 1024 * 1024
function Check.zipEntries(path, max_dir)
    local f = io.open(path, "rb")
    if not f then return nil, "cannot open" end
    local function fail(why) f:close(); return nil, why end
    if f:read(4) ~= "PK\3\4" then return fail("not a zip") end
    local len = f:seek("end")
    local from = math.max(0, len - 70000)
    f:seek("set", from)
    local tail = f:read("*a") or ""
    local at, found = 1, nil
    while true do
        local i = tail:find("PK\5\6", at, true)
        if not i then break end
        found, at = i, i + 1
    end
    if not found or #tail - found < 21 then return fail("no end record") end
    local count, cd_size, cd_off = le(tail, found + 10, 2), le(tail, found + 12, 4), le(tail, found + 16, 4)
    local cd_at = from + found - 1 - cd_size
    local delta = cd_at - cd_off
    if count == 0 or cd_at < 0 or delta < 0 then return fail("bad directory") end
    if max_dir and cd_size > max_dir then return fail("directory too big") end
    f:seek("set", cd_at)
    local cd = f:read(cd_size) or ""
    local out, p = {}, 1
    for _n = 1, count do
        if cd:sub(p, p + 3) ~= "PK\1\2" then return fail("bad directory") end
        local e = { method = le(cd, p + 10, 2), crc = le(cd, p + 16, 4), csize = le(cd, p + 20, 4), size = le(cd, p + 24, 4), offset = le(cd, p + 42, 4) + delta }
        local nlen, xlen, clen = le(cd, p + 28, 2), le(cd, p + 30, 2), le(cd, p + 32, 2)
        out[cd:sub(p + 46, p + 45 + nlen)] = e
        p = p + 46 + nlen + xlen + clen
    end
    for _name, e in pairs(out) do
        f:seek("set", e.offset)
        local head = f:read(30) or ""
        if head:sub(1, 4) ~= "PK\3\4" or e.offset + 30 + le(head, 27, 2) + le(head, 29, 2) + e.csize > cd_at then return fail("an entry is missing") end
        e.data = e.offset + 30 + le(head, 27, 2) + le(head, 29, 2)
    end
    f:close()
    return out, nil, cd_size
end

-- 1.3.966: the zip directory of a book, read once and kept for the next ask
-- (the page count, the identity and the details all ask for the same book):
-- the last few books only, and only directories of modest size; a changed
-- file (size or date) is read again. Same answers as Check.zipEntries.
Check.CACHE_BOOKS = 3
Check.CACHE_ENTRIES = 6000
local cached, cached_order = {}, {}
function Check.entriesFor(path, max_dir)
    local ok_l, lfs = pcall(require, "libs/libkoreader-lfs")
    local attr = ok_l and type(lfs) == "table" and lfs.attributes and lfs.attributes(path) or nil
    local stamp = type(attr) == "table" and attr.size and (tostring(attr.size) .. ":" .. tostring(attr.modification)) or nil
    local hit = stamp and cached[path]
    if hit and hit.stamp == stamp then
        if max_dir and hit.cd_size and hit.cd_size > max_dir then return nil, "directory too big" end
        Check.cache_hits = (Check.cache_hits or 0) + 1
        return hit.entries
    end
    local entries, why, cd_size = Check.zipEntries(path, max_dir)
    if stamp and entries then
        local n = 0
        for _k in pairs(entries or {}) do n = n + 1 end
        if n <= Check.CACHE_ENTRIES then
            if not cached[path] then cached_order[#cached_order + 1] = path end
            cached[path] = { stamp = stamp, entries = entries, cd_size = cd_size }
            while #cached_order > Check.CACHE_BOOKS do cached[table.remove(cached_order, 1)] = nil end
        end
    end
    return entries, why
end
function Check.forgetEntries(path)
    if path then cached[path] = nil else cached, cached_order = {}, {} end
end

-- ------------------------------------------------- every file inside (1.3.940)

local ok_bit, bits = pcall(require, "bit")
if not ok_bit then bits = bit32 end -- luacheck: ignore
local band, bxor, rshift = bits.band, bits.bxor, bits.rshift
local CRC = {}
for i = 0, 255 do
    local c = i
    for _bit = 1, 8 do
        if band(c, 1) == 1 then c = bxor(0xEDB88320, rshift(c, 1)) else c = rshift(c, 1) end
    end
    CRC[i] = c
end
local function feed(c, s)
    for i = 1, #s do c = bxor(CRC[band(bxor(c, s:byte(i)), 255)], rshift(c, 8)) end
    return c
end
local function crc32(s)
    return bxor(feed(0xFFFFFFFF, s), 0xFFFFFFFF) % 4294967296
end
Check.crc32 = crc32

-- A file inside bigger than this is not read into memory to be checked.
Check.MAX_ENTRY = 32 * 1048576

-- 1.3.942: a big file kept as it is (not compressed) is checked from the zip
-- itself, a piece at a time.
local function storedRight(path, e)
    local f = io.open(path, "rb")
    if not f then return false end
    f:seek("set", e.data)
    local c, left, n = 0xFFFFFFFF, e.size, 0
    while left > 0 do
        local piece = f:read(math.min(left, 65536))
        if not piece then break end
        c, left, n = feed(c, piece), left - #piece, n + 1
        if n % 128 == 0 then collectgarbage() end
    end
    f:close()
    return left == 0 and bxor(c, 0xFFFFFFFF) % 4294967296 == e.crc
end

-- Every file inside the zip read with `Archiver` and compared with the size and
-- checksum the zip lists for it. true, or false and the one that is wrong.
local function walk(path, Archiver)
    local entries, why = Check.zipEntries(path, Check.MAX_DIR)
    if not entries then return false, why end
    local arc = Archiver.Reader:new()
    local ok, good, name = pcall(function()
        if not arc:open(path) then return false, "cannot open" end
        local seen, held, unchecked = 0, 0, nil
        for entry in arc:iterate() do
            if entry.mode == "file" then
                seen = seen + 1
                local e = entries[entry.path]
                local size = tonumber(entry.size) or 0
                if size > Check.MAX_ENTRY then
                    if e and e.method == 0 and e.csize == e.size then
                        if not storedRight(path, e) then return false, entry.path end
                    else
                        unchecked = entry.path
                    end
                elseif size > 0 then
                    local data = arc:extractToMemory(entry.index)
                    if not data or (e and (#data ~= e.size or crc32(data) ~= e.crc)) then return false, entry.path end
                    -- (by size: collecting costs memory too, in a forked process)
                    held = held + size
                    if held > 16 * 1048576 then held = 0; data = nil; collectgarbage() end
                end
            end
        end
        local listed = 0
        for k in pairs(entries) do if k:sub(-1) ~= "/" then listed = listed + 1 end end
        if seen < listed then return false, "an entry is missing" end
        -- (1.3.942: not called right when part of it was not looked at)
        if unchecked then return nil, "too big to check: " .. unchecked end
        return true
    end)
    pcall(function() arc:close() end)
    if not ok then return false, tostring(good) end
    return good, name
end

-- Two tiny whole zips (one stored, one compressed) and one made below: the
-- reader must pass them
-- before its word is taken against a book.
Check.SAMPLES = {
    "504b03041400000000000000215c43c6bb6ea8020000a802000005000000612e747874416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20416c657068207a697020636865636b2e20504b010214031400000000000000215c43c6bb6ea8020000a8020000050000000000000000000000800100000000612e747874504b0506000000000100010033000000cb0200000000",
    "504b03041400000008000000215c43c6bb6e1a000000a802000005000000612e74787473cc492dc850a8ca2c5048ce484dced653701c151815187c0200504b010214031400000008000000215c43c6bb6e1a000000a8020000050000000000000000000000800100000000612e747874504b05060000000001000100330000003d0000000000",
}

local function le_out(v, n)
    local t = {}
    for i = 1, n do t[i] = string.char(v % 256); v = math.floor(v / 256) end
    return table.concat(t)
end
-- A whole zip of three stored files, so that going from one file to the next
-- is tried too.
local function severalFiles()
    local body, cd = "", ""
    for i = 1, 3 do
        local name, data = "f" .. i .. ".txt", ("Aleph " .. i .. ". "):rep(60 * i)
        local sizes = le_out(crc32(data), 4) .. le_out(#data, 4) .. le_out(#data, 4) .. le_out(#name, 2) .. le_out(0, 2)
        cd = cd .. "PK\1\2" .. le_out(20, 2) .. le_out(20, 2) .. le_out(0, 8) .. sizes .. le_out(0, 10) .. le_out(#body, 4) .. name
        body = body .. "PK\3\4" .. le_out(20, 2) .. le_out(0, 8) .. sizes .. name .. data
    end
    return body .. cd .. "PK\5\6" .. le_out(0, 4) .. le_out(3, 2) .. le_out(3, 2) .. le_out(#cd, 4) .. le_out(#body, 4) .. le_out(0, 2)
end

-- true: every file inside is right. false, name: one is damaged. nil: this
-- e-reader's archive reader cannot be used to tell. dir: for the two samples.
function Check.contents(path, Archiver, dir)
    -- (a name of its own: two downloads must not share it)
    local sample = dir .. "/" .. (path:match("[^/]*$") or "book") .. ".check.zip"
    local samples = { severalFiles() }
    for _i, hex in ipairs(Check.SAMPLES) do
        samples[#samples + 1] = hex:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end)
    end
    for _i, bytes in ipairs(samples) do
        local f = io.open(sample, "wb")
        if not f then return nil, "no room" end
        f:write(bytes)
        f:close()
        local good, why = walk(sample, Archiver)
        os.remove(sample)
        if not good then return nil, why end
    end
    return walk(path, Archiver)
end

-- Whether a downloaded file is whole. ext: its extension, lower case.
function Check.wholeFile(path, ext)
    if ext == "epub" or ext == "cbz" then
        local entries, why = Check.zipEntries(path, Check.MAX_DIR)
        if not entries then return false, why end
        if ext == "epub" then
            if not entries["META-INF/container.xml"] then return false, "no container" end
            for name in pairs(entries) do if name:lower():match("%.opf$") then return true end end
            return false, "no package file"
        end
        return true
    end
    local f = io.open(path, "rb")
    if not f then return false, "cannot open" end
    local head = f:read(68) or ""
    local len = f:seek("end")
    f:seek("set", math.max(0, len - 70000))
    local tail = f:read("*a") or ""
    f:close()
    if len == 0 then return false, "empty" end
    if head:lower():match("^%s*<!doctype html") or head:lower():match("^%s*<html") then return false, "a web page" end
    if ext == "pdf" then return head:sub(1, 5) == "%PDF-" and tail:find("%%EOF", 1, true) ~= nil end
    if ext == "mobi" or ext == "azw" or ext == "azw3" then
        local kind = head:sub(61, 68)
        return kind == "BOOKMOBI" or kind == "TEXtREAd"
    end
    return true
end

return Check
