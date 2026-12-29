-- Tests des surlignages, du temps de lecture et de leur envoi. Depuis koreader : luajit tests/reading_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local failures = 0
local function check(label, condition)
    if not condition then
        failures = failures + 1
        print("ÉCHEC : " .. label)
    end
end

--- Faux KOReader

local attributes = {} -- chemin → { mode, size, modification }
package.loaded["libs/libkoreader-lfs"] = { attributes = function(path, key)
    local found = attributes[path]
    return found and key and found[key] or found
end }
local sidecars, opened = {}, {}
package.loaded["docsettings"] = {
    isHashLocationEnabled = function() return false end,
    getSidecarDir = function(_, path, location) return (location == "dir" and "/fiches" or "") .. path:match("(.*)%.") .. ".sdr" end,
    getSidecarFilename = function(path) return "metadata." .. path:match("%.(%w+)$") .. ".lua" end,
    openSettingsFile = function(path)
        table.insert(opened, path)
        return { data = sidecars[path] or {} }
    end,
    open = function() error("DocSettings:open efface des fichiers") end,
}
local slept, copied = 0, {}
package.loaded["ffi/util"] = {
    realpath = function(path) return (path:gsub("^/lien/", "/l/")) end,
    sleep = function(seconds) slept = slept + seconds end,
    copyFile = function(from, to)
        table.insert(copied, from)
        attributes[to] = attributes[from]
    end,
}
package.loaded["ffi/sha2"] = { md5 = function(text) return "<" .. text:sub(1, 200) .. #text .. ">" end }
package.loaded["util"] = { fixUtf8 = function(text) return (text:gsub("\255", "?")) end }
package.loaded["logger"] = { info = function() end, warn = function() end }
package.loaded["json"] = { encode = function(item) return "{" .. (item.text or "") .. "|" .. (item.note or "") .. "}" end }
package.loaded["datastorage"] = { getSettingsDir = function() return "/r" end }
local saved = {}
package.loaded["luasettings"] = { open = function() return {
    readSetting = function(_, key) return saved[key] end,
    saveSetting = function(_, key, value) saved[key] = value end,
    flush = function() saved.flushed = (saved.flushed or 0) + 1 end,
} end }
local requests, answer = {}, 200
package.loaded["elzevirnet"] = {
    basicAuth = function() return "x" end,
    request = function(method, url, body)
        table.insert(requests, { method = method, url = url, body = body })
        return type(answer) == "function" and answer(#requests) or answer
    end,
}
package.loaded["elzevirtask"] = {}
local features = {} -- du serveur ; nil : pas de réponse
package.loaded["elzevirsite"] = {
    features = function() return features end,
    sendPositions = function(_account, _identity, _features, list) table.insert(requests, { url = "positions " .. #list }) end,
    fetchHighlights = function() table.insert(requests, { url = "surlignages du site" }) end,
    fetch = function(_account, _identity, _files, _features, _wanted, result)
        table.insert(requests, { url = "site" })
        result.fetched = true
    end,
}
package.loaded["elzevircorrections"] = {
    changed = function(_files, states) return states["1"] and {} or { { book = "1" } }, {}, false end,
    encode = function(book) return '{"book":"' .. book.book .. '"}' end,
}
local settings = {}
G_reader_settings = { readSetting = function(_, key) return settings[key] end } -- luacheck: ignore
local removed = {}
os.remove = function(path) removed[path] = true attributes[path] = nil end -- luacheck: ignore

local Highlights = require("elzevirhighlights")
local Statistics = require("elzevirstatistics")
local Reading = require("elzevirreading")

--- Texte

check("coupé sans casser un caractère", Highlights.clean("éàü", 2) == "éà")
check("un caractère de 4 octets compte double", Highlights.clean("a😀b", 3) == "a😀" and Highlights.clean("a😀b", 2) == "a")
check("vide, absent", Highlights.clean(" \n", 9) == nil and Highlights.clean(nil, 9) == nil and Highlights.clean(3, 9) == nil)
check("contrôles retirés, lignes gardées", Highlights.clean("a\1\nb\0\255", 9) == "a\nb?")

--- Choix

local picked = Highlights.pick{
    { drawer = "lighten", text = "Passage", chapter = "Un", pageref = "xii", pageno = 9, datetime = "2026-03-01 21:00:00" },
    { text = "dans Un", chapter = "Un", pageno = 10 },
    { text = "dans Un", note = "Ma note", pageno = 11, datetime = "2026-02-30 21:00:00" },
    { drawer = "lighten", text = " ", datetime = "2026-03-01 21:00:00" },
    { drawer = "lighten", text = "", note = "Seule" },
}
check("surlignages et notes seulement", #picked == 3)
check("champs d'un surlignage", picked[1].text == "Passage" and picked[1].page == "xii" and picked[1].chapter == "Un"
    and picked[1].created_at == "2026-03-01 21:00:00")
check("signet annoté : note seule, date impossible omise",
    picked[2].text == nil and picked[2].note == "Ma note" and picked[2].page == "11" and picked[2].created_at == nil)
check("état sans ambiguïté", Highlights.stateOf{ { text = "ab" } } ~= Highlights.stateOf{ { text = "a", note = "b" } }
    and Highlights.stateOf{ { text = "a" } } ~= Highlights.stateOf{ { note = "a" } })

local placed = { drawer = "lighten", text = "P", pos0 = "/a", pos1 = "/b", page = "/a", color = "red", elzevir_id = "x1" }
local before, after = Highlights.pick{ placed }, Highlights.pick({ placed, { page = "/c", note = "N" }, { drawer = "lighten", text = "PDF", pos0 = { x = 1 }, pos1 = { x = 2 }, page = 3 } }, true)
check("place et aspect : seulement si le serveur les accepte", before[1].pos0 == nil and before[1].color == nil and before[1].id == nil)
check("place, aspect et identifiant", after[1].pos0 == "/a" and after[1].pos1 == "/b" and after[1].color == "red" and after[1].drawer == "lighten" and after[1].id == "x1")
check("note de page, PDF", after[2].pos0 == "/c" and after[2].pos1 == nil and after[3].pos0 == nil and after[3].drawer == nil)
check("état : change avec le serveur, la couleur, l'identifiant", Highlights.stateOf(before) ~= Highlights.stateOf(after, true)
    and Highlights.stateOf({ { text = "a" } }) ~= Highlights.stateOf({ { text = "a" } }, true)
    and Highlights.stateOf({ { text = "a", color = "red" } }, true) ~= Highlights.stateOf({ { text = "a", color = "blue" } }, true))

--- Fiches

local function sidecar(path, date, annotations)
    attributes[path] = { mode = "file", size = 10, modification = date }
    sidecars[path] = annotations and { annotations = annotations } or {}
end
local function mark(text) return { drawer = "lighten", text = text } end
local A, B = "/l/a.sdr/metadata.epub.lua", "/l/b.sdr/metadata.epub.lua"
sidecar(A, 1, { mark("A") })
sidecar(B, 1, { mark("B") })
local files = {
    { path = "/l/a.epub", md5 = "1", id = "10" }, { path = "/l/b.epub", md5 = "2", id = "20" },
    { path = "/l/jamais.epub", md5 = "3", id = "30" },
}
local changed, known, dirty = Highlights.changed(files, {}, {})
check("livres à envoyer, sauf jamais ouvert", #changed == 2 and changed[1].book == "1" and dirty)
check("JSON d'un livre", Highlights.encode(changed[1]) == '{"book":"1","state":"' .. changed[1].state .. '","annotations":[{A|}]}')
local states = { ["1"] = changed[1].state, ["2"] = changed[2].state }

opened = {}
changed, known, dirty = Highlights.changed(files, states, known)
check("rien de changé : rien de relu", #changed == 0 and #opened == 0 and not dirty)
local relocated, located_known = Highlights.changed(files, states, known, true)
check("serveur mis à jour : tout repart une fois", #relocated == 2)
check("puis plus rien", #Highlights.changed(files, { ["1"] = relocated[1].state, ["2"] = relocated[2].state }, located_known, true) == 0)
opened = {}

sidecar(A, 2, {})
changed, known = Highlights.changed(files, states, known)
check("tout effacé : liste vide envoyée", #changed == 1 and Highlights.encode(changed[1]):find('"annotations":[]', 1, true) ~= nil)

sidecar(A, 3, nil)
changed, known = Highlights.changed(files, states, known)
check("fiche illisible ou pas encore convertie : rien", #changed == 0)
sidecar("/fiches" .. A, 4, { mark("A") })
check("fiche la plus récente", #Highlights.changed(files, states, known) == 0)

files[4] = { path = "/l/copie.epub", md5 = "4", id = "10" }
sidecar("/l/copie.sdr/metadata.epub.lua", 1, { mark("C") })
changed, known = Highlights.changed(files, states, known)
check("copies d'un livre réunies", #changed == 1 and changed[1].book == "1" and Highlights.encode(changed[1]):find("[{A|},{C|}]", 1, true) ~= nil)

package.loaded["apps/reader/readerui"] = { instance = {
    document = { file = "/lien/b.epub" }, annotation = { annotations = { mark("B"), mark("Neuf") } },
} }
files[4] = nil
changed = Highlights.changed(files, states, known)
check("livre ouvert : lu en mémoire", #changed == 1 and Highlights.encode(changed[1]):find("[{B|},{Neuf|}]", 1, true) ~= nil)
package.loaded["apps/reader/readerui"] = nil

--- Statistiques

local DB, COPY = "/r/statistics.sqlite3", "/r/elzevir-statistiques.tmp"
local rows, closed
package.loaded["lua-ljsqlite3/init"] = { open = function(path)
    check("la copie seule est ouverte", path == COPY)
    return {
        exec = function() if rows == "abîmée" then error("not a database") end return rows end,
        close = function() closed = true end,
    }
end }
local M1, M2 = ("a"):rep(32), ("b"):rep(32)
rows = { { M1, M1, M2, ("z"):rep(32) }, { "2026-03-01", "2026-03-02", "2026-03-01", "2026-03-01" }, { 60, 1e6, 30, 1 }, { 1, 2, 3, 1 } }

local function database(suffix, age, size)
    attributes[DB .. suffix] = { mode = "file", size = size or 10, modification = os.time() - age }
end
check("base absente", #Statistics.changed({}, {}, true) == 0 and #copied == 0)
database("", 100)
database("-wal", 50)
settings.statistics = { is_enabled = false }
check("statistiques désactivées", #Statistics.changed({}, {}, true) == 0 and #copied == 0)
settings.statistics, settings.plugins_disabled = { is_enabled = true }, { statistics = true }
check("plugin désactivé", #Statistics.changed({}, {}, true) == 0 and #copied == 0)
settings.plugins_disabled = {}

local books, stats = Statistics.changed({}, {}, true)
check("un livre par empreinte valable", #books == 2 and books[1].book == M1 and books[2].days == '[["2026-03-01",30,3]]')
check("jour borné à 24 heures", books[1].days == '[["2026-03-01",60,1],["2026-03-02",86400,2]]')
check("base et journal copiés, copie effacée", table.concat(copied, " ") == DB .. " " .. DB .. "-wal"
    and closed and removed[COPY] and removed[COPY .. "-wal"] and not removed[DB])
copied = {}
local received = { [M1] = books[1].state, [M2] = books[2].state }
check("base inchangée : pas relue", #Statistics.changed(received, stats, true) == 0 and #copied == 0)
check("serveur en retard : relue", #Statistics.changed({ [M1] = books[1].state }, stats, true) == 1)

copied, slept = {}, 0
database("-journal", 100)
check("écriture en cours : attendre, puis renoncer", #Statistics.changed({}, stats, true) == 0 and #copied == 0 and slept == 4)
check("sans attendre à la mise en veille", #Statistics.changed({}, stats, false) == 0 and slept == 4)
attributes[DB .. "-journal"] = nil
rows = "abîmée"
local none, same = Statistics.changed({}, stats, true)
check("base illisible : rien, et rien d'oublié", #none == 0 and same == stats)
rows = nil
check("base vide", #Statistics.changed({}, {}, true) == 0)

--- Envoi

local account, identity = { address = "https://e", username = "u", password = "p" }, { device_id = "d" }
local function send(data, id, corrections)
    requests, saved = {}, {}
    Reading.send(account, id or identity, { code = 200, data = data, known_files = files }, true, { corrections = corrections })
end
rows = { { M1 }, { "2026-03-01" }, { 60 }, { 1 } }
sidecar(A, 5, { mark("A") })
send({ received = 1 })
check("serveur antérieur : rien", #requests == 0)
send({ annotations = {}, statistics = {} }, {})
check("sans identifiant : rien", #requests == 0)
send({ annotations = {}, statistics = {} })
check("un envoi de chaque sorte", #requests == 2 and requests[1].url == "https://e/device/annotations"
    and requests[2].url == "https://e/device/statistics" and requests[1].method == "PUT")
check("corps", requests[2].body == '{"format":1,"device_id":"d","books":[{"book":"' .. M1 .. '","state":"<[["2026-03-01",60,1]]21>","days":[["2026-03-01",60,1]]}]}')
local everything = { annotations = {}, statistics = {}, metadata = {} }
send(everything)
check("corrections : pas si le réglage est éteint", #requests == 2)
send({ annotations = {}, statistics = {} }, nil, true)
check("ni à un serveur antérieur", #requests == 2)
send(everything, nil, true)
check("corrections envoyées", #requests == 3 and requests[2].url == "https://e/device/metadata"
    and requests[2].body == '{"format":1,"device_id":"d","books":[{"book":"1"}]}')
features = nil
send(everything)
check("serveur muet sur ce qu'il sait faire : rien", #requests == 0)
features = {}
requests, saved = {}, {}
local from_site = Reading.send(account, identity, { code = 200, data = everything, known_files = files }, true, { site = {} })
local order = {}
for _, request in ipairs(requests) do table.insert(order, (request.url:gsub("https://e/device/", ""))) end
check("ordre : surlignages du site avant l'envoi, le reste à la fin",
    table.concat(order, " ") == "positions 0 surlignages du site annotations statistics site" and from_site.fetched == true)
answer = 403
send({ annotations = {}, statistics = {} })
check("refus : s'arrêter là", #requests == 1)
answer = 400
send({ annotations = {}, statistics = {} })
check("livres refusés : continuer", #requests == 2)
answer = 200
for i = 1, 30 do
    files[i] = { path = "/l/" .. i .. ".epub", md5 = tostring(i), id = tostring(i) }
    sidecar("/l/" .. i .. ".sdr/metadata.epub.lua", 1, { { drawer = "x", text = ("a"):rep(20000), note = ("b"):rep(20000) },
        { drawer = "x", text = ("c"):rep(20000) }, { drawer = "x", text = ("d"):rep(20000) } })
end
send({ annotations = {}, statistics = {} })
local largest = 0
for _, request in ipairs(requests) do largest = math.max(largest, #request.body) end
check("envois d'un mégaoctet au plus", #requests == 4 and largest < 1100000)

--- Notes et avis

local Reviews = require("elzevirreviews")
package.loaded["json"].encode = function(value) return type(value) == "string" and '"' .. value .. '"' or "{}" end
local function given(summary)
    local picked = Reviews.pick(summary)
    return tostring(picked.rating) .. "|" .. tostring(picked.review)
end
check("note et avis", given{ rating = 4, note = "Très bien", status = "complete" } == "4|Très bien")
check("ce qui n'est pas donné", given{ rating = 0, note = " " } == "nil|nil" and given(nil) == "nil|nil" and given{} == "nil|nil")
check("notes impossibles", given{ rating = 6 } == "nil|nil" and given{ rating = 2.5 } == "nil|nil" and given{ rating = "3" } == "nil|nil"
    and given{ rating = 0 / 0 } == "nil|nil")

local function review(path, date, summary)
    attributes[path] = { mode = "file", size = 10, modification = date }
    sidecars[path] = summary and { summary = summary, doc_pages = 3 } or {}
end
files = { { path = "/l/a.epub", md5 = "1", id = "10" }, { path = "/l/b.epub", md5 = "2", id = "20" }, { path = "/l/jamais.epub", md5 = "3", id = "30" },
    { path = "/l/copie.epub", md5 = "1", id = "10" } }
review(A, 11, { rating = 4, note = "Bien" })
review(B, 11, { status = "reading" })
review("/l/copie.sdr/metadata.epub.lua", 11, { status = "abandoned" })
requests, saved, answer = {}, {}, 200
local function sync(data)
    requests = {}
    Reading.send(account, identity, { code = 200, data = data or { annotations = {}, statistics = {}, metadata = { ["1"] = "x" } }, known_files = files }, true, { corrections = true })
    for _, request in ipairs(requests) do
        if request.url:find("/device/reviews", 1, true) then return request.body end
    end
end
local FULL = '{"format":1,"device_id":"d","books":[{"partial_md5":"1","rating":4,"review":"Bien"}]}'
check("serveur antérieur : pas de notes", sync({ annotations = {}, statistics = {} }) == nil)
check("livre noté seulement, une fois par empreinte", sync() == FULL)
opened = {}
check("renvoyé à chaque fois, sans relire les fiches", sync() == FULL and not table.concat(opened):find(B, 1, true))
review(A, 12, { rating = 4 })
check("avis effacé", sync() == '{"format":1,"device_id":"d","books":[{"partial_md5":"1","rating":4,"review":null}]}')
review(A, 13, { status = "reading" })
answer = function(count) return requests[count].url:find("reviews") and 503 or 200 end
local EMPTY = '{"format":1,"device_id":"d","books":[{"partial_md5":"1","rating":null,"review":null}]}'
check("tout effacé : envoyé vide", sync() == EMPTY)
check("tant que le serveur ne l'a pas reçu", sync() == EMPTY)
answer = 200
check("puis une dernière fois", sync() == EMPTY and sync() == nil)
review(B, 14, { rating = 2 })
check("autre livre noté", sync():find('"2","rating":2', 1, true) ~= nil)
review(B, 15, nil)
check("fiche illisible : ne dit rien", sync() == nil)
attributes[B] = nil
check("fiche disparue : ne dit rien", sync() == nil)
package.loaded["apps/reader/readerui"] = { instance = { document = { file = "/lien/b.epub" }, doc_settings = { data = { summary = { rating = 5 } } } } }
check("livre ouvert : lu en mémoire", sync():find('"2","rating":5', 1, true) ~= nil)
package.loaded["apps/reader/readerui"] = nil
answer = 404
check("route absente : sans erreur", pcall(sync))

print(failures == 0 and "surlignages et temps de lecture : OK" or (failures .. " échec(s)"))
os.exit(failures == 0 and 0 or 1)
