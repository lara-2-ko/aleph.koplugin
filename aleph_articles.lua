-- Aleph modification, 2026-12-07 (1.4.19): series sorted without their
-- article (a reader on Reddit). On its own, so the library code can use it
-- without loading the lists' code.
local Articles = {}


-- 1.4.19: a series' name without the article it starts with, for sorting
-- (a reader on Reddit): "The Expanse" under E, "La Passe-miroir" under P,
-- "L'Assassin royal" under A. English, French, Spanish, Italian and
-- Portuguese articles, but not the one-letter words that are also ordinary
-- words ("I", "O", "E"). A name that is only an article stays as it is.
-- An elided article (l', un') goes with either apostrophe (' or ’).
local ARTICLES = {
    ["the"] = true, ["a"] = true, ["an"] = true,
    ["le"] = true, ["la"] = true, ["les"] = true, ["un"] = true, ["une"] = true, ["des"] = true,
    ["el"] = true, ["los"] = true, ["las"] = true, ["una"] = true, ["unos"] = true, ["unas"] = true,
    ["il"] = true, ["lo"] = true, ["gli"] = true, ["uno"] = true,
    ["os"] = true, ["um"] = true, ["uma"] = true,
}
local ELIDED = { ["l"] = true, ["un"] = true }
function Articles.withoutArticle(str)
    str = tostring(str or "")
    local s = str:gsub("^%s+", "")
    -- l'Assassin, L’Assassin, un'altra
    for _i, apostrophe in ipairs({ "'", "\226\128\153" }) do
        local word, rest = s:match("^(%a+)" .. apostrophe .. "(.+)$")
        if word and ELIDED[word:lower()] and not rest:match("^%s") then return rest end
    end
    local word, rest = s:match("^(%a+)%s+(.+)$")
    if word and ARTICLES[word:lower()] then return rest end
    return str
end

-- The key a series sorts by: lower case, without its article.
function Articles.sortName(str)
    return Articles.withoutArticle(str):lower()
end


return Articles
