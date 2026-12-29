--[[
Synchronisation automatique : quand elle part, quand elle s'arrête. Le Wi-Fi est dans `elzevirwifi.lua`, le
travail dans `elzevirdownload.lua`. Rien n'est affiché : le résultat se lit dans les réglages du module (historique et
accueil).

COMMENT ÇA MARCHE
  · Réglages et résultat dans `settings/elzevir.lua` : `auto_sync` ({ start, stop, hours, since }), `auto_last`
    (dernière synchronisation automatique) et `auto_due` (à faire dès que possible).
  · L'heure de la liseuse fait foi, pas un minuteur : il s'arrête en veille. Tout est revu au réveil.
  · Sur PocketBook, « Suspend » veut dire veille, couvercle fermé ou autre application au premier plan, et le
    système peut figer KOReader aussitôt. À ce moment, le Wi-Fi n'est donc pas allumé et aucun livre n'est
    téléchargé. Seuls l'inventaire et les accusés de réception en attente partent, si le Wi-Fi est déjà connecté ; le
    reste est fait au réveil.
  · Identifiants refusés : un essai par jour au plus, jusqu'à la prochaine configuration ou synchronisation manuelle réussie
    (`auto_refused`). Des essais répétés feraient bloquer le réseau par le serveur.
  · Une action manuelle du module interrompt la synchronisation automatique et garde le Wi-Fi.
]]

local Device = require("device")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local Download = require("elzevirdownload")
local Fonts = require("elzevirfonts")
local History = require("elzevirhistory")
local Identity = require("elzevirdevice")
local Ignored = require("elzevirignored")
local Library = require("elzevirlibrary")
local News = require("elzevirnews")
local Settings = require("elzevirsettings")
local Site = require("elzevirsite")
local Task = require("elzevirtask")
local Wifi = require("elzevirwifi")
local Window = require("elzevirwindow")

local MIN_GAP_S = 10 * 60      -- entre deux synchronisations automatiques
local START_DELAY_S = 10       -- laisser s'ouvrir l'accueil ou le livre
local WAKE_DELAY_S = 5         -- kosync se connecte une seconde après le réveil : utiliser son Wi-Fi
local RETRY_S = 20             -- autre travail en cours
local LAST_BOOK_S = 15 * 60    -- au-delà, plus de nouveau livre ; celui en cours se termine
local MAX_DURATION_S = 60 * 60 -- 300 Mo à 0,7 Mbit/s, comme l'accepte le serveur pour un envoi
local REFUSED_S = 24 * 60 * 60 -- après des identifiants refusés
local SLEEP_DURATION_S = 4     -- mise en veille retardée d'autant au plus

local Auto = { HOURS = Settings.SYNC_HOURS }

local plugin         -- module de l'écran courant
local run            -- synchronisation en cours : { inventory_only, how, cancel, yielded, dir }
local suspended = false
local manual = 0     -- synchronisations manuelles en cours
local started = false

--- Module de l'écran courant : bibliothèque ou lecteur.
function Auto.app()
    return plugin
end

--- Réglages

function Auto.settings()
    return plugin.state:readSetting("auto_sync") or {}
end

local function isEnabled()
    local settings = Auto.settings()
    return settings.start or settings.stop or (settings.hours or 0) > 0
end

local function save(key, value)
    plugin.state:saveSetting(key, value)
    plugin.state:flush()
end

local function setDue(due)
    if plugin.state:isTrue("auto_due") ~= due then save("auto_due", due) end
end

--- Dernière synchronisation automatique : { time, result, ... } ; nil s'il n'y en a pas eu.
function Auto.last()
    return plugin.state:readSetting("auto_last")
end

-- Secondes depuis `time` ; infini si l'horloge a reculé, ou sans date.
local function since(time)
    local elapsed = time and os.time() - time or math.huge
    return elapsed >= 0 and elapsed or math.huge
end

local function isTooSoon()
    local last = Auto.last()
    return last ~= nil and since(last.time) < MIN_GAP_S
end

-- Identifiants refusés il y a peu : attendre.
local function untilRefusalEnds()
    return math.max(0, REFUSED_S - since(plugin.state:readSetting("auto_refused")))
end

--- Le compte vient de changer, ou d'être accepté : ne plus attendre.
function Auto.forgetRefusal()
    if plugin.state:hasNot("auto_refused") then return end
    plugin.state:delSetting("auto_refused")
    plugin.state:flush()
end

-- Secondes avant la prochaine échéance de l'intervalle (0 : dépassée) ; nil s'il n'y en a pas.
local function untilInterval()
    local settings, last = Auto.settings(), Auto.last()
    if (settings.hours or 0) == 0 then return end
    local elapsed = math.min(since(settings.since), since(last and last.time))
    return math.max(0, settings.hours * 3600 - elapsed)
end

--- Échéances

local check

-- Prochain passage. L'attente est découpée : le minuteur s'arrête quand la liseuse dort.
local function schedule(delay)
    UIManager:unschedule(check)
    if suspended or not isEnabled() then return end
    if not delay then
        delay = untilInterval()
        local last = Auto.last()
        if plugin.state:isTrue("auto_due") then
            delay = math.min(delay or math.huge, math.max(0, MIN_GAP_S - since(last and last.time)))
        end
    end
    if delay then delay = math.max(delay, untilRefusalEnds()) end
    if delay then UIManager:scheduleIn(math.max(1, math.min(delay, MIN_GAP_S)), check) end
end

--- Déroulement

-- Notre Wi-Fi est resté allumé malgré nous : le dire dans les réglages.
local function noteWifi(off)
    if off ~= false then return end
    History.noteWifi(plugin.state)
    local last = Auto.last() or {}
    last.wifi_on = true
    save("auto_last", last)
end

-- Garde le résultat de `finished`, une synchronisation automatique.
local function record(finished, result, details)
    local last = Auto.last() or {}
    last.result, last.books, last.left = result, details.books, details.left
    save("auto_last", last)
    History.add(plugin.state, { time = last.time, how = finished.how, hours = finished.how == "hours" and Auto.settings().hours or nil,
        result = result, books = details.books, left = details.left })
end

-- `result` : « done », ou la cause de l'échec (clé « auto.… »).
local function finish(result, details)
    if not run then return end
    local finished = run
    run = nil
    UIManager:unschedule(Auto.stop)
    details = details or {}
    -- Fin réussie : plus rien à rattraper, sauf des livres laissés pour le réveil.
    local complete = result == "done" and not (finished.inventory_only and (details.left or 0) > 0)
    logger.info("elzevir: synchronisation automatique :", result, details.books or 0, "livre(s)")
    record(finished, result, details)
    if result == "refused" then
        save("auto_refused", os.time())
    elseif result == "done" then
        Auto.forgetRefusal()
    end
    if details.inventory then History.setInventory(plugin.state, details.inventory, Ignored.count(plugin.state, details.unknown)) end
    News.store(plugin.state, details.news)
    if complete then setDue(false) elseif finished.inventory_only or suspended then setDue(true) end
    if details.fonts then Fonts.register(details.fonts.added) end
    local changed = details.site and Site.receive(plugin.state, finished.account, details.site, plugin.ui)
    if (details.books or 0) > 0 or changed then Library.refresh() elseif complete then Library.updateCards() end
    Wifi.release(noteWifi)
    schedule()
    Window.refresh()
end

--- Interrompt la synchronisation en cours.
function Auto.stop(result)
    if not run then return end
    if run.cancel then run.cancel() end
    Download.cleanUp(run.dir)
    finish(result or "timeout")
end

local function work(job)
    local current = run
    if run.inventory_only then
        UIManager:scheduleIn(SLEEP_DURATION_S, Auto.stop, "interrupted")
    else
        job.deadline = os.time() + LAST_BOOK_S
        job.news = News.due(plugin.state, plugin.version)
        UIManager:scheduleIn(MAX_DURATION_S, Auto.stop)
    end
    run.cancel = Task.run(function() return Download.run(job) end, function(outcome)
        if run ~= current then return end
        run.cancel = nil
        finish(History.resultOf(outcome), outcome)
    end)
end

-- Ce qu'il faut pour synchroniser ; nil et la cause sinon.
local function prepare(inventory_only)
    local account, ui = plugin:account(), plugin.ui
    if not account or not ui.opds then return nil, "notConfigured" end
    local settings = ui.opds.opds_settings
    if not settings.sync_dir or lfs.attributes(settings.sync_dir, "mode") ~= "directory" then
        return nil, "noFolder"
    end
    return {
        servers = { account.server },
        settings = settings,
        account = account,
        identity = Identity.fields(plugin.state),
        open_file = ui.document and ui.document.file,
        inventory_only = inventory_only,
        fonts = plugin.state:nilOrTrue("sync_fonts"),
        corrections = plugin.state:nilOrTrue("sync_metadata"),
        site = Site.options(plugin.state, inventory_only),
    }
end

-- `how` : « start », « stop » ou « hours », pour l'historique.
local function begin(inventory_only, how)
    local job, problem = prepare(inventory_only)
    run = { inventory_only = inventory_only, how = how, dir = job and job.settings.sync_dir, account = job and job.account }
    save("auto_last", { time = os.time() }) -- avant tout : un plantage ne doit pas la relancer sans fin
    -- Un échec n'est pas retenté toutes les dix minutes, mais au prochain déclencheur.
    if not inventory_only then setDue(false) end
    if not job then return finish(problem) end
    if Wifi.isConnected() then return work(job) end
    if not Wifi.canConnect() then return finish("wifiOff") end
    local current = run
    Wifi.connect(function(connected, off)
        if run == current then -- sinon, interrompue par la mise en veille
            if run.yielded then
                finish("interrupted")
            elseif connected then
                work(job)
            else
                finish("noNetwork")
            end
        end
        noteWifi(off)
    end)
end

-- `at_wake` : allumage ou réveil.
check = function(at_wake)
    if suspended or not plugin or not isEnabled() then return end
    at_wake = at_wake == true and Auto.settings().start
    local due = plugin.state:isTrue("auto_due") or untilInterval() == 0
    if not at_wake and not due then return schedule() end
    if run then return end
    if manual > 0 or Task.isActive() or Wifi.isBusy() then
        setDue(true)
        return schedule(RETRY_S)
    end
    if isTooSoon() or untilRefusalEnds() > 0 then return schedule() end
    begin(false, not at_wake and untilInterval() == 0 and "hours" or "start")
end

local function wake()
    check(true)
end

--- Événements

--- Module de l'écran courant ; à son premier appel, KOReader vient de démarrer.
function Auto.attach(elzevir)
    plugin = elzevir
    if started then return end
    started = true
    local last = Auto.last()
    if last and not last.result then record({ how = "start" }, "interrupted", {}) end -- KOReader arrêté pendant qu'elle avait lieu
    local exit = Device.exit
    Device.exit = function(...)
        local ok, problem = pcall(Auto.onExit)
        if not ok then logger.warn("elzevir: arrêt de la synchronisation impossible", problem) end
        return exit(...)
    end
    UIManager:scheduleIn(START_DELAY_S, wake)
end

function Auto.onSuspend()
    if suspended then return end
    suspended = true
    UIManager:unschedule(check)
    UIManager:unschedule(wake)
    if run then
        if run.cancel then -- laisser une chance au livre en cours
            UIManager:unschedule(Auto.stop)
            UIManager:scheduleIn(SLEEP_DURATION_S, Auto.stop, "interrupted")
        else
            finish("interrupted")
            Wifi.abort()
        end
        return
    end
    if not Auto.settings().stop or isTooSoon() or untilRefusalEnds() > 0 then return end
    setDue(true)
    UIManager:nextTick(function() -- après les autres modules
        if suspended and not run and manual == 0 and not Task.isActive() and not Wifi.isBusy()
                and Wifi.isConnected() then
            begin(true, "stop")
        end
    end)
end

function Auto.onResume()
    if not suspended then return end
    suspended = false
    -- Veille trop courte pour l'arrêter : la laisser finir. Si elle a été figée, sa connexion est morte, et
    -- elle s'arrêtera d'elle-même.
    if run and run.cancel and not run.inventory_only then
        UIManager:unschedule(Auto.stop)
        UIManager:scheduleIn(MAX_DURATION_S, Auto.stop)
    end
    if isEnabled() then UIManager:scheduleIn(WAKE_DELAY_S, wake) end
end

function Auto.onExit()
    if not plugin then return end
    if Auto.settings().stop and not isTooSoon() then setDue(true) end
    if run then
        if run.cancel then run.cancel() end
        Download.cleanUp(run.dir)
        record(run, "interrupted", {})
        if isEnabled() then setDue(true) end -- une restauration vient peut-être de tout désactiver
    end
    Wifi.closeOnExit()
end

--- Des réglages viennent de changer : `values`, parmi `start`, `stop` et `hours`.
function Auto.apply(values)
    local settings = Auto.settings()
    for name, value in pairs(values) do settings[name] = value end
    if values.hours then settings.since = os.time() end -- le premier délai part de maintenant
    save("auto_sync", settings)
    if not isEnabled() then setDue(false) end
    if not run then schedule() end
end

function Auto.change(name, value)
    Auto.apply({ [name] = value })
end

--- Réglages à sauvegarder, options désactivées comprises : les restaurer désactive aussi.
function Auto.choices()
    local settings = Auto.settings()
    return { start = settings.start or false, stop = settings.stop or false, hours = settings.hours or 0 }
end

--- Avant une action manuelle du module : elle passe devant, et le Wi-Fi reste allumé.
function Auto.yield()
    Wifi.claim()
    if not run then return end
    if run.cancel then return Auto.stop("interrupted") end
    run.yielded = true -- connexion en cours : l'action manuelle s'en servira
end

--- Encadre une synchronisation manuelle.
function Auto.hold() manual = manual + 1 end
function Auto.unhold() manual = manual - 1 end

return Auto
