-- Tests du téléchargement silencieux. Depuis koreader : luajit tests/download_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local dir = os.tmpname()
os.remove(dir)
assert(os.execute("mkdir -p '" .. dir .. "'") == 0)

local function read(path)
    local file = io.open(path, "rb")
    if not file then return end
    local content = file:read("*a")
    file:close()
    return content
end

-- Reprises : les vraies, dont les règles sont vérifiées dans partial_test.lua.
local journal = {}
package.loaded["datastorage"] = { getSettingsDir = function() return "/reglages" end }
package.loaded["luasettings"] = { open = function()
    return {
        readSetting = function(_, key) return journal[key] end,
        saveSetting = function(_, key, value) journal[key] = value end,
        flush = function() end,
    }
end }
package.loaded["libs/libkoreader-lfs"] = {
    attributes = function(path) return read(path) and #read(path) end,
    dir = function(path) return io.popen("ls -a '" .. path .. "'"):lines() end,
}
package.loaded["ffi/MD5"] = { sumFile = function() return ("a"):rep(32) end }
package.loaded["ffi/util"] = { fsyncOpenedFile = function() end }
package.loaded["logger"] = { warn = function() end, info = function() end }
package.loaded["socketutil"] = { set_timeout = function() end, reset_timeout = function() end }
package.loaded["ui/uimanager"] = {}
local forgotten = 0
package.loaded["elzevircards"] = { forget = function() forgotten = forgotten + 1 end }
local fonts
package.loaded["elzevirfonts"] = { sync = function(_account, deadline)
    fonts = deadline or "polices"
    if fonts == 0 then error("panne") end
    return { added = {} }
end }
package.loaded["elzevirinventory"] = { send = function() return { code = 200, data = { received = 1 } } end }
local journal -- vrai si l'envoi peut attendre KOReader
package.loaded["elzevirreading"] = { send = function(_, _, sent, patient)
    assert(sent.code == 200)
    journal = patient
    error("panne")
end }

-- Rangement : sous le nom du catalogue ici ; ses règles sont vérifiées dans place_test.lua.
package.loaded["elzevirplace"] = { new = function(options)
    function options.idOf(_, item) return item.url:match("(%w+)%.%w+$") end
    function options.keyOf(_, id) return id end
    function options.isOpen(_, item) return item.file == options.open_file end
    function options.put(_, item, part)
        local replaces = read(item.file) ~= nil
        assert(os.rename(part, item.file))
        return item.file, replaces
    end
    return options
end }

-- Accusés : `events` retient l'ordre des étapes, `arrived` les livres dont l'accusé n'est pas encore parti.
local events, arrived = {}, {}
package.loaded["elzevirreceipt"] = {
    HEADER = "X-Elzevir-Ack",
    add = function(path) table.insert(events, "reçu " .. path:match("[^/]+$")) end,
    send = function() table.insert(events, "accusés") end,
    removeArrived = function(items, place)
        assert(place.dir == dir)
        for i = #items, 1, -1 do if arrived[items[i].file] then table.remove(items, i) end end
    end,
}

local answer -- { code (nil : aucune réponse), contenu, longueur annoncée, autre en-tête }
local during -- ce que voit le disque pendant le téléchargement
local asked -- en-têtes de la demande
package.loaded["socket.http"] = {
    schemes = { http = { create = function() return function()
        local lines = { "HTTP/1.1 " .. answer[1] .. " x", "Content-Length: " .. (answer[3] or #answer[2]), 'ETag: "' .. ("a"):rep(32) .. '"',
            "Accept-Ranges: bytes" }
        if answer[4] then table.insert(lines, answer[4]) end
        table.insert(lines, "")
        return { receive = function() return table.remove(lines, 1) end }
    end end } },
    request = function(request)
        asked = request.headers
        assert(asked["X-Elzevir-Ack"] == "1", "accusé non annoncé")
        assert(asked["Accept-Encoding"] == "identity" and request.redirect == false)
        if not answer[1] then return nil, "closed" end
        local conn = request.create()
        repeat local line = conn:receive() until line == ""
        if not request.sink(answer[2]:sub(1, 3)) then return nil, "refusé" end
        during = { read(dir .. "/a.epub"), read(dir .. "/.elzevir.part") ~= nil }
        request.sink(answer[2]:sub(4))
        if answer[3] and answer[3] > #answer[2] then return nil, "closed" end
        request.sink(nil)
        return 1, answer[1], {}
    end,
}

local flagged
local Browser = {}
Browser.__index = Browser
function Browser:extend(options) return setmetatable(options, self) end
function Browser.fetchFeed() return flagged and {} or nil end
function Browser:fillPendingSyncs(server)
    table.insert(events, "liste")
    self:fetchFeed(server.url)
    for _, name in ipairs(flagged or {}) do
        table.insert(self.pending_syncs, { file = dir .. "/" .. name, url = "http://x/" .. name })
    end
end
package.loaded["opdsbrowser"] = Browser

local Download = require("elzevirdownload")
local function run(options)
    local job = { server = {}, settings = { sync_dir = dir }, account = {} }
    for key, value in pairs(options or {}) do job[key] = value end
    return Download.run(job)
end

flagged, answer = { "a.epub" }, { 200, "contenu", 7 }
local result = run()
assert(result.books == 1 and result.left == 0 and result.catalog and result.received and not result.cut)
assert(journal == true, "journal de lecture envoyé, sa panne sans effet")
assert(read(dir .. "/a.epub") == "contenu" and not read(dir .. "/.elzevir.part"))
assert(during[1] == nil and during[2], "le livre n'apparaît qu'une fois complet")
assert(table.concat(events, ", ") == "accusés, liste, reçu a.epub, accusés", "accusés avant la liste, puis à la fin")
assert(forgotten == 1, "nouveau livre : sa fiche est à remplir comme telle")
answer = { 200, "contenu", 7 }
run()
assert(forgotten == 1, "livre remplacé : les modifications de sa fiche sont retenues")

-- Une coupure ne touche pas au livre déjà là.
for _, cut in ipairs{ { nil }, { 200, "" }, { 200, "neuf", 7 }, { 500, "erreur", 6 } } do
    answer, events = cut, {}
    result = run()
    assert(table.concat(events, ", ") == "accusés, liste", "un livre coupé n'est pas confirmé")
    assert(result.books == 0 and result.left == 1 and result.cut)
    assert(read(dir .. "/a.epub") == "contenu" and not read(dir .. "/.elzevir.part"))
end

-- Un CBZ coupé est repris à la synchro suivante ; décoché entre-temps, il est oublié.
local PART = dir .. "/.elzevir-b.part"
flagged, answer = { "b.cbz" }, { 200, "page une, ", 20 }
result = run()
assert(result.cut and result.left == 1 and read(PART) == "page une, " and not read(dir .. "/b.cbz") and not asked["Range"])
answer = { nil }
assert(run().cut and read(PART) == "page une, " and asked["Range"] == "bytes=9-")
answer, events = { 206, " page deux.", 11, "Content-Range: bytes 9-19/20" }, {}
result = run()
assert(result.books == 1 and not result.cut and read(dir .. "/b.cbz") == "page une, page deux." and not read(PART))
assert(table.concat(events, ", ") == "accusés, liste, reçu b.cbz, accusés")
os.remove(dir .. "/b.cbz")
answer = { 200, "page une, ", 20 }
run()
flagged = nil
run()
assert(read(PART), "catalogue illisible : rien n'est effacé")
flagged = {}
run()
assert(not read(PART))

-- Arrivé, mais accusé pas encore parti : pas de second téléchargement.
flagged, answer, events, arrived = { "a.epub" }, { 200, "neuf", 4 }, {}, { [dir .. "/a.epub"] = true }
result = run()
assert(result.books == 0 and result.left == 0 and not result.cut and read(dir .. "/a.epub") == "contenu")
arrived = {}

-- Livre ouvert, veille, catalogue illisible.
flagged, answer = { "a.epub", "c.epub" }, { 200, "complet", 7 }
result = run{ open_file = dir .. "/a.epub" }
assert(result.books == 1 and result.left == 1 and not result.cut and read(dir .. "/a.epub") == "contenu")
flagged = { "d.epub", "e.cbz" }
result = run{ deadline = os.time() - 1 }
assert(result.books == 0 and result.left == 2 and result.late and not result.cut and result.received, "trop tard pour un livre de plus")
flagged = { "d.epub" }
result = run{ inventory_only = true }
assert(result.books == 0 and result.left == 1 and not read(dir .. "/d.epub"))
flagged = nil
assert(run().catalog == false)

-- Polices : après le reste, jamais à la mise en veille, et leur échec ne change rien.
flagged = {}
assert(not run().fonts and not fonts, "synchronisation des polices désactivée")
assert(run{ fonts = true }.fonts and fonts == "polices")
fonts = nil
assert(not run{ fonts = true, inventory_only = true }.fonts and not fonts)
result = run{ fonts = true, deadline = 0 }
assert(fonts == 0 and not result.fonts and result.received)

for _, name in ipairs{ "a.epub", "c.epub" } do os.remove(dir .. "/" .. name) end
os.remove(dir)
print("téléchargement silencieux : OK")
