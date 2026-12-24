-- Tests de « Synchroniser maintenant ». Depuis koreader : luajit tests/sync_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local events = {}
local function log(text) table.insert(events, text) end
local function nothing() end

package.loaded["ui/widget/infomessage"] = { new = function(_, options) return options end }
package.loaded["ui/network/manager"] = { runWhenConnected = function(_, callback) callback() end }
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

local arrived = {}
package.loaded["elzevirreceipt"] = {
    send = function() log("accusés") end,
    removeArrived = function(items, concerns)
        for i = #items, 1, -1 do if arrived[items[i].file] and concerns(items[i]) then table.remove(items, i) end end
    end,
}
local answers = {}
package.loaded["elzevirdownload"] = {
    fetch = function(item, dir)
        log("module " .. item.file .. " " .. dir)
        local code = answers[item.file]
        return code == nil, code
    end,
    cleanUp = function() log("ménage") end,
}

local ELZEVIR, OTHER = { url = "http://elzevir/opds/recent", sync = true }, { url = "http://autre/opds", sync = true }
local feeds
local Browser = {}
Browser.__index = Browser
function Browser:extend(options) return setmetatable(options, self) end
function Browser.fetchFeed() return {} end
function Browser:fillPendingSyncs(server)
    log("liste")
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
        },
    } }
    Sync.execute()
    return table.concat(events, ", ")
end
local START = "inventaire annulé, « Synchronizing lists… », accusés, liste, liste, "

feeds = { [ELZEVIR] = { "a", "b", "c" }, [OTHER] = { "d" } }
answers = { b = 301, c = 404 }
local result = run()
assert(result == START .. "module a /l, module b /l, opds b, module c /l, opds d, ménage, inventaire", result)

feeds, arrived = { [ELZEVIR] = { "a" }, [OTHER] = {} }, { a = true }
result = run()
assert(result == START .. "« Up to date! », inventaire", result)

feeds, arrived = { [ELZEVIR] = {}, [OTHER] = { "a" } }, { a = true }
result = run()
assert(result == START .. "opds a, ménage, inventaire", result)

print("synchroniser maintenant : OK")
