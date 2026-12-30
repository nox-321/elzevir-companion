-- Tests des connexions vérifiées, sans réseau. La vérification elle-même a besoin des bibliothèques de KOReader :
-- docs/MISE-A-JOUR.md. Depuis koreader : luajit tests/https_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

package.loaded["socket.url"] = { parse = function(url)
    local scheme, rest = url:match("^(%a+)://([^/]*)")
    if not scheme then return {} end
    local user, password, authority = rest:match("^(.-):(.-)@(.*)$")
    authority = authority or rest
    local port = authority:match(":(%d+)$")
    local host = port and authority:sub(1, -#port - 2) or authority
    return { scheme = scheme, host = host:match("^%[(.+)%]$") or host, port = port, user = user, password = password }
end }

-- Réseau factice : `sent` retient ce qui passe, `answers` ce que répond le proxy, `chain` et `names` le certificat.
local sent, answers, chain, names, valid_dates, stores
package.loaded["socket"] = {
    try = function(value, problem) if not value then error({ problem }, 0) end return value, problem end,
    newtry = function() return function(value, problem) if not value then error({ problem }, 0) end return value end end,
    protect = function(func) return function(...)
        local ok, value = pcall(func, ...)
        if ok then return value end
        return nil, type(value) == "table" and value[1] or value
    end end,
    tcp = function()
        return {
            connect = function(_, host, port) table.insert(sent, "tcp " .. host .. " " .. port) return 1 end,
            send = function(_, text) table.insert(sent, (text:gsub("\r\n", "|"))) return #text end,
            receive = function() return table.remove(answers, 1) end,
            close = function() end,
        }
    end,
}
package.loaded["ssl"] = {
    newcontext = function() if stores == false then return nil, "magasin" end return "magasin" end,
    wrap = function(_, config)
        local strict = config == "magasin"
        return {
            sni = function(_, host) table.insert(sent, "sni " .. host) end,
            settimeout = function() end,
            dohandshake = function()
                if strict and not chain then return nil, "certificate verify failed" end
                return true
            end,
            getpeerverification = function() return chain end,
            getpeercertificate = function() return {
                extensions = function() return { ["2.5.29.17"] = names } end,
                validat = function() return valid_dates end,
            } end,
            send = function(_, text) table.insert(sent, "tls " .. text) return #text end,
            close = function() end,
        }
    end,
}
package.loaded["mime"] = { b64 = function(text) return "<" .. text .. ">" end }
package.loaded["socketutil"] = {}
local original = function() return "KOReader" end
local http = { TIMEOUT = 1, schemes = { https = { create = original } } }
package.loaded["socket.http"] = http
local Https = require("elzevirhttps")

--- Hôte et adresse IP

local SAN = { dNSName = { "livres.example", "*.maison.example", "192.168.1.9" }, iPAddress = { "192.168.1.5", "fd00::1:0:5" } }
for host, expected in pairs{ ["livres.example"] = true, ["LIVRES.example"] = true, ["livres.example."] = true, ["a.maison.example"] = true,
        ["maison.example"] = false, ["a.b.maison.example"] = false, ["autre.example"] = false, ["192.168.1.5"] = true,
        ["192.168.1.9"] = false, ["192.168.1.50"] = false, ["fd00::1:0:5"] = true, ["FD00:0:0:0:0:1:0:5"] = true, ["fd00::1:5"] = false,
        ["::1"] = false } do
    assert(Https.certifies(SAN, host) == expected, host)
end
assert(not Https.certifies(nil, "livres.example") and not Https.certifies({ dNSName = {} }, "livres.example"))

--- Adresse acceptée : protocole, hôte et port

assert(Https.origin("https://Nas.local:8443/opds/recent") == "https://nas.local:8443" and Https.origin("https://a.b:443/x") == "https://a.b")
assert(not Https.origin("http://a.b") and not Https.origin(nil) and not Https.origin("a.b"))
Https.setAccepted{ ["https://nas.local:8443"] = true }
assert(Https.isAccepted("https://nas.local:8443/device/info") and not Https.isAccepted("https://nas.local/") and not Https.isAccepted("https://nas.local:9443"))
Https.setAccepted(nil)
assert(not Https.isAccepted("https://nas.local:8443/"))

--- Appels

local function reset()
    sent, answers, chain, names, valid_dates, stores, http.PROXY = {}, {}, true, { dNSName = { "livres.example" } }, true, nil, nil
end
-- Ce que fait LuaSocket d'une demande.
local request = package.loaded["socket"].protect(function(host, port)
    local conn = http.schemes.https.create({})()
    if conn == nil then error("connecteur", 0) end
    package.loaded["socket"].try(conn:connect(host, port))
    conn:send("secret")
    return 1
end)
local function call(url, host, port)
    local seen_proxy = "?"
    local cause, ok, done = Https.call(url or "https://livres.example/a", function()
        seen_proxy = http.PROXY
        return request(host or "livres.example", port or 443)
    end)
    assert(ok and http.schemes.https.create == original, "connecteur de KOReader rétabli")
    return cause, done, table.concat(sent, ", "), seen_proxy
end

reset()
local cause, done, trace = call()
assert(not cause and done == 1 and trace == "tcp livres.example 443, sni livres.example, tls secret")
reset()
names = { dNSName = { "autre.example" } }
cause, done, trace = call()
assert(cause == "name" and not done and not trace:find("secret"))
reset()
chain = false
cause, done, trace = call()
assert(cause == "unknown" and not done and not trace:find("secret"))
reset()
chain, valid_dates = false, false
cause, done, trace = call()
assert(cause == "date" and not done and not trace:find("secret"), "dates du certificat, sans rien envoyer")

-- Tunnel à travers le proxy : le mot de passe du proxy va au proxy seul, celui du serveur au serveur seul.
reset()
http.PROXY, answers = "http://lea:code@proxy:8080", { "HTTP/1.1 200 OK", "X: y", "" }
local seen
cause, done, trace, seen = call("https://livres.example:8443/", nil, 8443)
assert(not cause and done == 1 and not seen and http.PROXY == "http://lea:code@proxy:8080")
assert(trace == "tcp proxy 8080, CONNECT livres.example:8443 HTTP/1.1|Host: livres.example:8443|Proxy-Authorization: Basic <lea:code>||, "
    .. "sni livres.example, tls secret", trace)
for status, expected in pairs{ ["HTTP/1.1 403 Non"] = "proxy", ["HTTP/1.1 501 Non"] = "proxy", ["HTTP/1.1 502 Non"] = false } do
    reset()
    http.PROXY, answers = "http://proxy", { status, "" }
    cause, done = call()
    assert((cause or false) == expected and not done, status)
end
reset()
http.PROXY = "socks5://proxy"
assert(call() == "proxy")

-- Rien ne change en http, ni pour une adresse acceptée ; une erreur ne laisse rien en place.
reset()
http.PROXY = "http://proxy"
Https.setAccepted{ ["https://nas.local"] = true }
for _, url in ipairs{ "http://livres.example/", "https://nas.local/a" } do
    local _cause, ok, create, proxy = Https.call(url, function() return http.schemes.https.create, http.PROXY end)
    assert(ok and create == original and proxy == "http://proxy", url)
end
local _cause, ok, problem = Https.call("https://livres.example/", function() error("panne", 0) end)
assert(not ok and problem == "panne" and http.PROXY == "http://proxy" and http.schemes.https.create == original)
print("connexions vérifiées : OK")
