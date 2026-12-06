-- Aleph modification, 2026-11-20: the Games widget's list of games.
--[[--
The games are installed KOReader plugins: those whose name or description
says they are a game (Sudoku, Minesweeper, Murdoku, Chess, Solitaire, 2048,
Wordle…), plus any other plugin the reader adds in Settings > Home > Games.
A game opens as its own menu entry does: the entry the top menu's Apps tab
found for it, or else the one the plugin adds to KOReader's menu.

Saved in Aleph's settings:
  games_shown  { [plugin name] = true | false }: shown on the widget or not,
               when not what was guessed
  games_icons  { [plugin name] = Aleph icon name }: the icon chosen
]]

local Prefs = require("aleph_prefs")
local _ = require("aleph_gettext")

local Games = {}

-- Words in a plugin's name, title or description that make it a game.
local WORDS = {
    "game", "sudoku", "murdoku", "minesweeper", "mine sweeper", "chess", "solitaire", "klondike", "2048",
    "wordle", "crossword", "tetris", "snake", "puzzle", "nonogram", "picross", "kakuro", "hangman",
    "mahjong", "checkers", "draughts", "reversi", "othello", "backgammon", "tic tac toe", "tictactoe",
    "sokoban", "minefield", "spelling bee", "word search", "wordsearch", "boggle", "trivia", "quiz",
    "jigsaw", "lights out", "flood it", "kenken", "battleship", "connect four", "go game", "dominoes",
    "freecell", "spider", "pairs", "memory game",
}

-- The icon a known game gets, by a word in its name.
local ICONS = {
    { "murdoku", "search" }, { "sudoku", "grid-3x3" }, { "kakuro", "grid-3x3" }, { "kenken", "grid-3x3" },
    { "mine", "bomb" }, { "chess", "chess-knight" }, { "checkers", "chess-rook" }, { "draughts", "chess-rook" },
    { "solitaire", "playing-cards" }, { "klondike", "playing-cards" }, { "freecell", "playing-cards" },
    { "spider", "playing-cards" }, { "card", "playing-cards" }, { "2048", "hash" }, { "tetris", "blocks" },
    { "sokoban", "blocks" }, { "wordle", "spell-check" }, { "crossword", "spell-check" }, { "word", "spell-check" },
    { "boggle", "spell-check" }, { "hangman", "spell-check" }, { "nonogram", "grid-2x2" }, { "picross", "grid-2x2" },
    { "puzzle", "puzzle" }, { "jigsaw", "puzzle" }, { "trivia", "brain" }, { "quiz", "brain" }, { "memory", "brain" },
    { "dice", "dices" }, { "backgammon", "dices" }, { "mahjong", "shapes" }, { "domino", "shapes" },
    { "snake", "joystick" }, { "battleship", "target" },
}
Games.DEFAULT_ICON = "gamepad-2"

local function lower(s) return tostring(s or ""):lower() end

local function looksLikeGame(plugin)
    local hay = lower(plugin.name) .. " " .. lower(plugin.fullname) .. " " .. lower(plugin.description)
    for _i, word in ipairs(WORDS) do
        if hay:find(word, 1, true) then return true end
    end
    return false
end
Games.looksLikeGame = looksLikeGame

local function prefs(key)
    local t = Prefs.get()[key]
    return type(t) == "table" and t or {}
end

local function savePref(key, name, value)
    local t = {}
    for k, v in pairs(prefs(key)) do t[k] = v end
    t[name] = value
    Prefs.set(key, next(t) and t or nil)
    Games.forget()
end

-- The icon a plugin gets unless one was chosen.
function Games.defaultIcon(plugin)
    local hay = lower(plugin.name) .. " " .. lower(plugin.fullname)
    for _i, pair in ipairs(ICONS) do
        if hay:find(pair[1], 1, true) then return pair[2] end
    end
    return Games.DEFAULT_ICON
end

function Games.icon(plugin)
    local chosen = prefs("games_icons")[plugin.name]
    if type(chosen) == "string" and chosen ~= "" then return chosen end
    return Games.defaultIcon(plugin)
end

-- The chosen icon; the plugin's own icon (nil) when it is the default.
function Games.setIcon(plugin, name)
    if name == Games.defaultIcon(plugin) then name = nil end
    savePref("games_icons", plugin.name, name)
end

function Games.isShown(plugin)
    local v = prefs("games_shown")[plugin.name]
    if v == nil then return plugin.guessed == true end
    return v == true
end

function Games.setShown(plugin, on)
    local value = on and true or false
    if value == (plugin.guessed == true) then value = nil end
    savePref("games_shown", plugin.name, value)
end

-- The reader's user interface: the file manager, or the book that is open.
function Games.ui()
    local ok, ui = pcall(function()
        local FM = package.loaded["apps/filemanager/filemanager"]
        if FM and FM.instance then return FM.instance end
        local RUI = package.loaded["apps/reader/readerui"]
        return RUI and RUI.instance
    end)
    return ok and ui or nil
end

-- Every enabled plugin but Aleph's own, games first, then by name. Each:
-- { name, fullname, description, label, guessed }.
local cache
function Games.forget() cache = nil end

function Games.plugins()
    if cache then return cache end
    local list = {}
    local ok, enabled = pcall(function() return require("pluginloader"):loadPlugins() end)
    for _i, p in ipairs(ok and enabled or {}) do
        local name = p.name
        if type(name) == "string" and not name:match("^aleph") then
            local entry = { name = name, fullname = p.fullname, description = p.description, path = p.path }
            entry.label = (type(p.fullname) == "string" and p.fullname ~= "") and p.fullname or name
            entry.guessed = looksLikeGame(entry)
            list[#list + 1] = entry
        end
    end
    table.sort(list, function(a, b)
        if a.guessed ~= b.guessed then return a.guessed end
        return lower(a.label) < lower(b.label)
    end)
    cache = list
    return list
end

-- The games on the widget, in that order.
function Games.shown()
    local out = {}
    for _i, p in ipairs(Games.plugins()) do
        if Games.isShown(p) then out[#out + 1] = p end
    end
    return out
end

function Games.find(name)
    for _i, p in ipairs(Games.plugins()) do
        if p.name == name then return p end
    end
end

-- ------------------------------------------------------------ opening one
local function hasAction(item)
    return type(item) == "table" and (item.callback or item.sub_item_table or item.sub_item_table_func)
end

-- The first entry that does something: the item itself, or the first of
-- its submenu (a game with several entries opens its first, usually Play).
local function firstAction(item)
    if type(item) ~= "table" then return nil end
    if item.callback then return item end
    local subs = item.sub_item_table
    if not subs and item.sub_item_table_func then
        local ok, t = pcall(item.sub_item_table_func)
        subs = ok and t or nil
    end
    for _i, sub in ipairs(type(subs) == "table" and subs or {}) do
        if type(sub) == "table" and sub.callback then return sub end
    end
end

-- The plugin's menu entries: from the Apps tab when the top menu has it,
-- else as the plugin adds them to KOReader's menu.
local function entryFor(ui, plugin)
    local ok, tab = pcall(function() return require("aleph_topmenu_page").apps(ui) end)
    if ok and type(tab) == "table" then
        for _i, item in ipairs(tab) do
            if item.icon_key == "app_" .. plugin.name and not item.unavailable then return item end
        end
    end
    local instance = ui and ui[plugin.name]
    if type(instance) ~= "table" or type(instance.addToMainMenu) ~= "function" then return nil end
    local items = {}
    local added = pcall(instance.addToMainMenu, instance, items)
    if not added then return nil end
    local keys = {}
    for key, value in pairs(items) do if hasAction(value) then keys[#keys + 1] = key end end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    return keys[1] and items[keys[1]] or nil
end

-- Opens a game. False (and a message) when it cannot be opened.
function Games.launch(name)
    local plugin = Games.find(name)
    local ui = Games.ui()
    local item = plugin and ui and entryFor(ui, plugin)
    local act = firstAction(item)
    if act then
        local ok, err = pcall(act.callback)
        if ok then return true end
        require("logger").warn("Aleph: game", name, "failed to open:", err)
    end
    pcall(function()
        require("aleph_toast").show(_("This game cannot be opened from here. Try it from KOReader's menu."), { icon = "gamepad-2", timeout = 3 })
    end)
    return false
end

return Games
