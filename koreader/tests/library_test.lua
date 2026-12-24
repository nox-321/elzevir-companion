-- Tests du rafraîchissement de la bibliothèque : accroches, fork, versions incompatibles.
-- Depuis koreader : luajit tests/library_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local failures = 0
local function check(label, condition)
    if not condition then
        failures = failures + 1
        print("ÉCHEC : " .. label)
    end
end

local calls, actions, warnings, ticks
local replaced = {} -- livres remplacés, à annoncer
local work, results -- fiches : travail en cours, puis ce qu'il renvoie
local function count(name) return function() calls[name] = (calls[name] or 0) + 1 end end
local function tick()
    local due = ticks
    ticks = {}
    for _, func in ipairs(due) do func() end
end

-- Installe le module dans un KOReader factice ; renvoie le navigateur OPDS et le module.
local function setup(simpleui, engine)
    calls, actions, warnings, ticks, work, results = {}, {}, 0, {}, nil, {}
    local browser = {
        downloadFile = function(_self, path, _url, _user, _password, callback)
            if callback then callback(path) end
            return true
        end,
        downloadPendingSyncs = function() return "doublons" end,
        downloadDownloadList = function() end,
    }
    package.loaded["elzevirlibrary"] = nil
    package.loaded["elzevircards"] = { hasRun = function() return true end, update = function(dir)
        assert(dir == "/livres")
        return results
    end }
    package.loaded["elzevirplace"] = { takeReplaced = function()
        local paths = replaced
        replaced = {}
        return paths
    end }
    package.loaded["elzevirtask"] = { run = function(func, callback)
        assert(not work, "un seul remplissage à la fois")
        work = function()
            work = nil
            callback(func())
        end
    end }
    package.loaded["ui/event"] = { new = function(_self, name) return name end }
    package.loaded["elzevirlang"] = { t = function(key) return key end }
    package.loaded["logger"] = { warn = function() warnings = warnings + 1 end }
    package.loaded["pluginloader"] = { enabled_plugins = { simpleui } }
    package.loaded["dispatcher"] = { registerAction = function(_self, id) actions[id] = true end }
    package.loaded["opdsbrowser"] = browser
    package.loaded["ui/uimanager"] = {
        nextTick = function(_self, func) table.insert(ticks, func) end,
        scheduleIn = function(_self, _delay, func) table.insert(ticks, func) end,
        broadcastEvent = function(_self, name) count(name)() end,
        unschedule = function(_self, func)
            for i = #ticks, 1, -1 do if ticks[i] == func then table.remove(ticks, i) end end
        end,
    }
    package.loaded["apps/filemanager/filemanager"] = {
        instance = { onRefresh = count("list"), simpleui = simpleui },
    }
    package.loaded["engines/sui_library_scan"] = { invalidate = count("scan"), invalidateTextMeta = count("meta") }
    package.loaded["engines/sui_screen_engine"] = engine
    local Library = require("elzevirlibrary")
    Library.install()
    Library.install() -- la bibliothèque, puis le lecteur
    return browser, Library
end

local engine = {
    knownScreenIds = function() return { "hs", "perso" } end,
    refreshScreen = function(_id, keep_cache) assert(keep_cache == false) count("screen")() end,
}

--- SimpleUI officiel

local browser, Library = setup({ name = "simpleui" }, engine)
check("geste proposé", actions["simpleui_library_refresh"])
local received
browser:downloadFile("/livre.epub", "url", "u", "p", function(path) received = path end)
check("rien avant le tour suivant", not calls.list)
tick()
check("à l'unité : rafraîchi une fois", calls.list == 1 and calls.scan == 1 and calls.meta == 1)
check("à l'unité : tous les écrans d'accueil", calls.screen == 2)
check("à l'unité : suite d'origine conservée", received == "/livre.epub")
check("dans un sous-processus : rien", browser:downloadFile("/livre.epub") == true and #ticks == 0)
check("synchronisation : retour conservé", browser:downloadPendingSyncs() == "doublons")
Library.refresh()
tick()
check("synchronisation : une seule fois", calls.list == 2)
browser:downloadDownloadList()
tick()
check("liste de téléchargements", calls.list == 3)

--- Fiches des bandes dessinées

browser, Library = setup({ name = "simpleui" }, engine)
engine.markAllStale = count("stale")
local rows = {}
package.loaded["bookinfomanager"] = { setBookInfoProperties = function(_self, path, card) rows[path] = card end }
Library.install(function() return "/livres" end)
Library.updateCards()
tick()
work()
check("aucune fiche changée : écran laissé tel quel", not next(calls))
Library.refresh()
tick()
check("les fiches d'abord", work and not next(calls))
results = { ["/livres/a.cbz"] = { title = "A", series = false } }
Library.updateCards() -- pendant le remplissage
tick()
work()
check("fiche changée : annoncée", calls.BookMetadataChanged == 1 and rows["/livres/a.cbz"].has_meta == "Y")
check("fiche changée : l'explorateur suit l'annonce", not calls.list)
check("fiche changée : accueils ouverts relus", calls.stale == 1 and calls.screen == 2)
results = {}
check("demande arrivée entre-temps : reprise", work ~= nil)
work()
check("rien de plus", calls.BookMetadataChanged == 1 and calls.screen == 2 and not work)
Library.updateCards()
results = nil
tick()
work()
check("remplissage en échec : rien ne casse", warnings == 0 and calls.screen == 2)

--- Livres remplacés sous le même nom

local deleted = {}
package.loaded["bookinfomanager"].deleteBookInfo = function(_self, path) table.insert(deleted, path) end
calls, results, replaced = {}, {}, { "/livres/a.epub", "/livres/b.cbz" }
Library.refresh()
tick()
work()
check("EPUB remplacé : son ancienne ligne est effacée, pas celle du CBZ", #deleted == 1 and deleted[1] == "/livres/a.epub")
check("livre remplacé : annoncé une fois, accueils relus", calls.BookMetadataChanged == 1 and calls.stale == 1 and not calls.list)
Library.refresh()
tick()
work()
check("puis rafraîchissement ordinaire", #deleted == 1 and calls.BookMetadataChanged == 1 and calls.list == 1)
engine.markAllStale, package.loaded["bookinfomanager"] = nil, nil

--- Fork encore installé

local fork = { name = "simpleui", refreshLibrary = count("fork") }
browser, Library = setup(fork, engine)
check("fork : ni accroche ni geste", not browser._elzevir_refresh and not next(actions))
browser:downloadPendingSyncs()
check("fork : rien de plus à la synchronisation native", #ticks == 0)
Library.refresh()
tick()
check("fork : son rafraîchissement, seul", calls.fork == 1 and not calls.list and not calls.screen)

--- Sans SimpleUI, ou version incompatible

browser = setup(nil, nil)
check("sans SimpleUI : rien", not browser._elzevir_refresh and not next(actions))

browser, Library = setup({ name = "simpleui" }, { knownScreenIds = function() error("changé") end })
Library.refresh()
tick()
check("version incompatible : la liste est rafraîchie, une ligne de journal", calls.list == 1 and warnings == 1)
setup({ name = "simpleui" }, nil)
package.loaded["engines/sui_library_scan"] = nil
package.loaded["apps/filemanager/filemanager"] = nil
Library.refresh()
tick()
check("en lecture, modules absents : rien ne casse", not calls.list and warnings == 0)

print(failures == 0 and "bibliothèque : OK" or (failures .. " échec(s)"))
os.exit(failures == 0 and 0 or 1)
