-- Tests de la mise à jour du module : adresses, versions, contrôle et échange des dossiers.
-- La vérification des certificats a besoin des bibliothèques de KOReader : docs/MISE-A-JOUR.md.
-- Depuis koreader : luajit tests/update_test.lua
local PLUGIN = "plugins/elzevir.koplugin"
package.path = PLUGIN .. "/?.lua;" .. package.path

local function lines(command)
    local names, pipe = {}, io.popen(command)
    for line in pipe:lines() do table.insert(names, line) end
    pipe:close()
    return names
end
local KINDS = { ["regular file"] = "file", ["regular empty file"] = "file", directory = "directory", ["symbolic link"] = "link" }
package.loaded["libs/libkoreader-lfs"] = {
    symlinkattributes = function(path) return KINDS[lines("stat -c %F '" .. path .. "' 2>/dev/null")[1]] end,
    dir = function(path)
        local names, i = lines("ls -a '" .. path .. "'"), 0
        return function() i = i + 1 return names[i] end
    end,
}
package.loaded["ffi/util"] = { fsyncDirectory = function() end }
package.loaded["ffi/archiver"], package.loaded["ffi/sha2"], package.loaded["json"] = {}, {}, {}
package.loaded["logger"] = { warn = function() end }
package.loaded["ssl"], package.loaded["socket.url"] = {}, {}
package.loaded["socket"] = {}
package.loaded["socketutil"] = { set_timeout = function() end, reset_timeout = function() end }
local answers, asked = {}, {}
package.loaded["socket.http"] = {
    request = function(request)
        table.insert(asked, request.url)
        local answer = answers[request.url]
        if not answer then return nil, "closed" end
        if answer.body then request.sink(answer.body) end
        return 1, answer.code, { location = answer.location }
    end,
}

local Https = require("elzevirhttps")
local Update = require("elzevirupdate")

local failures = 0
local function check(label, condition)
    if not condition then
        failures = failures + 1
        print("ÉCHEC : " .. label)
    end
end

--- Adresses et noms de certificats

for _, url in ipairs{ "https://api.github.com/repos/x", "https://github.com/a?b", "https://github.com",
        "https://objects.githubusercontent.com/x", "https://release-assets.githubusercontent.com/x?sig=a%2Fb" } do
    check("admise : " .. url, Https.allowedHost(url))
end
for _, url in ipairs{ "http://github.com/a", "https://github.com:444/a", "https://github.com@evil.example/", "https://u:p@github.com/",
        "https://github.com.evil.example/", "https://evil.example/github.com", "https://github.com\\@evil.example/", "/a", "",
        "https://raw.githubusercontent.com/a", "https://github.com/a\r\nX: 1", "https://github.com#@evil.example/" } do
    check("refusée : " .. url, not Https.allowedHost(url))
end
check("pas d'adresse", not Https.allowedHost(nil))

for name, expected in pairs{ ["github.com"] = true, ["GitHub.com"] = true, ["*.github.com"] = false, ["*.com"] = false, ["*"] = false,
        ["github.com.evil.example"] = false, ["github.com\0.evil.example"] = false, ["api.github.com"] = false } do
    check("github.com avec un certificat « " .. name .. " »", Https.matchesHost(name, "github.com") == expected)
end
check("joker", Https.matchesHost("*.github.com", "api.github.com"))
check("joker sur une seule étiquette", not Https.matchesHost("*.github.com", "a.b.github.com"))
check("joker partiel", not Https.matchesHost("a*.github.com", "api.github.com"))

answers["https://github.com/a"] = { code = 302, location = "https://release-assets.githubusercontent.com/b" }
answers["https://release-assets.githubusercontent.com/b"] = { code = 200, body = "contenu" }
check("redirection suivie", Https.get("https://github.com/a", 100, 10) == "contenu")
answers["https://github.com/a"].location = "https://evil.example/b"
asked = {}
local body, problem = Https.get("https://github.com/a", 100, 10)
check("redirection refusée, sans demande à cette adresse", not body and problem.kind == "host" and #asked == 1)
answers["https://github.com/a"].location = "https://github.com/a"
body, problem = Https.get("https://github.com/a", 100, 10)
check("boucle", not body and problem.kind == "network")

--- Notes de version : traduites si elles le sont, sinon en anglais ; toujours courtes et sans l'empreinte

do
    local Lang = require("elzevirlang")
    local API = "https://api.github.com/repos/nox-321/elzevir-companion/releases/latest"
    local FRENCH = "https://github.com/nox-321/elzevir-companion/releases/download/v9.0.0/notes-fr.md"
    package.loaded["json"].decode = function(text) return { tag_name = "v9.0.0", body = text } end
    local shown = Lang.shown
    local function notes(language, french, current)
        Lang.shown, asked = language, {}
        answers[API] = { code = 200, body = "\nNews.\n\nSHA-256: `00`\n" }
        answers[FRENCH] = french
        local result = Update.check(current or "1.0.0")
        return result.version == "9.0.0" and result.notes, #asked
    end
    local text, requests = notes("fr", { code = 200, body = "\nNouveautés.\n" })
    check("notes en français", text == "Nouveautés." and requests == 2)
    text, requests = notes("en", { code = 200, body = "Nouveautés." })
    check("notes en anglais, sans autre demande", text == "News." and requests == 1)
    check("pas traduites : en anglais", notes("fr") == "News." and notes("fr", { code = 404, body = "Not Found" }) == "News.")
    check("traduction vide : en anglais", notes("fr", { code = 200, body = "\n \n" }) == "News.")
    check("traduction trop longue : en anglais", notes("fr", { code = 200, body = ("x"):rep(70000) }) == "News.")
    text = notes("fr", { code = 200, body = ("é"):rep(400) .. "\nfin" })
    check("traduction coupée entre deux caractères", text == ("é"):rep(299) .. "…\n…")
    text, requests = notes("fr", { code = 200, body = "Nouveautés." }, "9.0.0")
    check("déjà à jour : pas d'autre demande", text == "News." and requests == 1)
    Lang.shown = shown
end

--- Versions et chemins

check("plus récente", Update.isNewer("1.0.1", "1.0.0") and Update.isNewer("1.10.0", "1.9.9") and Update.isNewer("2.0.0", "1.9.9"))
check("1.2.1 passe à 1.4.3", Update.isNewer("1.4.3", "1.2.1") and not Update.isNewer("1.2.1", "1.4.3"))
check("pas plus récente", not Update.isNewer("1.0.0", "1.0.0") and not Update.isNewer("1.9.0", "1.10.0"))
check("version illisible", not Update.isNewer("2.0", "1.0.0") and not Update.isNewer("2.0.0-beta", "1.0.0"))

for path, expected in pairs{ ["elzevir.koplugin/"] = "", ["elzevir.koplugin/main.lua"] = "main.lua",
        ["elzevir.koplugin/elzevirlocales/pt-BR.lua"] = "elzevirlocales/pt-BR.lua" } do
    check("chemin admis : " .. path, Update.relativePath(path) == expected)
end
for _, path in ipairs{ "main.lua", "/elzevir.koplugin/main.lua", "elzevir.koplugin/../opds.koplugin/main.lua", "elzevir.koplugin/..",
        "elzevir.koplugin//etc/passwd", "elzevir.koplugin/a\\..\\b", "elzevir.koplugin/./a", "elzevir.koplugin.bis/a",
        "elzevir.koplugin/.git/config", "elzevir.koplugin/a\0b", "elzevir.koplugin/C:a", "elzevir.koplugin/a./b" } do
    check("chemin refusé : " .. path, not Update.relativePath(path))
end

--- Contrôle et échange, dans un dossier temporaire

local version = io.open(PLUGIN .. "/_meta.lua"):read("*a"):match('version = "([%d.]+)"')
local root = os.tmpname()
os.remove(root)
local path = root .. "/elzevir.koplugin"
local function run(command) assert(os.execute(command) == 0, command) end
local function write(file, content) local f = assert(io.open(file, "wb")) f:write(content) f:close() end
local function versionIn(folder)
    local file = io.open(folder .. "/_meta.lua")
    local found = file and file:read("*a"):match('version = "([%d.]+)"')
    if file then file:close() end
    return found
end
-- Prépare une version, comme `prepare` la laisse.
local function stage(number)
    run(("mkdir -p '%s.nouveau' && cp -r %s '%s.nouveau/'"):format(path, PLUGIN, path))
    run(("sed -i 's/version = \"[0-9.]*\"/version = \"%s\"/' '%s.nouveau/elzevir.koplugin/_meta.lua'"):format(number, path))
end
run("mkdir -p '" .. root .. "' && cp -r " .. PLUGIN .. " '" .. path .. "'")

check("module complet", Update.verify(path, version))
check("autre version", not Update.verify(path, "9.9.9"))
check("dossier absent", not Update.verify(root .. "/rien", version))
for name, content in pairs{ ["elzevirnet.lua"] = false, ["main.lua"] = "return {", ["elzevirlang.lua"] = "",
        ["elzevirtask.lua"] = string.dump(function() end) } do
    run(("cp '%s/%s' '%s/sauf'"):format(path, name, root))
    if content then write(path .. "/" .. name, content) else os.remove(path .. "/" .. name) end
    check("refusé : " .. name .. (content and " abîmé" or " absent"), not Update.verify(path, version))
    run(("cp '%s/sauf' '%s/%s'"):format(root, path, name))
end
run("ln -s /etc/passwd '" .. path .. "/lien'")
check("lien refusé", not Update.verify(path, version))
os.remove(path .. "/lien")
check("module de nouveau complet", Update.verify(path, version))

check("rien de préparé : rien ne change", not Update.install(path) and versionIn(path) == version and not Update.previousVersion(path))
stage("9.0.0")
check("mise à jour", Update.install(path) and versionIn(path) == "9.0.0" and Update.previousVersion(path) == version)
stage("9.1.0")
check("seconde mise à jour", Update.install(path) and versionIn(path) == "9.1.0" and Update.previousVersion(path) == "9.0.0")
check("aucun reste", #lines("ls '" .. root .. "' | grep koplugin") == 2)
check("rien de préparé : la précédente reste", not Update.install(path) and versionIn(path) == "9.1.0" and Update.previousVersion(path) == "9.0.0")
check("retour", Update.restore(path) and versionIn(path) == "9.0.0" and Update.previousVersion(path) == "9.1.0")
os.remove(path .. ".precedent/elzevirnet.lua")
check("précédente abîmée : rien ne change", not Update.restore(path) and versionIn(path) == "9.0.0")

os.rename(path .. ".precedent", path .. ".ancien")
stage("9.2.0")
Update.cleanUp(path)
check("échange coupé, repris au démarrage", Update.previousVersion(path) == "9.1.0" and #lines("ls '" .. root .. "' | grep koplugin") == 2)
run("mkdir '" .. root .. "/ailleurs' && touch '" .. root .. "/ailleurs/a' && ln -s '" .. root .. "/ailleurs' '" .. path .. ".nouveau'")
Update.cleanUp(path)
check("lien retiré sans être suivi", io.open(root .. "/ailleurs/a") and #lines("ls '" .. root .. "' | grep koplugin") == 2)

run("rm -r '" .. root .. "'")
print(failures == 0 and "mise à jour du module : OK" or (failures .. " échec(s)"))
os.exit(failures == 0 and 0 or 1)
