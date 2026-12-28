-- Tests de l'allumage et de l'extinction du Wi-Fi, sur un faux PocketBook. Depuis koreader : luajit tests/wifi_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;tests/?.lua;" .. package.path
local Clock = require("clock")
package.loaded["ui/uimanager"] = Clock.UIManager
local shown = 0
Clock.UIManager.show = function() shown = shown + 1 end
Clock.UIManager.close = function() shown = shown - 1 end
Clock.UIManager.broadcastEvent = function() end

local link, radio, calls, known, off_duration, stuck
local jobs = {} -- sous-processus : fin
package.loaded["ffi/util"] = {
    sleep = function() end, usleep = function() Clock.now = Clock.now + 0.1 end,
    isSubProcessDone = function(pid) return Clock.now >= jobs[pid] end,
    runInSubProcess = function(func)
        local first = #calls + 1
        func()
        local connecting = calls[first] == "power 1"
        local lasts = connecting and (known and 3 or 28) or off_duration
        table.insert(jobs, Clock.now + lasts)
        Clock.UIManager:scheduleIn(lasts, function()
            if connecting then link = link or known elseif not stuck then link, radio = false, false end
        end)
        return #jobs
    end,
}
package.loaded["ffi/inkview"] = {
    WiFiPower = function(on) table.insert(calls, "power " .. on); if on == 1 then radio = true end end,
    NetDisconnect = function() table.insert(calls, "disconnect") end,
    NetMgrPing = function() end,
}
os.execute = function(command) table.insert(calls, (command:match("netagent ([%w_ ]-) >"))) end
local open = io.open
io.open = function(path, ...)
    if not path:find("^/sys/class/net/") then return open(path, ...) end
    if not radio or not path:find("eth0") then return nil end
    return { read = function() return "0x1003" end, close = function() end }
end
package.loaded["device"] = { isPocketBook = function() return true end, hasWifiToggle = function() return true end }
package.loaded["ui/event"] = { new = function(_, name) return name end }
package.loaded["ui/widget/infomessage"] = { new = function(_, options) return options end }
package.loaded["libs/libkoreader-lfs"] = { attributes = function() return "file" end }
package.loaded["logger"] = { info = function() end, warn = function() end }
package.loaded["gettext"] = function(text) return text end

local NetworkMgr, Wifi
local function start(options)
    Clock.tasks, calls, shown = {}, {}, 0
    link, radio, known = options.link or false, options.radio or false, options.known or false
    off_duration, stuck = options.off_duration or 2, options.stuck
    NetworkMgr = { pending_connection = false }
    function NetworkMgr:isConnected() return link end
    function NetworkMgr:beforeWifiAction(callback) table.insert(calls, "fenêtre"); if callback then callback() end end
    function NetworkMgr:runWhenConnected(callback)
        if link then callback() else self:beforeWifiAction(callback) end
    end
    function NetworkMgr:disableWifi() link = false end
    package.loaded["ui/network/manager"] = NetworkMgr
    package.loaded["elzevirwifi"] = nil
    Wifi = require("elzevirwifi")
end
local result
local function connect()
    result = nil
    Wifi.connect(function(connected, off) result = { connected, off } end)
end
local function idle()
    assert(not Wifi.isBusy() and shown == 0 and Clock.standby == 0, "tout doit être rendu")
end

start{ known = true, off_duration = 20 }
connect(); Clock.run(5)
assert(result[1] == true and Wifi.isBusy() and shown == 0, "connexion silencieuse")
local off
Wifi.release(function(is_off) off = is_off end)
assert(off == nil and Wifi.isBusy(), "l'extinction n'est pas attendue")
Clock.run(5)
assert(Clock.standby == 0, "la veille n'est pas retenue pendant toute l'extinction")
Clock.run(17)
assert(off == true and not radio)
assert(table.concat(calls, ", ") == "power 1, net on, connect_silent, disconnect, power 0, wifi off", table.concat(calls, ", "))
idle()

start{ known = false }
connect(); Clock.run(29)
assert(result == nil, "encore en recherche")
Clock.run(8)
assert(result[1] == false and result[2] == true and not radio, "aucun réseau connu : Wi-Fi éteint")
idle()

start{ known = true, stuck = true }
connect(); Clock.run(5)
Wifi.release(function(is_off) off = is_off end); Clock.run(5)
assert(off == false, "Wi-Fi resté allumé : signalé")

start{ known = true }
connect(); Clock.run(5)
local used = false
NetworkMgr:runWhenConnected(function() used = true end)
Wifi.release(function(is_off) off = is_off end); Clock.run(30)
assert(used and off == true and link and radio, "utilisé par quelqu'un d'autre : il reste allumé")
idle()

start{ known = true }
connect(); Clock.run(1)
used = false
NetworkMgr:runWhenConnected(function() used = true end)
assert(not used and shown == 1, "l'action attend la connexion en cours")
Clock.run(5)
Wifi.release(function() end); Clock.run(30)
assert(used and link, "l'action est faite, le Wi-Fi reste")
idle()

start{ known = true }
connect(); Clock.run(5)
Wifi.release(function() end); Clock.run(0.5)
used = false
NetworkMgr:runWhenConnected(function() used = true end)
assert(not used, "connexion en train de s'éteindre")
Clock.run(10)
assert(used and calls[#calls] == "fenêtre", "l'action reprend après l'extinction, par le chemin habituel")

start{ known = true, radio = true }
connect(); Clock.run(4)
assert(#calls == 0, "radio déjà allumée : laisser le système se reconnecter")
link = true; Clock.run(1)
Wifi.release(function(is_off) off = is_off end); Clock.run(30)
assert(result[1] == true and link and radio and #calls == 0, "connexion du système : on n'y touche pas")

start{ known = true }
connect(); Clock.run(1)
Wifi.abort(); Clock.run(10)
assert(result[1] == false and not radio, "abandon pendant la connexion")
idle()

start{ known = true, off_duration = 60 }
connect(); Clock.run(5)
local before = Clock.now
Wifi.closeOnExit()
assert(Clock.now - before < 5, "la fermeture attend quelques secondes au plus")

-- Action de l'utilisateur
local answer, waited_off
local function request() answer = nil; Wifi.whenIdle(function() Wifi.request(function(ok) answer = ok end) end) end
start{ known = true }
request(); Clock.run(5)
assert(answer == true and link and radio, "action : connectée, le Wi-Fi reste")
Clock.run(100); assert(link)
link = false; Clock.run(40)
idle()

start{ off_duration = 20 }
request(); Clock.run(35)
assert(answer == false and radio, "prévenue sans attendre l'extinction")
Wifi.whenIdle(function() waited_off = not radio end)
assert(waited_off == nil)
Clock.run(25)
assert(waited_off and not radio, "la suite attend l'extinction")
idle()

start{ radio = true }
request(); Clock.run(60)
assert(answer == false and not radio, "action échouée : radio éteinte, pour que l'essai suivant puisse aboutir")
idle()

start{ known = true }
connect(); Clock.run(1); request(); Clock.run(5)
assert(answer == true and result[1] == true, "se joint à la connexion automatique")
Wifi.release(function(is_off) off = is_off end); Clock.run(20)
assert(link and radio, "et garde le Wi-Fi")

print("Wi-Fi : OK")
