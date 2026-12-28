--[[
Connexion au réseau pour une action de l'utilisateur : elle est lancée, ou un message dit pourquoi elle ne l'est pas.

`NetworkMgr:runWhenConnected` abandonne sans rien afficher si une connexion est déjà en cours, ou si celle qu'il a
proposée échoue. Le module WifiIndicator, conseillé, masque aussi le message d'échec que KOReader affiche dans les
autres cas.

COMMENT ÇA MARCHE
  · Pendant la connexion, `NetworkMgr` lève un drapeau. S'il retombe sans que l'action ait été lancée, c'est un échec.
  · Avec « Activer le Wi-Fi ? », la surveillance ne commence qu'à l'accord : un refus n'est pas un échec.
  · Sur PocketBook, `elzevirwifi.lua` essaie les réseaux enregistrés sans rien ouvrir. La liste des réseaux du système
    (`NetConnect`, qui fige KOReader tant qu'elle est ouverte) n'apparaît que si l'utilisateur la demande.
  · Mise en veille pendant la connexion : elle est abandonnée, et le message attend le réveil.
  · Si KOReader a déjà affiché son message d'échec, rien n'est ajouté.

La synchronisation automatique ne passe pas par ici : elle n'affiche jamais rien.
]]

local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local _ = require("gettext")

local Wifi = require("elzevirwifi")
local t = require("elzevirlang").t

local POLL_S = 0.25

local Connect = {}

local asked = setmetatable({}, { __mode = "k" }) -- action → demande, le temps de « Activer le Wi-Fi ? »

local function isConnecting()
    return NetworkMgr.pending_connection or NetworkMgr.pending_connectivity_check
end

-- SimpleUI remplace la fenêtre par la sienne, avec le même texte.
local function isFailureShown()
    local text = _("Error connecting to the network")
    for _i, window in ipairs(UIManager._window_stack or {}) do
        if window.widget and window.widget.text == text then return true end
    end
    return false
end

local function tell(request, key)
    if request.done or request.wanted and not request.wanted() then return end
    request.done = true
    UIManager:show(InfoMessage:new{ text = t(key) })
end

local function watch(request)
    if request.done then return end
    if isConnecting() then
        UIManager:scheduleIn(POLL_S, function() watch(request) end)
    elseif not isFailureShown() then
        tell(request, "network.failed")
    end
end

--- PocketBook : connexion sans fenêtre

local current -- demande en cours de connexion
local missed  -- demande abandonnée par la mise en veille
local toggleWifiOn -- celle de KOReader

local function isWanted(request)
    return not request.done and (not request.wanted or request.wanted())
end

-- Un appui sur le message abandonne la connexion.
local function showProgress(request)
    request.info = InfoMessage:new{
        text = _("Connecting to Wi-Fi…"),
        dismiss_callback = function()
            if not request.info then return end
            request.info, request.done, current = nil, true, nil
            Wifi.abort()
        end,
    }
    UIManager:show(request.info)
    UIManager:forceRePaint()
end

local function hideProgress(request)
    local info = request.info
    request.info, current = nil, nil
    if info then UIManager:close(info) end
end

-- Demandée par l'utilisateur : la liste des réseaux du système.
local function openList(request, action)
    current = request
    showProgress(request)
    Wifi.whenIdle(function()
        if request.done then return end
        hideProgress(request)
        if NetworkMgr.pending_connection then return tell(request, "network.busy") end
        toggleWifiOn(NetworkMgr, action)
        watch(request)
    end)
end

local function offerList(request, action)
    if not isWanted(request) then return end
    UIManager:show(ConfirmBox:new{
        text = t("network.none"),
        cancel_text = t("button.close"),
        ok_text = t("network.choose"),
        ok_callback = function() UIManager:nextTick(function() openList(request, action) end) end,
    })
end

local function connectSilently(request, action)
    if current then return tell(request, "network.busy") end
    current = request
    showProgress(request)
    Wifi.whenIdle(function()
        if request.done then return end
        if NetworkMgr.pending_connection and not Wifi.isWorking() then
            hideProgress(request)
            return tell(request, "network.busy")
        end
        Wifi.request(function(connected)
            if request.done then return end
            hideProgress(request)
            if connected then action() else offerList(request, action) end
        end)
    end)
end

function Connect.onSuspend()
    local request = current
    if not request or request.done then return end
    hideProgress(request)
    missed = isWanted(request) and { wanted = request.wanted } or nil
    request.done = true
    Wifi.abort()
end

function Connect.onResume()
    local request = missed
    missed = nil
    if request then tell(request, "network.failed") end
end

local hooked = false
local function hook()
    if hooked or not NetworkMgr.toggleWifiOn then return end
    hooked = true
    -- Appelé quand l'utilisateur accepte d'activer le Wi-Fi.
    toggleWifiOn = NetworkMgr.toggleWifiOn
    function NetworkMgr:toggleWifiOn(callback, ...)
        local request = callback and asked[callback]
        if not request then return toggleWifiOn(self, callback, ...) end
        asked[callback] = nil
        if Wifi.canConnect() then return connectSilently(request, callback) end
        -- Une autre connexion a commencé pendant la question : KOReader oublierait l'action.
        if self.pending_connection then return tell(request, "network.busy") end
        local result = toggleWifiOn(self, callback, ...)
        watch(request)
        return result
    end
end

--- Appelle `callback` une fois connecté ; sinon, affiche pourquoi. `wanted` (facultatif) renvoie faux si l'action a été
--- abandonnée entre-temps : rien n'est alors affiché.
function Connect.run(callback, wanted)
    local request = { wanted = wanted }
    -- Nos propres connexions et extinctions font attendre l'action, sans la perdre.
    local waits = Wifi.isWorking()
    if NetworkMgr.pending_connection and not waits and not NetworkMgr:isConnected() then
        return tell(request, "network.busy")
    end
    hook()
    local function action()
        request.done = true
        callback()
    end
    local setting = G_reader_settings:readSetting("wifi_enable_action")
    if Wifi.canConnect() and (waits or not NetworkMgr:isConnected() and setting == "turn_on") then
        return connectSilently(request, action)
    end
    asked[action] = request
    NetworkMgr:runWhenConnected(action)
    if setting == "turn_on" or setting == "ignore" then watch(request) end
end

return Connect
