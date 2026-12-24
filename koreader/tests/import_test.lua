-- Tests du choix des livres à envoyer : quand proposer les livres supprimés. Depuis koreader : luajit tests/import_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local shown
local function widget(kind)
    return { new = function(_class, options)
        options.kind = kind
        return options
    end }
end
for name, kind in pairs{ ["ui/widget/confirmbox"] = "question", ["ui/widget/infomessage"] = "message" } do
    package.loaded[name] = widget(kind)
end
package.loaded["ui/widget/container/widgetcontainer"] = { extend = function(_class, class)
    class.new = function(_, options)
        options.kind = "liste"
        return setmetatable(options, { __index = class })
    end
    return class
end }
local refreshed
package.loaded["ui/uimanager"] = {
    show = function(_self, window) shown = window end,
    setDirty = function(_self, window, mode, region) refreshed = window == shown and mode ~= nil and region == nil end,
}
package.loaded["device"] = { screen = { getWidth = function() return 100 end, getHeight = function() return 200 end } }
package.loaded["elzevirlang"] = { t = function(key, params) return key .. (params and ":" .. tostring(params.count) or "") end }
for _, name in ipairs{ "ffi/blitbuffer", "ui/widget/buttondialog", "elzevirnet" } do
    package.loaded[name] = {}
end
for _, name in ipairs{ "ui/widget/buttontable", "ui/widget/container/framecontainer", "ui/widget/menu", "ui/widget/verticalgroup" } do
    package.loaded[name] = { new = function(_class, options)
        options.getSize = function() return { w = 100, h = 20 } end
        options.getButtonById = function() return { setText = function() end } end
        options.updateItems = function() end
        return options
    end }
end
package.loaded["util"] = { getFriendlySize = tostring }
package.loaded["elzevirupload"] = {}
local Import = require("elzevirimport")

local failures = 0
local function check(label, condition)
    if not condition then
        failures = failures + 1
        print("ÉCHEC : " .. label)
    end
end

local function state(...)
    local ignored = {}
    for _, md5 in ipairs{ ... } do ignored[md5] = true end
    return {
        readSetting = function() return ignored end,
        delSetting = function() ignored = {} end,
        flush = function() end,
    }
end
local a, b, c = { md5 = "a" }, { md5 = "b" }, { md5 = "c" }
local function choose(files, removed, settings) Import.choose(files, removed, settings or state(), print) end

choose({}, {})
check("rien : simple message", shown.kind == "message" and shown.text == "import.nothing")

choose({}, { a, b })
check("seulement des livres supprimés : bouton", shown.kind == "question" and shown.text == "import.nothing"
    and shown.ok_text == "import.showRemoved:2")
shown.ok_callback()
check("leur liste", shown.kind == "liste" and shown.force == true and #shown.files == 2)

choose({ a }, { b })
check("livres absents d'abord", shown.kind == "liste" and not shown.force and shown.files[1] == a and shown.removed[1] == b)

choose({}, { a }, state("a"))
check("supprimé et ignoré : masqué", shown.kind == "question" and shown.text:find("import.allIgnored:1", 1, true)
    and not shown.other_buttons)
shown.ok_callback()
check("réaffiché : proposé", shown.ok_text == "import.showRemoved:1")

choose({ a }, { b, c }, state("a", "c"))
check("ignorés et supprimés : les deux choix", shown.text:find("import.allIgnored:2", 1, true)
    and shown.other_buttons[1][1].text == "import.showRemoved:1")

-- Sur encre électronique, une zone dessinée sans être rafraîchie garde l'écran précédent.
choose({ { md5 = "d", name = "d.epub", size = 1 } }, {})
shown:init()
check("ouverture : tout l'écran rafraîchi, boutons compris", refreshed)
refreshed = false
shown:toggle(shown.menu.item_table[1])
check("livre coché : boutons rafraîchis", refreshed and #shown:selection() == 1)

-- Limite de chaque format.
local MB = 1024 * 1024
choose({ { md5 = "e", name = "e.epub", size = 101 * MB }, { md5 = "f", name = "f.cbz", size = 300 * MB },
    { md5 = "g", name = "g.cbz", size = 300 * MB + 1 } }, {})
local list = shown
list:init()
local items = list.menu.item_table
check("trop gros grisés", items[1].dim and not items[2].dim and items[3].dim)
for _, item in ipairs(items) do list:toggle(item) end
check("trop gros non cochés", #list:selection() == 1 and list:selection()[1].md5 == "f" and shown.text:find("import.tooLarge", 1, true))

print(failures == 0 and "choix des livres : OK" or (failures .. " échec(s)"))
os.exit(failures == 0 and 0 or 1)
