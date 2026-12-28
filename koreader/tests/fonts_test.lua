-- Tests des polices. Depuis koreader : luajit tests/fonts_test.lua
-- L'essai d'une police par les bibliothèques de KOReader n'est vérifiable que dans KOReader : il est simulé ici.
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local root = os.tmpname()
os.remove(root)
local DIR = root .. "/elzevir"
os.execute("mkdir '" .. root .. "'")

local function read(name)
    local file = io.open(DIR .. "/" .. name, "rb")
    if not file then return end
    local content = file:read("*a")
    file:close()
    return content
end
local function write(name, content)
    local file = assert(io.open(DIR .. "/" .. name, "wb"))
    file:write(content)
    file:close()
end
local function names()
    local found = {}
    local list = io.popen("ls -A '" .. DIR .. "' 2>/dev/null")
    for name in list:lines() do if name ~= "elzevir.lua" then table.insert(found, name) end end
    list:close()
    return found
end
local function mode(path)
    local list = io.popen("stat -c %F '" .. path .. "' 2>/dev/null")
    local kind = list:read("*l")
    list:close()
    return ({ ["regular file"] = "file", ["regular empty file"] = "file", ["directory"] = "directory", ["symbolic link"] = "link" })[kind]
end
-- Fausse empreinte : 64 chiffres qui dépendent de tout le contenu.
local function hash(content)
    local sum = 7
    for i = 1, #content do sum = (sum * 31 + content:byte(i)) % 4294967291 end
    return (("%08x"):format(sum)):rep(8)
end

local journal, version = {}, "v1"
local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end
package.loaded["datastorage"] = { getDataDir = function() return "/donnees" end }
package.loaded["device"] = { isAndroid = function() return false end }
local FontList = { fontdir = root, fontlist = {}, fontinfo = {} }
package.loaded["fontlist"] = FontList
package.loaded["luasettings"] = { open = function() return {
    readSetting = function(_, key) return copy(journal[key]) end,
    saveSetting = function(_, key, value) journal[key] = copy(value) end,
    flush = function() write("elzevir.lua", "") end,
} end }
package.loaded["string.buffer"] = {}
package.loaded["ffi/util"] = { fsyncOpenedFile = function() end, fsyncDirectory = function() end }
package.loaded["libs/libkoreader-lfs"] = {
    symlinkattributes = mode,
    attributes = function(path) return #read(path:match("[^/]+$")) end,
    mkdir = function(path) os.execute("mkdir '" .. path .. "'") end,
    dir = function() return ipairs(names()) and coroutine.wrap(function() for _, name in ipairs(names()) do coroutine.yield(name) end end) end,
}
package.loaded["logger"] = { info = function() end, warn = function() end }
package.loaded["ffi/sha2"] = { sha256 = function()
    local content = ""
    return function(chunk)
        if chunk then content = content .. chunk else return hash(content) end
    end
end }
package.loaded["version"] = { getCurrentRevision = function() return version end }
local task
package.loaded["elzevirtask"] = { run = function(func, callback) task = function() callback(func()) end end }

local answer, served, downloads, break_download
package.loaded["elzevirnet"] = {
    basicAuth = function() return "Basic" end,
    request = function(method, url)
        assert(method == "GET" and url == "https://x/device/fonts")
        return answer[1], answer[2]
    end,
    download = function(url, _headers, sink)
        downloads = downloads + 1
        local content = served[tonumber(url:match("/device/fonts/(%d+)$"))]
        for i = 1, #content, 5 do if not sink(content:sub(i, i + 4)) then return end end
        return not break_download and 200 or nil
    end,
}

local Fonts = require("elzevirfonts")
local probed
Fonts.probe = function(path)
    assert(path:find("%.part$"), "essayée avant d'être rangée")
    local content = read(path:match("[^/]+$"))
    table.insert(probed, content)
    if content:find("abîmée") then return nil, "KOReader a planté" end
    return content:match("Famille %a+")
end

local TTF, OTF = "\0\1\0\0", "OTTO"
local function account(fonts)
    served, answer = {}, { 200, { format = 1, fonts = {} } }
    for id, font in ipairs(fonts) do
        served[id] = font[2]
        table.insert(answer[2].fonts, { id = id, name = font[1], size = #font[2], sha256 = hash(font[2]) })
    end
end
local function sync(deadline)
    downloads, probed = 0, {}
    return Fonts.sync({ address = "https://x", username = "ana" }, deadline)
end
local function nameOf(base, content, extension) return base .. "-" .. hash(content):sub(1, 12) .. "." .. (extension or "ttf") end
local function check(expected, label)
    table.sort(expected)
    local found = names()
    table.sort(found)
    assert(table.concat(found, " ") == table.concat(expected, " "), label .. " : " .. table.concat(found, " "))
end

-- Rien à faire : le dossier n'est même pas créé.
account{}
local result = sync()
assert(#result.added == 0 and not mode(DIR))

-- Serveur antérieur, page du site, panne, réponse inattendue : rien ne change.
local A, B = TTF .. "Famille A, contenu", OTF .. "Famille B, contenu"
account{ { "A.ttf", A }, { "Ma police.otf", B } }
result = sync()
assert(#result.added == 2 and result.removed == 0 and result.failed == 0 and #probed == 2)
local a, b = nameOf("A", A), nameOf("Ma-police", B, "otf")
check({ a, b }, "installées")
assert(read(a) == A and read(b) == B)
for _, refusal in ipairs{ {}, { 404 }, { 200 }, { 500, { error = "x" } }, { 200, {} }, { 200, { format = 2, fonts = {} } },
        { 200, { format = 1, fonts = { "x" } } }, { 200, { format = 1, fonts = { { id = 1, name = "x" } } } } } do
    answer = refusal
    assert(sync() == nil)
    check({ a, b }, "serveur sans polices")
end

-- Déjà là : rien n'est redemandé.
account{ { "A.ttf", A }, { "Ma police.otf", B } }
result = sync()
assert(downloads == 0 and #result.added == 0)

-- Journal perdu : reconnues d'après leur contenu, sans les télécharger de nouveau.
journal = {}
result = sync()
assert(downloads == 0 and #result.added == 2 and journal.files[a].family == "Famille A")

-- Supprimée d'Elzevir : retirée, et sa famille retenue. Les autres fichiers du dossier ne sont pas à nous.
write("Perso.ttf", "à moi")
account{ { "A.ttf", A } }
result = sync()
assert(result.removed == 1 and journal.gone["Famille B"])
check({ a, "Perso.ttf" }, "retirée")

-- Déposée de nouveau.
account{ { "A.ttf", A }, { "Ma police.otf", B } }
assert(#sync().added == 1 and not journal.gone["Famille B"])

-- Remplacée à la main : ni réécrite, ni effacée.
write(a, "remplacée")
result = sync()
assert(downloads == 0 and read(a) == "remplacée")
account{}
result = sync()
assert(result.removed == 1 and read(a) == "remplacée" and not journal.files[a])
check({ a, "Perso.ttf" }, "remplacée à la main")
account{ { "A.ttf", A } }
assert(#sync().added == 0 and read(a) == "remplacée")
os.remove(DIR .. "/" .. a)

-- Effacée à la main : elle revient tant qu'elle est dans Elzevir.
assert(#sync().added == 1 and #sync().added == 0)
os.remove(DIR .. "/" .. a)
assert(#sync().added == 1)

-- Abîmée : jamais rangée, pas redemandée avant une autre version de KOReader ou un nouveau dépôt.
local C = TTF .. "Famille C abîmée"
account{ { "A.ttf", A }, { "C.ttf", C } }
result = sync()
assert(#result.added == 0 and result.refused[1] == "C.ttf")
check({ a, "Perso.ttf" }, "abîmée")
result = sync()
assert(downloads == 0 and #result.refused == 0)
version = "v2"
assert(#sync().refused == 1)
account{ { "A.ttf", A } }
sync()
account{ { "A.ttf", A }, { "C.ttf", C } }
assert(#sync().refused == 1)

-- Pas une police : refusée sans être ouverte.
account{ { "A.ttf", A }, { "D.ttf", "ttcf Famille D" } }
assert(#sync().refused == 1 and #probed == 0)

-- Transfert coupé, contenu différent, trop long, trop tard : redemandée plus tard, rien ne reste.
local E = TTF .. "Famille E, contenu"
account{ { "A.ttf", A }, { "E.ttf", E } }
break_download = true
assert(sync().failed == 1)
break_download = false
served[2] = TTF .. "Famille E, Contenu"
assert(sync().failed == 1 and #probed == 0)
served[2] = E .. "et la suite"
assert(sync().failed == 1 and #probed == 0)
served[2] = E
assert(sync(os.time() - 1).failed == 1 and downloads == 0)
check({ a, "Perso.ttf" }, "transfert coupé")
write("X.ttf.part", "reste") write("X.ttf.part.html", "reste")
assert(#sync().added == 1)
check({ a, nameOf("E", E), "Perso.ttf" }, "restes effacés")

-- Noms et listes hostiles.
local good = { id = 1, name = "A.ttf", size = 10, sha256 = ("0a"):rep(32) }
local function name(changes)
    local entry = copy(good)
    for key, value in pairs(changes) do entry[key] = value end
    return Fonts.fileName(entry)
end
assert(name{} == "A-0a0a0a0a0a0a.ttf")
assert(name{ name = "../../etc/passwd.ttf" } == "etc-passwd-0a0a0a0a0a0a.ttf")
assert(name{ name = "é.otf" } == "police-0a0a0a0a0a0a.otf")
assert(#name{ name = ("a"):rep(500) .. ".ttf" } == 60 + 1 + 12 + 4)
for _, changes in ipairs{ { name = "A.lua" }, { name = "A.ttc" }, { name = 3 }, { id = "1" }, { size = 0 }, { size = 1e9 },
        { sha256 = "../" .. ("0"):rep(61) }, { sha256 = "0a" } } do
    assert(not name(changes))
end

-- Lien à la place du dossier : rien n'y est écrit.
os.execute(("rm -r '%s' && mkdir '%s/ailleurs' && ln -s '%s/ailleurs' '%s'"):format(DIR, root, root, DIR))
journal = {}
assert(sync().failed == 2 and #names() == 0)

-- Pour l'écran : familles reçues, et noms des polices refusées.
journal = { files = { ["B-Bold.ttf"] = { family = "beta" }, ["B-Regular.ttf"] = { family = "beta" }, ["A.otf"] = { family = "Alpha" } },
    refused = { aa = "v1", bb = "v1" }, refused_names = { aa = "Plume abîmée" } }
write("elzevir.lua", "")
local families, refused = Fonts.list()
assert(#families == 2 and families[1].family == "Alpha" and families[1].file == "elzevir/A.otf")
assert(families[2].styles == 2 and families[2].file == "elzevir/B-Regular.ttf", "le romain sert d'exemple")
assert(#refused == 2 and refused[1] == "?" and refused[2] == "Plume abîmée", "refusée par une version antérieure : sans nom")
os.execute("rm -r '" .. root .. "'")


-- Utilisables sans redémarrer.
function FontList:_readList() self.fontinfo["n.ttf"] = {} table.insert(self.fontlist, "déjà connue") end
local loaded = {}
assert(Fonts.register{} and Fonts.register{ "n.ttf" } and #FontList.fontlist == 1)
FontList.fontlist = {}
package.loaded["libs/libkoreader-cre"] = { registerFont = function(path) table.insert(loaded, path) end }
assert(Fonts.register{ "n.ttf" } and loaded[1] == "n.ttf" and FontList.fontlist[1] == "n.ttf" and #FontList.fontlist == 1)
assert(not Fonts.register{ "inconnue.ttf" }, "au prochain démarrage")
FontList._readList = nil
assert(not Fonts.register{ "n.ttf" }, "autre version de KOReader")

-- Police retirée : le livre reprend la police par défaut, sauf si une autre du même nom existe.
os.execute(("mkdir -p '%s' && touch '%s/elzevir.lua'"):format(DIR, DIR))
local faces, settings, shown = { "Noto Serif", "Famille A" }, {}, nil
package.loaded["document/credocument"] = { engineInit = function() return { getFontFaces = function() return faces end } end }
G_reader_settings = { readSetting = function(_, key) return settings[key] end, delSetting = function(_, key) settings[key] = nil end }
local function open(face, general)
    settings.cre_font, shown = general, nil
    local ui = { rolling = {}, font = { font_face = face },
        document = { default_font = "Noto Serif", setFontFace = function(_, value) shown = value end } }
    Fonts.replaceGone(ui)
    return ui.font.font_face
end
journal = { gone = { ["Famille A"] = true, ["Famille B"] = true } }
assert(open("Famille B") == "Noto Serif" and shown == "Noto Serif")
assert(open("Famille B", "Famille A") == "Famille A")
assert(open("Famille B", "Famille B") == "Noto Serif" and not settings.cre_font)
assert(open("Famille A") == "Famille A" and not shown)
assert(open("Famille Z") == "Famille Z" and not shown, "police que le module n'a pas retirée")
Fonts.replaceGone({ paging = {} })

-- Pour l'écran : familles reçues, et noms des polices refusées.
journal = { files = { ["B-Bold.ttf"] = { family = "beta" }, ["B-Regular.ttf"] = { family = "beta" }, ["A.otf"] = { family = "Alpha" } },
    refused = { aa = "v1", bb = "v1" }, refused_names = { aa = "Plume abîmée" } }
write("elzevir.lua", "")
local families, refused = Fonts.list()
assert(#families == 2 and families[1].family == "Alpha" and families[1].file == "elzevir/A.otf")
assert(families[2].styles == 2 and families[2].file == "elzevir/B-Regular.ttf", "le romain sert d'exemple")
assert(#refused == 2 and refused[1] == "?" and refused[2] == "Plume abîmée", "refusée par une version antérieure : sans nom")
os.execute("rm -r '" .. root .. "'")


print("polices : OK")
