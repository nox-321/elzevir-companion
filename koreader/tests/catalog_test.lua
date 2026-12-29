-- Tests de la bibliothèque du serveur : requêtes, réponses inattendues, serveur antérieur à la 1.7.0, couvertures.
-- Depuis koreader : luajit tests/catalog_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local failures = 0
local function check(label, condition)
    if not condition then
        failures = failures + 1
        print("ÉCHEC : " .. label)
    end
end

local asked, answers = {}, {}
local files, downloads, rendered = {}, {}, {}
package.loaded["datastorage"] = { getDataDir = function() return "/koreader" end }
package.loaded["libs/libkoreader-lfs"] = {
    attributes = function(path, what)
        if not files[path] then return end
        return what == "mode" and "file" or { modification = files[path] }
    end,
    dir = function()
        local names = {}
        for path in pairs(files) do table.insert(names, (path:match("[^/]+$"))) end
        local i = 0
        return function() i = i + 1 return names[i] end
    end,
}
package.loaded["logger"] = { warn = function() end }
package.loaded["ffi/sha2"] = { md5 = function(text) return (text:gsub("%W", "_")) end }
package.loaded["util"] = { fixUtf8 = function(text) return text end, makePath = function() end }
package.loaded["elzevirnet"] = {
    basicAuth = function(name, password) return name .. ":" .. password end,
    retryMinutes = function(headers) return headers["retry-after"] end,
    request = function(method, url, _body, headers)
        table.insert(asked, method .. " " .. url:gsub("^http://serveur", ""))
        check("identifiants envoyés", headers.Authorization == "alice:secret")
        local answer = table.remove(answers, 1) or {}
        return answer[1], answer[2], answer[3]
    end,
    download = function(url, _headers, write)
        table.insert(downloads, url)
        local answer = table.remove(answers, 1) or {}
        if answer[2] and not write(answer[2]) then return end
        return answer[1]
    end,
}
local image
package.loaded["ui/renderimage"] = {
    renderImageData = function(_self, data) return data ~= "illisible" and image or nil end,
    scaleBlitBuffer = function(_self, bb, width, height)
        table.insert(rendered, { width, height })
        return bb
    end,
}
image = { getWidth = function() return 1000 end, getHeight = function() return 1000 end, free = function() end,
    writeToFile = function(_self, path) files[path] = 1 return true end }
os.rename = function(from, to) files[from], files[to] = nil, files[from] return true end
os.remove = function(path) files[path] = nil return true end

local Catalog = require("elzevircatalog")
local account = { address = "http://serveur", username = "alice", password = "secret" }
local null = setmetatable({}, { __tostring = function() return "null" end }) -- `null` du JSON n'est pas nil

-- Requête : tout est encodé, rien de trop
answers = { { 200, { format = 1, total = 1, books = { { id = 7, title = "A\nB", authors = { "X", null, "Y" }, series = null,
    series_index = null, rating = null, cover = null, requested = true, on_device = null }, { id = "7" }, { title = "sans id" } } } } }
local result = Catalog.list(account, { q = "l'été & moi", sort = "title", shelf = 3 }, 2, 21)
check("requête encodée", asked[1] == "GET /device/library?page=2&per_page=21&q=l%27%C3%A9t%C3%A9%20%26%20moi&shelf=3&sort=title")
check("livres inutilisables écartés", result.books and #result.books == 1 and result.total == 1)
local book = result.books[1]
check("champs au propre", book.title == "A B" and book.authors == "X, Y" and book.series == nil and book.rating == nil
    and book.cover == nil and book.requested == true and book.on_device == false)

-- Échecs
local function cause(answer, query)
    answers = { answer }
    return Catalog.list(account, query or {}, 1, 10).cause
end
check("serveur injoignable", cause{} == "unreachable")
check("identifiants refusés", cause{ 401, {} } == "refused")
check("serveur 1.6.0 : 404", cause{ 404 } == "unsupported" and cause{ 404, { error = "x" } } == "unsupported")
check("serveur 1.6.0 : page du site", cause{ 200 } == "unsupported" and cause{ 200, { state = "OK" } } == "unsupported")
check("étagère supprimée", cause({ 404, { error = "x" } }, { shelf = 3 }) == "gone")
check("réponse sans livres", cause{ 200, { format = 1, total = 3 } } == "failed" and cause{ 500, {} } == "failed")
answers = { { 429, {}, { ["retry-after"] = 4 } } }
check("attente demandée", Catalog.list(account, {}, 1, 10).retry == 4)

-- Séries et étagères
answers = { { 200, { format = 1, series = { { name = " S  & T", count = 2 }, { name = null }, "x" } } } }
result = Catalog.groups(account, "series")
check("nom de série rendu tel quel", #result.list == 1 and result.list[1].key == " S  & T" and result.list[1].count == 2)

-- Demandes
asked, answers = {}, { { 200, { format = 1, requested = true } }, { 200, { format = 1, requested = false } }, { 404, { error = "x" } } }
check("demande notée", Catalog.request(account, 7, true).requested == true)
check("demande retirée", Catalog.request(account, 7, false).requested == false)
check("méthodes", asked[1] == "PUT /device/library/7/request" and asked[2] == "DELETE /device/library/7/request")
check("livre disparu", Catalog.request(account, 8, true).cause == "gone")

-- Couvertures
local function cover(id, key) return { id = id, cover = key } end
check("couverture changée : autre fichier", Catalog.coverPath(account, cover(1, "a")) ~= Catalog.coverPath(account, cover(1, "b")))
check("sans couverture", Catalog.coverPath(account, { id = 1 }) == nil and Catalog.readyCover(account, { id = 1 }) == nil)
answers = { { 200, "image" }, { 200, "illisible" }, { 404 }, { 200, ("x"):rep(9 * 1024 * 1024) }, { 200, "image" } }
result = Catalog.fetchCovers(account, { cover(1, "a"), cover(2, "a"), cover(3, "a") })
check("couverture gardée", Catalog.readyCover(account, cover(1, "a")) ~= nil)
check("proportions gardées", rendered[1][1] == rendered[1][2] and rendered[1][1] == Catalog.COVER_WIDTH)
check("illisible et absente : pas redemandées", #result.missing == 2 and result.missing[1] == 2 and result.missing[2] == 3)
check("aucun fichier entamé", not next((function() local left = {} for path in pairs(files) do if path:find("%.part$") then left[path] = 1 end end return left end)()))
result = Catalog.fetchCovers(account, { cover(4, "a"), cover(5, "a") })
check("trop lourde : écrite nulle part, les suivantes arrivent", Catalog.readyCover(account, cover(4, "a")) == nil
    and result.missing[1] == 4 and Catalog.readyCover(account, cover(5, "a")) ~= nil)
downloads, answers = {}, { { 429 } }
Catalog.fetchCovers(account, { cover(6, "a"), cover(7, "a") })
check("serveur occupé : on n'insiste pas", #downloads == 1)

print(failures == 0 and "bibliothèque du serveur : OK" or (failures .. " échec(s)"))
os.exit(failures == 0 and 0 or 1)
