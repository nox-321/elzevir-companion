-- Tests de la connexion demandée par l'utilisateur. Depuis koreader : luajit tests/connect_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;tests/?.lua;" .. package.path
local Clock = require("clock")
local UIManager = Clock.UIManager
package.loaded["ui/uimanager"] = UIManager
package.loaded["ui/widget/infomessage"] = { new = function(_, options) return options end }
package.loaded["gettext"] = function(text) return text end
package.loaded["elzevirlang"] = { t = function(key) return key end }
package.loaded["ui/widget/confirmbox"] = package.loaded["ui/widget/infomessage"]
local working, silent, listener, idle, aborted
package.loaded["elzevirwifi"] = {
    isWorking = function() return working end,
    canConnect = function() return silent end,
    whenIdle = function(action) idle = action end,
    request = function(callback) listener = callback end,
    abort = function() aborted = true end,
}
local FAILURE = "Error connecting to the network"

function UIManager:forceRePaint() end
function UIManager:close(widget)
    if widget.dismiss_callback then widget.dismiss_callback() end
end

local masked, messages -- WifiIndicator masque les messages de KOReader
function UIManager:show(widget)
    if masked and widget.text == FAILURE then return end
    table.insert(messages, widget.text)
    table.insert(self._window_stack, { widget = widget })
end

-- Faux `NetworkMgr` : mêmes abandons que celui de KOReader.
local setting, link, reachable, question, waiting
G_reader_settings = { readSetting = function() return setting end }
local NetworkMgr = {}
package.loaded["ui/network/manager"] = NetworkMgr
function NetworkMgr:isConnected() return link end
function NetworkMgr:connect(callback, announces)
    if self.pending_connection then return end
    self.pending_connection = true
    UIManager:scheduleIn(reachable and 3 or 45, function()
        if not self.pending_connection then return end
        link = reachable
        if link and callback then callback() end
        self.pending_connection = false
        if not link and announces then UIManager:show{ text = FAILURE } end
    end)
end
function NetworkMgr:toggleWifiOn(callback) self:connect(callback) end
function NetworkMgr:runWhenConnected(callback)
    if working then waiting = callback return end
    if link then return callback() end
    if setting == "turn_on" then return self:connect(callback, true) end
    if not self.pending_connection then question = function() self:toggleWifiOn(callback) end end
end

local Connect = require("elzevirconnect")
local launched
local function start(options)
    Clock.tasks, messages, UIManager._window_stack, launched, question = {}, {}, {}, 0, nil
    NetworkMgr.pending_connection = options.pending or false
    setting, link, reachable = options.setting, options.link or false, options.reachable or false
    masked, working = options.masked, options.working or false
    Connect.run(function() launched = launched + 1 end, options.wanted)
end
local function expect(label, count, text)
    local shown = table.concat(messages, ", ")
    assert(launched == count and shown == (text or ""), label .. " : " .. launched .. " « " .. shown .. " »")
end

start{ link = true }
expect("connecté", 1)

for _, action in ipairs{ "turn_on", "prompt" } do
    start{ setting = action, pending = true }
    expect("connexion déjà en cours, " .. action, 0, "network.busy")
end

start{ setting = "turn_on", reachable = true }
Clock.run(60)
expect("activation automatique", 1)

start{ setting = "turn_on" }
Clock.run(44)
expect("pas de message avant l'échec", 0)
Clock.run(20)
expect("échec annoncé par KOReader : un seul message", 0, FAILURE)

start{ setting = "turn_on", masked = true }
Clock.run(60)
expect("échec masqué par WifiIndicator", 0, "network.failed")

start{ reachable = true }
question(); Clock.run(60)
expect("Wi-Fi accepté", 1)

start{}
question(); Clock.run(60)
expect("Wi-Fi accepté, échec", 0, "network.failed")

start{}
NetworkMgr:connect(); Clock.run(200)
expect("Wi-Fi refusé, puis échec d'une autre connexion : rien à dire", 0)

start{}
NetworkMgr:connect(); question(); Clock.run(60)
expect("autre connexion commencée pendant la question", 0, "network.busy")

local wanted = true
start{ setting = "turn_on", masked = true, wanted = function() return wanted end }
wanted = false
Clock.run(60)
expect("fenêtre de configuration fermée entre-temps", 0)

-- Synchronisation automatique en train de se connecter : `elzevirwifi.lua` garde l'action, puis la relance.
start{ setting = "turn_on", pending = true, working = true }
Clock.run(5)
expect("l'action attend", 0)
NetworkMgr.pending_connection, working = false, false
NetworkMgr:runWhenConnected(waiting)
Clock.run(60)
expect("relancée sans succès", 0, FAILURE)

start{ pending = true, working = true }
Clock.run(5)
NetworkMgr.pending_connection, working = false, false
NetworkMgr:runWhenConnected(waiting)
expect("relancée : KOReader pose sa question", 0)
question(); Clock.run(60)
expect("relancée, acceptée, échec", 0, "network.failed")

-- PocketBook : connexion silencieuse, et la liste des réseaux seulement si on la demande.
silent, idle, listener, aborted = true, nil, nil, false
local CONNECTING, box = "Connecting to Wi-Fi…", nil
local showAny = UIManager.show
function UIManager:show(widget)
    if widget.ok_callback then box = widget end
    showAny(self, widget)
end

start{ setting = "turn_on" }
idle(); listener(true)
expect("connexion silencieuse", 1, CONNECTING)
assert(not aborted, "fermer le message après coup n'abandonne rien")

start{ setting = "turn_on" }
idle(); listener(false); Clock.run(60)
expect("aucun réseau : un message, pas de liste", 0, CONNECTING .. ", network.none")
reachable = true
box.ok_callback(); Clock.run(1)
assert(launched == 0 and not NetworkMgr.pending_connection, "la liste attend l'extinction")
idle(); Clock.run(60)
expect("liste demandée, réseau choisi", 1, table.concat({ CONNECTING, "network.none", CONNECTING }, ", "))

start{}
question(); idle(); listener(true)
expect("« Activer le Wi-Fi ? » accepté", 1, CONNECTING)

start{ setting = "turn_on" }
idle()
UIManager:close(UIManager._window_stack[1].widget)
assert(aborted, "un appui abandonne la connexion")
listener(true)
expect("abandonnée", 0, CONNECTING)

start{ setting = "turn_on" }
idle(); Connect.onSuspend(); listener(false)
expect("mise en veille : rien sur l'écran de veille", 0, CONNECTING)
Connect.onResume(); Connect.onResume()
expect("au réveil", 0, CONNECTING .. ", network.failed")

start{ setting = "turn_on" }
Connect.run(function() launched = launched + 1 end)
idle(); listener(true)
expect("deux demandes à la fois", 1, CONNECTING .. ", network.busy")

print("connexion demandée : OK")
