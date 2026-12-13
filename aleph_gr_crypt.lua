-- Aleph modification, 2026-12-07 (1.4.10): the Goodreads cookie, encrypted
-- on its way from the browser extension (security review of 1.4.8).
--[[--
Until 1.4.9 the "Aleph Goodreads cookie" extension sent the cookie and a
four-digit code over the local network as plain text. From 1.4.10 (with the
extension 1.1.0) the e-reader shows a 12-character code, the extension seals
the cookie with it, and the code itself never crosses the network:

  k     = HMAC-SHA256(key = the code, "aleph-goodreads-cookie v2")
  k_enc = HMAC-SHA256(k, "enc"),  k_mac = HMAC-SHA256(k, "mac")
  keystream block i = HMAC-SHA256(k_enc, nonce .. uint32be(i))
  ct    = plaintext XOR keystream
  tag   = HMAC-SHA256(k_mac, "v2" .. nonce .. ct)

sent as JSON { v = 2, nonce, ct, tag } (base64). The e-reader checks the tag
(a wrong code or a changed message fails it, and counts as a wrong try),
then decrypts. Someone on the network sees neither the code nor the cookie,
and guessing a 12-character code (about 59 bits) is out of reach. Only SHA-256
is needed: KOReader's ffi/sha2 here, WebCrypto's HMAC in the extension.

  Crypt.newCode()           12 characters from /dev/urandom, or nil
  Crypt.format(code)        "ABCD-EFGH-JKMN"
  Crypt.normalize(text)     what was typed, as the code
  Crypt.open(req, code)     the plaintext, or nil and "tag" / "bad"
  Crypt.seal(plain, code, nonce)   the same as the extension (tests)
]]

local Crypt = {}

-- Letters and digits that are hard to mix up (no 0 O 1 I L).
Crypt.ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
Crypt.LENGTH = 12
Crypt.RANDOM = "/dev/urandom"
Crypt.INFO = "aleph-goodreads-cookie v2"

local function bxor(a, b)
    local ok, bit = pcall(require, "bit")
    if ok and bit and bit.bxor then return bit.bxor(a, b) end
    -- Without the bit library (tests on Lua 5.3+).
    local r, p = 0, 1
    for _i = 1, 8 do
        local x, y = a % 2, b % 2
        if x ~= y then r = r + p end
        a, b, p = (a - x) / 2, (b - y) / 2, p * 2
    end
    return r
end

local function xorBytes(a, b)
    local out = {}
    for i = 1, #a do out[i] = string.char(bxor(a:byte(i), b:byte(i))) end
    return table.concat(out)
end

local function hexToBin(hex)
    return (hex:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end))
end

-- SHA-256 as hex (KOReader's ffi/sha2); replaceable (tests).
function Crypt.sha256hex(s)
    return require("ffi/sha2").sha256(s)
end

local function sha256(s) return hexToBin(Crypt.sha256hex(s)) end

function Crypt.hmac(key, msg)
    if #key > 64 then key = sha256(key) end
    key = key .. string.rep("\0", 64 - #key)
    local ipad = xorBytes(key, string.rep("\54", 64))
    local opad = xorBytes(key, string.rep("\92", 64))
    return sha256(opad .. sha256(ipad .. msg))
end

local function keys(code)
    local k = Crypt.hmac(code, Crypt.INFO)
    return Crypt.hmac(k, "enc"), Crypt.hmac(k, "mac")
end

local function u32(i)
    return string.char(math.floor(i / 16777216) % 256, math.floor(i / 65536) % 256, math.floor(i / 256) % 256, i % 256)
end

local function keystream(k_enc, nonce, n)
    local out, i = {}, 0
    local have = 0
    while have < n do
        local block = Crypt.hmac(k_enc, nonce .. u32(i))
        out[#out + 1] = block
        have = have + #block
        i = i + 1
    end
    return table.concat(out):sub(1, n)
end

-- Equal strings, compared in a time that does not depend on where they differ.
local function same(a, b)
    if #a ~= #b then return false end
    local diff = 0
    for i = 1, #a do
        if a:byte(i) ~= b:byte(i) then diff = diff + 1 end
    end
    return diff == 0
end

function Crypt.newCode()
    local f = io.open(Crypt.RANDOM, "rb")
    if not f then return nil end
    local out = {}
    local n = #Crypt.ALPHABET
    local limit = 256 - (256 % n) -- no bias: bytes past the last whole round are skipped
    local tries = 0
    while #out < Crypt.LENGTH and tries < 8 do
        tries = tries + 1
        local s = f:read(32)
        if not s or #s ~= 32 then break end
        for i = 1, #s do
            local b = s:byte(i)
            if b < limit and #out < Crypt.LENGTH then
                local k = b % n + 1
                out[#out + 1] = Crypt.ALPHABET:sub(k, k)
            end
        end
    end
    f:close()
    if #out ~= Crypt.LENGTH then return nil end
    return table.concat(out)
end

function Crypt.format(code)
    return tostring(code):gsub("(....)(....)(....)", "%1-%2-%3")
end

function Crypt.normalize(text)
    return (tostring(text or ""):upper():gsub("[^A-Z0-9]", ""))
end

local function unb64(s)
    if type(s) ~= "string" or s == "" or s:find("[^%w%+/=]") then return nil end
    local ok, v = pcall(function() return require("mime").unb64(s) end)
    return ok and v or nil
end

function Crypt.open(req, code)
    if type(req) ~= "table" or tonumber(req.v) ~= 2 then return nil, "bad" end
    local nonce, ct, tag = unb64(req.nonce), unb64(req.ct), unb64(req.tag)
    if not (nonce and ct and tag) or #nonce < 12 or #tag ~= 32 then return nil, "bad" end
    local k_enc, k_mac = keys(Crypt.normalize(code))
    if not same(Crypt.hmac(k_mac, "v2" .. nonce .. ct), tag) then return nil, "tag" end
    return xorBytes(ct, keystream(k_enc, nonce, #ct))
end

function Crypt.seal(plain, code, nonce)
    local k_enc, k_mac = keys(Crypt.normalize(code))
    local ct = xorBytes(plain, keystream(k_enc, nonce, #plain))
    local mime = require("mime")
    return { v = 2, nonce = (mime.b64(nonce)), ct = (mime.b64(ct)), tag = (mime.b64(Crypt.hmac(k_mac, "v2" .. nonce .. ct))) }
end

return Crypt
