-- Tests de ce que la fenêtre affiche : historique, nouvelle version, journal, essai de connexion. Depuis koreader :
-- luajit tests/news_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local answers, asked = {}, {}
package.loaded["elzevirnet"] = {
    basicAuth = function() return "Basic x" end,
    request = function(method, url, _, headers)
        table.insert(asked, method .. " " .. url)
        local answer = answers[url:match("^%w+://[^/]+(.*)$")] or {}
        assert(url:find("/api/health", 1, true) or headers.Authorization or headers["x-auth-key"])
        return answer[1], answer[2], {}
    end,
}
local release
package.loaded["elzevirupdate"] = { check = function() return release end, isNewer = function(a, b) return a > b end }
package.loaded["datastorage"] = {}
package.loaded["util"] = { diskUsage = function() return { available = 5 } end }
package.loaded["libs/libkoreader-lfs"] = { attributes = function(path) return path == "/livres" and "directory" or nil end }

local data = {}
local state = {
    readSetting = function(_, key) return data[key] end,
    saveSetting = function(_, key, value) data[key] = value end,
    nilOrTrue = function(_, key) return data[key] ~= false end,
    flush = function() end,
}
local now = 1000000
os.time = function() return now end

--- Historique

local History = require("elzevirhistory")
assert(#History.list(state) == 0 and not History.isAlert(History.list(state)[1]))
for i = 1, 25 do History.add(state, { time = i, how = "start", result = "done" }) end
assert(#History.list(state) == 20 and History.list(state)[1].time == 25)
History.add(state, { time = 26, how = "manual", result = "done" })
History.noteWifi(state)
assert(not History.isAlert(History.list(state)[1]) and History.isAlert(History.list(state)[2]), "Wi-Fi resté allumé : synchro automatique seule")
assert(History.isAlert{ result = "refused" } and not History.isAlert{ result = "noNetwork" } and not History.isAlert{ result = "interrupted" })
History.setInventory(state, { error = "x" }, 1)
assert(not History.inventory(state))
History.setInventory(state, { received = 5, matched = 3, unknown = 2 }, 2)
History.setAbsent(state, 1)
assert(History.inventory(state).absent == 1 and History.inventory(state).received == 5)

--- Nouvelle version : un essai par jour au plus

local News = require("elzevirnews")
local account = { address = "https://elzevir.example", username = "u", password = "p", server = { sync = true } }
local changes = 0
News.onChange(function() changes = changes + 1 end)
local job = News.due(state, "1.5.0")
assert(job.update and job.current == "1.5.0")
assert(News.due(state, "1.5.0"), "synchronisation arrêtée avant la recherche : à refaire")
local function run() News.store(state, News.run(job, account)) end
run() -- GitHub et le serveur ne répondent pas
assert(not News.due(state, "1.5.0") and not News.known(state, "1.5.0").checked, "un essai sans réponse compte")
now = now + 24 * 3600 - 1
assert(not News.due(state, "1.5.0"))
now = now + 1
assert(News.due(state, "1.5.0"), "même si l'essai précédent a échoué")
now = now - 24 * 3600 - 1
assert(News.due(state, "1.5.0"), "horloge reculée")
answers["/device/info"], release = { 200, { version = "1.5.0" } }, { version = "1.6.0", notes = "Neuf" }
changes = 0
run()
local known = News.known(state, "1.5.0")
assert(known.newer and known.version == "1.6.0" and known.notes == "Neuf" and known.server == "1.5.0" and known.checked == now)
assert(changes == 1 and News.announced(state, "1.5.0") == "1.6.0")
assert(not News.known(state, "1.6.0").newer and not News.announced(state, "1.6.0"), "installée : plus rien à signaler")

News.setEnabled(state, false)
assert(changes == 2 and not News.announced(state, "1.5.0") and News.known(state, "1.5.0").newer, "désactivée : rien n'est signalé")
now = now + 48 * 3600
job = News.due(state, "1.5.0")
assert(not job.update and not News.run(job, account).release, "désactivée : GitHub n'est pas interrogé")
run()
assert(not News.due(state, "1.5.0"))
News.setEnabled(state, true)
assert(News.announced(state, "1.5.0") == "1.6.0" and News.due(state, "1.5.0").update, "réactivée : cherche sans attendre demain")
job = News.due(state, "1.5.0")
run()
News.setEnabled(state, false)
News.setEnabled(state, true)
assert(not News.due(state, "1.5.0"), "déjà cherché aujourd'hui")
News.store(state, { server = nil })
assert(News.known(state, "1.5.0").server == "1.5.0")
News.forgetServer(state)
assert(not News.known(state, "1.5.0").server and News.due(state, "1.5.0"))
for _, old in ipairs{ { 404 }, { 200 }, { 200, { version = "<html>" } } } do
    answers["/device/info"] = old
    assert(not News.serverVersion(account), "ancien serveur")
end

--- Essai de connexion

local Check = require("elzevircheck")
local kosync = { custom_server = "https://elzevir.example/", username = "u", userkey = "k", auto_sync = true }
local function check(changes, dir)
    answers = { ["/api/health"] = { 200, { state = "OK" } }, ["/device/info"] = { 200, { version = "1.5.0" } }, ["/opds/recent"] = { 200 },
        ["/users/auth"] = { 200, { authorized = "OK" } } }
    for path, answer in pairs(changes or {}) do answers[path] = answer end
    asked = {}
    return Check.run{ account = account, dir = dir or "/livres", kosync = kosync }
end
local result = check()
assert(result.server.ok and result.server.version == "1.5.0" and result.credentials.ok and result.catalog.ok and result.folder.free == 5
    and result.progress.ok)
result = check({ ["/api/health"] = {} }, "/absent")
assert(result.server.cause == "unreachable" and not result.credentials and result.folder.cause == "missing" and #asked == 1)
assert(check({ ["/api/health"] = { 200 } }).server.cause == "notElzevir")
result = check({ ["/device/info"] = { 401 } })
assert(result.credentials.cause == "refused" and not result.catalog and #asked == 2, "un seul essai refusé")
result = check({ ["/device/info"] = { 404 }, ["/device/backups"] = { 200, {} } })
assert(result.credentials.ok and not result.server.version, "serveur antérieur à la 1.5.0")
assert(check({ ["/device/info"] = { 200 }, ["/device/backups"] = { 401 } }).credentials.cause == "refused")
assert(check({ ["/users/auth"] = { 401 } }).progress.cause == "refused")
account.server.sync, kosync.auto_sync = false, false
result = check()
assert(result.catalog.cause == "unticked" and result.progress.cause == "manual")
kosync.userkey = nil
assert(check().progress.cause == "notConfigured")

--- Journal

local Journal = require("elzevirjournal")
for line, expected in pairs{
    ["Authorization: Basic dTpw"] = "Authorization: Basic •••",
    ["accès elz_dev_AbC-9_x refusé"] = "accès ••• refusé",
    ["http://u:p@elzevir.example/x"] = "http://•••@elzevir.example/x",
    ["userkey = 0a1b, reste"] = "userkey = •••, reste",
    ["password: abc"] = "password: •••",
    ["mot secret-1 deux fois secret-1"] = "mot ••• deux fois •••",
    ["Livre « Le Secret » reçu"] = "Livre « Le Secret » reçu",
} do
    local shown = Journal.redact(line, { "secret-1" })
    assert(shown == expected, shown)
end
local path = os.tmpname()
local file = io.open(path, "w")
file:write("12/28/26-08:12:42 INFO  elzevir: premier\n12/28/26-08:12:43 WARN  autre: rien\n  pile elzevir.lua\n12/28/26-08:13:00 WARN  elzevir-sync: second\n")
file:close()
local messages = Journal.read(nil, path)
assert(#messages == 2 and messages[1].time == "28/12 08:13:00" and messages[1].text == "second" and messages[2].text == "premier")
os.remove(path)
assert(not Journal.read(nil, path))

print("historique, versions, essai et journal : OK")
