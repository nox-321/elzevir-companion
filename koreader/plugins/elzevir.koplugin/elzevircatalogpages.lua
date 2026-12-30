--[[
Pages « Bibliothèque Elzevir » : tous les livres du compte, lus sur le serveur (`elzevircatalog.lua`), et la demande d'un livre
pour cette liseuse. Le reste est la synchronisation habituelle.

COMMENT ÇA MARCHE
  · Une page de la fenêtre montre autant de livres que l'écran en contient. Ils sont demandés trois écrans à la fois.
  · Tant que les livres suivants n'arrivent pas, ceux d'avant restent affichés : l'encre électronique ne clignote qu'une fois.
  · Les couvertures arrivent ensuite, ensemble. Celles des livres d'un écran quitté ne sont plus attendues.
  · Présent sur la liseuse : d'après le dernier inventaire, plus à jour que la réponse du serveur.
]]

local ImageWidget = require("ui/widget/imagewidget")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local util = require("util")

local Auto = require("elzevirauto")
local Catalog = require("elzevircatalog")
local Connect = require("elzevirconnect")
local Dialog = require("elzevirdialog")
local Draw = require("elzevirdraw")
local History = require("elzevirhistory")
local Inventory = require("elzevirinventory")
local Lang = require("elzevirlang")
local Net = require("elzevirnet")
local Task = require("elzevirtask")
local t = Lang.t

local px = Draw.px

local ROW = 212            -- hauteur d'un livre dans la liste
local SCREENS = 3          -- écrans demandés d'un coup
local MAX_PER_REQUEST = 100 -- limite du serveur
local COVERS_STEP_S = 4    -- entre deux affichages de couvertures arrivées

local SORTS = { added = "catalog.sortAdded", title = "catalog.sortTitle", series = "catalog.sortSeries" }
local STATUS = { to_read = "catalog.toRead", reading = "catalog.reading", read = "catalog.read", archived = "catalog.archived" }

local Pages = {}

local function goTo(win, id, arg)
    return function() win:go(id, arg) end
end

--- Réseau

local FAILURES = { unreachable = "server.unreachable", refused = "server.badCredentials", unsupported = "catalog.unsupported", gone = "catalog.gone" }

local function explain(result)
    if not result then return t("catalog.crashed") end
    if result.certificate then return Net.explainCertificate(result.certificate) end
    if FAILURES[result.cause] then return t(FAILURES[result.cause]) end
    return Net.explain(result.code, result.data, { ["retry-after"] = result.retry and result.retry * 60 })
end

-- Exécute `func` en arrière-plan, une fois connecté ; `callback` reçoit son résultat, si la page est encore là. Quitter la
-- page l'arrête.
local function ask(win, func, callback)
    local data = win:data()
    local function wanted() return win:isOpen() and win:data() == data end
    Auto.yield()
    data.running, data.offline = false, nil
    Connect.run(function()
        if not wanted() then return end
        if data.on_leave then data.on_leave() end
        local cancel
        cancel = Task.run(func, function(result)
            if data.on_leave == cancel then data.on_leave = nil end
            if wanted() then callback(result) end
        end)
        data.on_leave, data.running = cancel, true
        if data.offline then
            data.offline = nil
            win:update()
        end
    end, wanted)
    if wanted() and not data.running then -- connexion en cours, ou refusée : de quoi recommencer
        data.offline = true
        win:update()
    end
end

-- Blocs d'attente ; `again` recommence, si la connexion n'a pas eu lieu.
local function waiting(win, again)
    local blocks = win.blocks
    if not win:data().offline then return blocks:text(t("catalog.loading")) end
    return blocks:text(t("catalog.offline")), blocks:buttons{ { label = t("catalog.retry"), primary = true, tap = again } }
end

--- Couvertures

local function paintCover(bb, path, x, y, width, height)
    local image = ImageWidget:new{ file = path, width = width, height = height, scale_factor = 0, file_do_cache = false }
    local ok, problem = pcall(function()
        image:getSize() -- la charge
        local w, h = math.min(width, image:getCurrentWidth()), math.min(height, image:getCurrentHeight())
        image:paintTo(bb, x, y) -- centrée dans le cadre
        bb:paintBorder(math.floor(x + (width - w) / 2), math.floor(y + (height - h) / 2), w, h, math.max(1, px(2)), Draw.GRAY)
    end)
    image:free()
    if not ok then
        logger.warn("elzevir: couverture illisible, à redemander :", path, problem)
        os.remove(path)
    end
    return ok
end

-- Couverture, ou à défaut un cadre avec le début du titre.
local function drawCover(bb, account, book, x, y, width, height)
    local path = Catalog.readyCover(account, book)
    if path and paintCover(bb, path, x, y, width, height) then return end
    bb:paintBorder(x, y, width, height, math.max(1, px(2)), Draw.GRAY)
    local style = { size = 26, color = Draw.DARK, align = "center", line_height = 0.1 }
    Draw.paintBox(bb, x + px(8), y + px(14), book.title, width - px(16), style, height - px(28))
end

-- Demande les couvertures de `books` qui manquent. `data.missing` : celles qu'il est inutile de redemander.
local function loadCovers(win, account, books)
    local data = win:data()
    data.missing = data.missing or {}
    local wanted = {}
    for _i, book in ipairs(books) do
        if book.cover and not data.missing[book.id] and not Catalog.readyCover(account, book) then table.insert(wanted, book) end
    end
    if #wanted == 0 or data.on_leave then return end
    local function left()
        local count = 0
        for _i, book in ipairs(wanted) do
            if not Catalog.readyCover(account, book) then count = count + 1 end
        end
        return count
    end
    local last, cancel, follow = #wanted, nil, nil
    follow = function()
        local now = left()
        if now < last then
            last = now
            win:update()
        end
        UIManager:scheduleIn(COVERS_STEP_S, follow)
    end
    local function stop()
        UIManager:unschedule(follow)
        cancel()
    end
    cancel = Task.run(function() return Catalog.fetchCovers(account, wanted) end, function(result)
        UIManager:unschedule(follow)
        if data.on_leave == stop then data.on_leave = nil end
        for _i, id in ipairs(result and result.missing or {}) do data.missing[id] = true end
        if not result then
            for _i, book in ipairs(wanted) do data.missing[book.id] = true end -- pas d'essais sans fin
        end
        if win:isOpen() and win:data() == data and left() < last then win:update() end
    end)
    data.on_leave = stop
    UIManager:scheduleIn(COVERS_STEP_S, follow)
end

--- Liste des livres

local function seriesOf(book)
    if not book.series then return end
    -- 2 et non 2.0 ; 2.5 reste 2.5.
    return book.series_index and t("catalog.volume", { series = book.series, number = (("%g"):format(book.series_index):gsub("%.", t("catalog.decimalMark"))) }) or book.series
end

local function formatOf(book)
    return book.format and book.format:upper() or nil
end

local function bookBlock(win, account, book, on_device)
    local height = px(ROW)
    local label = on_device and t("catalog.here") or book.requested and t("catalog.requested") or nil
    local lines = {}
    if book.authors then table.insert(lines, book.authors) end
    local detail = { seriesOf(book), formatOf(book) }
    detail = table.concat({ detail[1] or detail[2], detail[1] and detail[2] or nil }, " · ")
    if detail ~= "" then table.insert(lines, detail) end
    return { height = height, rule = true, paint = function(bb, x, y, width, touch)
        local cover_width, cover_height = px(124), px(180)
        drawCover(bb, account, book, x, y + math.floor((height - cover_height) / 2), cover_width, cover_height)
        local left = x + cover_width + px(30)
        local room = width - cover_width - px(30)
        local label_style = { size = 32, bold = on_device, color = not on_device and Draw.DARK or nil, align = "right" }
        if label then
            local label_width = Draw.width(label, label_style)
            Draw.line(bb, x + width, y + height / 2, label, label_style)
            if on_device then
                Draw.icon(bb, "coche", x + width - label_width - px(56), y + height / 2, 44)
                label_width = label_width + px(56)
            end
            room = room - label_width - px(30)
        end
        local style = { size = 40, bold = true, line_height = 0.12 }
        local title_height = math.min(Draw.boxHeight(book.title, room, style), 2 * Draw.boxHeight("A", room, style))
        local top = y + math.floor((height - title_height - #lines * px(44)) / 2)
        Draw.paintBox(bb, left, top, book.title, room, style, title_height)
        for i, line in ipairs(lines) do
            Draw.line(bb, left, top + title_height + px(44) * (i - 0.5), line, { size = 33, color = Draw.DARK }, room)
        end
        touch(x - px(28), y, width + px(56), height, goTo(win, "catalog_book", book))
    end }
end

-- Boutons du haut. Dans une série ou une étagère : le tri seul, une recherche porte sur toute la bibliothèque.
local function toolBar(win, arg, set)
    local function search()
        win.pages.ask{ title = t("catalog.search"), value = arg.q or "", hint = t("catalog.searchHint"), ok = t("catalog.find"),
            on_done = function(input)
                input = util.trim(input):sub(1, 200)
                if input == "" then return false end
                if not arg.q then return win:go("catalog", { q = input }) end
                set("q", input)
                win:update()
            end }
    end
    local list = {}
    if not arg.series and not arg.shelf then table.insert(list, { label = t("catalog.search"), tap = search }) end
    if #list == 1 and not arg.q then
        table.insert(list, { label = t("catalog.series"), tap = goTo(win, "catalog_groups", "series") })
        table.insert(list, { label = t("catalog.shelves"), tap = goTo(win, "catalog_groups", "shelves") })
    end
    table.insert(list, { label = t("catalog.options"), tap = goTo(win, "catalog_options", { filter = arg, set = set }) })
    return win.blocks:buttons(list, { before = 4, after = 14 })
end

local function reset(data)
    data.chunks, data.total, data.failed, data.page, data.wanted = {}, nil, nil, 1, nil
end

-- Livres de l'écran `page` ; nil s'ils ne sont pas encore là.
local function booksOf(data, page)
    local chunk = data.chunks[math.floor((page - 1) / SCREENS) + 1]
    if not chunk then return end
    local first, books = ((page - 1) % SCREENS) * data.rows, {}
    for i = first + 1, math.min(first + data.rows, #chunk) do table.insert(books, chunk[i]) end
    return books
end

local function load(win, account, arg, page)
    local data = win:data()
    if data.on_leave then data.on_leave() end -- couvertures de l'écran quitté
    data.on_leave = nil
    local index, rows, stamp = math.floor((page - 1) / SCREENS) + 1, data.rows, {}
    data.wanted, data.stamp, data.failed = page, stamp, nil
    ask(win, function() return Catalog.list(account, arg, index, rows * SCREENS) end, function(result)
        if data.stamp ~= stamp then return end -- l'écran a tourné, ou le tri a changé
        data.wanted = nil
        if result and result.books then
            data.chunks[index], data.total = result.books, result.total
            data.page = math.max(1, math.min(page, math.ceil(result.total / rows))) -- moins de livres qu'avant
        else
            data.failed = explain(result)
        end
        win:update()
    end)
end

--- `arg` : { q, series, shelf, name = titre de la liste, format, sort }, tous facultatifs.
function Pages.catalog(win, arg)
    arg = arg or win:data().arg or {}
    local app, blocks, data = win.app, win.blocks, win:data()
    data.arg = arg
    local account = app:account()
    local screen = { title = arg.name or arg.q and t("catalog.results", { words = arg.q }) or t("catalog.title"),
        path = (arg.name or arg.q) and t("catalog.title") or "Elzevir" }
    if not account then
        screen.blocks = { blocks:text(t("account.notConfigured")),
            blocks:buttons{ { label = t("page.account"), primary = true, tap = goTo(win, "account") } } }
        return screen
    end
    local function set(name, value)
        arg[name] = value
        reset(data)
    end
    local bar = toolBar(win, arg, set)
    local rows = math.max(1, math.min(math.floor(MAX_PER_REQUEST / SCREENS), math.floor((win:room() - bar.height) / px(ROW))))
    -- Une synchronisation a eu lieu : les demandes ont changé.
    local last = History.list(app.state)[1]
    local synced = last and last.time
    if data.rows ~= rows then
        reset(data)
        data.rows = rows
    elseif data.synced ~= synced then
        local page = data.page
        reset(data)
        data.page = page
    end
    data.synced = synced

    local list, books = { bar }, booksOf(data, data.page)
    if not books and not data.wanted and not data.failed then
        data.wanted = data.page
        UIManager:nextTick(function() if win:data() == data and win:isOpen() then load(win, account, arg, data.page) end end)
    end
    if data.failed then
        table.insert(list, blocks:text(data.failed))
        table.insert(list, blocks:buttons{ { label = t("catalog.retry"), primary = true, tap = function() load(win, account, arg, data.page) win:update() end } })
    elseif not books then
        for _i, block in ipairs{ waiting(win, function() load(win, account, arg, data.page) end) } do table.insert(list, block) end
    elseif #books == 0 then
        table.insert(list, blocks:text(t((arg.q or arg.format) and "catalog.noResult" or "catalog.empty")))
    else
        data.known = Inventory.known(account)
        for _i, book in ipairs(books) do
            table.insert(list, bookBlock(win, account, book, data.known.ids[tostring(book.id)] ~= nil))
        end
        if not data.wanted then UIManager:nextTick(function() if win:data() == data and win:isOpen() then loadCovers(win, account, books) end end) end
    end
    screen.blocks = list
    screen.pager = { page = data.wanted or data.page, pages = data.failed and 1 or math.max(1, math.ceil((data.total or 0) / rows)),
        label = data.wanted and t(data.offline and "catalog.offlineShort" or "catalog.loadingShort") or nil, turn = function(page)
            if booksOf(data, page) then
                if data.on_leave then data.on_leave() end
                data.on_leave, data.stamp, data.wanted, data.page = nil, nil, nil, page
            else
                load(win, account, arg, page)
            end
            win:update()
        end }
    return screen
end

--- Séries, ou étagères : `kind` vaut « series » ou « shelves ».
function Pages.catalog_groups(win, kind)
    local blocks, data, account = win.blocks, win:data(), win.app:account()
    local is_series = kind == "series"
    local screen = { title = t(is_series and "catalog.series" or "catalog.shelves"), path = t("catalog.title"), blocks = {} }
    if not account then return screen end
    local function start()
        data.started, data.failed = true, nil
        ask(win, function() return Catalog.groups(account, kind) end, function(result)
            if result and result.list then data.list = result.list else data.failed = explain(result) end
            win:update()
        end)
    end
    if not data.started then
        data.started = true
        UIManager:nextTick(function() if win:data() == data and win:isOpen() then start() end end)
    end
    if data.failed then
        screen.blocks = { blocks:text(data.failed), blocks:buttons{ { label = t("catalog.retry"), primary = true, tap = function() start() win:update() end } } }
    elseif not data.list then
        screen.blocks = { waiting(win, start) }
    elseif #data.list == 0 then
        screen.blocks = { blocks:text(t(is_series and "catalog.noSeries" or "catalog.noShelf")) }
    else
        for _i, group in ipairs(data.list) do
            table.insert(screen.blocks, blocks:row{ title = group.name, title_lines = 2, value = tostring(group.count), nav = true,
                tap = goTo(win, "catalog", { name = group.name, series = is_series and group.key or nil, shelf = not is_series and group.id or nil }) })
        end
    end
    return screen
end

--- Tri et format. `arg` : { filter = celui de la liste, set(nom, valeur) }.
function Pages.catalog_options(win, arg)
    local blocks, filter, list = win.blocks, arg.filter, {}
    local function radio(name, value, current, title)
        return blocks:row{ radio = value == current, title = t(title), tap = function()
            arg.set(name, value)
            win:update()
        end }
    end
    if not filter.series then -- une série est toujours dans l'ordre des tomes
        table.insert(list, blocks:section(t("catalog.sort")))
        if filter.shelf then table.insert(list, radio("sort", nil, filter.sort, "catalog.sortShelf")) end
        for _i, sort in ipairs(Catalog.SORTS) do
            table.insert(list, radio("sort", sort, filter.sort or not filter.shelf and "added" or nil, SORTS[sort]))
        end
    end
    table.insert(list, blocks:section(t("catalog.format")))
    table.insert(list, radio("format", nil, filter.format, "catalog.allFormats"))
    table.insert(list, radio("format", "epub", filter.format, "catalog.epub"))
    table.insert(list, radio("format", "cbz", filter.format, "catalog.cbz"))
    return { title = t("catalog.options"), path = t("catalog.title"), blocks = list }
end

--- Un livre

local function openFile(win, path)
    local ui, Window = win.app.ui, require("elzevirwindow")
    Window.closeAll()
    UIManager:nextTick(function() require("apps/filemanager/filemanagerutil").openFile(ui, path, nil, true) end)
end

-- Demande le livre, ou retire la demande ; `after` est appelée si le serveur l'a noté.
local function request(win, account, book, wanted, after)
    local data = win:data()
    if data.asking then return end
    ask(win, function() return Catalog.request(account, book.id, wanted) end, function(result)
        data.asking = nil
        if result and result.requested ~= nil then
            book.requested = result.requested
            win:update()
            if after then after() end
        else
            win:update()
            Dialog.message(explain(result), t("catalog.failed"))
        end
    end)
    data.asking = data.running or nil
    win:update()
end

function Pages.catalog_book(win, book)
    local app, blocks, data = win.app, win.blocks, win:data()
    local account = app:account()
    if not account then return { title = book.title, path = t("catalog.title"), blocks = { blocks:text(t("account.notConfigured")) } } end
    local path = Inventory.known(account).ids[tostring(book.id)]
    local lines = {}
    local function line(key, value)
        if value then table.insert(lines, { t(key), value }) end
    end
    line("catalog.seriesLine", seriesOf(book))
    line("catalog.format", formatOf(book))
    line("catalog.language", book.language)
    line("catalog.size", book.size and util.getFriendlySize(book.size))
    line("catalog.addedAt", book.added_at and Lang.date(book.added_at, true))
    line("catalog.status", STATUS[book.status] and t(STATUS[book.status]))
    line("catalog.rating", book.rating and book.rating >= 1 and book.rating <= 5 and ("★"):rep(book.rating) .. ("☆"):rep(5 - book.rating) or nil)

    local cover_width, cover_height = px(360), px(520)
    local list = {
        blocks:space(14),
        { height = cover_height + px(30), paint = function(bb, x, y, width)
            drawCover(bb, account, book, x, y, cover_width, cover_height)
            local left, room = x + cover_width + px(44), width - cover_width - px(44)
            local style = { size = 50, bold = true, line_height = 0.15 }
            local height = math.min(Draw.boxHeight(book.title, room, style), px(330))
            Draw.paintBox(bb, left, y, book.title, room, style, height)
            if book.authors then
                Draw.paintBox(bb, left, y + height + px(20), book.authors, room, { size = 38, color = Draw.DARK },
                    cover_height - height - px(20))
            end
        end },
        blocks:card{ lines = lines, after = 10 },
    }
    if path then
        table.insert(list, blocks:buttons({ { label = t("catalog.open"), primary = true, tap = function() openFile(win, path) end } }, { before = 14, after = 10 }))
        table.insert(list, blocks:text(t("catalog.hereHelp"), { small = true, before = 8 }))
    elseif book.requested then
        table.insert(list, blocks:buttons({ { label = t("menu.sync"), primary = true, tap = function() app:synchronize() end } }, { before = 14, after = 10 }))
        table.insert(list, blocks:buttons({ { label = t("catalog.withdraw"), tap = not data.asking and function() request(win, account, book, false) end or nil } },
            { before = 6, after = 10 }))
        table.insert(list, blocks:text(t("catalog.requestedHelp"), { small = true, before = 8 }))
    else
        table.insert(list, blocks:buttons({ { label = t("catalog.receive"), primary = true, tap = not data.asking and function()
            request(win, account, book, true, function() app:synchronize() end)
        end or nil } }, { before = 14, after = 10 }))
        table.insert(list, blocks:buttons({ { label = t("catalog.later"), tap = not data.asking and function() request(win, account, book, true) end or nil } },
            { before = 6, after = 10 }))
        table.insert(list, blocks:text(t("catalog.receiveHelp"), { small = true, before = 8 }))
    end
    if book.cover and not Catalog.readyCover(account, book) and not data.asking then
        UIManager:nextTick(function() if win:data() == data and win:isOpen() then loadCovers(win, account, { book }) end end)
    end
    return { title = t("catalog.book"), path = t("catalog.title"), blocks = list }
end

return Pages
