--[[
Rafraîchissement de la bibliothèque de SimpleUI : elle ne relit pas le disque d'elle-même quand des
livres arrivent. Les fiches des bandes dessinées sont remplies juste avant (`elzevircards.lua`).

COMMENT ÇA MARCHE
  · Après un téléchargement du plugin OPDS : à l'unité, par la synchronisation (native ou
    « Synchroniser ») ou par la liste de téléchargements ; et à la demande, par un geste.
  · La synchronisation et la liste téléchargent dans un sous-processus, d'où rien ne peut changer
    l'écran : on attend, dans le processus principal, la fin de la fonction qui l'a lancé.
  · Une fiche remplie doit aussi remplacer celle que KOReader et SimpleUI gardent : la ligne de « Explorateur avec
    couvertures » est corrigée sur place, puis `BookMetadataChanged` est annoncé. L'effacer (`InvalidateMetadataCache`)
    ferait disparaître série et résumé d'un accueil ouvert.
  · Un livre remplacé (`elzevirplace.lua`) garde son chemin : KOReader le croit inchangé. Son ancienne ligne est donc
    effacée ; elle est refaite comme pour un nouveau livre. Un CBZ garde la sienne, corrigée d'après sa fiche.
  · Un accueil de SimpleUI déjà ouvert ne remet à jour que la progression : `markAllStale` l'oblige à relire les titres.
  · L'ancien fork de SimpleUI savait déjà le faire (`refreshLibrary`). S'il est encore installé,
    rien n'est accroché ici : on se contente de l'appeler après « Synchroniser ».

LIMITES CONNUES
  · Rien après « Écraser » ou « Télécharger des copies » (fichiers en double de la synchro native).
  · Dépend d'API internes de SimpleUI et du plugin OPDS ; s'il en manque une, cette étape est sautée.
]]

local Event = require("ui/event")
local PluginLoader = require("pluginloader")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local Cards = require("elzevircards")
local Formats = require("elzevirformats")
local Place = require("elzevirplace")
local Task = require("elzevirtask")
local t = require("elzevirlang").t

local ACTION_ID = "simpleui_library_refresh" -- identifiant du fork : les gestes déjà réglés restent valables
local FIRST_RUN_DELAY_S = 5 -- laisser s'ouvrir l'accueil

local Library = {}

local getFolder        -- dossier de synchronisation
local wanted = false   -- écran à rafraîchir, même sans fiche changée
local updating = false -- fiches en cours de remplissage
local again = false    -- nouvelle demande entre-temps
local first_run = false

local function call(func, ...)
    if type(func) ~= "function" then return end
    local ok, result = pcall(func, ...)
    if ok then return result end
    logger.warn("elzevir: rafraîchissement de la bibliothèque incomplet", result)
end

-- Module de SimpleUI, s'il a déjà servi : sinon, il n'a rien en mémoire à rafraîchir.
local function loaded(name)
    local module = package.loaded[name]
    return type(module) == "table" and module or {}
end

-- Fiches changées : `cards`, chemin → champs affichés, `false` pour un champ vide ; `replaced`, livres remplacés.
local function announce(cards, replaced)
    local covers = loaded("bookinfomanager")
    for _i, path in ipairs(replaced) do
        if (Formats.of(path) or {}).id ~= "cbz" then call(covers.deleteBookInfo, covers, path) end
    end
    for path, card in pairs(cards) do
        card.has_meta = "Y"
        call(covers.setBookInfoProperties, covers, path, card)
    end
    UIManager:broadcastEvent(Event:new("BookMetadataChanged")) -- rafraîchit aussi l'explorateur
end

local function refreshNow(cards)
    cards = cards or {}
    local replaced = call(Place.takeReplaced) or {}
    local changed = next(cards) ~= nil or #replaced > 0
    if changed then announce(cards, replaced) end
    local fm = loaded("apps/filemanager/filemanager").instance
    if fm and fm.simpleui and fm.simpleui.refreshLibrary then
        call(fm.simpleui.refreshLibrary, fm.simpleui)
        return
    end
    local scan = loaded("engines/sui_library_scan")
    call(scan.invalidate)
    call(scan.invalidateTextMeta)
    if fm and not changed then call(fm.onRefresh, fm) end
    -- Les écrans d'accueil gardent leur propre liste ; un écran fermé est laissé tel quel.
    local engine = loaded("engines/sui_screen_engine")
    if changed then call(engine.markAllStale) end
    for _i, id in ipairs(call(engine.knownScreenIds) or {}) do
        call(engine.refreshScreen, id, false)
    end
end

-- Remplit les fiches, puis rafraîchit l'écran. Un remplissage n'est jamais interrompu : il écrit des fiches.
local function update()
    if updating then
        again = true
        return
    end
    local dir = getFolder and call(getFolder)
    local function finish(cards)
        updating = false
        if wanted or cards and next(cards) then
            wanted = false
            refreshNow(cards)
        end
        if again then
            again = false
            update()
        end
    end
    if not dir then return finish() end
    updating = true
    Task.run(function() return Cards.update(dir) end, finish)
end

--- Remplit les fiches des bandes dessinées ; l'écran n'est rafraîchi que si l'une d'elles a changé. Au prochain tour de
--- boucle : plusieurs demandes à la suite n'en font qu'une.
function Library.updateCards()
    UIManager:unschedule(update)
    UIManager:nextTick(update)
end

--- Des livres sont arrivés : remplit leurs fiches, puis rafraîchit l'écran.
function Library.refresh()
    wanted = true
    Library.updateCards()
end

local function hookDownloads()
    local ok, OPDSBrowser = pcall(require, "opdsbrowser")
    -- La classe est commune à la bibliothèque et au lecteur, qui créent chacun ce plugin.
    if not ok or type(OPDSBrowser) ~= "table" or OPDSBrowser._elzevir_refresh then return end
    OPDSBrowser._elzevir_refresh = true

    -- À l'unité : seul cas où un `caller_callback` est donné.
    local downloadFile = OPDSBrowser.downloadFile
    if type(downloadFile) == "function" then
        OPDSBrowser.downloadFile = function(browser, path, url, username, password, caller_callback)
            return downloadFile(browser, path, url, username, password, caller_callback and function(...)
                Library.refresh()
                return caller_callback(...)
            end)
        end
    end
    for _i, name in ipairs({ "downloadPendingSyncs", "downloadDownloadList" }) do
        local original = OPDSBrowser[name]
        if type(original) == "function" then
            OPDSBrowser[name] = function(...)
                local result = original(...)
                Library.refresh()
                return result
            end
        end
    end
end

--- À appeler une fois les plugins chargés. `folder` : fonction qui renvoie le dossier de synchronisation. Sans SimpleUI, ou
--- avec le fork, seules les fiches sont prises en charge.
function Library.install(folder)
    getFolder = folder
    if not first_run then
        first_run = true
        -- Une fois, pour les livres déjà là ; ensuite, à chaque synchronisation.
        if not Cards.hasRun() then UIManager:scheduleIn(FIRST_RUN_DELAY_S, Library.updateCards) end
    end
    local simpleui
    for _i, plugin in ipairs(PluginLoader.enabled_plugins or {}) do
        if plugin.name == "simpleui" then simpleui = plugin end
    end
    if not simpleui or simpleui.refreshLibrary then return end
    hookDownloads()
    require("dispatcher"):registerAction(ACTION_ID, {
        category = "none",
        event = "ElzevirRefreshLibrary",
        title = t("library.refresh"),
        filemanager = true,
    })
end

return Library
