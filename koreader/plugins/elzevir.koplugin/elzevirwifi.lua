--[[
Wi-Fi d'une synchronisation automatique : l'allumer sans fenêtre, puis l'éteindre si c'est elle qui l'a allumé.

`NetworkMgr` ne convient pas sur PocketBook : son `turnOnWifi` appelle `NetConnect`, qui fige KOReader et ouvre la
liste des réseaux du système si aucun n'est connu ; son `turnOffWifi` coupe la connexion mais peut laisser la radio
allumée (koreader/koreader#12705).

COMMENT ÇA MARCHE
  · `netagent connect_silent`, commande du système PocketBook, essaie les réseaux enregistrés sans rien
    afficher. Elle n'est pas documentée ; relevés sur InkPad 4 et Vivlio Verse :
    https://github.com/szymonnogiec/koreader-pocketbook-wifi
  · Tous les appels au système se font dans un sous-processus : `WiFiPower(0)` peut durer 20 secondes.
  · Ne jamais lire la sortie de `netagent` : il peut rester actif, et la lecture ne finirait pas.
  · `NetworkConnected` n'est pas annoncé : kosync pourrait alors ouvrir une fenêtre.
  · Une action qui demande le réseau passe par `NetworkMgr` : le Wi-Fi n'est alors plus à nous, et reste allumé.
    Pendant la connexion ou l'extinction, elle attend son tour : deux connexions à la fois se bloqueraient.

Ailleurs que sur PocketBook, le Wi-Fi n'est jamais allumé : seul un Wi-Fi déjà connecté sert.
]]

local Device = require("device")
local Event = require("ui/event")
local InfoMessage = require("ui/widget/infomessage")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local _ = require("gettext")

local CONNECT_TIMEOUT_S = 30
local OWN_RETURN_S = 8       -- radio déjà allumée : le système se reconnecte peut-être seul, au réveil
local LATE_LINK_S = 5        -- la connexion peut apparaître juste après la fin de `connect_silent`
local OFF_TIMEOUT_S = 60
local OFF_HOLD_S = 4         -- mise en veille retardée d'autant au plus
local PING_INTERVAL_S = 30   -- sans signe de vie, le système coupe un Wi-Fi inactif
local POLL_S = 0.5

local Wifi = {
    NETAGENT = "/ebrmain/bin/netagent",
    INTERFACES = "/sys/class/net/",
}

local phase      -- nil, "connecting", "open" (connecté par nous) ou "closing"
local owned      -- ce que nous avons allumé : "radio", ou "link" si la radio l'était déjà
local claimed    -- quelqu'un d'autre se sert du réseau : ne plus l'éteindre
local waiting = {} -- actions arrivées pendant la connexion ou l'extinction
local waiting_info
local poll
local off_pid    -- extinction en cours

local function inkview()
    local ok, library = pcall(require, "ffi/inkview")
    return ok and library or nil
end

--- Le Wi-Fi peut-il être allumé en silence sur cet appareil ?
function Wifi.canConnect()
    return Device:isPocketBook() and Device:hasWifiToggle() and inkview() ~= nil
        and lfs.attributes(Wifi.NETAGENT, "mode") == "file"
end

function Wifi.isConnected()
    return NetworkMgr:isConnected() and true or false
end

--- Une connexion ou une extinction est-elle en cours, par nous ou par KOReader ?
function Wifi.isBusy()
    return phase ~= nil or NetworkMgr.pending_connection == true
end

--- La connexion ou l'extinction en cours est-elle la nôtre ? Les actions attendent alors leur tour.
function Wifi.isWorking()
    return phase ~= nil
end

-- `isWifiOn` signifie « connecté » sur PocketBook. L'interface disparaît quand la radio est éteinte.
local function radioOn()
    for _i, name in ipairs{ "eth0", "wlan0" } do
        local file = io.open(Wifi.INTERFACES .. name .. "/flags", "r")
        if file then
            local flags = tonumber(file:read("*l") or "")
            file:close()
            if flags and flags % 2 == 1 then return true end -- IFF_UP
        end
    end
    return false
end

local function run(func)
    local pid, problem = ffiUtil.runInSubProcess(func)
    if not pid then logger.warn("elzevir: sous-processus impossible", problem) end
    return pid or nil
end

-- Un sous-processus terminé reste à ramasser.
local function collect(pid)
    if not ffiUtil.isSubProcessDone(pid) then UIManager:scheduleIn(2, function() collect(pid) end) end
end

local function schedulePoll(func)
    poll = func
    UIManager:scheduleIn(POLL_S, func)
end

local function ping()
    if phase ~= "open" then return end
    pcall(function() inkview().NetMgrPing() end) -- absente des vieux systèmes
    UIManager:scheduleIn(PING_INTERVAL_S, ping)
end

-- Fin d'une connexion ou d'une extinction : les actions en attente reprennent.
local function resumeWaiting()
    NetworkMgr.pending_connection = false
    if waiting_info then UIManager:close(waiting_info) end
    waiting_info = nil
    local callbacks = waiting
    waiting = {}
    for _i, callback in ipairs(callbacks) do NetworkMgr:runWhenConnected(callback) end
end

--- Actions de l'utilisateur et des autres modules

--- Le Wi-Fi sert à autre chose : ne plus l'éteindre.
function Wifi.claim()
    if phase == "connecting" or phase == "open" then claimed = true end
end

local function wait(callback)
    table.insert(waiting, callback)
    if waiting_info then return end
    waiting_info = InfoMessage:new{ text = _("Connecting to Wi-Fi…") }
    UIManager:show(waiting_info)
end

local hooked = false
-- Posé à la première connexion seulement : options désactivées, rien ne change dans KOReader.
local function hook()
    if hooked then return end
    hooked = true
    for _i, name in ipairs{ "runWhenOnline", "runWhenConnected", "willRerunWhenOnline", "willRerunWhenConnected",
            "goOnlineToRun", "enableWifi" } do
        local original = NetworkMgr[name]
        if original then
            NetworkMgr[name] = function(manager, callback, ...)
                Wifi.claim()
                -- La connexion qui s'éteint paraît encore bonne.
                if phase == "closing" and callback and name:find("[rR]erun") then
                    wait(callback)
                    return true
                elseif phase == "closing" and callback and name:find("^runWhen") then
                    return wait(callback)
                end
                return original(manager, callback, ...)
            end
        end
    end
    local beforeWifiAction = NetworkMgr.beforeWifiAction
    function NetworkMgr:beforeWifiAction(callback)
        if phase ~= "connecting" and phase ~= "closing" then return beforeWifiAction(self, callback) end
        Wifi.claim()
        if callback then wait(callback) end
    end
    -- Éteint par quelqu'un d'autre : il n'y a plus rien à éteindre.
    local disableWifi = NetworkMgr.disableWifi
    function NetworkMgr:disableWifi(...)
        if phase == "open" then claimed = true end
        return disableWifi(self, ...)
    end
end

--- Extinction

-- Dans le sous-processus. Les trois étapes sont nécessaires sur InkPad 4 : sans `WiFiPower(0)`, plus aucune
-- connexion n'aboutit ensuite ; sans `wifi off`, certains modèles gardent la radio allumée.
local function powerOff()
    local library = inkview()
    library.NetDisconnect()
    if owned ~= "radio" then return end
    library.WiFiPower(0)
    os.execute(Wifi.NETAGENT .. " wifi off >/dev/null 2>&1")
end

local function isOff()
    if owned == "radio" then return not radioOn() end
    return not Wifi.isConnected()
end

-- `callback` reçoit faux si le Wi-Fi est resté allumé.
local function close(callback)
    if poll then UIManager:unschedule(poll) end
    if not owned then -- radio déjà allumée, rien n'a encore été tenté
        phase, claimed = nil, nil
        callback(true)
        return resumeWaiting()
    end
    phase = "closing"
    NetworkMgr.pending_connection = true
    local pid = run(powerOff)
    off_pid = pid
    local waited, holding = 0, true
    UIManager:preventStandby()
    local function release()
        if holding then UIManager:allowStandby() end
        holding = false
    end
    local function check()
        local done = not pid or ffiUtil.isSubProcessDone(pid)
        waited = waited + POLL_S
        if waited >= OFF_HOLD_S then release() end
        if not done and waited < OFF_TIMEOUT_S then return schedulePoll(check) end
        release()
        if not done then collect(pid) end
        local off = isOff()
        if not off then logger.warn("elzevir: le Wi-Fi est resté allumé") end
        phase, owned, claimed, off_pid = nil, nil, nil, nil
        callback(off)
        resumeWaiting()
    end
    schedulePoll(check)
end

--- À la fin de la synchronisation : éteint le Wi-Fi si nous l'avons allumé et que personne d'autre ne s'en sert.
--- `callback` reçoit faux s'il est resté allumé malgré nous.
function Wifi.release(callback)
    if phase ~= "open" then return callback(true) end
    if not claimed then return close(callback) end
    phase, owned, claimed = nil, nil, nil
    callback(true)
end

--- Connexion

-- Dans le sous-processus : il finit avec `connect_silent`, qui abandonne seul après 28 secondes environ.
local function connectSilently()
    inkview().WiFiPower(1)
    os.execute(Wifi.NETAGENT .. " net on >/dev/null 2>&1 &") -- peut rester actif
    ffiUtil.sleep(1)
    os.execute(Wifi.NETAGENT .. " connect_silent >/dev/null 2>&1")
end

--- Connecte à un réseau enregistré. `callback` reçoit vrai une fois connecté ; sinon, faux et l'état de
--- l'extinction (voir `close`), le Wi-Fi étant déjà éteint. Une seule connexion à la fois.
function Wifi.connect(callback)
    hook()
    phase, claimed = "connecting", nil
    NetworkMgr.pending_connection = true
    local radio_was_on = radioOn()
    owned = not radio_was_on and "radio" or nil
    local waited, pid, ended_at = 0, nil, nil

    local function check()
        if Wifi.isConnected() then
            if pid then collect(pid) end
            NetworkMgr.pending_connection = false
            phase = owned and "open" or nil
            ping()
            logger.info("elzevir: Wi-Fi connecté en", waited, "s")
            if claimed then UIManager:broadcastEvent(Event:new("NetworkConnected")) end
            callback(true)
            return resumeWaiting()
        end
        if not pid and not ended_at and (not radio_was_on or waited >= OWN_RETURN_S) then
            owned = owned or "link"
            pid = run(connectSilently)
            if not pid then ended_at = waited end
        elseif pid and not ended_at and ffiUtil.isSubProcessDone(pid) then
            ended_at = waited
        end
        if waited >= CONNECT_TIMEOUT_S or ended_at and waited - ended_at >= LATE_LINK_S then
            if pid and not ended_at then collect(pid) end
            logger.info("elzevir: pas de connexion après", waited, "s")
            return close(function(off) callback(false, off) end)
        end
        waited = waited + POLL_S
        schedulePoll(check)
    end
    Wifi.abort = function()
        if phase ~= "connecting" then return end
        if pid and not ended_at then collect(pid) end
        close(function(off) callback(false, off) end)
    end
    check()
end

--- Abandonne une connexion en cours ; le `callback` de `Wifi.connect` est appelé.
function Wifi.abort() end

--- KOReader se ferme : plus de boucle, attendre l'extinction quelques secondes au plus.
function Wifi.closeOnExit()
    if not owned or claimed then return end
    local pid = off_pid or run(powerOff)
    phase = "closing"
    for _i = 1, OFF_HOLD_S * 10 do
        if not pid or ffiUtil.isSubProcessDone(pid) then return end
        ffiUtil.usleep(100 * 1000)
    end
end

return Wifi
