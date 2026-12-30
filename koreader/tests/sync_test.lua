-- Tests de « Synchroniser maintenant » : avancement, bilan, interruption. Depuis koreader : luajit tests/sync_test.lua
-- Le travail lui-même est vérifié dans download_test.lua.
package.path = "plugins/elzevir.koplugin/?.lua;tests/?.lua;" .. package.path
local Clock = require("clock")
local nothing = function() end

local events, dialogs, windows, job, finish, progress, removed
local function log(text) table.insert(events, text) end

local UIManager = Clock.UIManager
UIManager.show = function(_, info) log("« " .. info.text .. " »") end
package.loaded["ui/uimanager"] = UIManager
package.loaded["ui/widget/infomessage"] = { new = function(_, options) return options end }
package.loaded["datastorage"] = { getSettingsDir = function() return "/reglages" end }
package.loaded["pluginloader"] = {}
package.loaded["libs/libkoreader-lfs"] = { attributes = function(path, what)
    if what == "size" then return path == "/l/.part" and 50 or nil end
    return path == "/l" and "directory" or nil
end }
package.loaded["logger"] = { info = nothing, warn = function(...) error(table.concat({ ... }, " ")) end }
package.loaded["util"] = { getFriendlySize = tostring }
package.loaded["elzevirlang"] = { t = function(key, params)
    return key .. (params and params.count and ":" .. params.count or params and params.number and ":" .. params.number or "")
end }
package.loaded["elzevirconnect"] = { run = function(callback) callback() end }
package.loaded["elzevirauto"] = { yield = nothing, hold = function() log("auto retenue") end, unhold = function() log("auto rendue") end,
    forgetRefusal = function() log("refus oublié") end }
package.loaded["elzevirlibrary"] = { refresh = function() log("bibliothèque") end, updateCards = function() log("fiches") end }
package.loaded["elzevirinventory"] = { cancel = function() log("inventaire annulé") end }
package.loaded["elzevirhome"] = {}
package.loaded["elzevirreading"] = { cancel = function() log("journal annulé") end }
package.loaded["elzevirsite"] = { options = function() return {} end, receive = function() return false end }
package.loaded["elzevirdevice"] = { fields = function() return {} end }
package.loaded["elzevirfonts"] = { register = function() return true end }
package.loaded["elzevirnews"] = { due = function() return { current = "1" } end, store = function(_, news) log("version " .. tostring(news)) end }
package.loaded["elzevirnet"] = { explainCertificate = function(cause) return "certificat " .. cause end }
package.loaded["elzevirwindow"] = { refresh = function() windows = windows + 1 end }
package.loaded["elzevirdownload"] = { readProgress = function() return progress end, cleanUp = function(dir) log("ménage " .. dir) end }
package.loaded["elzevirtask"] = { run = function(_, callback)
    finish = callback
    return function() log("arrêté") end
end }
local Dialog = {}
Dialog.show = function(options)
    options.change = function(self, changes) for key, value in pairs(changes) do self[key] = value end log("avancement") end
    options.close = function(self) self.closed = true end
    table.insert(dialogs, options)
    return options
end
Dialog.message = function(text, title) return Dialog.show{ title = title, text = text, buttons = {} } end
Dialog.confirm = function(options) return Dialog.show(options) end
Dialog.restartNow = nothing
package.loaded["elzevirdialog"] = Dialog
os.remove = function(path) removed[path] = true end

local ELZEVIR, OTHER, IDLE = { url = "e", sync = true }, { url = "o", sync = true }, { url = "i" }
local settings, account, opds, opened = {}, nil, nil, nil
local state = {
    readSetting = function(_, key) return settings[key] end,
    saveSetting = function(_, key, value) settings[key] = value end,
    nilOrTrue = function(_, key) return settings[key] ~= false end,
    flush = nothing,
}
package.loaded["opdsbrowser"] = { fillPendingSyncs = nothing, downloadFile = nothing }
local Sync = require("elzevirsync")
local Download = package.loaded["elzevirdownload"]
Download.run = function(options) job = options end

local function begin(sync_dir)
    Clock.tasks, events, dialogs, windows, removed, progress, finish, opened = {}, {}, {}, 0, {}, nil, nil, nil
    opds = { loadSettings = nothing, servers = { ELZEVIR, OTHER, IDLE }, opds_settings = { sync_dir = sync_dir or "/l" },
        pending_syncs = { { catalog = "o", file = "vieux" }, { catalog = "i", file = "autre" } } }
    package.loaded["apps/filemanager/filemanager"] = { instance = { opds = opds, elzevir = {
        state = state, version = "1",
        account = function() return account end,
        sendInventoryQuietly = function() log("inventaire") end,
        openSettings = function(_, page) opened = page end,
        importBooks = function() opened = "envoi" end,
        offerSetup = function() opened = "association" end,
    } } }
    Sync.execute()
end
local function result(changes)
    local outcome = { books = 1, titles = { "Phare" }, left = 0, catalog = true, received = true, code = 200, unread = {}, pending = {}, last_downloads = {},
        inventory = { received = 5, matched = 4, unknown = 1 }, unknown = { "x" }, news = "neuve" }
    for key, value in pairs(changes or {}) do outcome[key] = value end
    return outcome
end
local function has(text) return (table.concat(events, ", ")):find(text, 1, true) ~= nil end
local function last() return dialogs[#dialogs] end
local function button(label)
    for _, item in ipairs(last().buttons) do if item.label == label then return item end end
end

-- Déroulement normal.
account = { server = ELZEVIR }
begin()
assert(has("inventaire annulé, journal annulé, auto retenue"))
assert(#opds.pending_syncs == 1 and opds.pending_syncs[1].file == "autre", "liste relue pour les catalogues cochés")
assert(last().title == "sync.running" and last().dismissable == false and button("button.interrupt"))
Clock.run(2)
assert(last().text == "sync.listing", "rien de noté encore")
progress = { number = 2, total = 4, title = "Phare", books = 1, size = 100, part = "/l/.part" }
Clock.run(1)
assert(last().text == "sync.book:2\nPhare\n100" and last().progress == 0.375, "un livre arrivé, la moitié du suivant")
events = {}
Clock.run(5)
assert(#events == 0, "écran redessiné seulement si l'avancement a changé")
progress = { number = 4, total = 4, title = "Fin", books = 4, size = 0, after = true }
Clock.run(5)
assert(has("bibliothèque") and last().text == "sync.after" and button("button.hide") and not button("button.interrupt"))
events = {}
finish(result{ last_downloads = { e = "dernier" }, pending = { { file = "z" } } })
assert(dialogs[1].closed and last().title == "sync.done" and not has("bibliothèque"), "bibliothèque déjà à jour")
assert(last().text == "sync.received:1\n• Phare" and not last().after, "titre du livre reçu")
assert(#last().lines == 3 and last().lines[1][1] == "sync.onDevice" and last().lines[3][1] == "sync.unknown" and last().lines[3][2] == "1",
    "aucune ligne à zéro")
button("sync.sendBooks").callback()
assert(opened == "envoi" and has("version neuve") and has("refus oublié") and has("auto rendue"))
assert(ELZEVIR.last_download == "dernier" and #opds.pending_syncs == 2 and opds.updated)
assert(settings.sync_history[1].how == "manual" and settings.sync_history[1].result == "done" and settings.inventory_last.absent == 1)
assert(windows == 1 and #Clock.tasks == 0 and removed["/reglages/elzevir-avancement.txt"])

-- Beaucoup de livres, puis aucun.
local many = {}
for i = 1, 11 do many[i] = "Livre " .. i end
begin()
finish(result{ books = 11, titles = many, left = 2 })
assert(last().text:find("• Livre 8\nlist.more:3$") and not last().text:find("Livre 9") and last().lines[1][1] == "sync.left")
begin()
finish(result{ books = 0, titles = {}, inventory = { received = 0, matched = 0, unknown = 0 }, unknown = {} })
assert(last().text == "sync.noNewBook" and #last().lines == 0)

-- Livre ignoré : l'envoi n'est pas proposé.
settings.ignored_books = { x = true }
begin()
finish(result())
assert(not button("sync.sendBooks"))

-- Résumé désactivé : une ligne si tout va bien, le bilan entier sinon.
settings.sync_summary = false
begin()
finish(result{ books = 0 })
assert(#dialogs == 1 and has("« sync.upToDate »"))
begin()
finish(result{ open_book = true })
assert(last().title == "sync.done" and last().after == "sync.openBook")
begin()
finish(result{ cut = true, left = 1 })
assert(last().title == "sync.incomplete")
settings.sync_summary = nil

-- Masquée : le bilan ne s'affiche que s'il y a un problème.
local function hide()
    begin()
    progress = { number = 1, total = 1, title = "a", books = 1, size = 0, after = true }
    Clock.run(1)
    button("button.hide").callback()
end
hide()
finish(result())
assert(#dialogs == 1)
hide()
finish(result{ code = 401, received = false })
assert(last().title == "sync.refusedTitle")
button("setup.repair").callback()
assert(opened == "account" and settings.sync_history[1].result == "refused")

-- Échecs.
begin()
finish(result{ books = 0, catalog = false, received = false, code = false, inventory = false })
assert(last().title == "sync.unreachableTitle")
button("test.title").callback()
assert(opened == "test")
begin()
finish(result{ books = 0, catalog = false, received = false, code = false, inventory = false, certificate = "date" })
assert(last().title == "certificate.title" and last().text == "certificat date" and settings.sync_history[1].result == "untrusted")
button("page.account").callback()
assert(opened == "account")
begin()
finish(nil)
assert(last().text == "sync.failed" and settings.sync_history[1].result == "crashed" and has("ménage /l"))
begin()
finish(result{ fonts = { added = {}, removed = 2, failed = 0, refused = { "Plume" } } })
assert(last().after == "fonts.refused\n\nfonts.restart" and button("button.restart").primary)

-- Interruption : le fichier entamé d'un autre catalogue est supprimé, l'inventaire part quand même.
begin()
progress = { number = 2, total = 3, title = "b", books = 1, size = 0, part = "/l/b", other = "/l/b" }
Clock.run(1)
local stop = button("button.interrupt").callback
stop()
assert(has("arrêté") and removed["/l/b"] and has("inventaire") and has("auto rendue") and last().title == "sync.interrupted")
assert(settings.sync_history[1].result == "interrupted" and settings.sync_history[1].books == 1 and settings.sync_history[1].left == 2)
local count = #dialogs
stop()
Clock.run(5)
assert(#dialogs == count, "une seule fois")

-- Rien à synchroniser.
begin("/absent")
assert(not finish and last().text == "sync.noFolder")
last().on_ok()
assert(opened == "folder")
ELZEVIR.sync, OTHER.sync = false, false
begin()
assert(not finish and last().text == "sync.noCatalog")
last().on_ok()
assert(opened == "account", "associer de nouveau réactive la réception")
account = nil
begin()
assert(not finish and opened == "association")

print("synchroniser maintenant : OK")
