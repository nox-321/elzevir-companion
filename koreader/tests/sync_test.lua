-- Tests de « Synchroniser maintenant ». Depuis koreader : luajit tests/sync_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local events = {}
local function log(text) table.insert(events, text) end
local function nothing() end

package.loaded["ui/widget/infomessage"] = { new = function(_, options) return options end }
package.loaded["elzevirconnect"] = { run = function(callback) callback() end }
package.loaded["pluginloader"] = {}
package.loaded["ui/trapper"] = { wrap = function(_, func) func() end }
package.loaded["ui/uimanager"] = { show = function(_, info) log("« " .. info.text .. " »") end, close = nothing, forceRePaint = nothing }
package.loaded["libs/libkoreader-lfs"] = { attributes = function() return "directory" end }
package.loaded["logger"] = { warn = function(...) error(table.concat({ ... }, " ")) end }
package.loaded["gettext"] = function(text) return text end
package.loaded["elzevirlang"] = { t = function(key) return key end }
package.loaded["elzevirauto"] = { yield = nothing, hold = nothing, unhold = nothing }
package.loaded["elzevirlibrary"] = { refresh = nothing, updateCards = nothing }
package.loaded["elzevirinventory"] = { cancel = function() log("inventaire annulé") end }
package.loaded["elzevirreading"] = { cancel = function() log("journal annulé") end }

local arrived = {}
package.loaded["elzevirreceipt"] = {
    send = function() log("accusés") end,
    removeArrived = function(items, _place, concerns)
        for i = #items, 1, -1 do if arrived[items[i].file] and concerns(items[i]) then table.remove(items, i) end end
    end,
}
local answers = {}
package.loaded["elzevirdownload"] = {
    fetch = function(item, place)
        log("module " .. item.file .. " " .. place.dir)
        local code = answers[item.file]
        return code == nil, code
    end,
    keep = function(item, _place, part) log("rangé " .. item.file .. " " .. part) return true end,
    cleanUp = function() log("ménage") end,
}

package.loaded["elzevirpartial"] = {
    plainPath = function(folder) return folder .. "/partiel" end,
    prune = function(items) log("tri " .. #items) end,
}

local open_book, noted
package.loaded["elzevirdevice"] = { fields = function() return {} end }
package.loaded["elzevirplace"] = {
    new = function(options)
        options.isOpen = function(_, item) return item.file == open_book end
        return options
    end,
    noteOpen = function() noted = true end,
    takeOpen = function()
        local was = noted
        noted = nil
        return was == true
    end,
}

local ELZEVIR, OTHER = { url = "http://elzevir/opds/recent", sync = true }, { url = "http://autre/opds", sync = true }
local feeds
local Browser = {}
Browser.__index = Browser
function Browser:extend(options) return setmetatable(options, self) end
local readable = true
function Browser.fetchFeed() return readable and {} or nil end
function Browser:fillPendingSyncs(server)
    log("liste")
    self:fetchFeed(server.url)
    for _, name in ipairs(feeds[server]) do
        table.insert(self.pending_syncs, { file = name, url = server.url .. "/" .. name, catalog = server.url })
    end
end
function Browser.downloadFile(_, path) log("opds " .. path) return true end
function Browser:downloadPendingSyncs()
    for _, item in ipairs(self.pending_syncs) do self:downloadFile(item.file, item.url) end
end
package.loaded["opdsbrowser"] = Browser

local Sync = require("elzevirsync")
local function run()
    events = {}
    package.loaded["apps/filemanager/filemanager"] = { instance = {
        opds = { loadSettings = nothing, servers = { ELZEVIR, OTHER }, pending_syncs = {}, opds_settings = { sync_dir = "/l" } },
        elzevir = {
            account = function() return { server = ELZEVIR } end,
            sendInventoryQuietly = function() log("inventaire") end,
            syncFonts = function() log("polices") end,
        },
    } }
    Sync.execute()
    return table.concat(events, ", ")
end
local START = "inventaire annulé, journal annulé, « Synchronizing lists… », accusés, liste, liste, "
local CLEAN = "tri 0, "

feeds = { [ELZEVIR] = { "a", "b", "c" }, [OTHER] = { "d" } }
answers = { b = 301, c = 404 }
local result = run()
assert(result == START .. "tri 3, module a /l, module b /l, opds /l/partiel, rangé b /l/partiel, module c /l, opds d, ménage, inventaire, polices", result)

feeds, arrived = { [ELZEVIR] = { "a" }, [OTHER] = {} }, { a = true }
result = run()
assert(result == START .. CLEAN .. "« Up to date! », inventaire, polices", result)

feeds, arrived = { [ELZEVIR] = {}, [OTHER] = { "a" } }, { a = true }
result = run()
assert(result == START .. CLEAN .. "opds a, ménage, inventaire, polices", result)

-- Livre ouvert : ni téléchargé ni remplacé, et l'écran le dit.
feeds, arrived, open_book = { [ELZEVIR] = { "a", "b" }, [OTHER] = {} }, {}, "a"
answers = {}
result = run()
assert(result == START .. "tri 2, module b /l, ménage, inventaire, polices, « sync.openBook »", result)

-- Catalogue illisible : les téléchargements à reprendre sont gardés.
feeds, readable = { [ELZEVIR] = {}, [OTHER] = {} }, false
result = run()
assert(result == START .. "inventaire, polices", result)

print("synchroniser maintenant : OK")
