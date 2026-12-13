-- Aleph modification, 2026-12-12 (1.4.92): the cover image named in an EPUB's
-- OPF, shared by the cover made as a book closes (aleph_local.lua) and the
-- WebDAV library's covers read from inside books (aleph_webdav_library.lua).
local OpfCover = {}

-- The cover image's href in an OPF (EPUB 3 properties="cover-image", else
-- EPUB 2 meta name="cover" -> item id), or nil.
function OpfCover.href(opf)
    opf = tostring(opf or "")
    for item in opf:gmatch("<[%w]*:?item%s[^>]*>") do
        local props = item:match('properties%s*=%s*"([^"]*)"') or item:match("properties%s*=%s*'([^']*)'")
        if props and (" " .. props .. " "):find(" cover%-image ") then
            return item:match('href%s*=%s*"([^"]*)"') or item:match("href%s*=%s*'([^']*)'")
        end
    end
    local id
    for meta in opf:gmatch("<[%w]*:?meta%s[^>]*>") do
        local name = meta:match('name%s*=%s*"([^"]*)"') or meta:match("name%s*=%s*'([^']*)'")
        if name == "cover" then id = meta:match('content%s*=%s*"([^"]*)"') or meta:match("content%s*=%s*'([^']*)'") end
    end
    if not id then return nil end
    for item in opf:gmatch("<[%w]*:?item%s[^>]*>") do
        local iid = item:match('id%s*=%s*"([^"]*)"') or item:match("id%s*=%s*'([^']*)'")
        if iid == id then return item:match('href%s*=%s*"([^"]*)"') or item:match("href%s*=%s*'([^']*)'") end
    end
    return nil
end
return OpfCover
