--[[
Pages de la fenêtre des réglages (`elzevirwindow.lua`), hors « Lecture » (`elzevirreadingpages.lua`) et envoi de livres
(`elzevirimport.lua`). Une page lit les réglages à chaque affichage ; `win.app` est le module (`main.lua`), qui fait le
travail.
]]

local InputDialog = require("ui/widget/inputdialog")
local PluginLoader = require("pluginloader")
local UIManager = require("ui/uimanager")
local util = require("util")

local Auto = require("elzevirauto")
local Bars = require("elzevirbars")
local CatalogPages = require("elzevircatalogpages")
local Collections = require("elzevircollections")
local Connect = require("elzevirconnect")
local Dialog = require("elzevirdialog")
local Draw = require("elzevirdraw")
local Fonts = require("elzevirfonts")
local History = require("elzevirhistory")
local Home = require("elzevirhome")
local Https = require("elzevirhttps")
local Identity = require("elzevirdevice")
local Import = require("elzevirimport")
local Inventory = require("elzevirinventory")
local Journal = require("elzevirjournal")
local Lang = require("elzevirlang")
local Net = require("elzevirnet")
local News = require("elzevirnews")
local Notice = require("elzevirnotice")
local Pair = require("elzevirpair")
local Patches = require("elzevirpatches")
local ReadingPages = require("elzevirreadingpages")
local Setup = require("elzevirsetup")
local SimpleMenu = require("elzevirmenu")
local t = Lang.t

local px = Draw.px

local RESULTS = {
    done = "auto.done", noNetwork = "auto.noNetwork", wifiOff = "auto.wifiOff", unreachable = "auto.unreachable",
    untrusted = "auto.untrusted",
    refused = "auto.refused", incomplete = "auto.incomplete", interrupted = "auto.interrupted", timeout = "auto.timeout",
    notConfigured = "auto.notConfigured", noFolder = "auto.noFolder", crashed = "auto.crashed",
}

local Pages = { send = Import.page, removed = Import.removedPage }
for name, page in pairs(ReadingPages) do Pages[name] = page end
for name, page in pairs(CatalogPages) do Pages[name] = page end
Pages.tapName, Pages.hidingGesture = nil, nil

local function goTo(win, id, arg)
    return function() win:go(id, arg) end
end

-- Interrupteur d'un réglage activé par défaut.
local function defaultOn(win, key)
    local state = win.app.state
    return state:nilOrTrue(key), function()
        state:flipNilOrTrue(key)
        state:flush()
        win:update()
    end
end

local function resultOf(entry)
    return entry.result and t(RESULTS[entry.result] or "auto.crashed") or t("auto.running")
end

-- « 28 déc. 08:12, réussie »
local function describeSync(entry)
    return t("history.line", { date = Lang.date(entry.time), result = resultOf(entry) })
end

local function lastSync(state)
    return History.list(state)[1]
end

--- Accueil

local function autoLabel()
    local settings, moments = Auto.settings(), {}
    if settings.start then table.insert(moments, t("home.atStart")) end
    if settings.stop then table.insert(moments, t("home.atStop")) end
    local hours = settings.hours or 0
    if hours > 0 then table.insert(moments, hours == 1 and t("home.everyHour") or t("home.everyHours", { hours = hours })) end
    return #moments > 0 and t("home.auto", { moments = table.concat(moments, ", ") }) or t("home.manual")
end

local function setupButtons(win, blocks)
    if win.app:canConfigure() then
        return {
            blocks:buttons({ { label = t("page.code"), primary = true, tap = goTo(win, "code") } }, { before = 8, after = 10 }),
            blocks:buttons({ { label = t("page.login"), tap = goTo(win, "login") } }, { before = 10, after = 10 }),
        }
    end
    return { blocks:text(t("account.noCatalog")) }
end

function Pages.home(win)
    local app, blocks, state = win.app, win.blocks, win.app.state
    local account, announced = app:account(), Notice.version()
    local list = {}
    if not win:data().asked then -- une fois par ouverture
        win:data().asked = true
        UIManager:nextTick(function() app:lookForNews() end)
    end
    if app:isReplaced() then
        table.insert(list, blocks:card{ title = t("update.restartTitle"), icon = "maj", strong = true, text = t("update.restartFirst") })
        table.insert(list, blocks:buttons({ { label = t("button.restart"), primary = true, tap = Dialog.restartNow } }, { before = 0, after = 14 }))
    elseif announced then
        table.insert(list, blocks:banner{ label = Notice.label(announced), tap = goTo(win, "update") })
    end
    if not account then
        table.insert(list, blocks:card{ title = t("home.welcome"), icon = "elzevir", strong = true, text = t("home.welcomeText"), after = 14 })
        for _i, block in ipairs(setupButtons(win, blocks)) do table.insert(list, block) end
        table.insert(list, blocks:section(t("home.withoutAccount")))
    else
        local last = lastSync(state)
        local sync = { t("home.lastSync"), t("home.never") }
        if last then sync[2] = describeSync(last) end
        if last and History.isAlert(last) then
            sync.alert = true
            if last.result == "done" then sync[2] = t("home.wifiLeftOn") end
            sync.tap = goTo(win, (last.result == "refused" or last.result == "untrusted") and "account" or "history")
        end
        table.insert(list, blocks:card{ after = 0, lines = {
            { t("home.server"), Setup.hostOf(account.address) }, { t("home.account"), account.username }, sync, { t("home.version"), app.version } } })
        table.insert(list, blocks:buttons({ { label = t("menu.sync"), primary = true, tap = function() app:synchronize() end } },
            { before = 22, after = 12 }))
    end

    local function row(icon, title, sub, id)
        table.insert(list, blocks:row{ icon = icon, title = t(title), sub = sub, nav = true, tap = goTo(win, id) })
    end
    if account then
        row("bibliotheque", "catalog.title", t("home.catalog"), "catalog")
        row("synchro", "page.sync", autoLabel(), "sync")
    end
    row("livre", "page.reading", t("home.reading"), "reading")
    if account then
        local families = Fonts.list()
        row("police", "page.fonts", #families > 0 and t("home.fonts", { count = #families }) or t("home.noFonts"), "fonts")
    end
    row("appareil", "page.account", t(SimpleMenu.isEnabled() and "home.deviceSimple" or "home.device", { name = Identity.name(state) }), "account")
    if account then
        local date = state:readSetting("last_backup")
        row("sauvegarde", "page.backup", date and t("home.backup", { date = Lang.date(date) }) or t("home.noBackup"), "backup")
    end
    row("maj", "page.update", announced and t("home.newVersion", { version = announced }) or t("home.installed", { version = app.version }), "update")
    row("info", "page.about", t("home.about"), "about")
    return { title = "Elzevir", blocks = list }
end

--- Synchronisation

local function hoursLabel(hours)
    if hours == 0 then return t("auto.never") end
    return hours == 1 and t("auto.everyHour") or t("auto.everyHours", { hours = hours })
end

function Pages.sync(win)
    local app, blocks, state = win.app, win.blocks, win.app.state
    local settings, last, inventory = Auto.settings(), lastSync(state), History.inventory(state)
    local summary, flipSummary = defaultOn(win, "sync_summary")
    local corrections, flipCorrections = defaultOn(win, "sync_metadata")
    local shelves, flipShelves = defaultOn(win, "sync_shelves")
    local marks, flipMarks = defaultOn(win, "sync_marks")
    local highlights, flipHighlights = defaultOn(win, "sync_highlights")
    local function toggle(name, title, sub)
        return blocks:row{ title = t(title), sub = t(sub), toggle = settings[name] or false, tap = function()
            Auto.change(name, not settings[name])
            win:update()
        end }
    end
    local send_sub = t("import.sub")
    if inventory and inventory.absent then
        send_sub = inventory.absent > 0 and t("import.absent", { count = inventory.absent }) or t("import.noneAbsent")
    end
    local fonts = state:nilOrTrue("sync_fonts")
    return { title = t("page.sync"), path = "Elzevir", blocks = {
        blocks:buttons({ { label = t("menu.sync"), primary = true, tap = function() app:synchronize() end } }, { before = 6, after = 12 }),
        blocks:row{ icon = "envoi", title = t("menu.import"), sub = send_sub, nav = true, tap = function() app:importBooks() end },
        blocks:section(t("auto.title")),
        toggle("start", "auto.start", "auto.startHelp"),
        toggle("stop", "auto.stop", "auto.stopHelp"),
        blocks:row{ title = t("auto.interval"), value = hoursLabel(settings.hours or 0), nav = true, tap = goTo(win, "interval") },
        blocks:section(t("sync.results")),
        blocks:row{ title = t("sync.summary"), sub = t("sync.summaryHelp"), toggle = summary, tap = flipSummary },
        blocks:row{ title = t("page.history"), sub = last and describeSync(last) or t("history.none"), nav = true, tap = goTo(win, "history") },
        blocks:section(t("sync.content")),
        blocks:row{ title = t("page.folder"), sub = app:syncFolder() or t("folder.unset"), nav = true, tap = goTo(win, "folder") },
        blocks:row{ title = t("page.fonts"), value = t(fonts and "fonts.on" or "fonts.off"), nav = true, tap = goTo(win, "fonts") },
        blocks:row{ title = t("sync.corrections"), sub = t("sync.correctionsHelp"), toggle = corrections, tap = flipCorrections },
        blocks:section(t("site.title")),
        blocks:row{ title = t("site.highlights"), sub = t("site.highlightsHelp"), toggle = highlights, tap = flipHighlights },
        blocks:row{ title = t("site.shelves"), sub = t("site.shelvesHelp"), toggle = shelves, tap = function()
            if not shelves then Collections.forget() end
            flipShelves()
        end },
        blocks:row{ title = t("site.marks"), sub = t("site.marksHelp"), toggle = marks, tap = flipMarks },
        blocks:text(t("sync.help"), { small = true }),
    } }
end

function Pages.interval(win)
    local current, list = Auto.settings().hours or 0, { win.blocks:text(t("auto.intervalHelp")) }
    for _i, hours in ipairs(Auto.HOURS) do
        table.insert(list, win.blocks:row{ radio = hours == current, title = hoursLabel(hours), tap = function()
            Auto.change("hours", hours)
            win:update()
        end })
    end
    return { title = t("auto.interval"), path = t("page.sync"), blocks = list }
end

local MOMENTS = { manual = "history.manual", start = "history.start", stop = "history.stop" }

function Pages.history(win)
    local blocks, list = win.blocks, {}
    for _i, entry in ipairs(History.list(win.app.state)) do
        local lines = { MOMENTS[entry.how] and t(MOMENTS[entry.how]) or t("history.hours", { hours = entry.hours or "?" }) }
        if (entry.books or 0) > 0 then table.insert(lines, t("auto.books", { count = entry.books })) end
        if (entry.left or 0) > 0 then table.insert(lines, t("auto.left", { count = entry.left })) end
        if entry.wifi_on then table.insert(lines, t("auto.wifiLeftOn")) end
        table.insert(list, blocks:row{ title = describeSync(entry), title_size = 39, sub = table.concat(lines, "\n") })
    end
    if #list == 0 then table.insert(list, blocks:text(t("history.empty"))) end
    return { title = t("page.history"), path = t("page.sync"), blocks = list, footer = blocks:buttons({
        { label = t("page.journal"), tap = goTo(win, "journal") }, { label = t("test.title"), tap = goTo(win, "test") } }, { before = 8, after = 8 }) }
end

function Pages.folder(win)
    local app, blocks, data = win.app, win.blocks, win:data()
    local dir = app:syncFolder()
    if data.dir ~= dir then -- lire le dossier une seule fois
        local files = dir and Inventory.scan(dir)
        data.dir, data.count = dir, files and #files
    end
    local lines = { { t("folder.current"), dir or t("folder.unset") } }
    if data.count then
        table.insert(lines, { t("folder.books"), tostring(data.count) })
        local free = util.diskUsage(dir).available
        if free then table.insert(lines, { t("folder.free"), util.getFriendlySize(free) }) end
    elseif dir then
        table.insert(lines, { t("folder.state"), t("folder.missing") })
    end
    return { title = t("page.folder"), path = t("page.sync"), blocks = {
        blocks:space(14),
        blocks:card{ lines = lines },
        blocks:buttons{ { label = t("folder.choose"), primary = true, tap = win.app.ui.opds and function() app:chooseFolder() end or nil } },
        blocks:text(t("folder.help")),
    } }
end

--- Polices

function Pages.fonts(win)
    local blocks = win.blocks
    local synced, flip = defaultOn(win, "sync_fonts")
    local families, refused = Fonts.list()
    local list = { blocks:row{ title = t("fonts.sync"), sub = t("fonts.syncHelp"), toggle = synced, tap = flip } }
    if #families > 0 then table.insert(list, blocks:section(t("fonts.received"))) end
    for _i, font in ipairs(families) do
        table.insert(list, { height = px(172), rule = true, paint = function(bb, x, y, width)
            local styles = font.styles == 1 and t("fonts.oneStyle") or t("fonts.styles", { count = font.styles })
            local detail = { size = 34, color = Draw.DARK, align = "right" }
            local room = width - Draw.width(styles, detail) - px(30)
            Draw.line(bb, x, y + px(58), font.family, { size = 50, face = font.file }, room)
            Draw.line(bb, x + width, y + px(58), styles, detail)
            Draw.line(bb, x, y + px(124), t("fonts.sample"), { size = 36, face = font.file, color = Draw.DARK }, width)
        end })
    end
    if #refused > 0 then table.insert(list, blocks:section(t("fonts.refusedTitle"))) end
    for _i, name in ipairs(refused) do table.insert(list, blocks:row{ title = name, title_lines = 2, sub = t("fonts.refusedHelp") }) end
    table.insert(list, blocks:text(t("fonts.help"), { small = true }))
    return { title = t("page.fonts"), path = "Elzevir", blocks = list }
end

--- Liseuse et compte

-- Accepte le certificat non vérifié de `address` une fois l'avertissement lu, puis appelle `on_done`.
local function acceptCertificate(win, address, on_done)
    Dialog.confirm{
        title = t("certificate.accept"),
        text = t("certificate.warning", { server = Setup.hostOf(address) }),
        ok = t("button.accept"),
        on_ok = function()
            Setup.acceptCertificate(win.app.state, address, true)
            on_done()
        end,
    }
end

-- Option « Accepter un certificat non vérifié » d'une adresse en https ; nil pour une autre.
local function certificateRow(win, address)
    if not address or not Https.origin(address) then return end
    local accepted = Https.isAccepted(address)
    return win.blocks:row{ title = t("certificate.accept"), sub = t("certificate.acceptHelp"), toggle = accepted, tap = function()
        if not accepted then return acceptCertificate(win, address, function() win:update() end) end
        Setup.acceptCertificate(win.app.state, address, false)
        win:update()
    end }
end

function Pages.account(win)
    local app, blocks, state = win.app, win.blocks, win.app.state
    local account, progress = app:account(), app:progressSettings()
    local list = {
        blocks:section(t("account.device")),
        blocks:row{ title = t("name.title"), value = Identity.name(state), nav = true, tap = function() app:rename() end },
        blocks:row{ title = t("page.simple"), sub = t("simpleMode.sub"), value = t(SimpleMenu.isEnabled() and "simpleMode.on" or "simpleMode.off"),
            nav = true, tap = goTo(win, "simple") },
    }
    local home, home_page = Home.state() -- nil sans SimpleUI
    if home then
        table.insert(list, blocks:section(t("home.simpleui")))
        table.insert(list, blocks:row{ icon = "elzevir", title = "Elzevir",
            sub = home == "present" and t("home.placed", { page = home_page }) or t("home.addHelp") })
        if home == "absent" then
            table.insert(list, blocks:buttons({ { label = t("home.add"), tap = function() app:addToHome() end } }, { before = 8, after = 10 }))
        end
    end
    table.insert(list, blocks:section(t("account.title")))
    if account then
        local synced = progress and progress.userkey and progress.auto_sync
        table.insert(list, blocks:card{ lines = {
            { t("setup.address"), Setup.hostOf(account.address) },
            { t("setup.username"), account.username },
            { t("account.access"), t(Setup.isPaired(account) and "account.paired" or "account.password") },
            { t("account.catalog"), t(account.server.sync and "account.ticked" or "account.unticked") },
            { t("setup.progress"), t(synced and "setup.automatic" or "account.notAutomatic") },
        } })
    else
        table.insert(list, blocks:card{ text = t("account.notConfigured") })
    end
    if app:canConfigure() then
        table.insert(list, blocks:row{ title = t("page.code"), sub = t("code.sub"), nav = true, tap = goTo(win, "code") })
        table.insert(list, blocks:row{ title = t("page.login"), sub = t("login.sub"), nav = true, tap = goTo(win, "login") })
    else
        table.insert(list, blocks:text(t("account.pluginsMissing")))
    end
    if account then
        table.insert(list, blocks:row{ title = t("test.title"), nav = true, tap = goTo(win, "test") })
        list[#list + 1] = certificateRow(win, account.address)
    end
    table.insert(list, blocks:text(t("name.help"), { small = true }))
    return { title = t("page.account"), path = "Elzevir", blocks = list }
end

-- Saisie d'un texte ; `on_done` le reçoit et renvoie faux pour garder la saisie ouverte.
local function ask(options)
    local dialog
    local function submit()
        if options.on_done(dialog:getInputText()) ~= false then UIManager:close(dialog) end
    end
    dialog = InputDialog:new{
        title = options.title,
        description = options.description,
        input = options.value,
        input_hint = options.hint,
        text_type = options.secret and "password" or nil,
        enter_callback = submit,
        buttons = { {
            { text = t("button.cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = options.ok or t("button.save"), callback = submit },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end
Pages.ask = ask

local EXAMPLE = "https://elzevir.example"

-- Lit une adresse ; nil, après un message, si elle est inutilisable.
local function readAddress(input)
    local address = Setup.normalizeAddress(input)
    if not address then Dialog.message(t("setup.invalidAddress", { example = EXAMPLE })) end
    return address
end

-- Une adresse en http:// se confirme.
local function withSafeAddress(address, key, callback)
    if not address:find("^http:") then return callback() end
    Dialog.confirm{ title = t("setup.insecureTitle"), text = t(key), ok = t("button.continue"), on_ok = callback }
end

function Pages.login(win)
    local app, blocks, data = win.app, win.blocks, win:data()
    if not data.form then
        local account = app:account()
        data.form = { address = account and account.address or "", username = account and account.username or "", password = "",
            name = Identity.name(app.state) }
    end
    local form = data.form
    local function field(key, title, hint, options)
        options = options or {}
        return blocks:field{ label = t(title), hint = hint, value = options.secret and ("•"):rep(math.min(#form[key], 12)) or form[key],
            tap = function()
                ask{ title = t(title), value = form[key], hint = hint, secret = options.secret, description = options.description,
                    on_done = function(input)
                        if options.read then
                            input = options.read(input)
                            if not input then return false end
                        end
                        form[key] = input
                        win:update()
                    end }
            end }
    end
    local function submit()
        local username = util.trim(form.username)
        if util.trim(form.address) == "" or username == "" or form.password == "" then return Dialog.message(t("setup.missingField")) end
        local address = readAddress(form.address)
        if not address then return end
        local account = { address = address, username = username, password = form.password, device_name = form.name }
        local function wanted() return win:isShowing("login") end
        withSafeAddress(address, "setup.insecureAddress", function()
            Connect.run(function()
                if not wanted() then return end
                coroutine.wrap(function()
                    if Setup.withPassword(Auto.app(), account) and wanted() then win:back() end
                end)()
            end, wanted)
        end)
    end
    local list = {
        blocks:space(14),
        field("address", "setup.address", EXAMPLE, { read = function(input)
            return util.trim(input) == "" and "" or readAddress(input)
        end }),
        field("username", "setup.username", t("setup.usernameHint")),
        field("password", "setup.password", t("setup.passwordHint"), { secret = true }),
        field("name", "name.title", Identity.model(), { description = t("name.description", { max = Identity.MAX_NAME }),
            read = function(input) return app:readName(input) end }),
        blocks:text(t("setup.help"), { before = 14 }),
        blocks:buttons({ { label = t("page.code"), tap = goTo(win, "code") } }, { before = 8 }),
    }
    if util.trim(form.address) ~= "" then list[#list + 1] = certificateRow(win, Setup.normalizeAddress(form.address)) end
    return { title = t("page.login"), path = t("page.account"), blocks = list, footer = blocks:buttons({ { label = t("button.cancel"), tap = function() win:back() end },
        { label = t("button.configure"), primary = true, tap = submit } }, { before = 8, after = 8 }) }
end

--- Association par un code

local CODE_FAILURES = { unreachable = "login.unreachable", forbidden = "code.forbidden", tooOld = "code.tooOld", busy = "code.busy" }

local function codeFailure(pair)
    if pair.cause == "tooMany" then return t("server.tooMany", { minutes = pair.minutes }) end
    if pair.cause == "untrusted" then return Net.explainCertificate(pair.certificate, true) end
    if CODE_FAILURES[pair.cause] then return t(CODE_FAILURES[pair.cause]) end
    return t("server.failed", { status = pair.http_status })
end

local function askForCode(win)
    local data, app = win:data(), win.app
    if data.pair then data.pair:stop() end
    data.pair = nil
    withSafeAddress(data.address, "code.insecureAddress", function()
        local identity = Identity.fields(app.state)
        if not identity.device_id then return Dialog.message(t("name.failed")) end
        local function wanted() return win:isShowing("code") end
        Connect.run(function()
            if not wanted() then return end
            local address = data.address
            data.pair = Pair.start(address, identity, function() if wanted() then win:update() end end, function(access)
                -- La page a pu être fermée, et un livre ouvert, entre-temps.
                local complete = Setup.withAccess(Auto.app(), { address = address, username = access.username, password = access.token })
                if wanted() then
                    if complete then win:back() else win:update() end
                end
            end)
            data.on_leave = function()
                data.pair:stop()
                data.pair = nil
            end
            win:update()
        end, wanted)
    end)
end

function Pages.code(win)
    local app, blocks, data = win.app, win.blocks, win:data()
    if data.address == nil then
        local account = app:account()
        data.address = account and account.address or ""
    end
    local function changeAddress()
        ask{ title = t("setup.address"), value = data.address, hint = EXAMPLE, on_done = function(input)
            local address = readAddress(input)
            if not address then return false end
            data.address, data.started = address, true
            win:update()
            UIManager:nextTick(function() askForCode(win) end)
        end }
    end
    local list, pair = {}, data.pair
    if data.address == "" then
        list = { blocks:space(14), blocks:field{ label = t("setup.address"), value = "", hint = EXAMPLE, tap = changeAddress },
            blocks:buttons({ { label = t("code.enterAddress"), primary = true, tap = changeAddress } }, { before = 22 }), blocks:text(t("code.addressHelp")) }
        return { title = t("page.code"), path = t("page.account"), blocks = list }
    end
    if not data.started then -- l'adresse est connue : demander le code sans attendre
        data.started = true
        UIManager:nextTick(function() if win:isShowing("code") then askForCode(win) end end)
    end
    local again = { label = t("code.new"), tap = function() askForCode(win) end }
    local change = { label = t("code.changeAddress"), tap = changeAddress }
    if pair and pair.status == "waiting" then
        list = {
            blocks:row{ title = t("code.stepOpen"), sub = t("code.stepOpenHelp", { server = Setup.hostOf(data.address) }), rule = false },
            blocks:row{ title = t("code.stepEnter"), sub = t("code.stepEnterHelp"), rule = false },
            { height = px(280), paint = function(bb, x, y, width)
                bb:paintBorder(x, y, width, px(250), px(7), Draw.BLACK, px(28))
                Draw.line(bb, x + width / 2, y + px(125), Pair.display(pair.code), { size = 150, bold = true, align = "center" }, width - px(40))
            end },
            blocks:row{ title = t("code.stepConfirm"), sub = t("code.stepConfirmHelp", { minutes = pair:minutesLeft() }), rule = false },
            blocks:buttons({ again, change }, { before = 20 }),
            blocks:text(t("code.help"), { small = true }),
        }
    else
        local title, text = Setup.hostOf(data.address), t(pair and "code.asking" or "code.help")
        if pair and pair.status == "expired" then
            title, text = t("code.expired"), t("code.expiredHelp")
        elseif pair and pair.status == "failed" then
            title, text = t("code.failed"), codeFailure(pair)
        end
        list = { blocks:space(14), blocks:card{ title = title, text = text },
            blocks:buttons{ { label = t(pair and pair.status ~= "asking" and "code.new" or "code.get"), primary = true,
                tap = not (pair and pair.status == "asking") and again.tap or nil }, change },
            blocks:buttons({ { label = t("page.login"), tap = goTo(win, "login") } }, { before = 0 }) }
        if pair and pair.cause == "untrusted" then
            table.insert(list, blocks:buttons({ { label = t("certificate.accept"), tap = function()
                acceptCertificate(win, data.address, function() askForCode(win) end)
            end } }, { before = 0 }))
        end
    end
    return { title = t("page.code"), path = t("page.account"), blocks = list }
end

--- Mode simple

function Pages.simple(win)
    local blocks, enabled = win.blocks, SimpleMenu.isEnabled()
    local function tab(icon, title, sub) return blocks:row{ icon = icon, title = t(title), sub = t(sub) } end
    return { title = t("page.simple"), path = t("page.account"), blocks = {
        blocks:row{ title = t("page.simple"), sub = t("simpleMode.restart"), toggle = enabled, tap = function() win.app:setSimpleMode(not enabled) end },
        blocks:section(t("simpleMode.tabs")),
        tab("livre", "simpleMode.book", "simpleMode.bookHelp"),
        tab("elzevir", "simpleMode.main", "simpleMode.mainHelp"),
        tab("appareil", "simpleMode.device", "simpleMode.deviceHelp"),
        tab("avance", "simpleMode.advanced", "simpleMode.advancedHelp"),
        blocks:text(t("simpleMode.help")),
    } }
end

--- Sauvegarde

function Pages.backup(win)
    local app, blocks = win.app, win.blocks
    local date = app.state:readSetting("last_backup")
    local before_update, flip = defaultOn(win, "update_backup")
    return { title = t("page.backup"), path = "Elzevir", blocks = {
        blocks:space(10),
        blocks:card{ after = 6, lines = {
            { t("backup.last"), date and Lang.date(date, true) or t("home.never") }, { t("backup.keptTitle"), t("backup.kept") } } },
        blocks:buttons({ { label = t("backup.now"), primary = true, tap = function() app:backup() end } }, { before = 16, after = 14 }),
        blocks:row{ title = t("page.restore"), sub = t("restore.sub"), nav = true, tap = function() app:chooseBackup() end },
        blocks:row{ title = t("page.contents"), nav = true, tap = goTo(win, "contents") },
        blocks:section(t("backup.automatic")),
        blocks:row{ title = t("backup.beforeUpdate"), sub = t("backup.beforeUpdateHelp"), toggle = before_update, tap = flip },
        blocks:text(t("backup.help"), { small = true }),
    } }
end

--- `lists` : { own, others }, listes de { title, sub, pinned, tap }.
function Pages.restore(win, lists)
    local blocks, list = win.blocks, {}
    for _i, section in ipairs{ { "restore.own", lists.own }, { "restore.others", lists.others } } do
        if #section[2] > 0 then table.insert(list, blocks:section(t(section[1]))) end
        for _j, backup in ipairs(section[2]) do
            table.insert(list, blocks:row{ title = backup.title, title_lines = 2, sub = backup.sub, value = backup.pinned and t("restore.pinned") or nil,
                nav = true, tap = backup.tap })
        end
    end
    return { title = t("page.restore"), path = t("page.backup"), blocks = list }
end

function Pages.contents(win)
    local blocks = win.blocks
    local function item(title, sub) return blocks:row{ title = title, sub = t(sub) } end
    return { title = t("page.contents"), path = t("page.backup"), blocks = {
        blocks:section(t("contents.sent")),
        item("KOReader", "contents.koreader"),
        item("SimpleUI", "contents.simpleui"),
        item("Elzevir", "contents.elzevir"),
        blocks:section(t("contents.neverSent")),
        item(t("contents.secrets"), "contents.secretsHelp"),
        item(t("contents.device"), "contents.deviceHelp"),
        item(t("contents.books"), "contents.booksHelp"),
    } }
end

--- Mise à jour

function Pages.update(win)
    local app, blocks = win.app, win.blocks
    local news, previous = News.known(app.state, app.version), app:previousVersion()
    local automatic = News.isEnabled(app.state)
    local before, flipBefore = defaultOn(win, "update_backup")
    local list = { blocks:space(10) }
    if app:isReplaced() then
        table.insert(list, blocks:card{ title = t("update.restartTitle"), icon = "maj", strong = true, text = t("update.restartFirst") })
        table.insert(list, blocks:buttons({ { label = t("button.restart"), primary = true, tap = Dialog.restartNow } }, { before = 8 }))
    elseif news.newer then
        table.insert(list, blocks:card{ title = t("update.availableTitle", { version = news.version }), icon = "maj", strong = true,
            text = t("update.current", { version = app.version }) .. (news.notes ~= "" and "\n\n" .. news.notes or "") })
        table.insert(list, blocks:buttons({ { label = Notice.label(news.version), primary = true, tap = function() app:installUpdate(news.version) end } }, { before = 8 }))
    else
        table.insert(list, blocks:card{ title = t(news.checked and "update.upToDate" or "update.unknown"), icon = news.checked and "coche" or "maj", lines = {
            { t("update.installed"), app.version }, { t("update.checked"), news.checked and Lang.date(news.checked) or t("home.never") } } })
        table.insert(list, blocks:buttons({ { label = t("update.check"), primary = true, tap = function() app:checkUpdate() end } }, { before = 8 }))
    end
    table.insert(list, blocks:row{ title = t("update.notify"), sub = t("update.notifyHelp"), toggle = automatic, tap = function()
        News.setEnabled(app.state, not automatic)
        win:update()
    end })
    table.insert(list, blocks:row{ title = t("update.backup"), sub = t("update.backupHelp"), toggle = before, tap = flipBefore })
    if previous and not app:isReplaced() then
        table.insert(list, blocks:section(t("rollback.title")))
        table.insert(list, blocks:row{ title = t("rollback.to", { version = previous }), sub = t("rollback.help"), nav = true,
            tap = function() app:rollBack(previous) end })
    end
    table.insert(list, blocks:text(t("update.help"), { small = true }))
    return { title = t("page.update"), path = "Elzevir", blocks = list }
end

--- À propos et dépannage

local function pluginVersion(name)
    for _i, plugin in ipairs(PluginLoader.enabled_plugins or {}) do
        if plugin.name == name then return plugin.version and tostring(plugin.version) or t("about.present") end
    end
end

function Pages.about(win)
    local app, blocks = win.app, win.blocks
    local patches, simpleui = #Patches.list(), pluginVersion("simpleui")
    local server = News.known(app.state, app.version).server
    local has_account = app:account() ~= nil
    local list = {
        blocks:space(10),
        blocks:card{ after = 4, lines = {
            { t("about.plugin"), app.version },
            { t("about.server"), server or t("about.unknown") },
            { "KOReader", (require("version"):getCurrentRevision()) },
            { "SimpleUI", simpleui or t("about.absent") },
            { t("about.device"), Identity.model() },
        } },
        blocks:section(t("about.troubleshooting")),
        blocks:row{ title = t("test.title"), sub = t("test.sub"), nav = true, dim = not has_account, tap = has_account and goTo(win, "test") or nil },
        blocks:row{ title = t("page.journal"), sub = t("journal.sub"), nav = true, tap = goTo(win, "journal") },
        blocks:row{ title = t("library.title"), sub = t("library.help"), dim = not simpleui, tap = simpleui and function() app:refreshLibrary() end or nil },
    }
    if patches > 0 then
        table.insert(list, blocks:row{ title = t("patches.title"), sub = t("patches.count", { count = patches }), nav = true,
            tap = function() app:offerRetirement() end })
    end
    table.insert(list, blocks:section(t("about.information")))
    table.insert(list, blocks:row{ title = t("page.gestures"), nav = true, tap = goTo(win, "gestures") })
    table.insert(list, blocks:row{ title = t("page.licence"), value = "AGPL-3.0", nav = true, tap = goTo(win, "licence") })
    return { title = t("page.about"), path = "Elzevir", blocks = list }
end

--- Test de connexion

local CAUSES = {
    unreachable = "test.unreachable", notElzevir = "test.notElzevir", refused = "test.refused", forbidden = "test.forbidden",
    tooMany = "test.tooMany", unticked = "test.unticked", missing = "test.missing", notConfigured = "test.notConfigured",
    manual = "test.manual",
}

local function causeText(step)
    if step.cause == "untrusted" then return Net.explainCertificate(step.certificate) end
    return CAUSES[step.cause] and t(CAUSES[step.cause]) or t("test.status", { status = step.status or "?" })
end

local function runTest(win)
    local data = win:data()
    data.started = true
    local function wanted() return win:isShowing("test") end
    win.app:testConnection(wanted, function(running, result)
        data.running, data.result = running, result or data.result
        if result then data.time = os.time() end
        if wanted() then win:update() end
    end, function(cancel) data.on_leave = cancel end)
end

function Pages.test(win)
    local app, blocks, data = win.app, win.blocks, win:data()
    local account, list = app:account(), {}
    if not account then
        for _i, block in ipairs(setupButtons(win, blocks)) do table.insert(list, block) end
        table.insert(list, 1, blocks:text(t("account.notConfigured")))
        return { title = t("test.title"), path = t("page.about"), blocks = list }
    end
    if not data.started then UIManager:nextTick(function() if win:isShowing("test") then runTest(win) end end) end
    local result, failed = data.result, false
    if data.running or not result then
        list = { blocks:space(14), blocks:card{ title = t(data.running and "test.running" or "test.ready"), text = Setup.hostOf(account.address) } }
    else
        table.insert(list, blocks:section(t("test.resultOf", { date = Lang.date(data.time) })))
        local function step(title, state, success)
            if not state then
                state = { skipped = true }
            elseif not state.ok then
                failed = true
            end
            local word = not state.ok and t(state.skipped and "test.skippedMark" or "test.failedMark")
            local style = { size = 38, bold = not state.skipped, color = state.skipped and Draw.GRAY or nil, align = "right" }
            table.insert(list, blocks:row{ title = t(title), sub = state.ok and success or not state.skipped and causeText(state) or t("test.skipped"),
                dim = state.skipped, control_width = word and Draw.width(word, style) or px(70), control = function(bb, edge, middle)
                    if state.ok then return Draw.icon(bb, "coche", edge - px(70), middle, 64) end
                    Draw.line(bb, edge - px(10), middle, word, style)
                end })
        end
        local server = result.server
        step("test.wifi", { ok = true }, t("test.wifiOk"))
        step("test.server", server, server.version and t("test.serverVersion", { server = Setup.hostOf(account.address), version = server.version })
            or t("test.serverOk", { server = Setup.hostOf(account.address) }))
        step("test.credentials", result.credentials, t("test.credentialsOk", { username = account.username }))
        step("test.catalog", result.catalog, t("test.catalogOk"))
        step("test.folder", result.folder, result.folder.ok and t("test.folderOk", { folder = app:syncFolder(),
            free = result.folder.free and util.getFriendlySize(result.folder.free) or "?" }) or nil)
        step("test.progress", result.progress, t("test.progressOk"))
    end
    local buttons = { { label = t("test.again"), primary = not failed, tap = not data.running and function() runTest(win) end or nil } }
    if failed then table.insert(buttons, { label = t("page.account"), primary = true, tap = goTo(win, "account") }) end
    table.insert(list, blocks:buttons(buttons, { before = 34 }))
    return { title = t("test.title"), path = t("page.about"), blocks = list }
end

--- Journal

function Pages.journal(win)
    local blocks, data = win.blocks, win:data()
    if not data.read then
        local account, progress = win.app:account(), win.app:progressSettings()
        data.read = true
        data.messages = Journal.read({ account and account.password or "", progress and progress.userkey or "" })
    end
    local list = {}
    if not data.messages then
        list = { blocks:text(t("journal.missing")) }
    elseif #data.messages == 0 then
        list = { blocks:text(t("journal.empty")) }
    else
        table.insert(list, blocks:section(t("journal.order")))
        for _i, message in ipairs(data.messages) do
            table.insert(list, blocks:row{ title = message.time, title_size = 32, sub = message.text, compact = true })
        end
    end
    table.insert(list, blocks:text(t("journal.help"), { small = true }))
    return { title = t("page.journal"), path = t("page.about"), blocks = list }
end

--- Informations

function Pages.gestures(win)
    local blocks, state = win.blocks, win.app.state
    return { title = t("page.gestures"), path = "Elzevir", blocks = {
        blocks:text(t("gestures.help")),
        blocks:section(t("gestures.koreader")),
        blocks:row{ title = t("home.action"), sub = t("gestures.settingsHelp") },
        blocks:row{ title = t("catalog.title"), sub = t("gestures.catalogHelp") },
        blocks:row{ title = t("page.hide_gesture"), sub = ReadingPages.hidingGesture(win.app.ui), nav = true, tap = goTo(win, "hide_gesture") },
        blocks:row{ title = t("library.refresh"), sub = t("gestures.refreshHelp") },
        blocks:section(t("gestures.simpleui")),
        blocks:row{ title = t("sync.action"), sub = t("gestures.syncHelp") },
        blocks:row{ title = "Elzevir", sub = t("gestures.buttonHelp") },
        blocks:section(t("gestures.bars")),
        blocks:row{ title = t("menu.topbar"), value = t(Bars.options(state, "top").tap and "gestures.topMenu" or "bars.tapNone"), nav = true,
            tap = goTo(win, "bar", "top") },
        blocks:row{ title = t("menu.bottombar"), value = ReadingPages.tapName(state), nav = true, tap = goTo(win, "tap") },
    } }
end

function Pages.licence(win)
    local blocks = win.blocks
    return { title = t("page.licence"), path = t("page.about"), blocks = {
        blocks:space(14),
        blocks:card{ lines = { { t("about.plugin"), "AGPL-3.0" }, { "KOReader", "AGPL-3.0" }, { t("licence.simpleui"), "GPL-3.0" } } },
        blocks:text(t("licence.text", { address = "github.com/nox-321/elzevir-companion" })),
    } }
end

return Pages
