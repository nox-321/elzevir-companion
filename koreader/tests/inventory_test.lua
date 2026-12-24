-- Tests du parcours du dossier et des empreintes. Depuis koreader : luajit tests/inventory_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

-- Faux dossier : nom → table (dossier), nombre (taille d'un fichier) ou « illisible » / « lien ».
local tree, reads = {}, {}
local function node(path)
    local current = tree
    for name in path:gmatch("[^/]+") do
        if type(current) ~= "table" then return end
        current = current[name]
    end
    return current
end
local lfs = {}
function lfs.dir(path)
    local dir = node(path)
    if type(dir) ~= "table" then error("cannot open " .. path) end
    local names = { ".", ".." }
    for name in pairs(dir) do table.insert(names, name) end
    local i = 0
    return function() i = i + 1 return names[i] end, {}
end
function lfs.attributes(path)
    local found = node(path)
    if found == nil then return end
    local is_file = type(found) == "number"
    return { mode = is_file and "file" or "directory", size = is_file and found or 0, modification = 100 }
end
function lfs.symlinkattributes(path) return node(path) == "lien" and "link" or lfs.attributes(path).mode end

local util = {}
function util.partialMD5(path)
    table.insert(reads, path)
    return not path:find("abîmé") and "md5:" .. path:match("[^/]+$") or nil
end

for _, name in ipairs{ "datastorage", "luasettings", "ui/uimanager", "ffi/util", "json", "logger", "elzevirnet", "elzevirdevice" } do
    package.loaded[name] = {}
end
package.loaded["libs/libkoreader-lfs"], package.loaded["util"] = lfs, util
local Inventory = require("elzevirinventory")

local failures = 0
local function check(label, condition)
    if not condition then
        failures = failures + 1
        print("ÉCHEC : " .. label)
    end
end
local function paths(files)
    local list = {}
    for _, file in ipairs(files or {}) do table.insert(list, file.path) end
    return table.concat(list, " ")
end

--- Parcours

tree = { livres = {
    ["b.epub"] = 10, ["A.EPUB"] = 10, ["c.kepub.epub"] = 10,
    ["t1.cbz"] = 10, ["T2.CBZ"] = 10, ["t3.cbr"] = 10, ["cbz"] = 10,
    ["notes.pdf"] = 10, ["epub"] = 10, ["x.epub.part"] = 10,
    ["vide.epub"] = 0, ["._b.epub"] = 10,
    ["b.sdr"] = { ["copie.epub"] = 10 },
    [".cache"] = { ["copie.epub"] = 10 },
    ["boucle"] = "lien",
    ["dossier.epub"] = {},
    ["série"] = { ["tome 1"] = { ["d.epub"] = 10 } },
} }
local names = {}
for _, file in ipairs(Inventory.scan("/livres/")) do table.insert(names, file.name) end
check("noms depuis le dossier", table.concat(names, " ") == "A.EPUB T2.CBZ b.epub c.kepub.epub série/tome 1/d.epub t1.cbz")
local expected = "/livres/A.EPUB /livres/T2.CBZ /livres/b.epub /livres/c.kepub.epub /livres/série/tome 1/d.epub /livres/t1.cbz"
check("EPUB et CBZ seuls, sous-dossiers compris", paths(Inventory.scan("/livres")) == expected)
check("barre finale sans effet", paths(Inventory.scan("/livres/")) == expected)

tree = { vide = {}, livres = { ["a.epub"] = 10, ["bloqué"] = "illisible" } }
local empty = Inventory.scan("/vide")
check("dossier vide : liste vide", empty and #empty == 0)
check("dossier absent : rien", Inventory.scan("/absent") == nil)
check("dossier non choisi : rien", Inventory.scan(nil) == nil and Inventory.scan("") == nil)
local partial, culprit = Inventory.scan("/livres")
check("sous-dossier illisible : rien, et le dossier en cause", partial == nil and culprit == "/livres/bloqué")

--- Empreintes gardées

local function file(path, size, date) return { path = path, size = size, date = date } end
local files = { file("/a.epub", 1, 1), file("/b.epub", 2, 2), file("/copie/a.epub", 1, 1), file("/abîmé.epub", 3, 3) }
local books, entries, changed = Inventory.fingerprints(files, {})
check("doublon et fichier illisible écartés", table.concat(books, " ") == "md5:a.epub md5:b.epub")
check("premier calcul à garder", changed == true and entries["/b.epub"].md5 == "md5:b.epub" and not entries["/abîmé.epub"])

table.remove(files)
reads = {}
local again, _, unchanged = Inventory.fingerprints(files, entries)
check("rien de relu", #reads == 0 and #again == 2 and unchanged == false)

files[1] = file("/a.epub", 1, 9)
files[2] = file("/b.epub", 9, 2)
Inventory.fingerprints(files, entries)
check("relu si la date ou la taille change", table.concat(reads, " ") == "/a.epub /b.epub")

local _, left, removed = Inventory.fingerprints({}, entries)
check("livre supprimé oublié", removed == true and next(left) == nil)

--- Livres absents du serveur

local listed = { { path = "/a", name = "a", size = 1 }, { path = "/b", name = "b", size = 2 },
    { path = "/copie/b", name = "copie/b", size = 2 }, { path = "/abîmé", name = "abîmé", size = 3 } }
local selected = Inventory.select(listed, { ["/a"] = { md5 = "1" }, ["/b"] = { md5 = "2" }, ["/copie/b"] = { md5 = "2" } },
    { "2", "inconnue" })
check("un seul fichier par empreinte", #selected == 1 and selected[1].path == "/b" and selected[1].md5 == "2")

--- Identifiants donnés par le serveur

local entries_by_path = { ["/a"] = { md5 = "1" }, ["/b"] = { md5 = "2" }, ["/copie/b"] = { md5 = "2" }, ["/c"] = { md5 = "3" } }
listed[5] = { path = "/c", name = "c", size = 4 }
local ids = Inventory.identify(listed, entries_by_path, { book_ids = { ["2"] = 1234567 }, unknown_books = { "1" } })
check("identifiant de chaque copie", ids["/b"] == "1234567" and ids["/copie/b"] == "1234567")
check("inconnu, illisible : absents", ids["/a"] == nil and ids["/abîmé"] == nil)
check("connu, mais de plusieurs livres ou supprimé", ids["/c"] == false)
check("serveur antérieur", Inventory.identify(listed, entries_by_path, { unknown_books = {} }) == nil)

print(failures == 0 and "inventaire : OK" or (failures .. " échec(s)"))
os.exit(failures == 0 and 0 or 1)
