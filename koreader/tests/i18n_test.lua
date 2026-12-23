-- Tests des traductions du module. Depuis device/koreader : luajit tests/i18n_test.lua
local PLUGIN = "plugins/elzevir.koplugin"
package.path = PLUGIN .. "/?.lua;" .. package.path
local Lang = require("elzevirlang")

local failures = 0
local function check(label, condition)
    if not condition then
        failures = failures + 1
        print("ÉCHEC : " .. label)
    end
end

local function listFiles(pattern)
    local names, pipe = {}, io.popen("ls " .. pattern)
    for name in pipe:lines() do table.insert(names, name) end
    pipe:close()
    return names
end

local function readFile(path)
    local file = assert(io.open(path))
    local content = file:read("*a")
    file:close()
    return content
end

-- « count,title » : paramètres d'un texte, triés, sans doublon.
local function params(text)
    local names, seen = {}, {}
    for name in text:gmatch("{(%w+)}") do
        if not seen[name] then table.insert(names, name) end
        seen[name] = true
    end
    table.sort(names)
    return table.concat(names, ",")
end

--- Mêmes clés et mêmes paramètres partout

local languages, count = {}, 0
for _, path in ipairs(listFiles(PLUGIN .. "/elzevirlocales/*.lua")) do
    local code = path:match("([^/]+)%.lua$")
    languages[code] = dofile(path)
    count = count + 1
    check(code .. " : nom de fichier attendu, comme « de » ou « pt-BR »", Lang.tag(code) == code)
    -- Dans une table Lua, une clé écrite deux fois passe inaperçue.
    local seen = {}
    for key in readFile(path):gmatch('\n%s*%["([^"]+)"%] =') do
        check(code .. " : clé en double, " .. key, not seen[key])
        seen[key] = true
    end
end
check("français et anglais présents", languages.fr and languages.en)

local reference = languages.fr
for code, messages in pairs(languages) do
    for key, text in pairs(reference) do
        local translated = messages[key]
        check(code .. " : clé manquante, " .. key, translated ~= nil)
        if translated ~= nil then
            check(code .. " : texte vide, " .. key, type(translated) == "string" and translated:find("%S"))
            check(code .. " : paramètres différents, " .. key, params(tostring(translated)) == params(text))
        end
    end
    for key in pairs(messages) do check(code .. " : clé en trop, " .. key, reference[key] ~= nil) end
end

--- Clés utilisées par le code

local source = ""
for _, path in ipairs(listFiles(PLUGIN .. "/*.lua")) do source = source .. readFile(path) end
for key in pairs(reference) do
    -- Mois : « date.month » suivi du numéro.
    check("clé inutilisée, " .. key, source:find('"' .. key:gsub("%d+$", "") .. '"', 1, true))
end
for key in source:gmatch('[^%w.]t%("([%w.]+)"[,)]') do check("clé inconnue, " .. key, reference[key] ~= nil) end

--- Choix de la langue et repli

for locale, tag in pairs{ fr = "fr", fr_FR = "fr-FR", ["fr_FR.UTF-8"] = "fr-FR", pt_BR = "pt-BR", C = "en",
        ["en_US:en"] = "en-US", [""] = "en", ["../fr"] = "en", ["fr\r\nX: 1"] = "en" } do
    check(("étiquette de « %s »"):format(locale), Lang.tag(locale) == tag)
end
check("étiquette sans réglage", Lang.tag(nil) == "en")

check("variante régionale", Lang.translator("fr-CA")("button.cancel") == languages.fr["button.cancel"])
check("langue absente : anglais", Lang.translator("tlh")("button.cancel") == languages.en["button.cancel"])

package.loaded["elzevirlocales/fr"] = { ["setup.address"] = "{a} {b} {a}" }
local t = Lang.translator("fr")
check("clé manquante : anglais", t("button.cancel") == languages.en["button.cancel"])
check("clé inconnue : la clé", t("nothing.here") == "nothing.here")
check("paramètres remplacés une seule fois", t("setup.address", { a = "{b} %1", b = 2 }) == "{b} %1 2 {b} %1")
check("paramètre oublié visible", t("setup.address", { a = 1 }) == "1 {b} 1")

print(failures == 0 and ("traductions : OK (%d langues)"):format(count) or (failures .. " échec(s)"))
os.exit(failures == 0 and 0 or 1)
