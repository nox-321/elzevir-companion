--[[
Synchronisation silencieuse : téléchargement des livres marqués, puis inventaire. Tout s'exécute dans un
sous-processus (`elzevirtask.lua`), sans rien afficher.

COMMENT ÇA MARCHE
  · Le navigateur OPDS de KOReader fournit la liste et les noms de fichiers, comme « Synchroniser maintenant » ;
    il n'affiche rien ici. Le téléchargement, lui, est fait par le module : celui de KOReader écrit directement
    dans le fichier final, et une coupure y laisserait un livre tronqué.
  · Un livre est écrit dans `.elzevir.part`, puis renommé une fois complet.
  · Seul le catalogue Elzevir est lu : les autres renverraient chaque fois leurs derniers livres.

⚠ Le serveur démarque un livre dès qu'il a remis tout le fichier à son système. Si la connexion est coupée
juste après, un petit livre (moins de quelques Mo) est démarqué sans être arrivé, et rien ne permet de le redemander
d'ici. Les livres interrompus sont donc notés : celui qui n'est ensuite ni dans le catalogue, ni sur la liseuse, est
signalé dans « Configurer la synchronisation ».
]]

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local ffiUtil = require("ffi/util")
local http = require("socket.http")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local socket = require("socket")
local socketutil = require("socketutil")

local Inventory = require("elzevirinventory")

local PART = "/.elzevir.part"
local BLOCK_TIMEOUT_S = 15 -- sans rien recevoir ; pas de limite au total, un gros livre peut être long

local Download = {}

--- Livres interrompus

local function openJournal()
    return LuaSettings:open(DataStorage:getSettingsDir() .. "/elzevir-interrompus.lua")
end

-- `interrupted` et `lost` : chemin → vrai.
local function note(path, interrupted)
    local journal = openJournal()
    local books, lost = journal:readSetting("interrupted") or {}, journal:readSetting("lost") or {}
    books[path], lost[path] = interrupted or nil, nil
    journal:saveSetting("interrupted", books)
    journal:saveSetting("lost", lost)
    journal:flush()
end

-- Un livre interrompu qui n'est plus proposé et n'est pas arrivé a été démarqué par la coupure.
local function findLost(pending)
    local journal = openJournal()
    local books = journal:readSetting("interrupted")
    if not books or not next(books) then return end
    local offered = {}
    for _i, item in ipairs(pending) do offered[item.file] = true end
    local lost = journal:readSetting("lost") or {}
    for path in pairs(books) do
        if not offered[path] then
            books[path] = nil
            if not lfs.attributes(path, "mode") then lost[path] = true end
        end
    end
    journal:saveSetting("interrupted", books)
    journal:saveSetting("lost", lost)
    journal:flush()
end

--- Noms des livres démarqués sans être arrivés.
function Download.lostBooks()
    local names = {}
    for path in pairs(openJournal():readSetting("lost") or {}) do
        if not lfs.attributes(path, "mode") then -- recoché et téléchargé depuis
            table.insert(names, (path:match("[^/]+$"):gsub("%.[^.]*$", "")))
        end
    end
    table.sort(names)
    return names
end

function Download.forgetLost()
    local journal = openJournal()
    if journal:hasNot("lost") then return end
    journal:delSetting("lost")
    journal:flush()
end

--- Efface le fichier partiel laissé par une interruption.
function Download.cleanUp(dir)
    if dir then os.remove(dir .. PART) end
end

--- Dans le sous-processus

-- Télécharge un livre ; renvoie vrai s'il est complet et en place.
local function fetch(item, dir)
    local part = dir .. PART
    local file = io.open(part, "wb")
    if not file then return false end
    note(item.file, true)
    local size, written = 0, true
    socketutil:set_timeout(BLOCK_TIMEOUT_S, -1)
    local ok, code, headers = pcall(function()
        return socket.skip(1, http.request{
            url = item.url,
            headers = { ["Accept-Encoding"] = "identity" },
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

    local expected = ok and type(headers) == "table" and tonumber(headers["content-length"])
    if ok and code == 200 and written and size > 0 and (not expected or expected == size)
            and os.rename(part, item.file) then
        note(item.file, false)
        return true
    end
    os.remove(part)
    logger.warn("elzevir: livre non téléchargé :", ok and code or "erreur", size, expected)
    if ok and type(code) == "number" and code ~= 200 then note(item.file, false) end -- refusé, pas coupé
    return false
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

--- `job` : { server, settings (du plugin OPDS), account, identity, open_file, inventory_only }.
--- Renvoie { books = arrivés, left = restant à télécharger, cut = au moins un échec, catalog = lu ou non,
--- received = inventaire reçu, code et failure = voir `Inventory.send` }.
function Download.run(job)
    silence()
    local dir = job.settings.sync_dir
    Download.cleanUp(dir)
    local result = { books = 0, left = 0 }
    local pending = listBooks(job)
    result.catalog = pending ~= nil
    if pending then
        if #pending < (job.settings.sync_max_dl or 50) then findLost(pending) end
        for _i, item in ipairs(pending) do
            -- Remplacer le livre ouvert gênerait la lecture : il reste marqué, et viendra plus tard.
            if job.inventory_only or item.file == job.open_file then
                result.left = result.left + 1
            elseif fetch(item, dir) then
                result.books = result.books + 1
            else
                result.left = result.left + 1
                result.cut = true
            end
        end
    end
    local sent = Inventory.send(dir, job.account, job.identity)
    result.code, result.failure = sent.code, sent.failure
    result.received = sent.code == 200 and sent.data ~= nil and sent.data.received ~= nil
    return result
end

return Download
