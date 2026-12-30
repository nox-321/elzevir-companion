--[[
Textes du module, dans la langue de KOReader ; anglais si elle n'est pas disponible, ou pour un texte manquant.
Une langue = un fichier `elzevirlocales/<code>.lua` (`de`, `pt-BR`), trouvé d'après son nom : docs/TRANSLATING.md.
Le nom du dossier est propre au module : KOReader partage les noms chargés entre tous ses modules.
]]

local FALLBACK = "en"

local Lang = {}

--- Étiquette de langue d'un réglage de KOReader : « pt_BR » donne « pt-BR » ; « C », vide ou douteux, l'anglais.
function Lang.tag(locale)
    local tag = type(locale) == "string" and locale:gsub("[.@:].*", ""):gsub("_", "-") or ""
    return tag:find("^%a%a%a?$") and tag or tag:find("^%a%a%a?%-[%w-]*%w$") and tag or FALLBACK
end

local function loadMessages(code)
    local name = "elzevirlocales/" .. code
    if not package.searchpath(name, package.path) then return end
    local ok, messages = pcall(require, name)
    if ok and type(messages) == "table" then return messages end
    require("logger").warn("elzevir: traduction illisible :", code, messages)
end

--- Textes de la langue la plus précise disponible : « pt-BR », puis « pt », sinon l'anglais. Son code en second.
function Lang.messages(tag)
    while tag do
        local messages = loadMessages(tag)
        if messages then return messages, tag end
        tag = tag:match("^(.+)%-")
    end
    return loadMessages(FALLBACK) or {}, FALLBACK
end

--- Fonction de traduction : `t("clé", { nom = valeur })` remplace `{nom}` dans le texte.
function Lang.translator(tag)
    local messages, fallback = Lang.messages(tag), Lang.messages(FALLBACK)
    return function(key, params)
        local text = messages[key] or fallback[key] or key
        return (text:gsub("{(%w+)}", function(name)
            local value = params and params[name]
            return value ~= nil and tostring(value) or nil
        end))
    end
end

-- Sans réglage, KOReader suit la langue du système. Un changement prend effet au redémarrage, comme pour lui.
local function currentLocale()
    local locale = G_reader_settings and G_reader_settings:readSetting("language")
    if locale then return locale end
    local ok, gettext = pcall(require, "gettext")
    return ok and gettext.current_lang or nil
end

--- Langue de KOReader, annoncée aussi au serveur (`Accept-Language`).
Lang.current = Lang.tag(currentLocale())
Lang.t = Lang.translator(Lang.current)
--- Langue des textes affichés : « fr » pour « fr-CA ».
Lang.shown = select(2, Lang.messages(Lang.current))

--- « 23 déc. 14:10 », à l'heure de la liseuse ; avec l'année si `with_year`.
function Lang.date(timestamp, with_year)
    local date = os.date("*t", timestamp)
    return Lang.t(with_year and "date.full" or "date.dayTime", {
        day = date.day,
        month = Lang.t("date.month" .. date.month),
        year = date.year,
        time = string.format("%02d:%02d", date.hour, date.min),
    })
end

return Lang
