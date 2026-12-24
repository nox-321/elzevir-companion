-- Tests de l'identité de la liseuse. Depuis koreader : luajit tests/device_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local Device = { model = "InkPad 4" }
package.loaded["device"] = Device
package.loaded["logger"] = { warn = function() end }
package.loaded["random"] = { uuid = function() return "uuid" end }
package.loaded["ffi/sha2"] = { md5 = function() return ("a"):rep(32) end }
local Identity = require("elzevirdevice")

local failures = 0
local function check(label, condition)
    if not condition then
        failures = failures + 1
        print("ÉCHEC : " .. label)
    end
end

-- Faux LuaSettings ; `file` absent : écriture impossible.
local function newState(data, read_only)
    local state = { data = data or {}, file = read_only and "/absent/x.lua" or os.tmpname() }
    function state:readSetting(key) return self.data[key] end
    function state:saveSetting(key, value) self.data[key] = value end
    function state:delSetting(key) self.data[key] = nil end
    function state:flush()
        local file = io.open(self.file, "w")
        if not file then return end
        file:write("return {")
        for key, value in pairs(self.data) do file:write(("[%q] = %q,"):format(key, value)) end
        file:write("}")
        file:close()
    end
    return state
end

--- Identifiant

local state = newState()
local id = Identity.id(state)
check("32 hexadécimaux", id and #id == 32 and not id:find("[^0-9a-f]"))
check("tiré une seule fois", Identity.id(state) == id and dofile(state.file).device_id == id)
local other = newState()
check("différent sur une autre liseuse", Identity.id(other) ~= id)
local damaged = newState{ device_id = "abîmé" }
check("identifiant abîmé remplacé", #Identity.id(damaged) == 32)
local read_only = newState(nil, true)
check("pas d'identifiant s'il ne peut pas être gardé", Identity.id(read_only) == nil and read_only.data.device_id == nil)
local bare = Identity.fields(read_only)
check("envoi sans identité dans ce cas", bare.device == "InkPad 4" and not bare.device_id and not bare.name and not bare.model)

--- Nom

check("modèle par défaut", Identity.name(state) == "InkPad 4")
check("espaces et retours retirés", Identity.cleanName("  Salon \n bleu\t") == "Salon bleu")
check("nom vide : le modèle", Identity.cleanName(" ") == "InkPad 4")
check("40 caractères accentués admis", Identity.cleanName(("é"):rep(40)) == ("é"):rep(40))
check("41 caractères refusés", Identity.cleanName(("é"):rep(41)) == nil)
check("nom enregistré", Identity.setName(state, "Salon") and Identity.name(state) == "Salon")
check("renommer garde l'identifiant", Identity.id(state) == id)
check("échec d'écriture signalé", not Identity.setName(read_only, "Salon"))
Device.model = ("é"):rep(41)
check("modèle trop long raccourci", Identity.name(other) == ("é"):rep(40))
Device.model = "InkPad 4"

--- Envoi

local fields = Identity.fields(state)
check("champs envoyés", fields.device == "InkPad 4" and fields.device_id == id and fields.name == "Salon" and fields.model == "InkPad 4")
local function server(...)
    local codes, sent = { ... }, {}
    local code, data = Identity.send(fields, function(sent_fields)
        table.insert(sent, sent_fields)
        return codes[#sent], "réponse " .. #sent
    end)
    return code, data, sent
end
local code, _, sent = server(200)
check("serveur à jour : un seul envoi", code == 200 and #sent == 1 and sent[1].device_id == id)
local old_code, data, old_sent = server(400, 201)
check("serveur ancien : refait sans identité", old_code == 201 and data == "réponse 2" and #old_sent == 2
    and old_sent[2].device == "InkPad 4" and not old_sent[2].device_id and not old_sent[2].name and not old_sent[2].model)
check("autre refus : pas de second envoi", select(3, server(429))[2] == nil and select(3, server(nil))[2] == nil)

--- Origine d'une sauvegarde

local null = function() end -- valeur que le décodeur JSON de KOReader donne à `null`
local own = Identity.origin({ device_id = id, name = "Salon", model = "InkPad 4", device = "InkPad 4" }, id)
check("cette liseuse", own.own and own.same_model and own.name == "Salon" and own.model == "InkPad 4")
local twin = Identity.origin({ device_id = "autre", name = "InkPad 4", model = "InkPad 4", device = "InkPad 4" }, id)
check("même modèle, autre liseuse", not twin.own and twin.identified and twin.same_model and twin.model == nil)
local foreign = Identity.origin({ device_id = "autre", name = "Salon", model = "Kobo", device = "Kobo" }, id)
check("autre modèle", not foreign.own and not foreign.same_model)
local copied = Identity.origin({ device_id = id, name = "Salon", model = "Kobo", device = "Kobo" }, id)
check("identifiant copié vers un autre modèle", not copied.same_model)
for _, missing in ipairs{ "nil", null } do
    if missing == "nil" then missing = nil end
    local old = Identity.origin({ device_id = missing, name = missing, model = missing, device = "InkPad 4" }, id)
    check("sauvegarde ancienne", not old.own and not old.identified and not old.same_model and old.name == "InkPad 4")
end
check("sans identifiant ici, rien n'est à cette liseuse", not Identity.origin({ device = "InkPad 4" }, nil).own)

os.remove(state.file)
os.remove(other.file)
os.remove(damaged.file)
print(failures == 0 and "identité de la liseuse : OK" or (failures .. " échec(s)"))
os.exit(failures == 0 and 0 or 1)
