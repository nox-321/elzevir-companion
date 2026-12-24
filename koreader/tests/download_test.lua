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

package.loaded["ffi/util"] = { fsyncOpenedFile = function() end }
package.loaded["logger"] = { warn = function() end }
package.loaded["socket"] = { skip = function(count, ...) return select(count + 1, ...) end }
package.loaded["socketutil"] = { set_timeout = function() end, reset_timeout = function() end }
package.loaded["ui/uimanager"] = {}
package.loaded["libs/libkoreader-lfs"] = { attributes = function(path)
    local file = io.open(path, "rb")
    if file then file:close() end
    return file and "file"
end }
local forgotten = 0
package.loaded["elzevircards"] = { forget = function() forgotten = forgotten + 1 end }
package.loaded["elzevirinventory"] = { send = function() return { code = 200, data = { received = 1 } } end }

-- Accusés : `events` retient l'ordre des étapes, `arrived` les livres dont l'accusé n'est pas encore parti.
local events, arrived = {}, {}
package.loaded["elzevirreceipt"] = {
    HEADER = "X-Elzevir-Ack",
    add = function(path) table.insert(events, "reçu " .. path:match("[^/]+$")) end,
    send = function() table.insert(events, "accusés") end,
    removeArrived = function(items)
        for i = #items, 1, -1 do if arrived[items[i].file] then table.remove(items, i) end end
    end,
}

local answer -- { code, contenu, longueur annoncée }
local during -- ce que voit le disque pendant le téléchargement
package.loaded["socket.http"] = { request = function(request)
    assert(request.headers["X-Elzevir-Ack"] == "1", "accusé non annoncé")
    request.sink(answer[2]:sub(1, 3))
    during = { read(dir .. "/a.epub"), read(dir .. "/.elzevir.part") ~= nil }
    request.sink(answer[2]:sub(4))
    if not answer[1] then return nil, "closed" end
    request.sink(nil)
    return 1, answer[1], { ["content-length"] = answer[3] and tostring(answer[3]) }
end }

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
assert(read(dir .. "/a.epub") == "contenu" and not read(dir .. "/.elzevir.part"))
assert(during[1] == nil and during[2], "le livre n'apparaît qu'une fois complet")
assert(table.concat(events, ", ") == "accusés, liste, reçu a.epub, accusés", "accusés avant la liste, puis à la fin")
assert(forgotten == 1, "nouveau livre : sa fiche est à remplir comme telle")
answer = { 200, "contenu", 7 }
run()
assert(forgotten == 1, "livre remplacé : les modifications de sa fiche sont retenues")

-- Une coupure ne touche pas au livre déjà là.
for _, cut in ipairs{ { nil, "neuf" }, { 200, "neuf", 7 }, { 500, "erreur", 6 } } do
    answer, events = cut, {}
    result = run()
    assert(table.concat(events, ", ") == "accusés, liste", "un livre coupé n'est pas confirmé")
    assert(result.books == 0 and result.left == 1 and result.cut)
    assert(read(dir .. "/a.epub") == "contenu" and not read(dir .. "/.elzevir.part"))
end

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

for _, name in ipairs{ "a.epub", "c.epub" } do os.remove(dir .. "/" .. name) end
os.remove(dir)
print("téléchargement silencieux : OK")
