--[[
Synchronisation silencieuse : téléchargement des livres marqués, inventaire, surlignages et temps de lecture, puis polices.
Tout s'exécute dans un sous-processus (`elzevirtask.lua`), sans rien afficher.

COMMENT ÇA MARCHE
  · Le navigateur OPDS de KOReader fournit la liste et les noms de fichiers, comme « Synchroniser maintenant » ;
    il n'affiche rien ici. Le téléchargement, lui, est fait par le module : celui de KOReader écrit directement
    dans le fichier final, et une coupure y laisserait un livre tronqué.
  · Un livre déjà là est remplacé sous son nom actuel (`elzevirplace.lua`).
  · Un livre est écrit au fil de l'eau dans un fichier caché, puis renommé une fois complet. Coupé, un CBZ reprend où il en
    était, un EPUB du début (`elzevirpartial.lua`).
  · Seul le catalogue Elzevir est lu : les autres renverraient chaque fois leurs derniers livres.
  · L'en-tête `X-Elzevir-Ack` demande au serveur d'attendre l'accusé de réception (`elzevirreceipt.lua`) pour
    démarquer le livre : une coupure, même à la toute fin, le laisse marqué.
  · « Synchroniser maintenant » télécharge aussi par `Download.fetch` (`elzevirsync.lua`).
]]

local http = require("socket.http")
local logger = require("logger")
local socketutil = require("socketutil")

local Cards = require("elzevircards")
local Fonts = require("elzevirfonts")
local Inventory = require("elzevirinventory")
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
--- complet et en place, l'accusé restant à envoyer ; sinon faux et le statut reçu (nil sans réponse). Bloque.
function Download.fetch(item, place)
    local partial = Partial.new(item, place)
    local headers = partial:headers()
    headers["Accept-Encoding"], headers[Receipt.HEADER] = "identity", "1"
    local code
    socketutil:set_timeout(BLOCK_TIMEOUT_S, -1)
    local ok, done, problem = pcall(http.request, {
        url = item.url,
        headers = headers,
        user = item.username,
        password = item.password,
        redirect = false, -- elle emporterait les identifiants
        create = Partial.watch(item.url, function(status, answer)
            code = status
            partial:start(status, answer)
        end),
        sink = function(chunk, cut)
            if chunk then return partial:write(chunk) and 1 or nil, "écriture impossible ou réponse refusée" end
            return not cut and 1 or nil, cut
        end,
    })
    socketutil:reset_timeout()

    if partial:finish(ok and done ~= nil) then
        local kept = Download.keep(item, place, partial.path)
        partial:discard()
        if kept then return true end
    end
    logger.warn("elzevir: livre non téléchargé :", code or "pas de réponse", partial.size, partial.expected, not (ok and done) and (ok and problem or done) or "")
    return false, code
end

-- Livres marqués : liste de { file, url, username, password } ; nil si le catalogue est illisible.
local function listBooks(job)
    local OPDSBrowser = require("opdsbrowser")
    local failed = false
    local browser = OPDSBrowser:extend{
        settings = job.settings,
        servers = { job.server },
        downloads = {},
        pending_syncs = {},
        _manager = {}, -- rien de ce que note le navigateur n'est enregistré
        sync = true,
        sync_force = true,
    }
    browser.fetchFeed = function(self, url, headers_only)
        local feed = OPDSBrowser.fetchFeed(self, url, headers_only)
        if not feed and not headers_only then failed = true end
        return feed
    end
    local ok, problem = pcall(browser.fillPendingSyncs, browser, job.server)
    if not ok then logger.warn("elzevir: catalogue illisible", problem) end
    if not ok or failed then return end
    return browser.pending_syncs
end

local function silence()
    local UIManager = require("ui/uimanager")
    UIManager.show = function() end
    UIManager.forceRePaint = function() end
end

--- `job` : { server, settings (du plugin OPDS), account, identity, open_file, inventory_only, fonts = les synchroniser
--- ou non, deadline = heure après laquelle aucun fichier n'est plus commencé (nil : sans limite) }.
--- Renvoie { books = arrivés, left = restant à télécharger, cut = au moins un échec, late = arrêté par `deadline`, catalog = lu ou non,
--- received = inventaire reçu, code et failure = voir `Inventory.send`,
--- fonts = voir `Fonts.sync` }.
function Download.run(job)
    silence()
    local dir = job.settings.sync_dir
    Download.cleanUp(dir)
    local result = { books = 0, left = 0 }
    Receipt.send(job.account) -- avant de lire le catalogue : ces livres n'ont pas à y être
    local place = Place.new{ dir = dir, account = job.account, identity = job.identity, open_file = job.open_file }
    local pending = listBooks(job)
    result.catalog = pending ~= nil
    if pending then
        Receipt.removeArrived(pending, place)
        Partial.prune(pending, place)
        for _i, item in ipairs(pending) do
            -- Remplacer le livre ouvert gênerait la lecture : il reste marqué, et viendra plus tard.
            if job.inventory_only then
                result.left = result.left + 1
            elseif job.deadline and os.time() >= job.deadline then
                result.left = result.left + 1
                result.late = true
            elseif place:isOpen(item) then
                result.left = result.left + 1
            elseif Download.fetch(item, place) then
                result.books = result.books + 1
            else
                result.left = result.left + 1
                result.cut = true
            end
        end
    end
    if result.books > 0 then Receipt.send(job.account) end
    local sent = Inventory.send(dir, job.account, job.identity)
    result.code, result.failure = sent.code, sent.failure
    result.received = sent.code == 200 and sent.data ~= nil and sent.data.received ~= nil
    -- À la mise en veille, le temps manque pour attendre KOReader.
    local ok, problem = pcall(Reading.send, job.account, job.identity, sent, not job.inventory_only)
    if not ok then logger.warn("elzevir: journal de lecture non envoyé", problem) end
    if job.fonts and not job.inventory_only then
        local synced, fonts = pcall(Fonts.sync, job.account, job.deadline)
        if synced then result.fonts = fonts else logger.warn("elzevir: polices non synchronisées", fonts) end
    end
    return result
end

return Download
