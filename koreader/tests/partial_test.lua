-- Tests de la reprise des CBZ. Depuis koreader : luajit tests/partial_test.lua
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
local function write(path, content)
    local file = assert(io.open(path, "wb"))
    file:write(content)
    file:close()
end

local saved = {}
package.loaded["datastorage"] = { getSettingsDir = function() return "/reglages" end }
package.loaded["luasettings"] = { open = function(_, path)
    assert(path == "/reglages/elzevir-reprises.lua")
    return {
        readSetting = function(_, key) return saved[key] end,
        saveSetting = function(_, key, value) saved[key] = value end,
        flush = function() end,
    }
end }
package.loaded["ffi/util"] = { fsyncOpenedFile = function(file) file:flush() end }
package.loaded["logger"] = { warn = function() end, info = function() end }
package.loaded["libs/libkoreader-lfs"] = {
    attributes = function(path, key)
        assert(key == "size")
        local content = read(path)
        return content and #content
    end,
    dir = function(path) return io.popen("ls -a '" .. path .. "'"):lines() end,
}
-- Empreinte factice : une par contenu, toujours la même.
local tags = {}
local function tagOf(content)
    if not tags[content] then
        table.insert(tags, content)
        tags[content] = ("%032x"):format(#tags)
    end
    return tags[content]
end
package.loaded["ffi/MD5"] = { sumFile = function(path) return tagOf(read(path)) end }
local http = { schemes = {} }
package.loaded["socket.http"] = http

local Partial = require("elzevirpartial")

local ADDRESS = "https://x/opds/download/"
local function newPlace(name)
    return {
        dir = dir,
        idOf = function(_, item) return item.url:match("^" .. ADDRESS .. "(%d+)%.%w+$") end,
        keyOf = function(_, id) return name .. " " .. id end,
    }
end
local place = newPlace("lea")
local COMIC, NOVEL = { url = ADDRESS .. "7.cbz" }, { url = ADDRESS .. "7.epub" }
local PART, PLAIN = dir .. "/.elzevir-7.part", dir .. "/.elzevir.part"

-- Serveur factice : répond à `partial` comme le vrai, et coupe après `cut` octets de contenu.
local function transfer(item, content, cut, options)
    options = options or {}
    local partial = Partial.new(item, options.place or place)
    local headers = partial:headers()
    local tag, from = '"' .. tagOf(content) .. '"', tonumber((headers["Range"] or ""):match("^bytes=(%d+)%-$"))
    local answer = { ["etag"] = options.etag or tag, ["accept-ranges"] = not options.old and "bytes" or nil }
    if from and headers["If-Range"] == tag and not options.old then
        answer["content-range"] = options.range or ("bytes %d-%d/%d"):format(from, #content - 1, #content)
        answer["content-length"] = tostring(#content - from)
        partial:start(206, answer)
    else
        from = nil
        answer["content-length"] = tostring(#content)
        partial:start(options.code or 200, answer)
    end
    local body = content:sub((from or 0) + 1)
    local sent = cut and body:sub(1, cut) or body
    local done = partial:write(sent) and #sent == #body
    if options.killed then return end
    return partial:finish(done), from, partial
end

local ONE, TWO = ("page une, "):rep(20), ("page deux, "):rep(20)

--- Coupé, repris, coupé de nouveau, repris : entier, et vérifié
local complete, from, partial = transfer(COMIC, ONE, 50)
assert(not complete and not from and read(PART) == ONE:sub(1, 50) and saved.parts["lea 7"].size == 50)
complete, from = transfer(COMIC, ONE, 30)
assert(not complete and from == 49 and read(PART) == ONE:sub(1, 79))
complete, from, partial = transfer(COMIC, ONE)
assert(complete and from == 78 and read(PART) == ONE and partial.path == PART)
partial:discard()
assert(not read(PART) and not next(saved.parts))

--- Pas de réponse, ou une erreur : ce qui est là reste
transfer(COMIC, ONE, 50)
partial = Partial.new(COMIC, place)
assert(partial:finish(false) == false and read(PART) == ONE:sub(1, 50))
assert(not transfer(COMIC, "page introuvable", nil, { code = 404 }) and read(PART) == ONE:sub(1, 50))

--- Livre corrigé, ou serveur qui ne sait pas reprendre : du début
complete, from, partial = transfer(COMIC, TWO, 60)
assert(not complete and not from and read(PART) == TWO:sub(1, 60) and saved.parts["lea 7"].tag == tagOf(TWO))
complete, from, partial = transfer(COMIC, TWO, nil, { old = true })
assert(complete and not from and read(PART) == TWO)
partial:discard()
transfer(COMIC, ONE, 50, { old = true })
assert(not read(PART) and not next(saved.parts), "rien à garder si le serveur ne sait pas reprendre")
transfer(COMIC, ONE, 50, { etag = 'W/"' .. tagOf(ONE) .. '"' })
assert(not read(PART), "ni sans version sûre")

--- Tué en route : seul ce qui était noté compte, le reste est réécrit
local STEP = 4 * 1024 * 1024
local LARGE = ("a"):rep(STEP) .. ("b"):rep(1000)
transfer(COMIC, LARGE, STEP + 10, { killed = true })
collectgarbage()
assert(saved.parts["lea 7"].size == STEP + 10)
write(PART, LARGE:sub(1, STEP + 10) .. ("\0"):rep(500))
complete, from, partial = transfer(COMIC, LARGE)
assert(complete and from == STEP + 9 and read(PART) == LARGE)

--- Entier sans avoir été rangé : la version est confirmée, puis c'est fini
saved.parts["lea 7"] = { path = PART, tag = tagOf(LARGE), size = #LARGE }
complete, from, partial = transfer(COMIC, LARGE)
assert(complete and from == #LARGE - 1)
partial:discard()

--- Contenu abîmé, fichier raccourci, réponse à côté : du début la fois suivante
transfer(COMIC, ONE, 50)
write(PART, ("x"):rep(50))
complete, from = transfer(COMIC, ONE)
assert(not complete and from == 49 and not read(PART) and not next(saved.parts))
transfer(COMIC, ONE, 50)
write(PART, "court")
complete, from, partial = transfer(COMIC, ONE)
assert(complete and not from)
partial:discard()
transfer(COMIC, ONE, 50)
for _, range in ipairs{ "bytes 3-199/200", "n'importe quoi" } do
    transfer(COMIC, ONE, 50)
    assert(not transfer(COMIC, ONE, nil, { range = range }) and not read(PART), range)
end
transfer(COMIC, ONE, 50)
partial = Partial.new(COMIC, place)
partial:start(416, {})
assert(not partial:finish(true) and not read(PART))

--- EPUB : jamais gardé
complete, from, partial = transfer(NOVEL, ONE, 50)
assert(not complete and not read(PLAIN) and not next(saved.parts))
complete, from, partial = transfer(NOVEL, ONE)
assert(complete and partial.path == PLAIN and read(PLAIN) == ONE)
partial:discard()

--- Ménage : ne reste que ce qui est encore à télécharger
local function names()
    local pipe = io.popen("ls -A '" .. dir .. "'")
    local list = pipe:read("*a"):gsub("\n", " ")
    pipe:close()
    return list
end
transfer(COMIC, ONE, 50)
transfer({ url = ADDRESS .. "8.cbz" }, TWO, 50)
write(dir .. "/.elzevir-9.part", "sans journal")
write(dir .. "/livre.cbz", "à garder")
Partial.prune({ COMIC, NOVEL }, place)
assert(names() == ".elzevir-7.part livre.cbz ", names())
assert(saved.parts["lea 7"] and not saved.parts["lea 8"])
Partial.prune({ COMIC }, newPlace("tom"))
assert(names() == "livre.cbz " and not next(saved.parts), "autre compte")

--- En-têtes lus au passage, avant le contenu
local lines = { "HTTP/", "HTTP/1.1 100 Continue", "", "HTTP/", "HTTP/1.1 206 Partial Content", "ETag: \"A\"", "Content-Range:bytes 1-2/3 ", "", "HTTP/1.1 500 dans le livre", "" }
local closed
http.schemes.https = { create = function() return function()
    return { receive = function() return table.remove(lines, 1) end, close = function() closed = true return 1 end }
end end }
local seen = {}
local conn = Partial.watch("https://x/a", function(code, headers)
    assert(#lines == 2)
    table.insert(seen, code .. headers.etag .. headers["content-range"])
end)()
while #lines > 0 do conn:receive() end
assert(table.concat(seen, "|") == '206"A"bytes 1-2/3' and conn:close() == 1 and closed)

os.execute("rm -rf '" .. dir .. "'")
print("reprise des CBZ : OK")
