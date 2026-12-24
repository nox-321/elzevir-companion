-- Tests des accusés de réception. Depuis koreader : luajit tests/receipt_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local journal, disk = {}, {} -- `disk` : chemin → empreinte
package.loaded["datastorage"] = { getSettingsDir = function() return "/reglages" end }
package.loaded["luasettings"] = { open = function() return {
    readSetting = function(_, key)
        local copy = {}
        for path, name in pairs(journal[key] or {}) do copy[path] = name end
        return copy
    end,
    saveSetting = function(_, key, value) journal[key] = value end,
    flush = function() end,
} end }
package.loaded["json"] = { encode = function(data) return data end }
package.loaded["libs/libkoreader-lfs"] = { attributes = function(path) return disk[path] and "file" or nil end }
package.loaded["logger"] = { info = function() end }
package.loaded["util"] = { partialMD5 = function(path) return disk[path] end }

local requests, answer = {}, nil
package.loaded["elzevirnet"] = {
    basicAuth = function() return "Basic" end,
    request = function(method, url, body)
        table.sort(body.books)
        table.insert(requests, method .. " " .. url .. " " .. table.concat(body.books, ","))
        return answer[1], answer[2]
    end,
}

local Receipt = require("elzevirreceipt")
local ana = { address = "https://x", username = "ana" }
local bob = { address = "https://x", username = "bob" }
local function waiting() return next(journal.books or {}) ~= nil end

Receipt.send(ana)
assert(#requests == 0, "rien en attente : aucun accès réseau")

-- Gardé tant qu'Elzevir n'a pas répondu, et le livre n'est pas retéléchargé d'ici là.
disk = { ["/l/a.epub"] = "aa", ["/l/b.epub"] = "bb" }
Receipt.add("/l/a.epub", ana)
Receipt.add("/l/b.epub", ana)
for _, refusal in ipairs{ {}, { 500, { error = "x" } }, { 401, { error = "x" } }, { 429, { error = "x" } },
        { 200 }, { 200, {} } } do
    answer = refusal
    Receipt.send(ana)
    assert(waiting(), "accusé perdu après " .. tostring(refusal[1]))
end
assert(requests[1] == "POST https://x/device/received aa,bb")
local items = { { file = "/l/a.epub" }, { file = "/l/c.epub" }, { file = "/l/b.epub", catalog = "autre" } }
local place = { hasArrived = function(_, item, arrived) return arrived[item.file] ~= nil end }
Receipt.removeArrived(items, place, function(item) return item.catalog ~= "autre" end)
assert(#items == 2 and items[1].file == "/l/c.epub" and items[2].catalog == "autre")

answer = { 200, { received = 2 } }
Receipt.send(ana)
assert(not waiting(), "confirmés")

-- Serveur antérieur aux accusés.
Receipt.add("/l/a.epub", ana)
answer = { 404 }
Receipt.send(ana)
assert(not waiting(), "abandonné sans erreur")

-- Livre effacé depuis, ou autre compte : rien n'est envoyé.
requests = {}
Receipt.add("/l/parti.epub", ana)
Receipt.add("/l/a.epub", bob)
Receipt.send(ana)
assert(#requests == 0 and not waiting())

print("accusés de réception : OK")
