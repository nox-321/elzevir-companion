--[[
Bibliothèque complète du compte, lue sur le serveur (1.7.0) : listes de livres, séries, étagères, demandes et couvertures.
Pages : `elzevircatalogpages.lua`. Contrat : `docs/COMPANION.md` du serveur, « Library ».

COMMENT ÇA MARCHE
  · Tout ce qui demande le réseau ou décode une image tourne dans un sous-processus (`elzevirtask.lua`).
  · Le serveur donne l'image d'origine : elle est réduite ici, une fois, puis gardée dans `cache/elzevir-couvertures`. Son nom
    dépend de la couverture : une image changée sur le site est donc redemandée.
  · Une image trop lourde, illisible ou absente n'est pas affichée, et n'est plus demandée avant la prochaine ouverture.
  · Rien n'est gardé des listes : la bibliothèque se consulte connecté.
]]

local DataStorage = require("datastorage")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local sha2 = require("ffi/sha2")
local util = require("util")

local Net = require("elzevirnet")

local PATH = "/device/library"
local MAX_COVER_BYTES = 8 * 1024 * 1024 -- au-delà, la décoder prendrait trop de mémoire
local MAX_COVERS = 600                  -- gardées ; les plus anciennes partent d'abord
local COVERS_DURATION_S = 45            -- pour les couvertures d'un écran

local Catalog = {
    COVER_WIDTH = 360, COVER_HEIGHT = 520, -- taille gardée au plus, en pixels : celle de la fiche d'un livre
    SORTS = { "added", "title", "series" },
}

local function headers(account)
    return { Authorization = Net.basicAuth(account.username, account.password) }
end

local function encode(text)
    return (text:gsub("[^%w%-._~]", function(c) return ("%%%02X"):format(c:byte()) end))
end

-- Texte affichable, nil s'il est vide ou absent (`null` n'est pas nil).
local function text(value, max)
    if type(value) ~= "string" then return end
    value = util.fixUtf8(value:sub(1, max or 1000), "?"):gsub("%c+", " ")
    return value:find("%S") and value or nil
end

local function number(value)
    return type(value) == "number" and value or nil
end

--- Cause d'un échec : « unreachable », « untrusted » (voir `failure`), « refused », « unsupported » (serveur antérieur à la 1.7.0), « gone » (étagère ou livre
--- disparu), ou « failed ». Nil si la réponse est celle attendue.
local function causeOf(code, data, may_be_gone)
    if not code then return "unreachable" end
    if code == 200 and data and data.format == 1 then return end
    if code == 401 then return "refused" end
    if code == 404 and may_be_gone and data then return "gone" end
    if code == 404 or code == 200 then return "unsupported" end
    return "failed"
end

local function failure(cause, code, data, answer)
    if answer and answer.certificate then return { cause = "untrusted", certificate = answer.certificate } end
    return { cause = cause, code = code, data = data, retry = answer and Net.retryMinutes(answer) or nil }
end

--- Livre de la réponse, mis au propre ; nil s'il est inutilisable.
function Catalog.clean(book)
    if type(book) ~= "table" or not number(book.id) or book.id % 1 ~= 0 or book.id < 1 then return end
    local authors = {}
    for _i, name in ipairs(type(book.authors) == "table" and book.authors or {}) do authors[#authors + 1] = text(name, 200) end
    return {
        id = book.id,
        title = text(book.title) or "?",
        authors = #authors > 0 and table.concat(authors, ", ") or nil,
        series = text(book.series),
        series_index = number(book.series_index),
        format = text(book.format, 10),
        language = text(book.language, 35),
        size = number(book.size),
        added_at = number(book.added_at),
        status = text(book.status, 20),
        rating = number(book.rating),
        cover = text(book.cover, 200),
        requested = book.requested == true,
        on_device = book.on_device == true,
    }
end

--- `query` : { q, series, shelf, format, sort }, tous facultatifs. Bloque. Renvoie { books, total }, ou { cause, … }.
function Catalog.list(account, query, page, per_page)
    local parts = { ("page=%d"):format(page), ("per_page=%d"):format(per_page) }
    for _i, name in ipairs{ "q", "series", "shelf", "format", "sort" } do
        if query[name] then table.insert(parts, name .. "=" .. encode(tostring(query[name]))) end
    end
    local code, data, answer = Net.request("GET", account.address .. PATH .. "?" .. table.concat(parts, "&"), nil, headers(account))
    local cause = causeOf(code, data, query.shelf ~= nil)
    if not cause and (type(data.books) ~= "table" or not number(data.total)) then cause = "failed" end
    if cause then return failure(cause, code, data, answer) end
    local books = {}
    for _i, book in ipairs(data.books) do books[#books + 1] = Catalog.clean(book) end
    return { books = books, total = data.total }
end

--- `kind` : « series » ou « shelves ». Renvoie { list = { { id, name, count } } }, ou { cause, … }.
function Catalog.groups(account, kind)
    local code, data, answer = Net.request("GET", account.address .. PATH .. "/" .. kind, nil, headers(account))
    local cause = causeOf(code, data)
    if not cause and type(data[kind]) ~= "table" then cause = "failed" end
    if cause then return failure(cause, code, data, answer) end
    local list = {}
    for _i, group in ipairs(data[kind]) do
        -- Le nom d'une série la désigne : il est rendu tel quel au serveur, et seulement affiché au propre.
        local name = type(group) == "table" and text(group.name)
        if name then table.insert(list, { id = number(group.id), key = group.name, name = name, count = number(group.count) or 0 }) end
    end
    return { list = list }
end

--- Demande un livre pour cette liseuse, ou retire la demande. Renvoie { requested }, ou { cause, … }.
function Catalog.request(account, id, wanted)
    local code, data, answer = Net.request(wanted and "PUT" or "DELETE", ("%s%s/%d/request"):format(account.address, PATH, id), nil,
        headers(account))
    local cause = causeOf(code, data, true)
    if cause then return failure(cause, code, data, answer) end
    return { requested = data.requested == true }
end

--- Couvertures

local function folder()
    return DataStorage:getDataDir() .. "/cache/elzevir-couvertures"
end

--- Fichier où est gardée, ou sera gardée, la couverture de ce livre ; nil s'il n'en a pas.
function Catalog.coverPath(account, book)
    if not book.cover then return end
    return ("%s/%s.png"):format(folder(), sha2.md5(table.concat({ account.address, account.username, book.id, book.cover }, "\n")))
end

--- Couverture prête à afficher ; nil s'il faut la demander.
function Catalog.readyCover(account, book)
    local path = Catalog.coverPath(account, book)
    return path and lfs.attributes(path, "mode") == "file" and path or nil
end

-- Taille réduite, sans agrandir ni déformer.
local function fit(width, height)
    local ratio = math.min(1, Catalog.COVER_WIDTH / width, Catalog.COVER_HEIGHT / height)
    return math.max(1, math.floor(width * ratio + 0.5)), math.max(1, math.floor(height * ratio + 0.5))
end

local function fetchCover(account, book, path)
    local chunks, size = {}, 0
    local code = Net.download(("%s%s/%d/cover"):format(account.address, PATH, book.id), headers(account), function(chunk)
        size = size + #chunk
        table.insert(chunks, chunk)
        return size <= MAX_COVER_BYTES
    end)
    if size > MAX_COVER_BYTES then return false, 413 end
    if code ~= 200 then return false, code end
    local data = table.concat(chunks)
    local RenderImage = require("ui/renderimage")
    local image = RenderImage:renderImageData(data, #data, false)
    if not image then return false, code end
    local width, height = fit(image:getWidth(), image:getHeight())
    image = RenderImage:scaleBlitBuffer(image, width, height, true)
    local part = path .. ".part"
    local done = image:writeToFile(part, "png")
    image:free()
    if done and lfs.attributes(part, "mode") == "file" and os.rename(part, path) then return true, code end
    os.remove(part)
    return false, code
end

local function prune()
    local files = {}
    for name in lfs.dir(folder()) do
        local path = folder() .. "/" .. name
        local attr = name:find("%.png") and lfs.attributes(path)
        if attr then table.insert(files, { path = path, date = attr.modification }) end
    end
    if #files <= MAX_COVERS then return end
    table.sort(files, function(a, b) return a.date > b.date end)
    for i = MAX_COVERS + 1, #files do os.remove(files[i].path) end
end

--- Dans un sous-processus : va chercher les couvertures de `books` qui manquent. Renvoie { missing = identifiants de celles
--- qu'il est inutile de redemander }.
function Catalog.fetchCovers(account, books)
    util.makePath(folder())
    local missing, deadline = {}, os.time() + COVERS_DURATION_S
    for _i, book in ipairs(books) do
        if os.time() > deadline then break end
        local ok, done, code = pcall(fetchCover, account, book, Catalog.coverPath(account, book))
        if not ok then logger.warn("elzevir: couverture illisible :", book.id, done) end
        if ok and not done and (not code or code == 401 or code == 429) then break end -- les suivantes échoueraient aussi
        if not ok or not done then table.insert(missing, book.id) end
    end
    pcall(prune)
    return { missing = missing }
end

return Catalog
