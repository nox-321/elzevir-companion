-- Tests du formulaire d'envoi d'un livre. Depuis koreader : luajit tests/net_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local request
package.loaded["socket.http"] = { request = function(options) request = options end }
package.loaded["json"] = { decode = function() end }
-- Assez de ltn12 pour lire la source : morceaux l'un après l'autre.
package.loaded["ltn12"] = { source = {
    string = function(text) return function() local chunk = text text = nil return chunk end end,
    cat = function(...)
        local sources = { ... }
        return function()
            while sources[1] do
                local chunk, problem = sources[1]()
                if chunk or problem then return chunk, problem end
                table.remove(sources, 1)
            end
        end
    end,
} }
package.loaded["mime"], package.loaded["elzevirlang"] = {}, { current = "fr" }
package.loaded["random"] = { uuid = function() return "u" end }
package.loaded["socket"] = { skip = function(count, ...) return select(count + 1, ...) end }
package.loaded["socketutil"] = { set_timeout = function() end, reset_timeout = function() end }
local cause
package.loaded["elzevirhttps"] = { call = function(_url, func) return cause, pcall(func) end } -- voir https_test.lua
package.loaded["elzevirlang"].t = function(key) return key end
package.loaded["elzevirlang"].date = function() return "" end
local Net = require("elzevirnet")

local path = os.tmpname()
local file = assert(io.open(path, "wb"))
file:write(("x"):rep(100000))
file:close()

for name, expected in pairs{
    ["série/Tome 1.CBZ"] = 'filename="livre.cbz"; filename*=UTF-8\'\'Tome%201.CBZ\r\nContent-Type: application/vnd.comicbook+zip\r\n\r\n',
    ["a.epub"] = 'filename="livre.epub"; filename*=UTF-8\'\'a.epub\r\nContent-Type: application/epub+zip\r\n\r\n',
} do
    local size, first, largest = 0, nil, 0
    package.loaded["socket.http"].request = function(options)
        request = options
        for chunk in options.source do
            first = first or chunk
            size, largest = size + #chunk, math.max(largest, #chunk)
        end
    end
    Net.upload("http://x", { path = path, name = name, size = 100000 }, {})
    assert(first:find(expected, 1, true), name .. " : " .. first)
    assert(tonumber(request.headers["Content-Length"]) == size, "longueur annoncée")
    assert(largest <= 16 * 1024, "lu par petits morceaux")
end

-- Serveur non reconnu : pas de statut, et la cause à la place des en-têtes.
package.loaded["socket.http"].request = function() return nil, "refusé" end
cause = "name"
local code, data, headers = Net.request("GET", "https://x")
assert(code == nil and data == nil and headers.certificate == "name")
assert(Net.explain(code, data, headers) == "certificate.name\n\ncertificate.remedy")
assert(Net.explain(nil, nil, { certificate = "autre" }):find("^certificate.unknown"))
code, data, headers = Net.upload("https://x", { path = path, name = "a.epub", size = 100000 }, {})
assert(code == nil and data == nil and headers.certificate == "name", "envoi")
assert(Net.download("https://x", {}, function() return true end) == nil, "téléchargement")
cause = nil
assert(Net.explain(Net.request("GET", "https://x")) == "server.unreachable")
os.remove(path)
print("formulaire d'envoi : OK")
