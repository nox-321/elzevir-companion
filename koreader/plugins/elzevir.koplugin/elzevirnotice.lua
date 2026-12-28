--[[
Nouvelle version signalée hors de la fenêtre des réglages : première ligne du menu Elzevir, icône de son onglet (mode simple)
et du bouton de SimpleUI.

  · Rien n'est enregistré ici ni dans SimpleUI : la version est redemandée à `source` (`main.lua`) à chaque affichage. Une
    pastille ne survit donc ni à la mise à jour, ni à une restauration, ni à l'option désactivée.
  · KOReader garde ses menus une fois construits, et ne sait pas les refaire. Les listes du module y sont donc corrigées sur
    place (`Notice.menu`), et elles seules.
  · Une ligne de menu n'accepte pas d'image : sa pastille est un caractère de la police de symboles de KOReader.
]]

local Font = require("ui/font")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local t = require("elzevirlang").t

local ENTRY_ID = "elzevir_update"
local BADGE = "\u{F06A}" -- rond noir, « ! » en blanc
local ICON, BADGED_ICON = "elzevir", "elzevir-maj"

local Notice = {}

local source = function() end
local shown -- dernière version affichée
local menus = setmetatable({}, { __mode = "k" }) -- voir `Notice.menu` ; un écran fermé n'est pas retenu

--- `func` renvoie la version à signaler, ou nil.
function Notice.setSource(func)
    source = func
    shown = func()
end

--- Version à signaler ; nil s'il n'y a rien à dire.
function Notice.version()
    return source()
end

function Notice.label(version)
    return t("update.to", { version = version })
end

--- Nom de l'icône d'Elzevir (dossier `icons`), avec sa pastille s'il le faut.
function Notice.icon()
    return source() and BADGED_ICON or ICON
end

--- Suivi d'un menu, à garder aussi longtemps que lui : { entry = ligne à y mettre s'il y a une version à signaler, list = la
--- liste à tenir à jour, set_icon = pour un onglet, fonction qui choisit son icône }. L'appelant remplit les deux dernières.
--- `open` mène à la page « Mise à jour ».
function Notice.menu(open)
    local version
    local menu = {}
    menu.entry = {
        id = ENTRY_ID,
        text_func = function()
            version = source() or version -- menu resté ouvert pendant un changement
            return Notice.label(version or "") .. "  " .. BADGE
        end,
        font_func = function(size) return Font:getFace("tfont", size) end, -- en gras
        separator = true,
        callback = open,
    }
    menus[menu] = true
    return menu
end

local function correct(menu)
    local list, place = menu.list, nil
    if not list then return end
    for i, item in ipairs(list) do
        if item == menu.entry then place = i end
    end
    local wanted = source() ~= nil
    if wanted and not place then
        table.insert(list, 1, menu.entry)
    elseif place and not wanted then
        table.remove(list, place)
    end
    if menu.set_icon then menu.set_icon() end
end

-- Fonctions de SimpleUI faites pour ça : seules les actions dont l'icône a changé sont redessinées. Un écran caché le fait
-- de lui-même en revenant.
local function refreshSimpleUI()
    local bar, engine = package.loaded["screens/sui_bottombar"], package.loaded["engines/sui_screen_engine"]
    if type(bar) == "table" and bar.refreshActionStates then bar.refreshActionStates() end
    if type(engine) == "table" and engine.syncActionStates then engine.syncActionStates() end
end

local function redraw()
    local ok, problem = pcall(refreshSimpleUI)
    if not ok then logger.warn("elzevir: pastille de SimpleUI non mise à jour :", problem) end
end

--- À appeler quand la version à signaler a pu changer.
function Notice.refresh()
    local version = source()
    if version == shown then return end
    shown = version
    for menu in pairs(menus) do correct(menu) end
    UIManager:nextTick(redraw)
end

return Notice
