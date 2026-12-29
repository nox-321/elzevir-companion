-- Tests de ce qui vient du site : étagères dans les collections, livres lus, notes. Depuis koreader : luajit tests/site_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local failures = 0
local function check(label, condition)
    if not condition then
        failures = failures + 1
        print("ÉCHEC : " .. label)
    end
end

--- Faux KOReader

local files, saved, warnings = {}, {}, 0 -- chemins présents ; fichiers de réglages
local function copy(value)
    if type(value) ~= "table" then return value end
    local new = {}
    for k, v in pairs(value) do new[k] = copy(v) end
    return new
end
local function equals(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do if not equals(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end
package.loaded["datastorage"] = { getSettingsDir = function() return "/s" end }
package.loaded["luasettings"] = { open = function(_self, path)
    local data = copy(saved[path] or {})
    return { readSetting = function(_, key) return data[key] end, saveSetting = function(_, key, value) data[key] = value end,
        flush = function() saved[path] = copy(data) end }
end }
local stored_lists, woken = nil, 0
package.loaded["elzevirannotations"] = { results = function() return {} end, wake = function() woken = woken + 1 end,
    store = function(reported, lists) stored_lists = { reported, lists } end }
package.loaded["json"] = { encode = function(value) return value end }
package.loaded["ffi/util"] = { realpath = function(path) return files[path] and path or nil end }
package.loaded["util"] = { tableDeepCopy = copy, tableEquals = equals }
package.loaded["logger"] = { info = function() end, warn = function(...) warnings = warnings + 1 end }

local C = { coll = { favorites = {} }, coll_settings = { favorites = { order = 1 } }, writes = 0 }
package.loaded["readcollection"] = C
function C:addCollection(name) self.coll[name], self.coll_settings[name] = {}, { order = 9 } end
function C:renameCollection(old, new)
    self.coll[new], self.coll_settings[new], self.coll[old], self.coll_settings[old] = self.coll[old], self.coll_settings[old], nil, nil
end
function C:removeCollection(name) self.coll[name], self.coll_settings[name] = nil, nil end
function C:addItem(file, name)
    local count = 0
    for _ in pairs(self.coll[name]) do count = count + 1 end
    self.coll[name][file] = { file = file, order = count + 1 }
end
function C:removeItem(file, name, no_write) assert(no_write) self.coll[name][file] = nil end
function C:getOrderedCollection(name)
    local list = {}
    for _, item in pairs(self.coll[name]) do table.insert(list, item) end
    table.sort(list, function(a, b) return a.order < b.order end)
    return list
end
function C:updateCollectionOrder(name, list) for i, item in ipairs(list) do self.coll[name][item.file].order = i end end
function C:write() self.writes = self.writes + 1 end

local sidecars, stored, cached = {}, {}, {}
package.loaded["elzevirhighlights"] = { findSidecar = function(path) return sidecars[path] ~= nil and path or nil end }
package.loaded["docsettings"] = { openSettingsFile = function(path) return { data = copy(sidecars[path]) } end }
package.loaded["apps/filemanager/filemanagerutil"] = { saveSummary = function(path, summary)
    table.insert(stored, path)
    summary.modified = os.date("%Y-%m-%d")
    sidecars[path] = sidecars[path] or {}
    sidecars[path].summary = summary
end }
package.loaded["ui/widget/booklist"] = { setBookInfoCacheProperty = function(path, name, value) cached[path .. name] = value end,
    resetBookInfoCache = function() end }

local answers, asked = {}, {}
package.loaded["elzevirnet"] = { basicAuth = function() return "x" end, request = function(_method, url, body)
    url = url:gsub("^https://e", "")
    table.insert(asked, url)
    asked.body = body or asked.body
    local answer = answers[url:match("^[^?]+")] or {}
    return answer[1], answer[2]
end }

local Collections, Marks, Site = require("elzevircollections"), require("elzevirmarks"), require("elzevirsite")

--- Collections

local function shelf(id, name, ...)
    local books = {}
    for _, md5 in ipairs{ ... } do table.insert(books, { md5 = md5, paths = { "/l/" .. md5 } }) end
    return { id = id, name = name, books = books }
end
local function show(name)
    if not C.coll[name] then return "absente" end
    local names = {}
    for _, item in ipairs(C:getOrderedCollection(name)) do table.insert(names, (item.file:gsub("^/l/", ""))) end
    return table.concat(names, " ")
end
for _, name in ipairs{ "a", "b", "c", "d", "perso" } do files["/l/" .. name] = true end

check("créée, dans l'ordre", Collections.apply({ shelf(1, "Vacances", "b", "a"), shelf(2, "Vide") }, "compte") == true and show("Vacances") == "b a")
check("pas de collection vide", show("Vide") == "absente")
local writes = C.writes
check("rien de neuf : rien d'écrit", Collections.apply({ shelf(1, "Vacances", "b", "a") }, "compte") == false and C.writes == writes)
C:addItem("/l/perso", "Vacances")
C:removeItem("/l/a", "Vacances", true)
Collections.apply({ shelf(1, "Vacances", "b", "a", "c") }, "compte")
check("ajout de l'utilisateur gardé, retrait respecté", show("Vacances") == "b c perso")
Collections.apply({ shelf(1, "Vacances", "c", "b", "a") }, "compte")
check("nouvel ordre", show("Vacances") == "c b perso")
Collections.apply({ shelf(1, "Vacances", "c", "a") }, "compte")
check("retiré du site", show("Vacances") == "c perso")
C.coll["Été"], C.coll_settings["Été"] = {}, { order = 5 }
Collections.apply({ shelf(1, "Été", "c", "a") }, "compte")
check("renommée sans toucher à celle de l'utilisateur", show("Été (Elzevir)") == "c perso" and show("Été") == "" and show("Vacances") == "absente")
C:renameCollection("Été (Elzevir)", "À moi")
Collections.apply({ shelf(1, "Été", "c", "b") }, "compte")
check("renommée ici : nom gardé, contenu suivi", show("À moi") == "c b perso")
C.coll_settings["À moi"].collate = "title"
writes = C.writes
Collections.apply({ shelf(1, "Été", "b", "c") }, "compte")
check("tri de l'utilisateur gardé", C.writes == writes)
C.coll["À moi"]["/l/c"], C.coll["À moi"]["/l/c2"], files["/l/c2"], files["/l/c"] = nil, { file = "/l/c2", order = 1 }, true, nil
local moved = shelf(1, "Été", "b")
table.insert(moved.books, { md5 = "c", paths = { "/l/c2" } })
Collections.apply({ moved }, "compte")
Collections.apply({ shelf(1, "Été", "b") }, "compte")
check("livre déplacé par KOReader : toujours à nous", C.coll["À moi"]["/l/c2"] == nil)
Collections.apply({}, "compte")
check("étagère supprimée : les livres de l'utilisateur restent", show("À moi") == "perso" and C.coll_settings["À moi"].elzevir == nil)
Collections.apply({ shelf(3, "favorites", "a"), shelf(4, "Deux", "a", "b") }, "compte")
check("nom des favoris", show("favorites (Elzevir)") == "a" and show("favorites") == "")
C:removeCollection("Deux")
Collections.apply({ shelf(4, "Deux", "a", "b", "d") }, "compte")
check("effacée ici : pas refaite ; supprimée du site : effacée", show("Deux") == "absente" and show("favorites (Elzevir)") == "absente")
Collections.forget()
Collections.apply({ shelf(4, "Deux", "a") }, "compte")
check("réactivée : refaite", show("Deux") == "a")
check("fenêtre ouverte : plus tard", Collections.apply({}, "compte", { collections = { coll_list = {} } }) == nil and show("Deux") == "a")
Collections.apply({ shelf(4, "Autre", "b") }, "autre compte")
check("autre compte", show("Deux") == "absente" and show("Autre") == "b")
saved["/s/elzevir-etageres.lua"] = nil
Collections.apply({ shelf(4, "Autre", "b") }, "autre compte")
Collections.apply({ shelf(4, "Autre", "a") }, "autre compte")
check("collection restaurée sans son suivi : reprise", show("Autre") == "a")
Collections.apply({ shelf(4, "Autre", "b") }, "autre compte")
local twins = { id = 4, name = "Autre", books = { { md5 = "b", paths = { "/l/a", "/l/b" } } } }
Collections.apply({ twins }, "autre compte")
check("deux copies : une seule entrée, la même", show("Autre") == "b")

--- Livres lus et notes

local DAY = 24 * 3600
local NOW = os.time{ year = 2026, month = 3, day = 10, hour = 12 }
local function merged(summary, mark, applied)
    local changes = Marks.merge(summary, mark, applied)
    return tostring(changes.status) .. "|" .. tostring(changes.rating)
end
local function on(day, status) return { status = status, modified = ("2026-03-%02d"):format(day) } end
check("lu : jamais ouvert, commencé avant", merged({}, { read_at = NOW }) == "complete|nil" and merged(on(9, "abandoned"), { read_at = NOW }) == "complete|nil")
check("lu le même jour : seulement s'il est en cours", merged(on(10, "reading"), { read_at = NOW }) == "complete|nil"
    and merged(on(10, "abandoned"), { read_at = NOW }) == "nil|nil")
check("changé ici depuis", merged(on(11, "reading"), { read_at = NOW }) == "nil|nil")
check("déjà lu, déjà reporté", merged(on(1, "complete"), { read_at = NOW }) == "nil|nil" and merged(on(1, "reading"), { read_at = NOW }, NOW) == "nil|nil")
check("nouveau marquage", merged(on(9, "reading"), { read_at = NOW }, NOW - DAY) == "complete|nil")
check("note", merged({}, { rating = { set = 4 } }) == "nil|4" and merged({ rating = 2 }, { rating = { set = 4, was = 2 } }) == "nil|4")
check("note changée ici", merged({ rating = 3 }, { rating = { set = 4, was = 2 } }) == "nil|nil" and merged({ rating = 3 }, { rating = { set = 4 } }) == "nil|nil")
local erased = { rating = 3, note = "avis" }
check("note effacée sur le site, avis gardé", merged(erased, { rating = { was = 3 } }) == "nil|0" and erased.rating == nil and erased.note == "avis")

local function mark(values, md5, ...)
    values.files = { { md5 = md5, paths = { ... } } }
    return { values }
end
sidecars = { ["/l/a"] = { summary = { status = "reading", modified = "2026-03-01", note = "avis" }, autre = 1 }, ["/l/b"] = {} }
check("reporté", Marks.apply(mark({ read_at = NOW }, "a", "/l/a")) == true and sidecars["/l/a"].summary.status == "complete"
    and sidecars["/l/a"].summary.note == "avis" and cached["/l/astatus"] == "complete")
sidecars["/l/a"].summary.status = "reading"
check("une seule fois", Marks.apply(mark({ read_at = NOW }, "a", "/l/a")) == false and sidecars["/l/a"].summary.status == "reading")
stored = {}
check("fiche illisible : rien, et à revoir", Marks.apply(mark({ read_at = NOW }, "b", "/l/b")) == false and #stored == 0
    and saved["/s/elzevir-marques.lua"].read.b == nil)
check("jamais ouvert", Marks.apply(mark({ read_at = NOW }, "c", "/l/d")) == true and sidecars["/l/d"].summary.status == "complete")
local open = { summary = { status = "reading", rating = 1 } }
files["/l/ouvert"] = true
package.loaded["apps/reader/readerui"] = { instance = { document = { file = "/l/ouvert" }, doc_settings = {
    readSetting = function(_, key) return open[key] end, saveSetting = function(_, key, value) open[key] = value end } } }
stored = {}
check("livre ouvert : en mémoire", Marks.apply(mark({ read_at = NOW, rating = { set = 5, was = 1 } }, "o", "/l/ouvert")) == true
    and open.summary.status == "complete" and open.summary.rating == 5 and open.summary.modified == os.date("%Y-%m-%d") and #stored == 0)
package.loaded["apps/reader/readerui"] = nil

--- Demandes

local account, identity = { address = "https://e", username = "u", password = "p" }, { device_id = "d" }
local known = { { path = "/l/b", md5 = "1" }, { path = "/l/a", md5 = "1" }, { path = "/l/c", md5 = "2" } }
answers["/device/info"] = { 200, { version = "1.6.0" } }
check("serveur 1.6.0", next(Site.features(account)) == nil)
answers["/device/info"] = { 200 }
check("page du site", next(Site.features(account)) == nil)
answers["/device/info"] = {}
check("sans réponse : on ne sait pas", Site.features(account) == nil)
answers["/device/info"] = { 200, { features = { "shelves", "marks", 3 } } }
local features = Site.features(account)
check("capacités", features.shelves and features.marks and not features.library)
local null = setmetatable({}, {})
answers["/device/shelves"] = { 200, { format = 1, enabled = true, shelves = { { id = 7, name = " É\n", books = { { files = { "9", "2" } }, { files = { "8" } } } } } } }
answers["/device/marks"] = { 200, { format = 1, enabled = true, books = { { files = { "1" }, read_at = 5, rating = { set = null, was = 3 } }, { files = { "9" }, read_at = 5 }, { files = { "2" } } } } }
local function fetch(having, wanted)
    asked = {}
    local result = {}
    Site.fetch(account, identity, known, having, wanted, result)
    return result
end
local result = fetch(features, { shelves = true, marks = true })
check("adresses", table.concat(asked, " ") == "/device/shelves?device_id=d /device/marks?device_id=d")
check("étagères : livres présents seulement", #result.shelves == 1 and result.shelves[1].name == "É" and #result.shelves[1].books == 1
    and result.shelves[1].books[1].paths[1] == "/l/c")
check("marques : toutes les copies", #result.marks == 1 and #result.marks[1].files[1].paths == 2 and result.marks[1].rating.set == nil and result.marks[1].rating.was == 3)
fetch({}, { shelves = true, marks = true })
check("serveur antérieur : rien demandé", #asked == 0)
fetch(features, { shelves = false, marks = false })
check("désactivé ici : rien demandé", #asked == 0)
answers["/device/shelves"][2] = { format = 1, enabled = false, shelves = {} }
answers["/device/marks"] = { 503 }
result = fetch(features, { shelves = true, marks = true })
check("désactivé sur le site, ou en panne : ne rien changer", result.shelves == nil and result.marks == nil)
answers["/device/shelves"][2] = { format = 1, enabled = true, shelves = { "x" } }
check("réponse abîmée : ne rien changer", fetch(features, { shelves = true }).shelves == nil)

--- Positions

local function sent(code, having)
    asked, answers["/device/positions"], result = {}, { code }, {}
    Site.sendPositions(account, identity, having or { positions = true }, { { book = "m" } }, result)
    return result.positions ~= nil
end
check("positions reçues, ou refusées pour toujours", sent(200) and asked.body.books[1].book == "m" and sent(400))
check("à renvoyer", not sent(503) and not sent(nil))
check("serveur antérieur : gardées", not sent(200, {}) and #asked == 0)
local function position(value, having)
    answers["/device/positions/m"] = { 200, { format = 1, position = value } }
    return Site.position(account, identity, having or { positions = true }, "m")
end
check("position du site", position{ percentage = 0.5, updated_at = 3, text = "t", fragment = 2, progress = null }.fragment == 2
    and position{ percentage = 0.5, updated_at = 3, progress = null }.progress == nil)
check("aucune, ou incompréhensible", position(null) == nil and position{ percentage = 2, updated_at = 3 } == nil and position{ percentage = 0.5 } == nil
    and position({ percentage = 0.5, updated_at = 3 }, {}) == nil)

--- Surlignages : demande

local function highlights(answer, having, results)
    asked, answers["/device/highlights"] = {}, answer
    result = {}
    Site.fetchHighlights(account, identity, having, { highlights = results or {} }, result)
    return result
end
local HAVING = { highlights = true }
local full = { 200, { format = 1, enabled = true, books = {
    { files = { "1", "2" }, changes = { { change = "c1", action = "add", highlight = "h1", pos0 = "a", pos1 = "b", text = "T", note = null, color = "red", made_at = 3 },
        { change = "c2", action = "update", highlight = null, pos0 = "a", pos1 = "b", created_at = null, was = { note = null, color = "red" }, set = { note = "N", color = "blue" } },
        { change = "c3", action = "explose", pos0 = "a" }, { change = "c4", action = "add", pos0 = "a" }, null } }, null } } }
check("serveur antérieur, ou désactivé ici : rien demandé", highlights(full, {}).highlights == nil and #asked == 0)
result = highlights(full, HAVING)
check("changements compris seulement", #result.highlights["1"] == 2 and result.highlights["2"][2].set.note == "N" and result.highlights["1"][2].was.note == nil
    and result.highlights["1"][2].highlight == nil and result.highlights["1"][2].created_at == nil and #asked == 1)
answers["/device/highlights/applied"] = { 200, {} }
result = highlights(full, HAVING, { { change = "c0", result = "applied" } })
check("compte rendu avant la demande", table.concat(asked, " ") == "/device/highlights/applied /device/highlights?device_id=d"
    and result.reported[1] == "c0" and asked.body.device_id == "d")
answers["/device/highlights/applied"] = { 500 }
result = highlights(full, HAVING, { { change = "c0", result = "applied" } })
check("compte rendu perdu : à refaire, sans demander", result.reported == nil and result.highlights == nil)
result = highlights({ 200, { format = 1, enabled = false, books = {} } }, HAVING)
check("désactivé sur le site : liste vide", result.highlights and next(result.highlights) == nil)
check("panne : liste gardée", highlights({ 500 }, HAVING).highlights == nil)

local state = { nilOrTrue = function() return true end }
check("application", Site.receive(state, account, { shelves = { shelf(1, "Fin", "a") } }) == true and show("Fin") == "a")
Site.receive(state, account, { highlights = {} })
check("surlignages gardés, livre ouvert prévenu", #stored_lists[1] == 0 and woken == 1)
warnings = 0
check("une panne n'arrête rien", Site.receive(state, account, { shelves = { {} }, marks = {} }) == false and warnings == 1)

print(failures == 0 and "ce qui vient du site : OK" or (failures .. " échec(s)"))
os.exit(failures == 0 and 0 or 1)
