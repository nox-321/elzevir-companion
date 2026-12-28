--[[
Préréglages des barres de lecture : « Minimal », « Complet » et « Mes réglages ».

  · Un préréglage remplace ce que les barres affichent : éléments, trait, ligne de progression, et lesquelles sont
    affichées. Marges, taille du texte et gestes ne changent pas.
  · Celui en cours n'est pas noté : il se reconnaît à ce que les barres affichent. Un élément déplacé, et ce sont « Mes
    réglages ».
  · « Mes réglages » sont mis de côté (`bars_mine` dans `settings/elzevir.lua`) quand un préréglage les remplace.
]]

local Bars = require("elzevirbars")
local Items = require("elzevirbaritems")

local KEY = "bars_mine"

local PRESETS = {
    minimal = {
        top = { enabled = false },
        bottom = { enabled = true, separator = false, progress = false, items = { page = "left", percent = "right" } },
    },
    full = {
        top = { enabled = true, separator = true, items = { chapter = "left", title = "center", clock = "right", wifi = "right",
            battery = "right" } },
        bottom = { enabled = true, separator = false, progress = true, items = { page = "left", chapter_pages = "center",
            time_left = "right", percent = "right" } },
    },
}

local Presets = { MINE = "mine", ORDER = { "minimal", "full" } }

-- Ce qu'une barre affiche ; rien de plus si elle est désactivée.
local function matches(state, side, look)
    if Bars.isEnabled(state, side) ~= look.enabled then return false end
    if not look.enabled then return true end
    local options = Bars.options(state, side)
    if options.separator ~= look.separator or side == "bottom" and options.progress ~= look.progress then return false end
    for _i, id in ipairs(Items.ORDER) do
        if options.items[id] ~= (look.items[id] or false) then return false end
    end
    return true
end

--- Préréglage affiché en ce moment, ou `Presets.MINE`.
function Presets.current(state)
    for _i, id in ipairs(Presets.ORDER) do
        if matches(state, "top", PRESETS[id].top) and matches(state, "bottom", PRESETS[id].bottom) then return id end
    end
    return Presets.MINE
end

-- Ce que les barres affichent, à garder.
local function snapshot(state)
    local looks = {}
    for _i, side in ipairs(Bars.SIDES) do
        local options = Bars.options(state, side)
        looks[side] = { enabled = Bars.isEnabled(state, side), separator = options.separator, items = options.items,
            progress = side == "bottom" and options.progress or nil }
    end
    return looks
end

-- Les réglages mis de côté peuvent venir d'une sauvegarde : `Bars.options` vérifie leurs valeurs à la lecture.
local function mine(state)
    local saved = state:readSetting(KEY)
    if type(saved) ~= "table" then return end
    local looks = {}
    for _i, side in ipairs(Bars.SIDES) do
        local look = saved[side]
        if type(look) ~= "table" or type(look.items) ~= "table" then return end
        looks[side] = { enabled = look.enabled == true, separator = look.separator == true, items = look.items,
            progress = side == "bottom" and look.progress == true or nil }
    end
    return looks
end

--- « Mes réglages » existent-ils, affichés ou mis de côté ?
function Presets.hasMine(state)
    return Presets.current(state) == Presets.MINE or mine(state) ~= nil
end

local function looksOf(state, id)
    if id ~= Presets.MINE then return PRESETS[id] end
    return Presets.current(state) ~= id and mine(state) or snapshot(state)
end

--- Barres telles que ce préréglage les montrerait, pour l'aperçu : { top, bottom }, voir `elzevirpreview.lua`.
function Presets.look(state, id)
    local looks, bars = looksOf(state, id), {}
    for _i, side in ipairs(Bars.SIDES) do
        bars[side] = Bars.options(state, side)
        for name, value in pairs(looks[side]) do bars[side][name] = value end
    end
    return bars
end

--- Barres telles qu'elles sont.
function Presets.now(state)
    local bars = {}
    for _i, side in ipairs(Bars.SIDES) do
        bars[side] = Bars.options(state, side)
        bars[side].enabled = Bars.isEnabled(state, side)
    end
    return bars
end

--- Applique un préréglage, d'un coup. `bars` : celles du livre ouvert, ou nil.
function Presets.apply(state, bars, id)
    local current = Presets.current(state)
    if current == id then return end
    local looks = looksOf(state, id)
    if current == Presets.MINE then state:saveSetting(KEY, snapshot(state)) end
    Bars.apply(state, bars, looks)
end

return Presets
