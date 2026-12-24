--[[
Identité de la liseuse, jointe aux sauvegardes et à l'inventaire. Contrat : docs/SPEC-LISEUSES.md §2 et §3.

  · L'identifiant est tiré au hasard une seule fois ; le nom est choisi par l'utilisateur, le modèle à défaut.
  · Les deux sont dans `settings/elzevir.lua`, sous des clés que `elzevirsettings.lua` ne connaît pas :
    ils ne sont ni sauvegardés, ni remplacés par une restauration.
]]

local Device = require("device")
local logger = require("logger")
local random = require("random")
local sha2 = require("ffi/sha2")

local ID_KEY, NAME_KEY = "device_id", "device_name"

local Identity = {
    MAX_NAME = 40, -- caractères, limite du serveur
}

-- `random` part de l'heure : deux liseuses allumées à la même seconde tireraient le même identifiant.
local function randomId()
    local file = io.open("/dev/urandom", "rb")
    local bytes = file and file:read(16)
    if file then file:close() end
    if bytes and #bytes == 16 then
        return (bytes:gsub(".", function(c) return ("%02x"):format(c:byte()) end))
    end
    return sha2.md5(table.concat({ random.uuid(), os.time(), os.clock(), tostring({}) }, " "))
end

-- 40 premiers caractères (UTF-8).
local function shorten(text)
    local count = 0
    for position in text:gmatch("()[^\128-\191]") do
        count = count + 1
        if count > Identity.MAX_NAME then return text:sub(1, position - 1) end
    end
    return text
end

--- Modèle de la liseuse ; c'est aussi le nom qu'envoyaient les versions sans identifiant.
function Identity.model()
    return tostring(Device.model or "KOReader"):sub(1, 80)
end

--- Nom saisi, mis en forme ; le modèle s'il est vide, nil s'il est trop long.
function Identity.cleanName(input)
    local name = input:gsub("[%z\1-\32\127]+", " "):gsub("^ ", ""):gsub(" $", "")
    if name == "" then return shorten(Identity.model()) end
    return shorten(name) == name and name or nil
end

--- `state` : réglages du plugin.
function Identity.name(state)
    local name = state:readSetting(NAME_KEY)
    return type(name) == "string" and Identity.cleanName(name) or shorten(Identity.model())
end

-- `LuaSettings:flush` ne signale pas une écriture impossible : relire le fichier.
local function save(state, key, value)
    state:saveSetting(key, value)
    state:flush()
    local ok, saved = pcall(dofile, state.file)
    return ok and type(saved) == "table" and saved[key] == value
end

--- Enregistre un nom rendu par `cleanName` ; faux si l'écriture échoue.
function Identity.setName(state, name)
    return save(state, NAME_KEY, name)
end

--- Identifiant, tiré au premier appel ; nil s'il ne peut pas être gardé : un nouveau à chaque
--- démarrage passerait pour autant de liseuses.
function Identity.id(state)
    local id = state:readSetting(ID_KEY)
    if type(id) == "string" and #id == 32 and not id:find("[^0-9a-f]") then return id end
    id = randomId()
    if save(state, ID_KEY, id) then return id end
    state:delSetting(ID_KEY)
    logger.warn("elzevir: identifiant de la liseuse non enregistré, envoi sans lui")
end

--- Champs à joindre à un envoi.
function Identity.fields(state)
    local id = Identity.id(state)
    return {
        device = Identity.model(),
        device_id = id,
        name = id and Identity.name(state),
        model = id and Identity.model(),
    }
end

--- Appelle `send(fields)`, qui renvoie le statut puis le reste de la réponse. Un serveur antérieur aux
--- identifiants refuse les champs qu'il ne connaît pas (400) : la requête est refaite sans eux.
function Identity.send(fields, send)
    local code, data, headers = send(fields)
    if code == 400 and fields.device_id then return send{ device = fields.device } end
    return code, data, headers
end

--- Origine d'une sauvegarde de la liste reçue (un champ absent y est `null`, qui n'est pas nil).
--- `own` : faite par cette liseuse ; `same_model` : faux aussi si le modèle est inconnu ;
--- `name` : nom à afficher ; `model` : nil s'il est inconnu ou déjà dit par le nom.
function Identity.origin(backup, id)
    local function text(value)
        return type(value) == "string" and value ~= "" and value:sub(1, 200) or nil
    end
    local device_id, model = text(backup.device_id), text(backup.model)
    local own = id ~= nil and device_id == id
    local name = text(backup.name) or text(backup.device) or "?"
    return {
        own = own,
        identified = device_id ~= nil,
        same_model = model == Identity.model() or own and not model,
        name = name,
        model = model ~= name and model or nil,
    }
end

return Identity
