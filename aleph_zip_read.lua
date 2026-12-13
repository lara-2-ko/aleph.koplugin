-- Aleph modification, 2026-12-08 (1.4.58): an entry of a zip (an EPUB, an
-- .xlsx) unpacked by its name with KOReader's ffi/archiver.
--[[--
KOReader's archiver (as in v2026.07) finds an entry by its name only among
the entries it has already walked past: Reader:open lists nothing, and
Reader:extractToMemory("META-INF/container.xml") on an archive not walked
yet answers nothing. Aleph read a book's container.xml and OPF that way
since 1.3.957 (it takes the list of files from the zip's own directory, so it
no longer walked the archive): with this KOReader every read of a book's
details failed, silently (Colorsoft and Paperwhite crash.logs, 8 Dec: "0 of
18 kept book detail(s) ... read again", 283 books' updates held back).

ZipRead.extract walks the archive once (headers only) when the name is not
known yet, then unpacks.
]]

local ZipRead = {}

function ZipRead.extract(arc, name)
    if type(name) ~= "string" then return arc:extractToMemory(name) end
    local entries = rawget(arc, "entries")
    local known = type(entries) == "table" and entries[name] ~= nil
    if not known and not rawget(arc, "_aleph_walked") then
        local data = arc:extractToMemory(name) -- (older archivers walk by themselves)
        if type(data) == "string" then return data end
        arc._aleph_walked = true
        for _e in arc:iterate() do end
    end
    return arc:extractToMemory(name)
end

return ZipRead
