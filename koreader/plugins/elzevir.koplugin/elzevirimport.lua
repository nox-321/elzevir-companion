--[[
Écrans de « Envoyer les livres absents du serveur » : liste à cocher, avancement et bilan.
L'envoi lui-même est dans `elzevirupload.lua`.

  · Aucun livre n'est coché d'avance : le dossier peut contenir des documents personnels.
  · Les livres supprimés d'Elzevir ont leur propre liste, ouverte par un bouton : les remettre se
    demande et se confirme.
  · Les livres ignorés sont retenus par empreinte dans `settings/elzevir.lua` (`ignored_books`), et
    donc encore reconnus après un renommage. Cette liste ne quitte pas la liseuse.
]]

local Blitbuffer = require("ffi/blitbuffer")
local ButtonDialog = require("ui/widget/buttondialog")
local ButtonTable = require("ui/widget/buttontable")
local ConfirmBox = require("ui/widget/confirmbox")
local FrameContainer = require("ui/widget/container/framecontainer")
local InfoMessage = require("ui/widget/infomessage")
local Menu = require("ui/widget/menu")
local Screen = require("device").screen
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local util = require("util")

local Formats = require("elzevirformats")
local Net = require("elzevirnet")
local Upload = require("elzevirupload")
local t = require("elzevirlang").t

local IGNORED = "ignored_books"
local MAX_FAILURES = 6 -- au-delà, le bilan déborderait de l'écran

local Import = {}

local function message(text)
    UIManager:show(InfoMessage:new{ text = text })
end

local function displayName(file)
    return (file.name:gsub("%.[^.]*$", ""))
end

local function isTooLarge(file)
    return file.size > Formats.of(file.name).max_size
end

--- Livres ignorés

local function ignoredBooks(state)
    return state:readSetting(IGNORED) or {}
end

local function ignore(state, files)
    local ignored = ignoredBooks(state)
    for _i, file in ipairs(files) do ignored[file.md5] = true end
    state:saveSetting(IGNORED, ignored)
    state:flush()
end

-- Livres à proposer, et nombre de ceux qui sont ignorés.
local function split(files, state)
    local ignored, offered = ignoredBooks(state), {}
    for _i, file in ipairs(files) do
        if not ignored[file.md5] then table.insert(offered, file) end
    end
    return offered, #files - #offered
end

-- `buttons` : lignes de boutons en plus.
local function confirmReset(state, prefix, callback, buttons)
    UIManager:show(ConfirmBox:new{
        text = prefix .. t("import.confirmReset"),
        cancel_text = t("button.cancel"),
        ok_text = t("button.show"),
        other_buttons = buttons,
        ok_callback = function()
            state:delSetting(IGNORED)
            state:flush()
            callback()
        end,
    })
end

--- Liste à cocher

-- Fournis à la création : `files`, `state`, `on_send(liste, force)` ; pour la liste des livres absents,
-- `removed`, les livres supprimés ; pour celle des livres supprimés, `force` et, si elle est ouverte
-- par-dessus l'autre, `parent`.
local Chooser = WidgetContainer:extend{ covers_fullscreen = true }

-- `parent` : liste restée ouverte dessous, avec ses coches.
local function showRemoved(removed, state, on_send, parent)
    UIManager:show(Chooser:new{ files = removed, state = state, on_send = on_send, force = true, parent = parent })
end

-- Bouton « Livres supprimés (n) » d'une question ; rien s'il n'y en a pas.
local function removedButton(removed, state, on_send)
    local count = #split(removed, state)
    if count == 0 then return end
    return { text = t("import.showRemoved", { count = count }), callback = function() showRemoved(removed, state, on_send) end }
end

local function nothingToSend(text, removed, state, on_send)
    local button = removedButton(removed, state, on_send)
    if not button then return message(text) end
    UIManager:show(ConfirmBox:new{
        text = text,
        icon = "notice-info",
        cancel_text = t("button.close"),
        ok_text = button.text,
        ok_callback = button.callback,
    })
end

function Chooser:init()
    self.checked = {} -- empreinte → vrai
    self:build()
end

function Chooser:selection()
    local list = {}
    for _i, file in ipairs(self.offered) do
        if self.checked[file.md5] then table.insert(list, file) end
    end
    return list
end

function Chooser:itemText(file)
    local mark = isTooLarge(file) and "✕" or self.checked[file.md5] and "☑" or "☐"
    return mark .. "  " .. displayName(file)
end

function Chooser:build()
    local ignored_count, removed, ignored_removed
    self.offered, ignored_count = split(self.files, self.state)
    removed, ignored_removed = split(self.removed or {}, self.state)
    ignored_count = ignored_count + ignored_removed
    local width = Screen:getWidth()

    local rows = { {
        { id = "ignore", text = t("import.ignore"), enabled_func = function() return #self:selection() > 0 end,
            callback = function() self:ignoreSelection() end },
        { id = "send", text = t("import.send", { count = #self:selection() }),
            enabled_func = function() return #self:selection() > 0 end,
            callback = function() self:send() end },
    } }
    if #removed > 0 then
        table.insert(rows, { {
            text = t("import.showRemoved", { count = #removed }),
            callback = function() showRemoved(self.removed, self.state, self.on_send, self) end,
        } })
    end
    if ignored_count > 0 then
        table.insert(rows, { {
            text = t("import.showIgnored", { count = ignored_count }),
            callback = function() confirmReset(self.state, "", function() self:ignoredChanged() end) end,
        } })
    end
    self.buttons = ButtonTable:new{ width = width, buttons = rows, zero_sep = true, show_parent = self }

    local items = {}
    for _i, file in ipairs(self.offered) do
        table.insert(items, {
            file = file,
            text = self:itemText(file),
            mandatory = util.getFriendlySize(file.size),
            dim = isTooLarge(file) or nil,
        })
    end
    local chooser = self
    self.menu = Menu:new{
        title = t(self.force and "import.removedTitle" or "import.title"),
        item_table = items,
        width = width,
        height = Screen:getHeight() - self.buttons:getSize().h,
        is_borderless = true,
        is_popout = false,
        multilines_show_more_text = true, -- la fin d'un nom long distingue souvent deux tomes
        show_parent = self,
        onMenuSelect = function(_menu, item) return chooser:toggle(item) end,
        onCloseAllMenus = function()
            UIManager:close(chooser)
            return true
        end,
        -- Appareils à touches : les boutons suivent la liste.
        mergeTitleBarIntoLayout = function(menu)
            Menu.mergeTitleBarIntoLayout(menu)
            for _i, row in ipairs(chooser.buttons.buttons_layout) do table.insert(menu.layout, row) end
        end,
    }
    self.buttons.layout = nil -- un seul des deux gère la sélection aux touches
    self.buttons.key_events = {}

    self[1] = FrameContainer:new{
        background = Blitbuffer.COLOR_WHITE,
        bordersize = 0,
        padding = 0,
        margin = 0,
        VerticalGroup:new{ align = "left", self.menu, self.buttons },
    }
    self.dimen = self[1]:getSize()
    self:refresh()
end

-- ⚠ Menu ne rafraîchit que sa propre surface. Sans ceci, les boutons sont dessinés en mémoire mais
-- l'encre électronique garde à leur place l'écran précédent (invisible sur un émulateur ordinaire).
function Chooser:refresh()
    UIManager:setDirty(self, "ui")
end

-- La liste du dessous compte aussi les livres ignorés et supprimés.
function Chooser:ignoredChanged()
    if self.parent then self.parent:build() end
    self:build()
end

function Chooser:send()
    local list = self:selection()
    local function go()
        UIManager:close(self)
        if self.parent then UIManager:close(self.parent) end
        self.on_send(list, self.force)
    end
    if not self.force then return go() end
    UIManager:show(ConfirmBox:new{
        text = t("import.confirmForce"),
        cancel_text = t("button.cancel"),
        ok_text = t("import.putBack"),
        ok_callback = go,
    })
end

-- Rotation : l'écran change après nous, et KOReader ne prévient que sa propre fenêtre. Redessiner
-- ensuite, aux nouvelles dimensions.
function Chooser:onSetRotationMode()
    UIManager:nextTick(function() UIManager:setDirty(self, "full") end)
end

function Chooser:paintTo(bb, x, y)
    if self.dimen.w ~= Screen:getWidth() or self.dimen.h ~= Screen:getHeight() then self:build() end
    WidgetContainer.paintTo(self, bb, x, y)
end

function Chooser:toggle(item)
    local file = item.file
    if isTooLarge(file) then
        message(t("import.tooLarge", { max = Formats.of(file.name).max_mb }))
        return true
    end
    self.checked[file.md5] = not self.checked[file.md5] or nil
    item.text = self:itemText(file)
    local button = self.buttons:getButtonById("send")
    button:setText(t("import.send", { count = #self:selection() }), button.width)
    self.menu:updateItems(nil, true)
    self:refresh()
    return true
end

function Chooser:ignoreSelection()
    ignore(self.state, self:selection())
    self.checked = {}
    if #split(self.files, self.state) > 0 then return self:ignoredChanged() end
    UIManager:close(self)
    if self.parent then
        self.parent:build()
    else
        nothingToSend(t("import.nothingLeft"), self.removed or {}, self.state, self.on_send)
    end
end

function Chooser:onCloseWidget()
    UIManager:setDirty(nil, "ui")
end

--- Propose les livres de `files` ({ path, size, name, md5 }) et, à la demande, ceux de `removed`, supprimés
--- d'Elzevir. `on_send` reçoit ceux à envoyer, et vrai s'il faut remettre des livres supprimés.
function Import.choose(files, removed, state, on_send)
    local offered, ignored_count = split(files, state)
    local _removed, ignored_removed = split(removed, state)
    ignored_count = ignored_count + ignored_removed
    if #offered > 0 then
        UIManager:show(Chooser:new{ files = files, removed = removed, state = state, on_send = on_send })
    elseif ignored_count > 0 then
        local button = removedButton(removed, state, on_send)
        confirmReset(state, t("import.allIgnored", { count = ignored_count }) .. "\n\n",
            function() Import.choose(files, removed, state, on_send) end, button and { { button } })
    else
        nothingToSend(t("import.nothing"), removed, state, on_send)
    end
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

local function summary(report)
    local paragraphs = {}
    if report.stopped then
        local result = report.result
        table.insert(paragraphs, t("import.stopped"))
        table.insert(paragraphs, result and Net.explain(result.code, result.data, result.headers, "import.unsupported")
            or t("import.crashed"))
    else
        table.insert(paragraphs, t(report.interrupted and "import.interrupted" or "import.done"))
    end

    local lines = {}
    for _i, line in ipairs{ { "import.added", report.added }, { "import.present", report.present },
            { "import.restored", report.restored }, { "import.removed", report.removed }, { "import.failed", #report.failed }, { "import.left", report.left } } do
        if line[2] > 0 then table.insert(lines, t(line[1], { count = line[2] })) end
    end
    if #lines > 0 then table.insert(paragraphs, table.concat(lines, "\n")) end

    lines = {}
    for i, failure in ipairs(report.failed) do
        if i > MAX_FAILURES then
            table.insert(lines, t("list.more", { count = #report.failed - MAX_FAILURES }))
            break
        end
        table.insert(lines, "• " .. displayName(failure.file) .. "\n" .. failureReason(failure.result))
    end
    if #lines > 0 then table.insert(paragraphs, table.concat(lines, "\n")) end
    return table.concat(paragraphs, "\n\n")
end

--- Envoie ces livres, puis affiche le bilan ; `on_done` le reçoit aussi. `force` : voir `Upload.start`.
function Import.send(files, account, on_done, force)
    local cancel, dialog
    local function close()
        if dialog then UIManager:close(dialog) end
        dialog = nil
    end
    cancel = Upload.start(files, account, function(i, file)
        close()
        dialog = ButtonDialog:new{
            title = t("import.running", { number = i, total = #files, title = displayName(file),
                size = util.getFriendlySize(file.size) }),
            dismissable = false, -- un appui à côté n'interrompt pas
            buttons = { { { text = t("button.interrupt"), callback = function() cancel() end } } },
        }
        UIManager:show(dialog)
    end, function(report)
        close()
        message(summary(report))
        on_done(report)
    end, force)
end

return Import
