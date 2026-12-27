--[[
Synchronisation automatique : quand elle part, quand elle s'arrête. Le Wi-Fi est dans `elzevirwifi.lua`, le
travail dans `elzevirdownload.lua`. Rien n'est affiché : le résultat se lit dans « Configurer la synchronisation ».

COMMENT ÇA MARCHE
  · Réglages et résultat dans `settings/elzevir.lua` : `auto_sync` ({ start, stop, hours, since }), `auto_last`
    (dernière synchronisation automatique) et `auto_due` (à faire dès que possible).
  · L'heure de la liseuse fait foi, pas un minuteur : il s'arrête en veille. Tout est revu au réveil.
  · Sur PocketBook, « Suspend » veut dire veille, couvercle fermé ou autre application au premier plan, et le
    système peut figer KOReader aussitôt. À ce moment, le Wi-Fi n'est donc pas allumé et aucun livre n'est
    téléchargé. Seuls l'inventaire et les accusés de réception en attente partent, si le Wi-Fi est déjà connecté ; le
    reste est fait au réveil.
  · Une action manuelle du module interrompt la synchronisation automatique et garde le Wi-Fi.
]]

local Device = require("device")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local Download = require("elzevirdownload")
local Fonts = require("elzevirfonts")
local Identity = require("elzevirdevice")
local Library = require("elzevirlibrary")
local Task = require("elzevirtask")
local Wifi = require("elzevirwifi")

local MIN_GAP_S = 10 * 60      -- entre deux synchronisations automatiques
local START_DELAY_S = 10       -- laisser s'ouvrir l'accueil ou le livre
local WAKE_DELAY_S = 5         -- kosync se connecte une seconde après le réveil : utiliser son Wi-Fi
local RETRY_S = 20             -- autre travail en cours
local LAST_BOOK_S = 15 * 60    -- au-delà, plus de nouveau livre ; celui en cours se termine
local MAX_DURATION_S = 60 * 60 -- 300 Mo à 0,7 Mbit/s, comme l'accepte le serveur pour un envoi
local SLEEP_DURATION_S = 4     -- mise en veille retardée d'autant au plus

local Auto = { HOURS = { 0, 1, 3, 6, 12, 24 } }

local plugin         -- module de l'écran courant
local run            -- synchronisation en cours : { inventory_only, cancel, yielded, dir }
local suspended = false
local manual = 0     -- synchronisations manuelles en cours
local started = false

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
    if delay then UIManager:scheduleIn(math.max(1, math.min(delay, MIN_GAP_S)), check) end
end

--- Déroulement

-- Notre Wi-Fi est resté allumé malgré nous : le dire dans la fenêtre de configuration.
local function noteWifi(off)
    if off ~= false then return end
    local last = Auto.last() or {}
    last.wifi_on = true
    save("auto_last", last)
end

-- `result` : « done », ou la cause de l'échec (clé « auto.… »).
local function finish(result, details)
    if not run then return end
    local finished = run
    run = nil
    UIManager:unschedule(Auto.stop)
    details = details or {}
    local last = Auto.last() or {}
    last.result, last.books, last.left = result, details.books, details.left
    -- Fin réussie : plus rien à rattraper, sauf des livres laissés pour le réveil.
    local complete = result == "done" and not (finished.inventory_only and (details.left or 0) > 0)
    logger.info("elzevir: synchronisation automatique :", result, details.books or 0, "livre(s)")
    save("auto_last", last)
    if complete then setDue(false) elseif finished.inventory_only or suspended then setDue(true) end
    if details.fonts then Fonts.register(details.fonts.added) end
    if (details.books or 0) > 0 then Library.refresh() elseif complete then Library.updateCards() end
    Wifi.release(noteWifi)
    schedule()
end

--- Interrompt la synchronisation en cours.
function Auto.stop(result)
    if not run then return end
    if run.cancel then run.cancel() end
    Download.cleanUp(run.dir)
    finish(result or "timeout")
end

local function resultOf(outcome)
    if not outcome then return "crashed" end
    if outcome.catalog and outcome.received and not outcome.cut and not outcome.late then return "done" end
    if outcome.failure == "folder" then return "noFolder" end
    if outcome.code == 401 then return "refused" end
    if not outcome.code and not outcome.failure and not outcome.catalog then return "unreachable" end
    if outcome.late and outcome.received and not outcome.cut then return "timeout" end
    return "incomplete"
end

local function work(job)
    local current = run
    if run.inventory_only then
        UIManager:scheduleIn(SLEEP_DURATION_S, Auto.stop, "interrupted")
    else
        job.deadline = os.time() + LAST_BOOK_S
        UIManager:scheduleIn(MAX_DURATION_S, Auto.stop)
    end
    run.cancel = Task.run(function() return Download.run(job) end, function(outcome)
        if run ~= current then return end
        run.cancel = nil
        finish(resultOf(outcome), outcome)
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
        server = account.server,
        settings = settings,
        account = account,
        identity = Identity.fields(plugin.state),
        open_file = ui.document and ui.document.file,
        inventory_only = inventory_only,
        fonts = plugin.state:nilOrTrue("sync_fonts"),
    }
end

local function begin(inventory_only)
    local job, problem = prepare(inventory_only)
    run = { inventory_only = inventory_only, dir = job and job.settings.sync_dir }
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
    if isTooSoon() then return schedule() end
    begin(false)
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
    if not Auto.settings().stop or isTooSoon() then return end
    setDue(true)
    UIManager:nextTick(function() -- après les autres modules
        if suspended and not run and manual == 0 and not Task.isActive() and not Wifi.isBusy()
                and Wifi.isConnected() then
            begin(true)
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
        local last = Auto.last()
        last.result = "interrupted"
        save("auto_last", last)
        setDue(true)
    end
    Wifi.closeOnExit()
end

--- Un réglage vient de changer.
function Auto.change(name, value)
    local settings = Auto.settings()
    settings[name] = value
    if name == "hours" then settings.since = os.time() end -- le premier délai part de maintenant
    save("auto_sync", settings)
    if not isEnabled() then setDue(false) end
    if not run then schedule() end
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
