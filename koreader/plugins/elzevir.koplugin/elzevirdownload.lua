--[[
Synchronisation : téléchargement des livres marqués, inventaire, surlignages et temps de lecture, puis polices. Tout
s'exécute dans un sous-processus (`elzevirtask.lua`), sans rien afficher : elle sert à la synchronisation automatique
(`elzevirauto.lua`) et à « Synchroniser maintenant » (`elzevirsync.lua`), qui suit l'avancement dans un petit fichier.

COMMENT ÇA MARCHE
  · Le navigateur OPDS de KOReader fournit la liste et les noms de fichiers. Le téléchargement des livres d'Elzevir est fait
    par le module : celui de KOReader écrit directement dans le fichier final, et une coupure y laisserait un livre tronqué.
  · Un livre déjà là est remplacé sous son nom actuel (`elzevirplace.lua`).
  · Un livre est écrit au fil de l'eau dans un fichier caché, puis renommé une fois complet. Coupé, un CBZ reprend où il en
    était, un EPUB du début (`elzevirpartial.lua`).
  · Automatique : seul le catalogue Elzevir est lu, les autres renverraient chaque fois leurs derniers livres. Manuelle :
    tous les catalogues cochés ; les livres des autres sont téléchargés par le plugin OPDS.
  · L'en-tête `X-Elzevir-Ack` demande au serveur d'attendre l'accusé de réception (`elzevirreceipt.lua`) pour
    démarquer le livre : une coupure, même à la toute fin, le laisse marqué.
]]

local http = require("socket.http")
local logger = require("logger")
local socketutil = require("socketutil")

local Cards = require("elzevircards")
local Fonts = require("elzevirfonts")
local Https = require("elzevirhttps")
local Inventory = require("elzevirinventory")
local News = require("elzevirnews")
local Partial = require("elzevirpartial")
local Place = require("elzevirplace")
local Reading = require("elzevirreading")
local Receipt = require("elzevirreceipt")

local BLOCK_TIMEOUT_S = 15 -- sans rien recevoir ; pas de limite au total, un gros livre peut être long

local Download = {}

--- Efface le fichier partiel laissé par une interruption, sauf celui d'un CBZ, qui sera repris.
function Download.cleanUp(dir)
    if dir then os.remove(Partial.plainPath(dir)) end
end

--- Dans le sous-processus

--- Range le livre complet `part` et note l'accusé à envoyer. Faux s'il n'a pas pu l'être.
function Download.keep(item, place, part)
    local path, replaces = place:put(item, part)
    if not path then return false end
    if not replaces then Cards.forget(path) end
    Receipt.add(path, place.account)
    return true
end

--- Télécharge un livre ({ file, url, username, password }) et le range avec `place` (`elzevirplace.lua`). Vrai s'il est
--- complet et en place, l'accusé restant à envoyer ; sinon faux, le statut reçu (nil sans réponse), et la cause si le serveur
--- n'a pas été reconnu. `note`, facultatif :
--- voir `noter`. Bloque.
function Download.fetch(item, place, note)
    local partial = Partial.new(item, place)
    local headers = partial:headers()
    headers["Accept-Encoding"], headers[Receipt.HEADER] = "identity", "1"
    local code
    socketutil:set_timeout(BLOCK_TIMEOUT_S, -1)
    local cause, ok, done, problem = Https.call(item.url, function()
        return http.request{
            url = item.url,
            headers = headers,
            user = item.username,
            password = item.password,
            redirect = false, -- elle emporterait les identifiants
            create = Partial.watch(item.url, function(status, answer)
                code = status
                partial:start(status, answer)
                if note then note("size", partial.expected or 0, partial.path) end
            end),
            sink = function(chunk, cut)
                if chunk then return partial:write(chunk) and 1 or nil, "écriture impossible ou réponse refusée" end
                return not cut and 1 or nil, cut
            end,
        }
    end)
    socketutil:reset_timeout()

    if partial:finish(ok and done ~= nil) then
        local kept = Download.keep(item, place, partial.path)
        partial:discard()
        if kept then return true end
    end
    logger.warn("elzevir: livre non téléchargé :", code or "pas de réponse", partial.size, partial.expected, not (ok and done) and (ok and problem or done) or "",
        cause and "certificat : " .. cause or "")
    return false, code, cause
end

-- Livres à télécharger de `servers`. Renvoie le navigateur, la liste de { file, url, username, password, catalog }, et ce
-- que le plugin OPDS voudrait retenir (adresse du catalogue → dernier livre). Un catalogue illisible est dans `unread`.
-- `own` : adresse de celui d'Elzevir, dont le certificat est vérifié ; en dernier, la cause s'il ne l'a pas été.
local function listBooks(servers, settings, own)
    local OPDSBrowser = require("opdsbrowser")
    local unread, last, current, cause = {}, {}, nil, nil
    local browser = OPDSBrowser:extend{
        settings = settings,
        servers = servers,
        downloads = {},
        pending_syncs = {},
        _manager = {}, -- rien de ce que note le navigateur n'est enregistré
        sync = true,
        sync_force = true,
    }
    browser.fetchFeed = function(self, url, headers_only)
        local feed
        if current.url == own then
            local refused, ok, answer = Https.call(url, function() return OPDSBrowser.fetchFeed(self, url, headers_only) end)
            if not ok then error(answer, 0) end
            cause, feed = cause or refused, answer
        else
            feed = OPDSBrowser.fetchFeed(self, url, headers_only)
        end
        if not feed and not headers_only then unread[current.url] = true end
        return feed
    end
    for _i, server in ipairs(servers) do
        current = server
        local ok, problem = pcall(browser.fillPendingSyncs, browser, server)
        if not ok then
            logger.warn("elzevir: catalogue illisible", problem)
            unread[server.url] = true
        end
        last[server.url] = server.last_download
    end
    return browser, browser.pending_syncs, last, unread, cause
end

local function silence()
    local UIManager = require("ui/uimanager")
    UIManager.show = function() end
    UIManager.forceRePaint = function() end
end

--- Avancement, écrit dans un fichier que lit `Download.readProgress` : une ligne par étape.
local function noter(path)
    local file = path and io.open(path, "w")
    if not file then return function() end end
    return function(...)
        file:write(table.concat({ ... }, "\t"), "\n")
        file:flush()
    end
end

local function titleOf(item)
    return (item.file:match("[^/]+$"):gsub("%.%w+$", ""):gsub("%c", " "))
end

-- Un livre du catalogue Elzevir.
local function fetchOurs(item, place, browser, note)
    local done, code, cause = Download.fetch(item, place, note)
    if done or not code or code < 300 or code >= 400 then return done, cause end
    -- Redirection : le module n'en suit pas, le plugin OPDS si. Il écrirait sur le fichier d'un autre livre.
    local part = Partial.plainPath(place.dir)
    local refused, ok, saved = Https.call(item.url, function()
        return browser:downloadFile(part, item.url, item.username, item.password)
    end)
    return ok and saved == true and Download.keep(item, place, part), refused
end

--- `job` : { servers = catalogues à lire, settings (du plugin OPDS), account = compte Elzevir (nil sans lui), identity,
--- open_file, inventory_only, fonts = les synchroniser ou non, progress = fichier d'avancement (nil : aucun),
--- news = voir `News.due`, deadline = heure après laquelle aucun fichier n'est plus commencé (nil : sans limite) }.
--- Renvoie { books = arrivés, titles = leurs titres, left = restant à télécharger, cut = au moins un échec, late = arrêté par `deadline`,
--- open_book = le livre ouvert n'a pas été remplacé, catalog = celui d'Elzevir a été lu, unread = autres catalogues
--- illisibles (titres), received = inventaire reçu, code et failure = voir `Inventory.send`, inventory = réponse du serveur
--- (nombres), certificate = cause si le serveur n'a pas été reconnu (voir `Https.call`), unknown = empreintes des livres qui en sont absents, fonts = voir `Fonts.sync`, news = voir `News.run`,
--- last_downloads, pending = livres d'autres catalogues non téléchargés }.
function Download.run(job)
    silence()
    local note = noter(job.progress)
    local dir, account = job.settings.sync_dir, job.account
    Download.cleanUp(dir)
    local result = { books = 0, titles = {}, left = 0, unread = {}, pending = {} }
    if account then Receipt.send(account) end -- avant de lire le catalogue : ces livres n'ont pas à y être
    local place = account and Place.new{ dir = dir, account = account, identity = job.identity, open_file = job.open_file }
    local browser, pending, unread
    browser, pending, result.last_downloads, unread, result.certificate = listBooks(job.servers, job.settings, account and account.server.url)
    local function isOurs(item) return account ~= nil and item.catalog == account.server.url end
    result.catalog = account == nil or not unread[account.server.url]
    for _i, server in ipairs(job.servers) do
        if unread[server.url] and not (account and server.url == account.server.url) then
            table.insert(result.unread, server.title or server.url)
        end
    end
    if place then
        Receipt.removeArrived(pending, place, isOurs)
        local ours = {}
        for _i, item in ipairs(pending) do
            if isOurs(item) then table.insert(ours, item) end
        end
        if result.catalog then Partial.prune(ours, place) end
    end
    for i, item in ipairs(pending) do
        local ours = isOurs(item)
        note("book", i, #pending, ours and "" or item.file, titleOf(item))
        local arrived, waits = false, false
        if job.inventory_only then
            waits = true
        elseif job.deadline and os.time() >= job.deadline then
            waits, result.late = true, true
        elseif ours and place:isOpen(item) then
            -- Remplacer le livre ouvert gênerait la lecture : il reste marqué, et viendra plus tard.
            waits, result.open_book = true, true
        elseif ours then
            local cause
            arrived, cause = fetchOurs(item, place, browser, note)
            result.certificate = result.certificate or cause
        else
            note("size", 0, item.file)
            arrived = browser:downloadFile(item.file, item.url, item.username, item.password) == true
        end
        if arrived then
            result.books = result.books + 1
            table.insert(result.titles, titleOf(item))
            note("arrived")
        else
            result.left = result.left + 1
            result.cut = result.cut or not waits
            if not ours then table.insert(result.pending, item) end
        end
    end
    note("after")
    if not account then
        result.no_account = true
        return result
    end

    if result.books > 0 then Receipt.send(account) end
    local sent = Inventory.send(dir, account, job.identity)
    result.code, result.failure = sent.code, sent.failure
    result.certificate = result.certificate or sent.headers and sent.headers.certificate
    result.received = sent.code == 200 and sent.data ~= nil and sent.data.received ~= nil
    if result.received then
        result.inventory = { received = sent.data.received, matched = sent.data.matched, unknown = sent.data.unknown }
        if sent.unknown_files then
            result.unknown = {}
            for _i, file in ipairs(sent.unknown_files) do table.insert(result.unknown, file.md5) end
        end
    end
    -- Refusé : chaque demande de plus compterait comme un essai refusé. Sans réponse : inutile d'insister.
    if sent.code == 401 or not sent.code and not sent.failure then return result end
    -- À la mise en veille, le temps manque pour attendre KOReader.
    local ok, site = pcall(Reading.send, account, job.identity, sent, not job.inventory_only, { corrections = job.corrections,
        site = job.site })
    if ok then result.site = site else logger.warn("elzevir: journal de lecture non envoyé", site) end
    if job.fonts and not job.inventory_only then
        local synced, fonts = pcall(Fonts.sync, account, job.deadline)
        if synced then result.fonts = fonts else logger.warn("elzevir: polices non synchronisées", fonts) end
    end
    if job.news and result.received then
        local asked, news = pcall(News.run, job.news, account)
        if not asked then logger.warn("elzevir: nouvelle version non recherchée", news) end
        result.news = asked and news or { tried = os.time() }
    end
    return result
end

--- Dans KOReader

--- Avancement noté dans `path` : { number, total, title, books = arrivés, size = taille attendue (0 : inconnue), part =
--- fichier en cours, other = fichier final d'un livre d'un autre catalogue, after = livres finis }. Nil avant le premier
--- livre.
function Download.readProgress(path)
    local file = io.open(path, "r")
    if not file then return end
    local content = file:read("*a")
    file:close()
    local progress, books = nil, 0
    for line in content:gmatch("([^\n]*)\n") do -- une ligne pas encore finie attend
        local kind, rest = line:match("^(%l+)\t?(.*)$")
        if kind == "book" then
            local number, total, other, title = rest:match("^(%d+)\t(%d+)\t([^\t]*)\t(.*)$")
            progress = { number = tonumber(number), total = tonumber(total), title = title, size = 0,
                other = other ~= "" and other or nil }
        elseif kind == "size" and progress then
            local size, part = rest:match("^(%d+)\t(.*)$")
            progress.size, progress.part = tonumber(size) or 0, part
        elseif kind == "arrived" and progress then
            books = books + 1
            progress.part, progress.other = nil, nil
        elseif kind == "after" then
            progress = progress or { number = 0, total = 0, size = 0 }
            progress.after, progress.part, progress.other = true, nil, nil
        end
    end
    if progress then progress.books = books end
    return progress
end

return Download
