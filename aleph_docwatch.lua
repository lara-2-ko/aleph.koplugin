-- Aleph modification, 2026-11-25 (1.3.77): diagnostic. The log of 25 Nov shows
-- a book being opened (CreDocument loading) about once a second for minutes,
-- the screen waiting for each; nothing in the log says who asks. This notes,
-- the first few times a session, the book and the chain of calls, and a count
-- every 50 opens, so the next crash.log names the cause. Costs nothing between
-- opens.
local Watch = {}
local installed = false
local opens, noted = 0, 0
Watch.MAX_NOTES = 8

local function chain()
    local out = {}
    for level = 3, 14 do
        local info = debug.getinfo(level, "Sl")
        if not info then break end
        local src = info.short_src or "?"
        src = src:match("([^/]+)$") or src
        out[#out + 1] = src .. ":" .. (info.currentline or 0)
    end
    return table.concat(out, " < ")
end

function Watch.install()
    if installed then return false end
    local ok, Registry = pcall(require, "document/documentregistry")
    if not ok or type(Registry) ~= "table" or type(Registry.openDocument) ~= "function" then return false end
    installed = true
    local original = Registry.openDocument
    Registry.openDocument = function(self, file, ...)
        opens = opens + 1
        local ok_log = pcall(function()
            if noted < Watch.MAX_NOTES then
                noted = noted + 1
                require("logger").info("Aleph: book opened (" .. opens .. "):", tostring(file), "from", chain())
            elseif opens % 50 == 0 then
                require("logger").info("Aleph: books opened this session:", opens, "last:", tostring(file))
            end
        end)
        if not ok_log then noted = Watch.MAX_NOTES end
        return original(self, file, ...)
    end
    return true
end

return Watch
