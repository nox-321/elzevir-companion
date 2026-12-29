-- Tests des déclencheurs de la synchronisation automatique. Depuis koreader : luajit tests/auto_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;tests/?.lua;" .. package.path
local Clock = require("clock")
package.loaded["ui/uimanager"] = Clock.UIManager

local HOUR = 3600
local connected, can_connect, connects, released, jobs, outcome, duration, busy

local device = { exit = function() end }
package.loaded["device"] = device
package.loaded["libs/libkoreader-lfs"] = { attributes = function() return "directory" end }
package.loaded["logger"] = { info = function() end, warn = function() end }
package.loaded["elzevirsite"] = { options = function() return {} end, receive = function() return false end }
package.loaded["elzevirdevice"] = { fields = function() return {} end }
package.loaded["elzevirlibrary"] = { refresh = function() end, updateCards = function() end }
package.loaded["elzevirdownload"] = { run = function(job) return job end, cleanUp = function() end }
local registered = 0
package.loaded["elzevirnews"] = { due = function() return { current = "1" } end, store = function() end }
package.loaded["elzevirwindow"] = { refresh = function() end }
package.loaded["elzevirfonts"] = { register = function(paths) registered = registered + #paths return true end }
package.loaded["elzevirtask"] = {
    isActive = function() return busy end,
    run = function(func, callback)
        local job = func()
        table.insert(jobs, job)
        local function done() callback(outcome) end
        Clock.UIManager:scheduleIn(duration, done)
        return function() Clock.UIManager:unschedule(done) end
    end,
}
package.loaded["elzevirwifi"] = {
    isConnected = function() return connected end,
    canConnect = function() return can_connect end,
    isBusy = function() return false end,
    connect = function(callback)
        connects = connects + 1
        Clock.UIManager:scheduleIn(5, function() callback(outcome ~= "sans réseau", true) end)
    end,
    release = function(callback) released = released + 1; callback(true) end,
    abort = function() end, claim = function() end, closeOnExit = function() end,
}

-- KOReader démarre avec ces réglages ; `state` : ce qu'il reste d'une session précédente.
local Auto, state
local function start(settings, saved)
    Clock.tasks = {}
    connected, can_connect, busy = false, true, false
    connects, released, jobs, duration = 0, 0, {}, 2
    outcome = { books = 1, left = 0, catalog = true, received = true, code = 200 }
    state = saved or {}
    state.auto_sync = settings
    package.loaded["elzevirauto"] = nil
    Auto = require("elzevirauto")
    Auto.attach({
        ui = { opds = { opds_settings = { sync_dir = "/livres" } } },
        account = function() return { server = {} } end,
        state = {
            readSetting = function(_, key) return state[key] end,
            saveSetting = function(_, key, value) state[key] = value end,
            delSetting = function(_, key) state[key] = nil end,
            hasNot = function(_, key) return state[key] == nil end,
            isTrue = function(_, key) return state[key] == true end,
            nilOrTrue = function(_, key) return state[key] ~= false end,
            flush = function() end,
        },
    })
end
local function check(name, count, result)
    assert(#jobs == count, name .. " : " .. #jobs .. " synchronisation(s) au lieu de " .. count)
    if result then assert(state.auto_last.result == result, name .. " : " .. tostring(state.auto_last.result)) end
end

start(nil)
Clock.run(48 * HOUR)
Auto.onSuspend(); Clock.sleep(HOUR); Auto.onResume(); Clock.run(HOUR)
check("options désactivées", 0)
assert(connects == 0 and state.auto_last == nil and #Clock.tasks == 0, "options désactivées : rien ne doit tourner")

start({ start = true })
Clock.run(60)
check("démarrage", 1, "done")
assert(connects == 1 and released == 1 and state.auto_last.books == 1)
Auto.onSuspend(); Clock.sleep(5 * 60); Auto.onResume(); Clock.run(60)
check("réveil moins de dix minutes après", 1)
Auto.onSuspend(); Clock.sleep(10 * 60); Auto.onResume(); Clock.run(60)
check("réveil", 2)
Clock.run(24 * HOUR)
check("allumage seul, liseuse restée allumée", 2)

start({ hours = 3, since = Clock.now })
Clock.run(3 * HOUR - 60)
check("avant l'échéance", 0)
Clock.run(120)
check("à l'échéance", 1)
Clock.run(6 * HOUR + 60)
check("échéances suivantes", 3)
Auto.onSuspend(); Clock.sleep(HOUR); Auto.onResume(); Clock.run(60)
check("réveil avant l'échéance", 3)
Auto.onSuspend(); Clock.sleep(5 * HOUR); Auto.onResume(); Clock.run(60)
check("échéance dépassée en veille", 4)

start({ stop = true })
Clock.run(HOUR)
check("extinction seule, au démarrage", 0)
Auto.onSuspend(); Clock.run(10)
check("veille sans Wi-Fi", 0)
assert(connects == 0 and state.auto_due == true, "la veille n'allume pas le Wi-Fi, le réveil s'en charge")
Clock.sleep(HOUR); Auto.onResume(); Clock.run(60)
check("réveil après une veille sans Wi-Fi", 1, "done")
assert(not jobs[1].inventory_only and state.auto_due == false)
connected = true
Clock.run(HOUR)
Auto.onSuspend(); Clock.run(10)
check("veille avec Wi-Fi", 2, "done")
assert(jobs[2].inventory_only and state.auto_due == false, "inventaire seul, et rien à rattraper")
Clock.sleep(HOUR); Auto.onResume(); Clock.run(60)
check("réveil, tout est fait", 2)
outcome.left = 2
Auto.onSuspend(); Clock.run(10)
assert(state.auto_due == true, "livres laissés pour le réveil")
Clock.sleep(HOUR); Auto.onResume(); Clock.run(60)
check("livres pris au réveil", 4)

start({ stop = true })
connected, duration = true, 100
Auto.onSuspend(); Clock.run(5)
assert(state.auto_last.result == "interrupted" and state.auto_due == true, "veille retardée de quatre secondes au plus")

start({ start = true, stop = true, hours = 1, since = Clock.now - 2 * HOUR })
Clock.run(60)
check("déclencheurs combinés, démarrage", 1)
Auto.onSuspend(); Clock.sleep(2 * HOUR); Auto.onResume(); Clock.run(60)
check("déclencheurs combinés, réveil", 2)

start({ start = true })
duration = 100
Clock.run(30)
Auto.onSuspend(); Clock.run(5)
assert(state.auto_last.result == "interrupted" and state.auto_due == true, "téléchargement interrompu par la veille")
duration = 2
Clock.sleep(HOUR); Auto.onResume(); Clock.run(60)
check("reprise au réveil", 2, "done")

start({ start = true })
duration = 100
Clock.run(30)
device.exit()
assert(state.auto_last.result == "interrupted" and state.auto_due == true, "fermeture de KOReader")
start({ hours = 24, since = Clock.now }, state)
Clock.run(HOUR)
check("reprise au démarrage suivant", 1, "done")

-- Polices : synchronisées sauf réglage contraire, utilisables aussitôt.
start({ start = true })
outcome.fonts = { added = { "a.ttf" } }
Clock.run(HOUR)
check("polices", 1, "done")
assert(jobs[1].fonts and registered == 1)
start({ start = true }, { sync_fonts = false })
Clock.run(HOUR)
assert(#jobs == 1 and not jobs[1].fonts)

for name, case in pairs{
    refused = { catalog = false, code = 401 },
    unreachable = { catalog = false },
    incomplete = { catalog = true, received = true, cut = true, code = 200, books = 0, left = 1 },
    noFolder = { catalog = true, failure = "folder" },
    timeout = { catalog = true, received = true, late = true, code = 200, books = 1, left = 1 },
} do
    start({ start = true })
    outcome = case
    Clock.run(HOUR)
    check(name, 1, name)
    assert(released == 1, name .. " : Wi-Fi rendu")
end
start({ start = true })
duration = 40 * 60
Clock.run(HOUR)
check("gros livre : plus de quinze minutes", 1, "done")
assert(jobs[1].deadline and jobs[1].deadline < Clock.now - 40 * 60, "pas de nouveau livre après quinze minutes")
start({ start = true })
duration = 2 * HOUR
Clock.run(HOUR + 60)
check("une heure au plus", 1, "timeout")
start({ start = true })
outcome = "sans réseau"
Clock.run(HOUR)
check("sans réseau", 0, "noNetwork")
assert(connects == 1, "sans réseau, pas d'essais répétés")
start({ start = true })
can_connect = false
Clock.run(HOUR)
check("appareil qui ne sait pas allumer le Wi-Fi", 0, "wifiOff")

start({ start = true })
duration = 100
Clock.run(30)
Auto.yield()
assert(state.auto_last.result == "interrupted" and state.auto_due ~= true, "l'action manuelle passe devant")

-- Identifiants refusés : un essai par jour au plus, même aux réveils, jusqu'à la prochaine configuration.
start({ start = true, stop = true, hours = 1, since = Clock.now })
outcome = { catalog = false, code = 401 }
Clock.run(60)
check("premier refus", 1, "refused")
Clock.run(5 * HOUR)
Auto.onSuspend(); Clock.sleep(HOUR); Auto.onResume(); Clock.run(60)
check("après un refus", 1)
Clock.run(24 * HOUR)
check("nouvel essai le lendemain", 2, "refused")
Auto.forgetRefusal()
outcome = { books = 0, left = 0, catalog = true, received = true, code = 200, inventory = { received = 3, matched = 2, unknown = 1 }, unknown = { "a" } }
Clock.run(2 * HOUR)
assert(#jobs > 2 and state.auto_last.result == "done" and state.auto_refused == nil, "reconfigurée : les essais reprennent")
assert(state.inventory_last.unknown == 1 and state.inventory_last.absent == 1)

-- Historique : ce qui l'a déclenchée, le plus récent d'abord.
start({ start = true, stop = true, hours = 3, since = Clock.now })
Clock.run(60)
Clock.run(3 * HOUR)
connected = true
Clock.run(HOUR)
Auto.onSuspend(); Clock.run(10)
local history = state.sync_history
assert(#history == 3 and history[1].how == "stop" and history[2].how == "hours" and history[2].hours == 3 and history[3].how == "start")
assert(history[3].books == 1 and history[3].result == "done" and history[3].time > 0)
assert(jobs[1].news and not jobs[3].news, "nouvelle version jamais recherchée à l'extinction")

-- KOReader tué pendant une synchronisation : l'historique le dit au démarrage suivant.
start({ start = true }, { auto_last = { time = Clock.now } })
assert(state.sync_history[1].result == "interrupted" and state.auto_last.result == "interrupted")
start({ start = true })
Auto.hold()
Clock.run(60)
check("pendant une synchronisation manuelle", 0)
Auto.unhold()
Clock.run(60)
check("après la synchronisation manuelle", 1)
start({ start = true })
busy = true
Clock.run(60)
check("pendant un autre travail", 0)
busy = false
Clock.run(60)
check("après l'autre travail", 1)

print("synchronisation automatique : OK")
