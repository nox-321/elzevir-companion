-- Tests de l'association par code et des adresses. Depuis koreader : luajit tests/pair_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;tests/?.lua;" .. package.path
local Clock = require("clock")
package.loaded["ui/uimanager"] = Clock.UIManager
local requests, answer, late = {}, nil, nil
package.loaded["json"] = { encode = function(value) return value end }
package.loaded["elzevirnet"] = { request = function(method, url, payload)
    table.insert(requests, { method .. " " .. url, payload })
    return answer[1], answer[2], answer[3] or {}
end }
package.loaded["elzevirtask"] = { run = function(func, callback)
    local result, cancelled = func(), false
    Clock.UIManager:scheduleIn(late or 0, function() if not cancelled then callback(result) end end)
    return function() cancelled = true end
end }
package.loaded["elzevirhttps"] = { call = function(_url, func) return nil, pcall(func) end } -- voir https_test.lua
local Pair = require("elzevirpair")

local changes, access, pair
local function begin(first)
    Clock.tasks, requests, changes, access, answer, late = {}, {}, 0, nil, first, nil
    pair = Pair.start("https://elzevir.example", { device_id = "0a", name = "Salon", model = "InkPad 4", extra = 1 },
        function() changes = changes + 1 end, function(received) assert(not access, "une seule fois") access = received end)
    Clock.run(1)
end
local CODE = { 201, { code = "K7M4PX", poll_token = "elz_poll_x", expires_in = 600, interval = 5 } }
local PENDING, CONFIRMED = { 202, { status = "pending" } }, { 200, { username = "camille", token = "elz_dev_a-B_9" } }

begin(CODE)
assert(pair.status == "waiting" and Pair.display(pair.code) == "K7M 4PX" and pair:minutesLeft() == 10 and changes == 1)
assert(requests[1][1] == "POST https://elzevir.example/device/pair" and requests[1][2].name == "Salon" and not requests[1][2].extra)
answer = PENDING
Clock.run(60)
assert(pair:minutesLeft() == 9 and changes == 3, "redessinée une fois par minute")
answer = {} -- coupure : on continue
Clock.run(30)
assert(pair.status == "waiting")
local before = #requests
answer = { 429, {}, { ["retry-after"] = "60" } }
Clock.run(50)
assert(#requests <= before + 1, "attend le délai demandé")
answer = CONFIRMED
Clock.run(60)
assert(access.username == "camille" and access.token == "elz_dev_a-B_9" and not pair.poll_token)
before = #requests
Clock.run(600)
assert(#requests == before, "plus rien n'est demandé")

-- Expiré : dit par le serveur, ou par l'horloge.
begin(CODE)
answer = { 410, { error = "x" } }
Clock.run(10)
assert(pair.status == "expired" and not access)
begin(CODE)
answer = {}
Clock.run(620)
assert(pair.status == "expired" and #Clock.tasks == 0)

-- Page quittée : rien de plus, mais une réponse en route n'est pas perdue.
begin(CODE)
answer, before = PENDING, changes
pair:stop()
Clock.run(60)
assert(#requests == 1 and changes == before)
begin(CODE)
answer, late = CONFIRMED, 20
Clock.run(10)
pair:stop()
Clock.run(60)
assert(access and access.token == "elz_dev_a-B_9")

-- Accès inutilisable : refusé.
begin(CODE)
answer = { 200, { username = "camille", token = "a b" } }
Clock.run(10)
assert(not access and pair.status == "waiting")

for cause, refusal in pairs{ unreachable = {}, untrusted = { nil, nil, { certificate = "name" } }, forbidden = { 403, {} }, tooOld = { 404 }, tooMany = { 429, {}, { ["retry-after"] = "121" } },
        busy = { 503, {} }, status = { 500 } } do
    begin(refusal)
    assert(pair.status == "failed" and pair.cause == cause, cause)
    if cause == "tooMany" then assert(pair.minutes == 3) end
end
begin({ 200 })
assert(pair.cause == "tooOld", "page du site")
begin({ 201, { code = "<b>", poll_token = "x" } })
assert(pair.status == "failed")

--- Adresses et compte

for _, name in ipairs{ "device", "luasettings", "dump", "apps/filemanager/filemanagerutil", "libs/libkoreader-lfs", "logger", "ffi/sha2",
        "elzevirauto", "elzevirdialog", "elzevirhome", "elzevirdevice", "elzevirnews", "elzevirlang" } do
    package.loaded[name] = {}
end
package.loaded["util"] = { trim = function(text) return (text:gsub("^%s+", ""):gsub("%s+$", "")) end }
local Setup = require("elzevirsetup")
for input, expected in pairs{ [" elzevir.example/ "] = "https://elzevir.example", ["HTTP://10.0.0.2:3000"] = "http://10.0.0.2:3000",
        ["https://elzevir.example/sous//"] = "https://elzevir.example/sous" } do
    assert(Setup.normalizeAddress(input) == expected, input)
end
for _, input in ipairs{ "", "ftp://x", "https://u:p@x", "https://x/?a", "x y", "https:///x" } do
    assert(not Setup.normalizeAddress(input), input)
end
assert(Setup.hostOf("https://elzevir.example") == "elzevir.example" and Setup.hostOf("http://x") == "http://x")
local ours = { title = "Elzevir", url = "https://elzevir.example/opds/recent", username = "u", password = "elz_dev_x" }
local account = Setup.findAccount{ { title = "Autre", url = "https://a/opds/recent", username = "u", password = "p" }, { url = "https://b/opds" }, ours }
assert(account.server == ours and account.address == "https://elzevir.example" and Setup.isPaired(account))
assert(not Setup.findAccount{ { title = "Elzevir", url = ours.url, username = "u", password = "" } } and not Setup.findAccount(nil))

--- Après l'association : la suite est proposée

local shown, done, home = nil, {}, "absent"
package.loaded["elzevirdialog"].show = function(options) shown = options end
package.loaded["elzevirhome"].state = function() return home end
package.loaded["elzevirlang"].t = function(key) return key end
package.loaded["elzevirauto"].forgetRefusal = function() end
package.loaded["elzevirnews"].forgetServer = function() end
package.loaded["libs/libkoreader-lfs"].attributes = function() return "directory" end
package.loaded["device"].hasSeamlessWifiToggle = function() return false end
package.loaded["ffi/sha2"].md5 = function(text) return text end
package.loaded["KOSyncQueue"] = { clear = function() end }
package.loaded["elzevirsetup"] = nil
local writable = true
local saved = {}
package.loaded["dump"] = function() return writable and "même" or tostring({}) end
package.loaded["luasettings"].open = function() end
Setup = require("elzevirsetup")
local real_dofile = dofile
dofile = function() return {} end -- luacheck: ignore
local function settings() return { data = saved, file = "x", flush = function() end, saveSetting = function() end, readSetting = function() return {} end } end
local function pairWith()
    done, shown = {}, nil
    local plugin = { kosync_class = { settings_obj = settings() }, ui = { opds = { loadSettings = function() end, servers = {}, pending_syncs = {},
        opds_settings = { sync_dir = "/l" }, settings = settings(), settings_file = "x" } },
        synchronize = function() table.insert(done, "synchro") end, addToHome = function(_, offer) table.insert(done, "accueil " .. tostring(offer)) end }
    local complete = Setup.withAccess(plugin, { address = "https://e", username = "u", password = "elz_dev_x" })
    local labels = {}
    for _, item in ipairs(shown.buttons) do
        table.insert(labels, item.label)
        if item.callback then item.callback() end
    end
    return complete, table.concat(labels, " "), table.concat(done, ", ")
end
local complete, labels, calls = pairWith()
assert(complete and shown.title == "setup.done" and labels == "menu.sync home.add button.close" and calls == "synchro, accueil true")
home = "present"
complete, labels = pairWith()
assert(complete and labels == "menu.sync button.close" and shown.buttons[1].primary and shown.buttons[2].cancel)
writable = false
complete, labels = pairWith()
assert(not complete and shown.title == "setup.incomplete" and labels == "button.close" and shown.buttons[1].primary)
dofile = real_dofile -- luacheck: ignore

print("association par code : OK")
