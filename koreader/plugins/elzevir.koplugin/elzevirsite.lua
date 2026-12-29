--[[
Ce qui vient du site d'Elzevir à chaque synchronisation (serveur 1.7.0) : surlignages (`elzevirannotations.lua`), étagères
(`elzevircollections.lua`), livres lus et notes (`elzevirmarks.lua`) ; et le texte des pages lues (`elzevirpositions.lua`). Contrat : `docs/COMPANION.md` du serveur, « Common rules of the 1.7.0 routes ».

COMMENT ÇA MARCHE
  · `GET /device/info` dit ce que le serveur sait faire. Rien n'est demandé, ni envoyé de nouveau, à un serveur qui ne le dit pas.
  · Les demandes se font dans le sous-processus de la synchronisation ; ce qu'elles changent, ensuite, dans le processus principal,
    qui garde en mémoire les collections et le livre ouvert.
  · Chaque partie peut être désactivée ici (page Synchronisation), et sur le site : `enabled` est alors faux, et rien ne change.
  · Un échec va dans crash.log et ne change pas le résultat de la synchronisation.
]]

local json = require("json")
local logger = require("logger")

local Annotations = require("elzevirannotations")
local Collections = require("elzevircollections")
local Marks = require("elzevirmarks")
local Net = require("elzevirnet")

local Site = {}

-- Il a besoin de ce fichier : à charger plus tard.
local function positions()
    return require("elzevirpositions")
end

local function get(account, path)
    return Net.request("GET", account.address .. path, nil, { Authorization = Net.basicAuth(account.username, account.password) })
end

local function send(account, method, path, value)
    return Net.request(method, account.address .. path, json.encode(value),
        { Authorization = Net.basicAuth(account.username, account.password) })
end

local function whole(value)
    return type(value) == "number" and value >= 0 and value % 1 == 0 and value or nil
end

--- Dans un sous-processus

--- Capacités du serveur : nom → vrai, vide pour un serveur antérieur ; nil s'il n'a pas répondu.
function Site.features(account)
    local code, data = get(account, "/device/info")
    if code ~= 200 and code ~= 404 then return end
    local features = {}
    if code == 200 and data and type(data.features) == "table" then
        for _i, name in ipairs(data.features) do
            if type(name) == "string" then features[name] = true end
        end
    end
    return features
end

-- Réponse attendue ; nil sinon, ou si l'utilisateur l'a désactivé sur le site.
local function ask(account, identity, path)
    local code, data = get(account, path .. "?device_id=" .. identity.device_id)
    if code == 200 and data and data.format == 1 then return data.enabled == true and data or nil end
    logger.info("elzevir: non reçu du site :", path, code or "pas de réponse")
end

-- Fichiers de la liseuse, par empreinte.
local function byMd5(files)
    local paths = {}
    for _i, file in ipairs(files) do
        paths[file.md5] = paths[file.md5] or {}
        table.insert(paths[file.md5], file.path)
    end
    for _md5, list in pairs(paths) do table.sort(list) end
    return paths
end

-- Copies d'un livre de la réponse qui sont ici : liste de { md5, paths }.
local function copiesOf(book, paths)
    local copies = {}
    for _i, md5 in ipairs(type(book) == "table" and type(book.files) == "table" and book.files or {}) do
        if type(md5) == "string" and paths[md5] then table.insert(copies, { md5 = md5, paths = paths[md5] }) end
    end
    return copies
end

local function shelvesOf(data, paths)
    if type(data.shelves) ~= "table" then return end
    local shelves = {}
    for _i, shelf in ipairs(data.shelves) do
        if type(shelf) ~= "table" or not whole(shelf.id) or type(shelf.name) ~= "string" or type(shelf.books) ~= "table" then return end
        local name = shelf.name:gsub("%c+", " "):gsub("^%s+", ""):gsub("%s+$", "")
        local books = {}
        for _j, book in ipairs(shelf.books) do books[#books + 1] = copiesOf(book, paths)[1] end -- une copie suffit
        if name ~= "" then table.insert(shelves, { id = whole(shelf.id), name = name, books = books }) end
    end
    return shelves
end

local function marksOf(data, paths)
    local marks = {}
    for _i, book in ipairs(type(data.books) == "table" and data.books or {}) do
        local files = copiesOf(book, paths)
        local rating = type(book) == "table" and type(book.rating) == "table" and book.rating or nil
        local read_at = type(book) == "table" and whole(book.read_at)
        if #files > 0 and (rating or read_at) then
            table.insert(marks, { files = files, read_at = read_at or nil,
                rating = rating and { set = whole(rating.set), was = whole(rating.was) } or nil })
        end
    end
    return marks
end

local function textOf(value)
    return type(value) == "string" and value ~= "" and value or nil
end

local function stateOf(value)
    value = type(value) == "table" and value or {}
    return { note = textOf(value.note), color = textOf(value.color) }
end

-- Changement mis au propre ; nil s'il est incompréhensible : il ne sera pas appliqué, et reste chez le serveur.
local function changeOf(value)
    if type(value) ~= "table" then return end
    local change = { change = textOf(value.change), action = value.action, highlight = textOf(value.highlight), pos0 = textOf(value.pos0),
        pos1 = textOf(value.pos1) }
    if not change.change or not change.pos0 then return end
    if value.action == "add" then
        change.text, change.note, change.color, change.drawer = textOf(value.text), textOf(value.note), textOf(value.color), textOf(value.drawer)
        change.made_at = whole(value.made_at)
        return change.highlight and change.text and change or nil
    end
    if value.action ~= "update" and value.action ~= "delete" then return end
    change.created_at, change.was = textOf(value.created_at), stateOf(value.was)
    if value.action == "update" then change.set = stateOf(value.set) end
    return change
end

-- Empreinte → changements, pour chaque copie du livre.
local function highlightsOf(data)
    local lists = {}
    for _i, book in ipairs(type(data.books) == "table" and data.books or {}) do
        local changes = {}
        for _j, value in ipairs(type(book) == "table" and type(book.changes) == "table" and book.changes or {}) do
            changes[#changes + 1] = changeOf(value)
        end
        for _j, md5 in ipairs(#changes > 0 and type(book.files) == "table" and book.files or {}) do
            if type(md5) == "string" then lists[md5] = changes end
        end
    end
    return lists
end

--- Envoie le texte des pages (`elzevirpositions.lua`). `list` : { book, progress, percentage, text }. `result.positions` : celles
--- dont le serveur n'a plus besoin.
function Site.sendPositions(account, identity, features, list, result)
    if not features.positions or #list == 0 then return end
    local code = send(account, "PUT", "/device/positions", { format = 1, device_id = identity.device_id, books = list })
    if code == 200 or code == 400 or code == 413 then result.positions = list end -- refusées : inutile d'insister
    if code ~= 200 then logger.info("elzevir: positions non envoyées :", code or "pas de réponse") end
end

--- Position du lecteur du site dans le livre `md5` : { percentage, text, fragment, progress, updated_at } ; nil s'il n'y en a pas
--- de plus récente que celles des liseuses.
function Site.position(account, identity, features, md5)
    if not features.positions then return end
    local code, data = get(account, ("/device/positions/%s?device_id=%s"):format(md5, identity.device_id))
    local position = code == 200 and data and data.format == 1 and data.position
    if type(position) ~= "table" or type(position.percentage) ~= "number" or type(position.updated_at) ~= "number" then return end
    if position.percentage < 0 or position.percentage > 1 then return end
    return { percentage = position.percentage, text = textOf(position.text), fragment = whole(position.fragment),
        progress = textOf(position.progress), updated_at = position.updated_at }
end

--- Avant l'envoi des surlignages : rend compte de ceux déjà reportés (`wanted.highlights`), puis demande les suivants.
function Site.fetchHighlights(account, identity, features, wanted, result)
    if not features.highlights or not wanted.highlights then return end
    if #wanted.highlights > 0 then
        local code = send(account, "POST", "/device/highlights/applied",
            { format = 1, device_id = identity.device_id, changes = wanted.highlights })
        if code ~= 200 then return logger.info("elzevir: surlignages reportés non annoncés :", code or "pas de réponse") end
        result.reported = {}
        for _i, done in ipairs(wanted.highlights) do table.insert(result.reported, done.change) end
    end
    local code, data = get(account, "/device/highlights?device_id=" .. identity.device_id)
    if code == 200 and data and data.format == 1 then
        result.highlights = data.enabled == true and highlightsOf(data) or {}
    else
        logger.info("elzevir: surlignages du site non reçus :", code or "pas de réponse")
    end
end

--- Après l'envoi des notes et avis. `files` : fichiers connus du serveur, liste de { path, md5 } ; `wanted` : { shelves, marks }.
--- Complète `result`.
function Site.fetch(account, identity, files, features, wanted, result)
    local paths = byMd5(files)
    if features.shelves and wanted.shelves then
        local data = ask(account, identity, "/device/shelves")
        result.shelves = data and shelvesOf(data, paths)
    end
    if features.marks and wanted.marks then
        local data = ask(account, identity, "/device/marks")
        result.marks = data and marksOf(data, paths)
    end
end

--- Dans KOReader

--- Ce qui est à envoyer et ce que l'utilisateur veut recevoir, à donner à `Reading`. `quick` : à la mise en veille, seulement les
--- positions.
function Site.options(state, quick)
    local list = positions().pending()
    if quick then return { positions = list } end
    return { positions = list, shelves = state:nilOrTrue("sync_shelves"), marks = state:nilOrTrue("sync_marks"),
        highlights = state:nilOrTrue("sync_highlights") and Annotations.results() or nil }
end

--- Applique `result`, rendu par le sous-processus. Vrai si la bibliothèque affichée a changé.
function Site.receive(state, account, result, ui)
    if type(result) ~= "table" then return false end
    local changed = false
    local function step(what, func, ...)
        local ok, done = pcall(func, ...)
        if not ok then logger.warn("elzevir: non appliqué :", what, done) end
        changed = changed or ok and done == true
    end
    if result.positions then step("positions", positions().received, result.positions) end
    if result.reported or result.highlights then
        step("surlignages", Annotations.store, result.reported or {}, result.highlights)
        Annotations.wake()
    end
    if result.shelves and state:nilOrTrue("sync_shelves") then
        step("étagères", Collections.apply, result.shelves, account.address .. " " .. account.username, ui)
    end
    if result.marks and state:nilOrTrue("sync_marks") then step("livres lus et notes", Marks.apply, result.marks) end
    return changed
end

return Site
