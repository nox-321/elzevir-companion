-- Tests du rangement des livres téléchargés. Depuis koreader : luajit tests/place_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local dir = os.tmpname()
os.remove(dir)
assert(os.execute("mkdir -p '" .. dir .. "/série'") == 0)
local PART = dir .. "/.elzevir.part"

local function read(path)
    local file = io.open(path, "rb")
    if not file then return end
    local content = file:read("*a")
    file:close()
    return content
end
local function write(path, content)
    local file = assert(io.open(path, "wb"))
    file:write(content)
    file:close()
end
local function reset()
    assert(os.execute("rm -rf '" .. dir .. "' && mkdir -p '" .. dir .. "/série'") == 0)
end

--- Archives : seul l'index est lu, les données n'ont pas à y être

local function le(value, size)
    local out = ""
    for _ = 1, size do
        out = out .. string.char(value % 256)
        value = math.floor(value / 256)
    end
    return out
end
local function zip(files)
    local index = ""
    for _, file in ipairs(files) do
        index = index .. "PK\1\2" .. ("\0"):rep(12) .. le(file[2], 4) .. le(10, 4) .. le(file[3] or 10, 4)
            .. le(#file[1], 2) .. ("\0"):rep(16) .. file[1]
    end
    return "PK" .. index .. "PK\5\6" .. ("\0"):rep(4) .. le(#files, 2) .. le(#files, 2) .. le(#index, 4) .. le(2, 4) .. le(0, 2)
end
-- `card` : somme de contrôle de la fiche ; `text` : celle du texte.
local function epub(text, card)
    return zip{ { "mimetype", 1 }, { "META-INF/container.xml", 2 }, { "OEBPS/", 0, 0 }, { "OEBPS/Content.OPF", card }, { "t.xhtml", text } }
end
local function cbz(page, card)
    return card and zip{ { "1.jpg", page }, { "ComicInfo.xml", card } } or zip{ { "1.jpg", page } }
end

--- KOReader factice

local settings = {}
package.loaded["datastorage"] = { getSettingsDir = function() return "/reglages" end }
package.loaded["luasettings"] = { open = function(_, path)
    assert(path == "/reglages/elzevir-livres.lua")
    return {
        readSetting = function(_, key) return settings[key] end,
        saveSetting = function(_, key, value) settings[key] = value end,
        delSetting = function(_, key) settings[key] = nil end,
        flush = function() end,
    }
end }
package.loaded["libs/libkoreader-lfs"] = {
    attributes = function(path, key)
        local pipe = io.popen("stat -L -c '%F|%s|%Y' '" .. path .. "' 2>/dev/null")
        local kind, size, date = pipe:read("*a"):match("^(.-)|(%d+)|(%d+)")
        pipe:close()
        if not kind then return end
        local attr = { mode = kind == "directory" and "directory" or "file", size = tonumber(size), modification = tonumber(date) }
        if key then return attr[key] end
        return attr
    end,
    dir = function(path)
        local pipe = io.popen("ls -a '" .. path .. "'")
        return pipe:lines()
    end,
}
package.loaded["docsettings"] = {
    getSidecarDir = function(_, path, location)
        return (location == "dir" and dir .. "/.docsettings" or "") .. path:match("^(.*)%.") .. ".sdr"
    end,
    findSidecarFile = function(_, path)
        local file = path:match("^(.*)%.") .. ".sdr/metadata." .. path:match("%w+$") .. ".lua"
        return read(file) and file or nil
    end,
    openSettingsFile = function(path) return { readSetting = function() return read(path) end } end,
}
package.loaded["ffi/util"] = { realpath = function(path) return read(path) and path:gsub("/lien/", "/") or nil end }
package.loaded["util"] = { partialMD5 = function() return "md5 du livre reçu" end }
package.loaded["elzevircomicinfo"] = { isCard = function(name) return name:lower() == "comicinfo.xml" end }
local server, asked = nil, 0 -- réponse à l'inventaire
package.loaded["elzevirinventory"] = { send = function()
    asked = asked + 1
    if server == "panne" then error("panne") end
    return { book_files = server }
end }

local Place = require("elzevirplace")
local ANA, BOB = { username = "ana", address = "https://x" }, { username = "bob", address = "https://x" }

local place
local function item(id, name, account)
    return { url = (account or ANA).address .. "/opds/download/" .. id .. "." .. name:match("%w+$"), file = dir .. "/" .. name }
end
local function start(account, open_file)
    place = Place.new{ dir = dir .. "/", account = account or ANA, identity = {}, open_file = open_file }
end
-- Reçoit un livre ; renvoie son nom depuis le dossier.
local function receive(id, name, content)
    write(PART, content)
    local path, replaces = place:put(item(id, name, place.account), PART)
    if not path then return nil, read(PART) ~= nil end
    assert(not read(PART) and read(path) == content)
    return path:sub(#dir + 2), replaces
end
local function scenario()
    reset()
    settings, server, asked = {}, nil, 0
    start()
end

local failures = 0
local function check(label, condition)
    if not condition then
        failures = failures + 1
        print("ÉCHEC : " .. label)
    end
end

--- Livre corrigé

for _, answer in ipairs{ "ancien serveur", "panne" } do
    scenario()
    server = answer == "panne" and "panne" or nil
    local name, replaces = receive(5, "A - Faux.epub", epub(1, 1))
    check(answer .. " : nouveau livre, nom habituel", name == "A - Faux.epub" and not replaces)
    start()
    name, replaces = receive(5, "B - Vrai.epub", epub(1, 2))
    check(answer .. " : corrigé, même fichier", name == "A - Faux.epub" and replaces)
    check(answer .. " : pas de second fichier", not read(dir .. "/B - Vrai.epub"))
    check(answer .. " : à annoncer une fois", Place.takeReplaced()[1] == dir .. "/A - Faux.epub" and #Place.takeReplaced() == 0)
end

scenario()
receive(5, "T.cbz", cbz(1))
check("CBZ : fiche ajoutée", receive(5, "Série 1.cbz", cbz(1, 7)) == "T.cbz")
check("CBZ : fiche changée", receive(5, "Série 2.cbz", cbz(1, 8)) == "T.cbz")

-- Livre d'avant ce module, reconnu par le serveur, même rangé ailleurs.
scenario()
write(dir .. "/série/vieux.epub", epub(1, 1))
write(dir .. "/autre.epub", epub(2, 1))
server = { [dir .. "/série/vieux.epub"] = "5", [dir .. "/autre.epub"] = "6" }
check("reconnu par le serveur", receive(5, "Neuf.epub", epub(1, 2)) == "série/vieux.epub")
receive(7, "Z.epub", epub(3, 1))
check("un seul inventaire par synchronisation", asked == 1)

-- Doublons déjà là : celui qui a été lu.
scenario()
for _, name in ipairs{ "a", "b" } do write(dir .. "/" .. name .. ".epub", epub(1, 1)) end
os.execute("mkdir '" .. dir .. "/b.sdr'")
write(dir .. "/b.sdr/metadata.epub.lua", "x")
server = { [dir .. "/a.epub"] = "5", [dir .. "/b.epub"] = "5" }
check("doublons : celui qui a une progression", receive(5, "c.epub", epub(1, 2)) == "b.epub")

--- Jamais le fichier d'un autre livre

-- Identifiant redonné à un autre livre par un serveur réinstallé.
scenario()
receive(5, "Ancien.epub", epub(1, 1))
start()
check("identifiant réutilisé", receive(5, "Autre.epub", epub(2, 1)) == "Autre.epub" and read(dir .. "/Ancien.epub") == epub(1, 1))
start()
check("identifiant réutilisé, même titre", receive(5, "Ancien.epub", epub(3, 1)) == "Ancien (2).epub"
    and read(dir .. "/Ancien.epub") == epub(1, 1))

-- Le serveur réinstallé connaît le livre sous un autre identifiant.
scenario()
receive(5, "A.epub", epub(1, 1))
receive(9, "B.epub", epub(2, 1))
server = { [dir .. "/A.epub"] = "9", [dir .. "/B.epub"] = "5" }
start()
check("le serveur l'emporte sur le journal", receive(5, "C.epub", epub(2, 2)) == "B.epub")

scenario()
receive(5, "A.epub", epub(1, 1))
start(BOB)
check("autre compte, même identifiant", receive(5, "B.epub", epub(2, 1)) == "B.epub" and read(dir .. "/A.epub") == epub(1, 1))

scenario()
check("homonymes", receive(5, "T.epub", epub(1, 1)) == "T.epub" and receive(6, "T.epub", epub(2, 1)) == "T (2).epub"
    and receive(7, "T.epub", epub(3, 1)) == "T (3).epub")
start()
check("homonyme corrigé", receive(6, "U.epub", epub(2, 2)) == "T (2).epub" and read(dir .. "/T.epub") == epub(1, 1))
check("même contenu, deux livres d'Elzevir", receive(8, "T.epub", epub(1, 1)) == "T (4).epub")

scenario()
write(dir .. "/T.cbz", cbz(1, 1))
server = { [dir .. "/T.cbz"] = false }
check("empreinte commune à deux livres : doute", receive(5, "T.cbz", cbz(1, 2)) == "T (2).cbz")

-- Fichiers déplacés à la main : un autre livre a pris la place.
scenario()
receive(5, "A.epub", epub(1, 1))
os.rename(dir .. "/A.epub", dir .. "/série/A.epub")
write(dir .. "/A.epub", epub(2, 1))
start()
check("place prise par un autre", receive(5, "B.epub", epub(1, 2)) == "B.epub" and read(dir .. "/A.epub") == epub(2, 1))

for label, content in pairs{ ["tronqué"] = epub(1, 1):sub(1, -5), ["modifié"] = zip{ { "t.xhtml", 1 }, { "note.txt", 4 } },
        ["sans texte"] = zip{ { "mimetype", 1 }, { "META-INF/container.xml", 2 }, { "c.opf", 3 } } } do
    scenario()
    write(dir .. "/T.epub", content)
    check("fichier " .. label .. " : gardé", receive(5, "T.epub", epub(1, 1)) == "T (2).epub" and read(dir .. "/T.epub") == content)
end

scenario()
write(dir .. "/T.epub", epub(1, 1))
check("même livre arrivé autrement : remplacé", receive(5, "T.epub", epub(1, 2)) == "T.epub")
scenario()
write(dir .. "/T.epub", "")
check("fichier vide : remplacé", receive(5, "T.epub", epub(1, 2)) == "T.epub")
scenario()
os.execute("mkdir '" .. dir .. "/T.epub'")
check("dossier de ce nom", receive(5, "T.epub", epub(1, 2)) == "T (2).epub")

-- Progression restée sans son livre.
for _, folder in ipairs{ "", "/.docsettings" .. dir } do
    for _, name in ipairs{ "metadata.epub.lua", "metadata.epub.lua.old" } do
        scenario()
        local sidecar = (folder == "" and dir or dir .. folder) .. "/T.sdr"
        os.execute("mkdir -p '" .. sidecar .. "'")
        write(sidecar .. "/" .. name, "md5 d'un autre")
        check("progression d'un autre livre : " .. sidecar .. name, receive(5, "T.epub", epub(1, 1)) == "T (2).epub")
        scenario()
        os.execute("mkdir -p '" .. sidecar .. "'")
        write(sidecar .. "/" .. name, "md5 du livre reçu")
        check("progression de ce livre : reprise", receive(5, "T.epub", epub(1, 1)) == "T.epub")
    end
end
scenario()
write(dir .. "/T.cbz", cbz(1))
check("même nom dans l'autre format : fiche commune évitée", receive(5, "T.epub", epub(1, 1)) == "T (2).epub")

--- Livre ouvert

scenario()
receive(5, "A.epub", epub(1, 1))
start(ANA, dir .. "/lien/A.epub")
write(dir .. "/B.epub", epub(2, 1))
local realpath = package.loaded["ffi/util"].realpath
package.loaded["ffi/util"].realpath = function(path) return (path:gsub("/lien/", "/")) end
check("ouvert, sous son ancien nom", place:isOpen(item(5, "Neuf.epub")) and not place:isOpen(item(6, "B.epub")))
local name, kept = receive(5, "Neuf.epub", epub(1, 2))
check("ouvert entre-temps : pas remplacé", name == nil and kept and read(dir .. "/A.epub") == epub(1, 1))
package.loaded["ffi/util"].realpath = realpath
check("rien à dire", not Place.takeOpen())
Place.noteOpen()
check("dit une fois", Place.takeOpen() and not Place.takeOpen())

--- Accusés en attente

scenario()
receive(5, "T.epub", epub(1, 1))
local arrived = { [dir .. "/T.epub"] = "ana https://x" }
check("arrivé, retrouvé sous un autre nom", place:hasArrived(item(5, "Neuf.epub"), arrived))
check("homonyme pas encore arrivé", not place:hasArrived(item(6, "T.epub"), arrived))
settings = {}
check("arrivé avant ce module", place:hasArrived(item(5, "T.epub"), arrived))

check("adresse d'un autre serveur : pas d'identifiant", place:idOf({ url = "https://xy/opds/download/5.epub" }) == nil
    and place:idOf({ url = "https://x/opds/download/5.epub" }) == "5")

os.execute("rm -rf '" .. dir .. "'")
print(failures == 0 and "rangement des livres : OK" or (failures .. " échec(s)"))
os.exit(failures == 0 and 0 or 1)
