--[[
« Envoyer des livres au serveur » : pages de la fenêtre (liste à cocher), avancement et bilan. L'envoi lui-même est dans
`elzevirupload.lua`.

  · Aucun livre n'est coché d'avance : le dossier peut contenir des documents personnels.
  · Les livres supprimés d'Elzevir ont leur propre page : les remettre se demande et se confirme.
  · Les titres et auteurs sont lus avant d'ouvrir la page (`elzevirtitles.lua`).
  · Les livres ignorés sont retenus sur la liseuse (`elzevirignored.lua`).
]]

local util = require("util")

local Dialog = require("elzevirdialog")
local Formats = require("elzevirformats")
local History = require("elzevirhistory")
local Ignored = require("elzevirignored")
local Net = require("elzevirnet")
local Titles = require("elzevirtitles")
local Upload = require("elzevirupload")
local t = require("elzevirlang").t

local MAX_FAILURES = 6 -- au-delà, le bilan serait trop long

local Import = {}

-- Titre ; à défaut, le nom du fichier.
local function titleOf(file)
    return file.title or Titles.fromName(file)
end

-- Auteurs ; pour un livre sans titre, son sous-dossier. `twin` : un autre a les mêmes titre et auteurs, montrer le fichier.
local function detailOf(file, twin)
    local folder = file.name:match("^(.*)/[^/]+$")
    local detail = file.authors or not file.title and folder or nil
    if not twin then return detail end
    return detail and detail .. "\n" .. file.name or file.name
end

local function isTooLarge(file)
    return file.size > Formats.of(file.name).max_size
end

--- Pages

-- `selection` : { files, removed, checked = empreinte → vrai, on_send(liste, force) }, partagée par les deux pages.

local function selected(files, checked)
    local list = {}
    for _i, file in ipairs(files) do
        if checked[file.md5] then table.insert(list, file) end
    end
    return list
end

local function addFiles(win, blocks, files, checked)
    local sendable, all, count = {}, true, {}
    local function cardOf(file) return titleOf(file) .. "\n" .. (file.authors or "") end
    for _i, file in ipairs(files) do
        count[cardOf(file)] = (count[cardOf(file)] or 0) + 1
        if not isTooLarge(file) then
            table.insert(sendable, file)
            all = all and checked[file.md5] == true
        end
    end
    if #sendable > 1 then
        table.insert(blocks, win.blocks:row{ check = all, title = t(all and "import.uncheckAll" or "import.checkAll"), value = tostring(#sendable),
            tap = function()
                for _i, file in ipairs(sendable) do checked[file.md5] = not all or nil end
                win:update()
            end })
    end
    for _i, file in ipairs(files) do
        local too_large = isTooLarge(file)
        table.insert(blocks, win.blocks:row{
            check = too_large and "no" or checked[file.md5] == true,
            dim = too_large,
            title = titleOf(file),
            title_lines = 2,
            sub = too_large and t("import.tooLarge", { max = Formats.of(file.name).max_mb }) or detailOf(file, count[cardOf(file)] > 1),
            value = util.getFriendlySize(file.size),
            tap = not too_large and function()
                checked[file.md5] = not checked[file.md5] or nil
                win:update()
            end or nil,
        })
    end
end

local function footer(win, selection, list, force)
    local function ignore()
        Ignored.add(win.app.state, list)
        for _i, file in ipairs(list) do selection.checked[file.md5] = nil end
        History.setAbsent(win.app.state, #Ignored.split(selection.files, win.app.state))
        win:update()
    end
    local function send()
        win:back()
        if force and win:isShowing("send") then win:back() end
        selection.on_send(list, force)
    end
    return win.blocks:buttons({
        { label = t("import.ignore"), tap = #list > 0 and ignore or nil },
        { label = t("import.send", { count = #list }), primary = true, tap = #list > 0 and (not force and send or function()
            Dialog.confirm{ title = t("import.confirmTitle"), text = t("import.confirmForce"), ok = t("import.putBack"), on_ok = send }
        end) or nil },
    }, { before = 8, after = 8 })
end

--- Livres de la liseuse absents d'Elzevir.
function Import.page(win, selection)
    local state, blocks = win.app.state, {}
    local offered, ignored = Ignored.split(selection.files, state)
    local removed, ignored_removed = Ignored.split(selection.removed, state)
    ignored = ignored + ignored_removed
    table.insert(blocks, win.blocks:text(t(#offered > 0 and "import.help" or "import.nothing"), { before = 6 }))
    addFiles(win, blocks, offered, selection.checked)
    if #removed > 0 or ignored > 0 then table.insert(blocks, win.blocks:section(t("import.otherLists"))) end
    if #removed > 0 then
        table.insert(blocks, win.blocks:row{ title = t("import.removedTitle"), sub = t("import.removedSub"), value = tostring(#removed),
            nav = true, tap = function() win:go("removed", selection) end })
    end
    if ignored > 0 then
        table.insert(blocks, win.blocks:row{ title = t("import.showIgnored"), value = tostring(ignored), nav = true, tap = function()
            Dialog.confirm{ title = t("import.ignoredTitle"), text = t("import.confirmReset"), ok = t("button.show"), on_ok = function()
                Ignored.clear(state)
                History.setAbsent(state, #selection.files)
                win:update()
            end }
        end })
    end
    return {
        title = t("menu.import"),
        path = #win.stack > 1 and t("page.sync") or "Elzevir",
        blocks = blocks,
        footer = #offered > 0 and footer(win, selection, selected(offered, selection.checked), false) or nil,
    }
end

--- Livres supprimés d'Elzevir, encore sur la liseuse.
function Import.removedPage(win, selection)
    local offered = Ignored.split(selection.removed, win.app.state)
    local blocks = { win.blocks:text(t(#offered > 0 and "import.removedHelp" or "import.nothingLeft"), { before = 6 }) }
    addFiles(win, blocks, offered, selection.checked)
    return {
        title = t("import.removedTitle"),
        path = t("menu.import"),
        blocks = blocks,
        footer = #offered > 0 and footer(win, selection, selected(offered, selection.checked), true) or nil,
    }
end

--- Envoi et bilan

local function failureReason(result)
    if result.unreadable then return t("import.unreadable") end
    if result.rar then return t("import.rar") end
    if result.no_cbz then return t("import.noCbz") end
    local detail = result.data and result.data.error
    if type(detail) == "string" then return detail:sub(1, 200) end
    if result.code == 413 then return t("import.refusedSize") end -- limite d'un proxy, plus basse
    return t("server.failed", { status = result.code })
end

-- Bilan d'un envoi, pour `Dialog.show`.
function Import.summary(report)
    local options = { title = t(report.stopped and "import.stopped" or report.interrupted and "import.interrupted" or "import.done"),
        lines = {}, buttons = { { label = t("button.close"), primary = true } } }
    if report.stopped then
        local result = report.result
        options.text = result and Net.explain(result.code, result.data, result.headers, "import.unsupported") or t("import.crashed")
    end
    for _i, line in ipairs{ { "import.added", report.added }, { "import.present", report.present },
            { "import.restored", report.restored }, { "import.removed", report.removed }, { "import.failed", #report.failed }, { "import.left", report.left } } do
        if line[2] > 0 then table.insert(options.lines, { t(line[1]), tostring(line[2]) }) end
    end
    local failures = {}
    for i, failure in ipairs(report.failed) do
        if i > MAX_FAILURES then
            table.insert(failures, t("list.more", { count = #report.failed - MAX_FAILURES }))
            break
        end
        table.insert(failures, "• " .. titleOf(failure.file) .. "\n" .. failureReason(failure.result))
    end
    if #failures > 0 then options.after = table.concat(failures, "\n") end
    return options
end

--- Envoie ces livres, puis affiche le bilan ; `on_done` le reçoit aussi. `force` : voir `Upload.start`.
function Import.send(files, account, on_done, force)
    local cancel, dialog
    cancel = Upload.start(files, account, function(i, file)
        local options = {
            title = t("import.running", { number = i, total = #files }),
            text = titleOf(file) .. "\n" .. util.getFriendlySize(file.size),
            progress = (i - 1) / #files,
        }
        if dialog then return dialog:change(options) end
        options.dismissable = false -- un appui à côté n'interrompt pas
        options.buttons = { { label = t("button.interrupt"), callback = function() cancel() end } }
        dialog = Dialog.show(options)
    end, function(report)
        if dialog then dialog:close() end
        Dialog.show(Import.summary(report))
        on_done(report)
    end, force)
end

return Import
