-- Tests de la reprise entre la liseuse et le lecteur du site. Depuis koreader : luajit tests/positions_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local failures = 0
local function check(label, condition)
    if not condition then
        failures = failures + 1
        print("ÉCHEC : " .. label)
    end
end

--- Faux KOReader. Une position « /DocFragment[c]/n » est le caractère n du chapitre c.

local book = {}
local function xp(c, n) return ("/DocFragment[%d]/%d"):format(c, n) end
local function place(position)
    local c, n = position:match("^/DocFragment%[(%d+)%]/(%d+)$")
    return tonumber(c), tonumber(n)
end
local searches, breaks = 0, {} -- places que la recherche ne traverse pas
local function unescape(text) return (text:gsub("\\s%*", ""):gsub("%(%?:…|\\%.\\%.\\%.%)", "..."):gsub("%[%-[^%]]*%]", "-"):gsub("%[%.…%]", "."):gsub("\\(.)", "%1")) end
local document = {
    file = "/l/a.epub",
    isXPointerInDocument = function(_, position) local c, n = place(position) return c ~= nil and book[c] ~= nil and n <= #book[c] end,
    getNextVisibleWordEnd = function(_, position)
        local c, n = place(position)
        local _start, stop = book[c]:find("%S+", n + 1)
        if stop then return xp(c, stop) end
        return book[c + 1] and xp(c + 1, (book[c + 1]:find("%s")) - 1) or nil
    end,
    getTextFromXPointers = function(_, from, to)
        local c, n = place(from)
        local last_c, last_n = place(to)
        local parts = {}
        while c < last_c do
            table.insert(parts, book[c]:sub(n))
            c, n = c + 1, 1
        end
        table.insert(parts, book[c]:sub(n, last_n))
        return table.concat(parts, "\n")
    end,
    -- Expression rationnelle réduite à ce que le module écrit : des textes, séparés par « | ».
    findAllText = function(_, pattern, _case, _context, _max, regex)
        assert(regex)
        searches = searches + 1
        local wanted, hits = {}, {}
        for part in (pattern:gsub("%(%?:…|\\%.\\%.\\%.%)", "\\.\\.\\.") .. "|"):gmatch("(.-)|") do table.insert(wanted, unescape(part)) end
        for c, chapter in ipairs(book) do
            for n = 1, #chapter do
                for _i, text in ipairs(wanted) do
                    local at, rest = n, text
                    while rest ~= "" and not (at > n and breaks[c .. ":" .. at]) do
                        if at > n and chapter:find("^%s", at) then at = at + 1
                        elseif chapter:sub(at, at) == rest:sub(1, 1) then at, rest = at + 1, rest:sub(2)
                        else break end
                    end
                    if rest == "" then table.insert(hits, { start = xp(c, n) }) break end
                end
            end
        end
        return #hits > 0 and hits or false
    end,
    getPageFromXPointer = function(_, position) local c, n = place(position) return (c - 1) * 10 + math.floor((n - 1) / 100) + 1 end,
    getPageCount = function() return #book * 10 end,
    clearSelection = function() end,
}
local saved, current_page = {}, 1
package.loaded["datastorage"] = { getSettingsDir = function() return "/s" end }
package.loaded["luasettings"] = { open = function() return {
    readSetting = function(_, key) return saved[key] end, saveSetting = function(_, key, value) saved[key] = value end, flush = function() end } end }
package.loaded["logger"] = { info = function() end, warn = function(...) print(...) end }
package.loaded["util"] = { fixUtf8 = function(text) return text end, partialMD5 = function() return "m" end,
    tableSize = function(list) local n = 0 for _ in pairs(list) do n = n + 1 end return n end }
package.loaded["ui/event"] = { new = function(_self, name, value) return { name = name, value = value } end }
local later = {}
package.loaded["ui/uimanager"] = { nextTick = function(_self, func) table.insert(later, func) end }
package.loaded["elzevirlang"] = { t = function(key) return key end }
package.loaded["elzevirdevice"] = { fields = function() return { device_id = "d" } end }
local dialogs = {}
package.loaded["elzevirdialog"] = { confirm = function(options) table.insert(dialogs, options) end }
local tasks = {}
package.loaded["elzevirtask"] = { run = function(func, callback) table.insert(tasks, function() callback(func()) end) end }
local features, position, positions_sent, asked_features = { positions = true }, nil, {}, 0
package.loaded["elzevirsite"] = {
    features = function() asked_features = asked_features + 1 return features end,
    position = function(_, _, having) return having.positions and position or nil end,
    sendPositions = function(_, _, having, list, result)
        if not having.positions then return end
        table.insert(positions_sent, list)
        result.positions = list
    end,
}
local network, reply = true, { percentage = 0.1, progress = "kosync", device = "Autre" }
local Client = { get_progress = function(_, _, _, _, callback) callback(network, network and reply or nil) end, update_progress = function() end }
package.loaded["KOSyncClient"] = Client
local function run()
    local due = tasks
    tasks = {}
    for _, func in ipairs(due) do func() end
end

local Positions, Text = require("elzevirpositions"), require("elzevirtext")

--- Recherche

local function fill(chapters)
    book = {}
    for c = 1, chapters do
        local words = {}
        for n = 1, 100 do words[n] = ("mot%d-%03d."):format(c, n) end
        book[c] = table.concat(words, " ") -- 10 caractères par mot, espace compris
    end
end
local function word(c, n) return xp(c, (n - 1) * 10 + 1) end
local function text(c, n) return book[c]:sub((n - 1) * 10 + 1, (n + 27) * 10) end
fill(5)
local found = Positions.textAt(document, word(2, 7))
check("texte de la page : assez, pas trop", found:sub(1, 19) == "mot2-007. mot2-008." and Text.length(Text.normalize(found)) >= 200 and #found <= 1000)
check("fin du livre", Positions.textAt(document, word(5, 99)) == "mot5-099. mot5-100.")
local function locate(values)
    values.percentage = values.percentage or 0.5
    return Positions.locate(document, values)
end
searches = 0
check("position convertie, texte vérifié : sans chercher", locate{ progress = word(3, 5), text = text(3, 5) } == word(3, 5) and searches == 0)
check("position convertie fausse : cherché", locate{ progress = word(3, 5), text = text(4, 8) } == word(4, 8) and searches == 1)
check("position absente du livre", locate{ progress = "/autre", text = text(4, 8) } == word(4, 8))
check("sans texte : la position du serveur, ou rien", locate{ progress = word(3, 5) } == word(3, 5) and locate{} == nil and locate{ progress = "/autre" } == nil)
check("introuvable", locate{ text = ("inconnu "):rep(20) } == nil)
check("trop court pour être sûr", locate{ text = "mot2-007. mot2-008." } == nil)
check("début commun, suite différente", locate{ text = text(2, 7):sub(1, 60) .. " puis tout autre chose" } == nil)
check("espaces du site, ou aucun", locate{ text = (text(2, 7):gsub(" ", "\194\160 ")) } == word(2, 7) and locate{ text = Text.normalize(text(2, 7)) } == word(2, 7))
breaks = { ["2:71"] = true } -- le onzième caractère, espace compris
check("mots coupés par une mise en forme", select(2, place(locate{ text = text(2, 7) })) == 74)
breaks = {}
book[4] = book[1]:sub(1, 500) .. book[4]:sub(501)
book[2] = book[2]:sub(1, 500) .. book[1]:sub(1, 500)
check("répété : même chapitre", locate{ text = text(1, 5), fragment = 4, percentage = 0.01 } == word(4, 5))
check("répété : le plus proche", locate{ text = text(1, 5):sub(1, 200), percentage = 0.31 } == word(2, 55) and locate{ text = text(1, 5):sub(1, 200), percentage = 0.02 } == word(1, 5))
book[1] = "Un « l’été… » — (dit-il) a+b ? [x] {y} fin du premier passage à chercher ici ou là."
local sought
local findAllText = document.findAllText
document.findAllText = function(_, pattern) sought = sought or pattern end
locate{ text = '"l\'été..."-(dit-il)a+b?[x]{y}findupremierpassageàchercher' }
check("signes de l'expression protégés", sought:find("(?:…|\\.\\.\\.)", 1, true) and sought:find("\\(\\s*d", 1, true) and sought:find('["“”„‟«»″]\\s*l\\s*[\'‘’‛′ʼ]\\s*é', 1, true)
    and sought:find("a\\s*\\+\\s*b", 1, true))
document.findAllText = findAllText

--- Déroulement

fill(5)
local events, calls = {}, 0
local kosync = { settings = { auto_sync = true, custom_server = "https://e", username = "u", sync_forward = 1 }, last_page_turn_timestamp = 0,
    getProgress = function(self, _ensure, _interactive)
        calls = calls + 1
        Client.get_progress({ custom_url = self.settings.custom_server }, self.settings.username, "k", "m", function(ok, body) self.answer = { ok, body } end)
    end }
local ui = { document = document, kosync = kosync, rolling = { getLastProgress = function() return xp(1, 1) end, getLastPercent = function() return 0.02 end },
    handleEvent = function(_, event) table.insert(events, event) end }
document.getCurrentPage = function() return current_page end
local app = { ui = ui, state = {}, account = function() return { address = "https://e", username = "u" } end }
local function pull(interactive)
    kosync.answer = nil
    ui.kosync:getProgress(false, interactive)
    run()
    return kosync.answer and kosync.answer[2]
end
Positions.open(app)
features = {}
check("serveur antérieur : réponse d'origine", pull() == reply)
features = { positions = true }
check("capacités gardées pour la session", asked_features == 1)
Client._elzevir = nil
package.loaded["elzevirpositions"] = nil
Client.get_progress = function(_, _, _, _, callback) callback(network, network and reply or nil) end
Client.update_progress = function() end
kosync.getProgress = function(self) Client.get_progress({ custom_url = self.settings.custom_server }, self.settings.username, "k", "m", function(ok, body) self.answer = { ok, body } end) end
Positions = require("elzevirpositions")
Positions.open(app)
check("rien de plus récent sur le site", pull() == reply)
position = { percentage = 0.31, text = text(3, 5), fragment = 3, updated_at = 500 }
local body = pull()
check("position du site retrouvée, donnée à KOReader", body.progress == word(3, 5) and body.percentage == 0.31 and body.timestamp == 500 and body.device == "Elzevir")
current_page = 21
check("déjà à cette page", pull().progress == xp(1, 1))
current_page = 1
position.text = ("inconnu "):rep(20)
check("introuvable : ne pas bouger, proposer", pull() == nil and #dialogs == 1 and #events == 0)
dialogs[1].on_ok()
check("accepté : au pourcentage", events[1].name == "GotoPercent" and events[1].value == 31)
check("proposé une fois", pull() == nil and #dialogs == 1)
check("demandé par l'utilisateur : répondre", pull(true) == nil and #dialogs == 2)
position.updated_at, kosync.last_page_turn_timestamp = 600, 700
check("la liseuse a lu depuis : rien", pull() == nil and #dialogs == 2)
position.updated_at, kosync.settings.sync_forward = 800, 3
check("avance désactivée : rien", pull() == nil and #dialogs == 2)
network = false
check("sans réseau : réponse d'origine", pull() == nil and kosync.answer[1] == false)
network = true
kosync.settings.custom_server = "https://autre"
check("autre serveur : réponse d'origine", pull() == reply)
kosync.settings.custom_server = "https://e"

local function push(progress) Client.update_progress({ custom_url = "https://e" }, "u", "k", "m", {}, progress, 0.02) end
push(xp(1, 1))
check("texte gardé jusqu'à la réponse", Positions.pending()[1].text:sub(1, 6) == "mot1-0" and Positions.pending()[1].percentage == 0.02)
run()
check("texte envoyé après la position", #positions_sent == 1 and positions_sent[1][1].progress == xp(1, 1) and #Positions.pending() == 0)
push("ancienne")
check("position d'une autre page : pas de texte", #Positions.pending() == 0)
push(xp(1, 1))
ui.rolling.getLastProgress = function() return xp(1, 31) end
push(xp(1, 31))
Positions.received{ { book = "m", progress = xp(1, 1) } }
check("changée entre-temps : à renvoyer", Positions.pending()[1].progress == xp(1, 31))
Positions.received(Positions.pending())
Positions.close()
check("fermeture : gardé, même sans réseau", Positions.pending()[1].progress == xp(1, 31))
later[1]()
check("livre fermé : réponse d'origine", pull() == reply)

print(failures == 0 and "reprise de la lecture : OK" or (failures .. " échec(s)"))
os.exit(failures == 0 and 0 or 1)
