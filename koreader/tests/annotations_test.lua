-- Tests des surlignages du site reportés dans un livre ouvert. Depuis koreader : luajit tests/annotations_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local failures = 0
local function check(label, condition)
    if not condition then
        failures = failures + 1
        print("ÉCHEC : " .. label)
    end
end

--- Faux KOReader : le « document » est une suite de caractères, une position est un nombre écrit.

local saved, written, folder_ok, scheduled, topmost, order = {}, {}, true, {}, nil, {}
local function copy(value)
    if type(value) ~= "table" then return value end
    local new = {}
    for k, v in pairs(value) do new[k] = copy(v) end
    return new
end
package.loaded["datastorage"] = { getSettingsDir = function() return "/s" end }
package.loaded["luasettings"] = { open = function(_self, path)
    local data = copy(saved[path] or {})
    return { readSetting = function(_, key) return data[key] end, saveSetting = function(_, key, value) data[key] = value end,
        flush = function() saved[path] = copy(data) table.insert(order, "résultats") end }
end }
package.loaded["ui/event"] = { new = function(_self, name, options) return { name = name, options = options } end }
package.loaded["ui/uimanager"] = {
    setDirty = function() end, getTopmostVisibleWidget = function() return topmost end,
    nextTick = function(_self, func) scheduled = { func, 0 } end, scheduleIn = function(_self, delay, func) scheduled = { func, delay } end,
    unschedule = function() scheduled = {} end,
}
package.loaded["dump"] = function(value) return tostring(#value.annotations) end
package.loaded["libs/libkoreader-lfs"] = {
    attributes = function(path, what)
        if not written[path] then return end
        return what == "size" and #written[path] or "file"
    end,
    dir = function()
        local names, i = {}, 0
        for path in pairs(written) do table.insert(names, (path:match("[^/]+$"))) end
        return function() i = i + 1 return names[i] end
    end,
}
local warnings = 0
package.loaded["logger"] = { info = function() end, warn = function() warnings = warnings + 1 end }
package.loaded["util"] = {
    makePath = function() end, trim = function(text) return text:match("^%s*(.-)%s*$") end, cleanupSelectedText = function(text) return text end,
    fixUtf8 = function(text) return text end, partialMD5 = function() return "m" end,
    writeToFile = function(data, path)
        if not folder_ok then return end
        written[path] = data
        table.insert(order, "copie")
        return true
    end,
}
package.loaded["elzevirhighlights"] = { clean = function(text) return type(text) == "string" and text:find("%S") and text or nil end }
os.remove = function(path) written[path] = nil end -- luacheck: ignore

local Annotations = require("elzevirannotations")
local BOOK = "Il était une fois un « petit » livre — très court."
local events, ui
local function at(position) return tonumber(position:match("%d+")) end
local function open(annotations)
    events = {}
    ui = {
        rolling = {}, dialog = "lecteur", toc = { getTocTitleByPage = function() return "Un" end }, highlight = {},
        view = { highlight = { saved_drawer = "underscore", saved_color = "gray" } },
        annotation = { annotations = annotations or {} },
        document = {
            file = "/l/a.epub",
            isXPointerInDocument = function(_, position) return position:find("^%d+$") ~= nil and at(position) <= #BOOK end,
            compareXPointers = function(_, a, b)
                if not a:find("%d") or not b:find("%d") then return end
                return at(b) > at(a) and 1 or at(b) < at(a) and -1 or 0
            end,
            getTextFromXPointers = function(_, a, b) return BOOK:sub(at(a), at(b) - 1) end,
        },
        handleEvent = function(_, event) table.insert(events, event.options) end,
        saveSettings = function() table.insert(order, "fiche") end,
    }
    function ui.annotation:addItem(item)
        table.insert(self.annotations, item)
        return #self.annotations
    end
    ui.bookmark = { removeItem = function(_, item, index)
        assert(ui.annotation.annotations[index] == item)
        table.remove(ui.annotation.annotations, index)
    end }
    topmost = ui
end
local function results()
    local list = {}
    for _, result in ipairs(Annotations.results()) do table.insert(list, result.change .. "=" .. result.result) end
    table.sort(list)
    return table.concat(list, " ")
end
local function run(changes, annotations)
    saved, written, order = {}, {}, {}
    open(annotations)
    Annotations.store({}, { m = changes })
    order = {}
    local count = Annotations.apply(ui, "m")
    return count, results()
end
local function change(action, values)
    local new = { change = "c", action = action, highlight = "h", pos0 = "4", pos1 = "10" }
    for key, value in pairs(values or {}) do new[key] = value end
    return new
end
local TEXT = BOOK:sub(4, 9)
local function mine(values)
    local item = { page = "4", pos0 = "4", pos1 = "10", text = TEXT, drawer = "lighten", color = "red", datetime = "2026-03-01 21:00:00" }
    for key, value in pairs(values or {}) do item[key] = value end
    return item
end

--- Ajout

local count, result = run{ change("add", { text = TEXT, note = "N", color = "red", drawer = "lighten", made_at = 1790000000 }) }
local item = ui.annotation.annotations[1]
check("ajouté", count == 1 and result == "c=applied" and item.text == TEXT and item.note == "N" and item.elzevir_id == "h" and item.chapter == "Un"
    and item.page == "4" and item.datetime == os.date("%Y-%m-%d %H:%M:%S", 1790000000))
check("KOReader prévenu", events[1].nb_notes_added == 1 and events[1].index_modified == 1)
check("copie avant, fiche écrite avant le résultat", table.concat(order, " ") == "copie fiche résultats")
check("une fois fait, plus rien n'attend", Annotations.apply(ui, "m") == nil and #ui.annotation.annotations == 1)
Annotations.store({}, { m = { change("add", { text = TEXT }) } })
check("liste reçue avant le compte rendu : ignoré", Annotations.apply(ui, "m") == nil)
Annotations.store({ "c" }, { m = { change("add", { text = TEXT }) } })
check("compte rendu reçu", results() == "" and Annotations.apply(ui, "m") == nil)

saved["/s/elzevir-surlignages.lua"] = { pending = { m = { change("add", { text = TEXT }) } } }
Annotations.apply(ui, "m")
check("éteinte avant de noter le résultat : pas de doublon", #ui.annotation.annotations == 1 and results() == "c=exists")
run({ change("add", { text = TEXT, highlight = "autre" }) }, { mine() })
check("déjà surligné ici : pas de doublon, rien de changé", #ui.annotation.annotations == 1 and results() == "c=exists" and next(written) == nil
    and ui.annotation.annotations[1].elzevir_id == nil)
run({ change("add", { text = TEXT, highlight = "autre", pos0 = "04" }) }, { mine() })
check("même place écrite autrement", results() == "c=exists")
run{ change("add", { text = "autre texte" }) }
check("texte différent", results() == "c=invalid" and #ui.annotation.annotations == 0 and next(written) == nil)
run{ change("add", { text = TEXT, pos1 = "999" }) }
check("position absente", results() == "c=invalid")
run{ change("add", { text = TEXT, pos0 = "10", pos1 = "4" }) }
check("positions inversées", results() == "c=invalid")
local from, to = BOOK:find("« petit »", 1, true)
run{ change("add", { text = '"petit"', pos0 = tostring(from), pos1 = tostring(to + 1) }) }
check("typographie : même texte", results() == "c=applied" and ui.annotation.annotations[1].text == "« petit »" and ui.annotation.annotations[1].color == "gray"
    and ui.annotation.annotations[1].drawer == "underscore")

--- Modification

local WAS, SET = { color = "red" }, { note = "N", color = "blue" }
count = run({ change("update", { highlight = nil, was = WAS, set = SET }) }, { mine() })
item = ui.annotation.annotations[1]
check("modifiée", count == 1 and results() == "c=applied" and item.note == "N" and item.color == "blue" and item.datetime == "2026-03-01 21:00:00")
check("compteurs de KOReader", events[1].nb_notes_added == 1 and events[1].nb_highlights_added == -1 and events[1].index_modified == nil)
run({ change("update", { was = WAS, set = SET }) }, { mine{ note = "La mienne" } })
check("changée ici : gardée", results() == "c=conflict" and ui.annotation.annotations[1].note == "La mienne" and next(written) == nil)
run({ change("update", { was = WAS, set = SET }) }, { mine{ note = " N\194\160\n", color = "blue" } })
check("déjà telle quelle", results() == "c=applied" and next(written) == nil)
run({ change("update", { was = WAS, set = SET }) }, {})
check("introuvable", results() == "c=missing")
run({ change("update", { was = WAS, set = SET }) }, { mine{ note = "x" }, mine{ elzevir_id = "h", pos0 = "5" } })
check("retrouvée par son identifiant d'abord", ui.annotation.annotations[2].note == "N" and ui.annotation.annotations[1].note == "x")
run({ change("update", { highlight = "z", created_at = "2026-03-01 21:00:00", was = WAS, set = SET }) }, { mine{ datetime = "2025-01-01 00:00:00" } })
check("autre date : ce n'est pas elle", results() == "c=missing")
run({ change("update", { was = { note = "N" }, set = {}, pos1 = false }) }, { { page = "4", note = "N", text = "dans Un" } })
check("note de page retirée, signet gardé", results() == "c=applied" and #ui.annotation.annotations == 1 and ui.annotation.annotations[1].note == nil)

--- Suppression

run({ change("delete", { was = WAS }) }, { mine{ note = "x" }, mine() })
check("supprimée, la bonne", results() == "c=applied" and #ui.annotation.annotations == 1 and ui.annotation.annotations[1].note == "x" and next(written) ~= nil)
run({ change("delete", { was = WAS }) }, { mine{ color = "blue" } })
check("changée ici : gardée", results() == "c=conflict" and #ui.annotation.annotations == 1)

--- Pannes

folder_ok = false
count = run({ change("delete", { was = WAS }), change("add", { change = "d", text = TEXT }) }, { mine() })
check("copie impossible : rien n'est changé, à reprendre", count == 0 and results() == "" and #ui.annotation.annotations == 1
    and #saved["/s/elzevir-surlignages.lua"].pending.m == 2)
folder_ok = true
saved, written = {}, {}
open()
Annotations.store({}, { m = { change("add", { text = TEXT }) } })
ui.saveSettings = function() error("disque plein") end
check("fiche non écrite : résultat non noté", not pcall(Annotations.apply, ui, "m") and results() == "")
written = {}
for i = 1, 5 do written["/s/elzevir-surlignages/m-2020010" .. i .. "-000000.lua"] = "x" end
written["/s/elzevir-surlignages/n-20200101-000000.lua"] = "x"
saved = {}
open()
Annotations.store({}, { m = { change("add", { text = TEXT }) } })
Annotations.apply(ui, "m")
local kept = 0
for _ in pairs(written) do kept = kept + 1 end
check("trois copies par livre", kept == 4 and written["/s/elzevir-surlignages/n-20200101-000000.lua"] ~= nil)

--- Quand

local on = true
local state = { nilOrTrue = function() return on end }
saved = {}
open()
Annotations.open(ui, state)
check("rien n'attend : rien de prévu", scheduled[1] == nil)
Annotations.store({}, { m = { change("add", { text = TEXT }) } })
Annotations.wake()
ui.highlight.hold_pos = {}
scheduled[1]()
check("sélection en cours : plus tard", #ui.annotation.annotations == 0 and scheduled[2] > 0)
ui.highlight.hold_pos, topmost = nil, "menu"
scheduled[1]()
check("fenêtre ouverte : plus tard", #ui.annotation.annotations == 0)
topmost = ui
scheduled[1]()
check("lecture : appliqué", #ui.annotation.annotations == 1)
Annotations.store({}, { m = { change("add", { change = "e", highlight = "i", pos0 = "5", text = BOOK:sub(5, 9) }) } })
Annotations.close()
Annotations.wake()
check("livre fermé : attendre", scheduled[1] == nil and #ui.annotation.annotations == 1)
on = false
Annotations.open(ui, state)
check("désactivé", scheduled[1] == nil)
on = true
Annotations.open(ui, state)
check("à l'ouverture, après KOReader", scheduled[1] ~= nil and scheduled[2] > 0)
ui.rolling = nil
Annotations.open(ui, state)
check("PDF, CBZ : jamais", scheduled[1] == nil)

print(failures == 0 and "surlignages du site : OK" or (failures .. " échec(s)"))
os.exit(failures == 0 and 0 or 1)
