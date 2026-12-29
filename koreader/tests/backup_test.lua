-- Aller-retour sauvegarde et restauration des réglages du module. Depuis koreader : luajit tests/backup_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;tests/?.lua;" .. package.path
local Clock = require("clock")
local HOUR = 3600
local jobs

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for k, v in pairs(value) do result[k] = copy(v) end
    return result
end

local nothing = function() end
local device = {}
package.loaded["ui/uimanager"] = Clock.UIManager
package.loaded["device"] = device
package.loaded["logger"] = { info = nothing, warn = nothing }
package.loaded["libs/libkoreader-lfs"] = {
    attributes = function(path) return path == "/livres" and "directory" or nil end,
}
package.loaded["datastorage"] = {
    getDataDir = function() return "/absent" end,
    getSettingsDir = function() return "/absent/settings" end,
}
package.loaded["luasettings"], package.loaded["dump"], package.loaded["ffi/util"] = {}, nothing, {}
package.loaded["version"] = { getCurrentRevision = function() return "v2026.07.1" end }
package.loaded["json"] = { encode = copy, decode = copy }
package.loaded["util"] = { fixUtf8 = function(text) return text end }
package.loaded["elzevirlang"] = { t = function(key) return key end }
local simple = false
package.loaded["elzevirmenu"] = {
    CONTEXTS = {},
    isEnabled = function() return simple end,
    enable = function() simple = true return true end,
    disable = function() simple = false return true end,
    userFile = nothing,
}
package.loaded["elzevirdevice"] = { fields = function() return {} end }
package.loaded["elzevirlibrary"] = { refresh = nothing, updateCards = nothing }
package.loaded["elzevirdownload"] = { run = function(job) return job end, cleanUp = nothing }
package.loaded["elzevirnews"] = { due = function() return { current = "1" } end, store = function() end }
package.loaded["elzevirwindow"] = { refresh = function() end }
package.loaded["elzevirfonts"] = { register = nothing }
package.loaded["elzevirtask"] = {
    isActive = function() return false end,
    run = function(func, callback)
        table.insert(jobs, func())
        local function done() callback({ catalog = true, received = true }) end
        Clock.UIManager:scheduleIn(2, done)
        return function() Clock.UIManager:unschedule(done) end
    end,
}
package.loaded["elzevirwifi"] = {
    isConnected = function() return true end,
    isBusy = function() return false end,
    release = function(callback) callback(true) end,
    closeOnExit = nothing,
}
package.loaded["elzevirsite"] = { options = function() return {} end, receive = function() return false end }
_G.G_reader_settings = { data = {} }

-- KOReader démarre avec les réglages `data` du module.
local Backup, state, data
local function start(saved)
    Clock.tasks, jobs, data = {}, {}, saved
    device.exit = nothing
    state = {
        readSetting = function(_, key) return data[key] end,
        saveSetting = function(_, key, value) data[key] = value end,
        delSetting = function(_, key) data[key] = nil end,
        hasNot = function(_, key) return data[key] == nil end,
        isTrue = function(_, key) return data[key] == true end,
        nilOrTrue = function(_, key) return data[key] ~= false end,
        flush = nothing,
    }
    package.loaded["elzevirauto"], package.loaded["elzevirbackup"] = nil, nil
    Backup = require("elzevirbackup")
    require("elzevirauto").attach({
        state = state,
        ui = { opds = { opds_settings = { sync_dir = "/livres" } } },
        account = function() return { server = {} } end,
    })
end

local function backup(saved)
    start(saved)
    return copy((Backup.create(state)))
end

-- Restaure `document` sur une liseuse aux réglages `saved`, puis redémarre KOReader.
local function restore(document, saved)
    start(saved)
    local plan = assert(Backup.parse(copy(document)), "sauvegarde illisible")
    assert(#Backup.apply(plan, state) == 0)
    device.exit()
    start(copy(data))
end

local document = backup({
    auto_sync = { start = true, stop = false, hours = 6, since = 5 },
    auto_due = true, auto_last = { time = 7, result = "done" }, device_id = "0123",
})
local sent = document.files["settings/elzevir"]
assert(sent.auto_sync.start == true and sent.auto_sync.stop == false and sent.auto_sync.hours == 6)
assert(sent.auto_sync.since == nil and sent.auto_due == nil and sent.auto_last == nil and sent.device_id == nil,
    "l'état interne n'est pas sauvegardé")

-- Liseuse neuve : la synchronisation part au démarrage, puis toutes les six heures.
restore(document, {})
assert(data.auto_sync.start == true and data.auto_sync.stop == false and data.auto_sync.hours == 6)
assert(data.auto_sync.since == Clock.now, "le premier délai part de la restauration")
Clock.run(60)
assert(#jobs == 1, "à l'allumage")
Clock.run(6 * HOUR + 60)
assert(#jobs == 2, "à l'échéance")

-- Intervalle seul : rien avant la première échéance, sans redémarrage non plus.
local hourly = backup({ auto_sync = { hours = 3 } })
restore(hourly, {})
Clock.run(3 * HOUR - 60)
assert(#jobs == 0, "avant l'échéance")
Clock.run(120)
assert(#jobs == 1, "à l'échéance")
start({ auto_sync = { hours = 24, since = Clock.now } })
Backup.apply(Backup.parse(copy(hourly)), state)
Clock.run(3 * HOUR + 60)
assert(#jobs == 1, "le minuteur suit le nouvel intervalle")

-- Tout était désactivé, même sans y avoir jamais touché : tout s'arrête ici aussi.
local last = { time = Clock.now - HOUR, result = "done" }
restore(backup({}), { auto_sync = { start = true, stop = true, hours = 1, since = 0 }, auto_due = true, auto_last = last })
Clock.run(48 * HOUR)
assert(#jobs == 0 and data.auto_due == false and #Clock.tasks == 0, "plus rien ne tourne")
assert(data.auto_last.time == last.time, "l'historique de cette liseuse reste")

-- Synchronisation en cours au moment où la restauration désactive tout.
start({ auto_sync = { start = true } })
Clock.run(10)
assert(#jobs == 1 and data.auto_last.result == nil, "en cours")
Backup.apply(Backup.parse({ format = 1, files = { ["settings/elzevir"] = {
    simple_mode = false, auto_sync = { start = false, stop = false, hours = 0 },
} } }), state)
device.exit()
assert(not data.auto_due, "rien à rattraper")

-- Valeurs inacceptables : celles de la liseuse restent, état interne compris.
local forged = copy(document)
forged.files["settings/elzevir"] = {
    simple_mode = true, auto_due = true, auto_last = { time = 1 },
    auto_sync = { start = "oui", stop = true, hours = 0.001, since = 1e12, autre = { 1 } },
}
restore(forged, { auto_sync = { start = false, hours = 12, since = 42 } })
assert(data.auto_sync.start == false and data.auto_sync.stop == true and data.auto_sync.hours == 12)
assert(data.auto_sync.since == 42 and data.auto_sync.autre == nil and data.auto_last == nil)

-- Sauvegarde d'avant la 1.4.3 : les options d'ici restent.
local old = copy(document)
old.files["settings/elzevir"].auto_sync = nil
restore(old, { auto_sync = { hours = 12, since = 42 } })
assert(data.auto_sync.hours == 12 and data.auto_sync.since == 42)

-- Geste des barres : ce qu'il faisait avant suit la sauvegarde ; celle d'une version antérieure n'y touche pas.
local gesture = { name = "tap_top_left_corner", previous = { toggle_bookmark = true } }
restore(backup({ bars_gesture = gesture }), {})
assert(data.bars_gesture.name == gesture.name and data.bars_gesture.previous.toggle_bookmark == true)
restore(document, { bars_gesture = gesture })
assert(data.bars_gesture.name == gesture.name)

print("sauvegarde et restauration : OK")
