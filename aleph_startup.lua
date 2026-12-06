-- Aleph modification, 2026-11-24 (1.3.68): how long Aleph takes to start, in
-- crash.log. From KOReader's launch to Home about 8 s went by on the
-- Paperwhite (crash.log 24 Nov 20:12), 4 s of them with nothing logged, and
-- the log could not say whose they were. Written once a run, when the first
-- Home page is built:
--
--   Aleph: startup: Aleph's file loaded 3.9 s after KOReader started; the
--   first Home page was built 4.1 s later (4.0 s of processor time)
local Startup = {}

local loaded_clock, loaded_time = os.clock(), os.time()
local boot_clock = loaded_clock   -- processor time of KOReader's process until now
local done

-- Called when the first Home page has been built.
function Startup.homeBuilt()
    if done then return end
    done = true
    pcall(function()
        require("logger").info(string.format(
            "Aleph: startup: Aleph's file loaded after %.1f s of KOReader's processor time; the first Home page was built %d s later (%.1f s of processor time)",
            boot_clock, os.time() - loaded_time, os.clock() - loaded_clock))
    end)
end

return Startup
