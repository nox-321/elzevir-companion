--[[
Accusés de réception : Elzevir ne démarque un livre qu'une fois confirmé par la liseuse. Contrat :
docs/SPEC-ACCUSE-RECEPTION.md.

COMMENT ÇA MARCHE
  · Un livre complet et en place est noté dans `settings/elzevir-recus.lua` (`books` : chemin → compte), puis
    signalé au serveur par son empreinte. Il est oublié quand le serveur l'a confirmé.
  · Un accusé qui n'est pas parti est renvoyé avant de relire le catalogue. S'il ne part toujours pas, le livre,
    encore proposé, n'est pas téléchargé de nouveau.
  · L'empreinte est calculée à l'envoi : un livre effacé depuis n'est pas confirmé, et sera donc retéléchargé.
  · Un compte ne confirme que ce qu'il a téléchargé : les accusés d'un autre compte sont abandonnés.
]]

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local json = require("json")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")

local Net = require("elzevirnet")

local FORMAT = 1
local PATH = "/device/received"

local Receipt = {
    HEADER = "X-Elzevir-Ack", -- à « 1 » : le serveur attend l'accusé pour démarquer
}

-- Relu à chaque fois : le sous-processus de téléchargement l'écrit, l'écran le lit.
local function open()
    local journal = LuaSettings:open(DataStorage:getSettingsDir() .. "/elzevir-recus.lua")
    return journal, journal:readSetting("books") or {}
end

local function save(journal, books)
    journal:saveSetting("books", books)
    journal:flush()
end

local function owner(account)
    return account.username .. " " .. account.address
end

--- Note un livre complet et en place.
function Receipt.add(path, account)
    local journal, books = open()
    books[path] = owner(account)
    save(journal, books)
end

--- Envoie les accusés en attente ; sans réseau s'il n'y en a pas. Bloque jusqu'à la réponse.
function Receipt.send(account)
    local journal, books = open()
    if not next(books) then return end
    local kept, hashes = {}, {}
    for path, name in pairs(books) do
        local md5 = name == owner(account) and lfs.attributes(path, "mode") == "file" and util.partialMD5(path)
        if md5 then
            kept[path] = name
            table.insert(hashes, md5)
        end
    end
    if #hashes > 0 then
        local code, data = Net.request("POST", account.address .. PATH, json.encode({ format = FORMAT, books = hashes }),
            { Authorization = Net.basicAuth(account.username, account.password) })
        -- 404 : serveur antérieur aux accusés, il a déjà démarqué. Au pire, le livre sera retéléchargé.
        if code == 200 and data and data.received or code == 404 then
            kept = {}
        else
            logger.info("elzevir: accusé de réception gardé pour la prochaine fois :", code or "pas de réponse")
        end
    end
    save(journal, kept)
end

--- Retire de `items` les livres déjà arrivés dont l'accusé n'est pas encore parti. À appeler après `Receipt.send`.
--- `place` : voir `elzevirplace.lua`. `concerns(item)`, facultatif : faux pour un livre d'un autre catalogue.
function Receipt.removeArrived(items, place, concerns)
    local _journal, books = open()
    for i = #items, 1, -1 do
        if (not concerns or concerns(items[i])) and place:hasArrived(items[i], books) then table.remove(items, i) end
    end
end

return Receipt
