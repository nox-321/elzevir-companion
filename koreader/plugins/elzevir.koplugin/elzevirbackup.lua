--[[
Sauvegarde et restauration des réglages : conversion Lua ↔ JSON, lecture et écriture des fichiers.
Le tri de ce qui peut voyager est dans `elzevirsettings.lua`.

Un document reçu est une donnée : il n'est jamais exécuté. Il est décodé, trié, puis réécrit avec
`dump`, qui ne produit que des tables, des nombres, des booléens et des chaînes échappées.
]]

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local Version = require("version")
local dump = require("dump")
local ffiUtil = require("ffi/util")
local json = require("json")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")

local Auto = require("elzevirauto")
local Settings = require("elzevirsettings")
local SimpleMenu = require("elzevirmenu")
local t = require("elzevirlang").t

local FORMAT = 1
local MAX_BODY = 1024 * 1024 -- limite du serveur
local MAX_DEPTH = 30

local Backup = {}

--- Conversion

-- JSON n'a ni clé numérique, ni chaîne d'octets quelconques. Une suite 1..n devient un tableau,
-- une table à clés textuelles un objet ; tout le reste passe par ces deux formes.
local PAIRS = "__elzevir_pairs"
local BYTES = "__elzevir_hex"

local function isUtf8(text)
    return util.fixUtf8(text, "") == text
end

local function encode(value)
    if type(value) == "string" and not isUtf8(value) then
        return { [BYTES] = (value:gsub(".", function(c) return string.format("%02x", c:byte()) end)) }
    elseif type(value) ~= "table" then
        return value
    end
    local count, only_text = 0, true
    for k in pairs(value) do
        count = count + 1
        if type(k) ~= "string" or k:sub(1, 10) == "__elzevir_" or not isUtf8(k) then only_text = false end
    end
    local result = {}
    if only_text then
        for k, v in pairs(value) do result[k] = encode(v) end
    elseif count == #value then
        for i, v in ipairs(value) do result[i] = encode(v) end
    else
        for k, v in pairs(value) do table.insert(result, { encode(k), encode(v) }) end
        result = { [PAIRS] = result }
    end
    return result
end

local function decode(value, depth)
    local kind = type(value)
    if kind == "string" or kind == "number" or kind == "boolean" then return value end
    if kind ~= "table" or depth > MAX_DEPTH then error("valeur inattendue", 0) end
    if type(value[BYTES]) == "string" then
        local hex = value[BYTES]
        if #hex % 2 == 1 or hex:find("[^%x]") then error("octets illisibles", 0) end
        return (hex:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
    end
    local result = {}
    if type(value[PAIRS]) == "table" then
        for _i, pair in ipairs(value[PAIRS]) do
            if type(pair) ~= "table" or pair[1] == nil or pair[2] == nil then error("paire illisible", 0) end
            local key = decode(pair[1], depth + 2)
            if type(key) == "table" or key ~= key then error("clé illisible", 0) end
            result[key] = decode(pair[2], depth + 2)
        end
        return result
    end
    for k, v in pairs(value) do result[k] = decode(v, depth + 1) end
    return result
end

--- Table Lua → texte JSON, et retour. Exposés pour les essais.
function Backup.toJson(data) return json.encode(encode(data)) end
function Backup.fromJson(text) return decode(json.decode(text), 1) end

--- Fichiers

local function dataPath(name)
    if name == Settings.READER then return DataStorage:getDataDir() .. "/settings.reader.lua" end
    return DataStorage:getSettingsDir() .. name:sub(#"settings" + 1) .. ".lua"
end

local function menuContext(name)
    for context, file_name in pairs(Settings.MENU_ORDER) do
        if file_name == name then return context end
    end
end

-- Réglages d'un fichier, sous forme de `LuaSettings`. Ceux que KOReader et SimpleUI gardent en
-- mémoire sont pris là : ils réécriraient les anciennes valeurs par-dessus le fichier.
local function open(name)
    if name == Settings.READER then return G_reader_settings end
    local path = dataPath(name)
    if name == Settings.SIMPLEUI then
        local store = package.loaded["infra/sui_store"]
        if store and type(store.iterateKeys) == "function" then
            local _next, data = store:iterateKeys()
            if type(data) == "table" then
                return LuaSettings:extend{ file = path, data = data }
            end
        end
    end
    return LuaSettings:open(path)
end

-- Réglages du module sauvegardés avec le mode simple.
local KEPT_BY_ELZEVIR = {
    "topbar", "bottombar", "bars", "bars_mine", "bars_gesture", "sync_fonts", "sync_metadata", "sync_summary",
    "sync_shelves", "sync_marks", "sync_highlights",
    "update_notify", "update_backup",
}

-- Contenu à sauvegarder d'un fichier ; nil s'il n'existe pas.
local function read(name, state)
    if name == Settings.ELZEVIR then
        local data = { simple_mode = SimpleMenu.isEnabled() }
        for _i, key in ipairs(KEPT_BY_ELZEVIR) do data[key] = state:readSetting(key) end
        data.auto_sync = Auto.choices()
        return data
    end
    local context = menuContext(name)
    if context then
        local path = SimpleMenu.userFile(context)
        local ok, order = pcall(dofile, path or "")
        return path and ok and type(order) == "table" and order or nil
    end
    if name ~= Settings.READER and lfs.attributes(dataPath(name), "mode") ~= "file" then return end
    return open(name).data
end

local function filter(file, data)
    local kept, refused = Settings.filter(file, data)
    local context = menuContext(file.name)
    if context and next(kept) and not SimpleMenu.isValidOrder(context, kept) then return {}, refused + 1 end
    return kept, refused
end

--- Document à envoyer, sans l'identité de la liseuse, et nombre de réglages écartés.
--- `state` : réglages du plugin.
function Backup.create(state)
    local files, refused = {}, 0
    for _i, file in ipairs(Settings.FILES) do
        local data = read(file.name, state)
        if data then
            local kept, count = filter(file, data)
            refused = refused + count
            -- Un objet vide serait écrit `[]`, que le serveur refuse.
            if next(kept) then files[file.name] = encode(kept) end
        end
    end
    return {
        format = FORMAT,
        koreader_version = tostring(Version:getCurrentRevision() or "?"):sub(1, 40),
        files = files,
    }, refused
end

--- Texte JSON de ce document avec l'identité `fields` (`elzevirdevice.lua`) ; nil, un message et la cause sinon.
function Backup.encode(document, fields)
    local complete = {}
    for key, value in pairs(document) do complete[key] = value end
    for key, value in pairs(fields) do complete[key] = value end
    local ok, body = pcall(json.encode, complete)
    if not ok then return nil, t("backup.notConvertible"), body end
    if #body > MAX_BODY then return nil, t("backup.tooLarge") end
    return body
end

--- Partie utilisable d'un document reçu : nom de fichier → réglages triés. Nil si rien ne l'est.
function Backup.parse(document)
    if type(document) ~= "table" or document.format ~= FORMAT or type(document.files) ~= "table" then return end
    local plan, refused = {}, 0
    for _i, file in ipairs(Settings.FILES) do
        local content = document.files[file.name]
        if content ~= nil then
            local ok, data = pcall(decode, content, 1)
            if not ok or type(data) ~= "table" then return end
            local kept, count = filter(file, data)
            refused = refused + count
            if next(kept) then plan[file.name] = kept end
        end
    end
    if not next(plan) then return end
    return plan, refused
end

--- Copie les fichiers actuels ; renvoie le dossier, ou nil si une copie manque.
function Backup.copyCurrent()
    local base = DataStorage:getSettingsDir() .. "/elzevir-avant-restauration"
    local folder = base .. "/" .. os.date("%Y-%m-%d_%H-%M-%S")
    if not util.makePath(folder) then return end
    G_reader_settings:flush()
    local paths = {}
    for _i, file in ipairs(Settings.FILES) do table.insert(paths, dataPath(file.name)) end
    for _i, context in ipairs(SimpleMenu.CONTEXTS) do
        local path = SimpleMenu.userFile(context)
        if path then table.insert(paths, path) end
    end
    for _i, path in ipairs(paths) do
        local size = lfs.attributes(path, "size")
        if size then
            local copy = folder .. "/" .. ffiUtil.basename(path)
            if ffiUtil.copyFile(path, copy) or lfs.attributes(copy, "size") ~= size then return end
        end
    end
    return folder
end

local function isSaved(settings)
    local ok, saved = pcall(dofile, settings.file)
    return ok and type(saved) == "table" and dump(saved, nil, true) == dump(settings.data, nil, true)
end

--- Écrit les réglages triés. À appeler écran fermé, juste avant de quitter : à la fermeture,
--- KOReader enregistre encore ses réglages. Renvoie les noms des fichiers non écrits (« menus » pour ceux des menus).
--- `state` : réglages du plugin, que l'appelant enregistre. `keep_display` : voir `Settings.merge`.
function Backup.apply(plan, state, keep_display)
    local failed = {}
    for _i, file in ipairs(Settings.FILES) do
        local received = plan[file.name]
        if received and file.name ~= Settings.ELZEVIR and not menuContext(file.name) then
            util.makePath((ffiUtil.dirname(dataPath(file.name))))
            local settings = open(file.name)
            Settings.merge(file, settings.data, received, keep_display)
            settings:flush()
            if not isSaved(settings) then table.insert(failed, file.name) end
        end
    end

    local simple = SimpleMenu.isEnabled()
    local elzevir = plan[Settings.ELZEVIR]
    if elzevir then simple = elzevir.simple_mode end
    -- Absent d'une sauvegarde ancienne : garder le choix fait ici.
    for _i, key in ipairs(KEPT_BY_ELZEVIR) do
        if elzevir and elzevir[key] ~= nil then state:saveSetting(key, elzevir[key]) end
    end
    if elzevir and elzevir.auto_sync then Auto.apply(elzevir.auto_sync) end
    local ok = SimpleMenu.disable()
    for context, name in pairs(Settings.MENU_ORDER) do
        if plan[name] and ok then ok = SimpleMenu.writeUserFile(context, dump(plan[name], nil, true)) end
    end
    if simple and ok then ok = SimpleMenu.enable() end
    if not ok then table.insert(failed, "menus") end
    return failed
end

return Backup
