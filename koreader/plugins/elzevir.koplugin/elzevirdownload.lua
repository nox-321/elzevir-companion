--[[
Synchronisation silencieuse : téléchargement des livres marqués, puis inventaire. Tout s'exécute dans un
sous-processus (`elzevirtask.lua`), sans rien afficher.

COMMENT ÇA MARCHE
  · Le navigateur OPDS de KOReader fournit la liste et les noms de fichiers, comme « Synchroniser maintenant » ;
    il n'affiche rien ici. Le téléchargement, lui, est fait par le module : celui de KOReader écrit directement
    dans le fichier final, et une coupure y laisserait un livre tronqué.
  · Un livre est écrit au fil de l'eau dans `.elzevir.part`, puis renommé une fois complet. Coupé, il est repris du début.
  · Seul le catalogue Elzevir est lu : les autres renverraient chaque fois leurs derniers livres.
  · L'en-tête `X-Elzevir-Ack` demande au serveur d'attendre l'accusé de réception (`elzevirreceipt.lua`) pour
    démarquer le livre : une coupure, même à la toute fin, le laisse marqué.
  · « Synchroniser maintenant » télécharge aussi par `Download.fetch` (`elzevirsync.lua`).
]]

local ffiUtil = require("ffi/util")
local http = require("socket.http")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local socket = require("socket")
local socketutil = require("socketutil")

local Cards = require("elzevircards")
local Inventory = require("elzevirinventory")
local Receipt = require("elzevirreceipt")

local PART = "/.elzevir.part"
local BLOCK_TIMEOUT_S = 15 -- sans rien recevoir ; pas de limite au total, un gros livre peut être long

local Download = {}

--- Efface le fichier partiel laissé par une interruption.
function Download.cleanUp(dir)
    if dir then os.remove(dir .. PART) end
end

--- Dans le sous-processus

--- Télécharge un livre ({ file, url, username, password }) dans `dir`, dossier de synchronisation. Vrai s'il est complet et
--- en place, l'accusé restant à envoyer ; sinon faux et le statut reçu (nil sans réponse). Bloque.
function Download.fetch(item, dir, account)
    local part = dir .. PART
    local file = io.open(part, "wb")
    if not file then return false end
    local size, written = 0, true
    socketutil:set_timeout(BLOCK_TIMEOUT_S, -1)
    local ok, code, headers = pcall(function()
        return socket.skip(1, http.request{
            url = item.url,
            headers = { ["Accept-Encoding"] = "identity", [Receipt.HEADER] = "1" },
            user = item.username,
            password = item.password,
            redirect = false, -- elle emporterait les identifiants
            sink = function(chunk)
                if not chunk then return 1 end
                written = file:write(chunk) and true or false
                size = size + #chunk
                return written and 1 or nil, "écriture impossible"
            end,
        })
    end)
    socketutil:reset_timeout()
    written = written and file:flush() and true or false
    if written then ffiUtil.fsyncOpenedFile(file) end
    written = file:close() and written

    if lfs.attributes(item.file, "mode") ~= "file" then Cards.forget(item.file) end
    local expected = ok and type(headers) == "table" and tonumber(headers["content-length"])
    if ok and code == 200 and written and size > 0 and (not expected or expected == size)
            and os.rename(part, item.file) then
        Receipt.add(item.file, account)
        return true
    end
    os.remove(part)
    logger.warn("elzevir: livre non téléchargé :", ok and code or "erreur", size, expected)
    return false, ok and type(code) == "number" and code or nil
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

--- `job` : { server, settings (du plugin OPDS), account, identity, open_file, inventory_only, deadline = heure après
--- laquelle aucun livre n'est plus commencé (nil : sans limite) }.
--- Renvoie { books = arrivés, left = restant à télécharger, cut = au moins un échec, late = arrêté par `deadline`, catalog = lu ou non,
--- received = inventaire reçu, code et failure = voir `Inventory.send` }.
function Download.run(job)
    silence()
    local dir = job.settings.sync_dir
    Download.cleanUp(dir)
    local result = { books = 0, left = 0 }
    Receipt.send(job.account) -- avant de lire le catalogue : ces livres n'ont pas à y être
    local pending = listBooks(job)
    result.catalog = pending ~= nil
    if pending then
        Receipt.removeArrived(pending)
        for _i, item in ipairs(pending) do
            -- Remplacer le livre ouvert gênerait la lecture : il reste marqué, et viendra plus tard.
            if job.inventory_only or item.file == job.open_file then
                result.left = result.left + 1
            elseif job.deadline and os.time() >= job.deadline then
                result.left = result.left + 1
                result.late = true
            elseif Download.fetch(item, dir, job.account) then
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
    return result
end

return Download
