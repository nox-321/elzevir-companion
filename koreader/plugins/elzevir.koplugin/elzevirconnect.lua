--[[
Connexion au réseau pour une action de l'utilisateur : elle est lancée, ou un message dit pourquoi elle ne l'est pas.

`NetworkMgr:runWhenConnected` abandonne sans rien afficher si une connexion est déjà en cours, ou si celle qu'il a
proposée échoue. Le module WifiIndicator, conseillé, masque aussi le message d'échec que KOReader affiche dans les
autres cas.

COMMENT ÇA MARCHE
  · Pendant la connexion, `NetworkMgr` lève un drapeau. S'il retombe sans que l'action ait été lancée, c'est un échec.
  · Avec « Activer le Wi-Fi ? », la surveillance ne commence qu'à l'accord : un refus n'est pas un échec.
  · Si KOReader a déjà affiché son message d'échec, rien n'est ajouté.

La synchronisation automatique ne passe pas par ici : elle n'affiche jamais rien.
]]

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

local hooked = false
local function hook()
    if hooked or not NetworkMgr.toggleWifiOn then return end
    hooked = true
    -- Appelé quand l'utilisateur accepte d'activer le Wi-Fi.
    local toggleWifiOn = NetworkMgr.toggleWifiOn
    function NetworkMgr:toggleWifiOn(callback, ...)
        local request = callback and asked[callback]
        if not request then return toggleWifiOn(self, callback, ...) end
        asked[callback] = nil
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
    asked[action] = request
    NetworkMgr:runWhenConnected(action)
    local setting = G_reader_settings:readSetting("wifi_enable_action")
    if setting == "turn_on" or setting == "ignore" then watch(request) end
end

return Connect
