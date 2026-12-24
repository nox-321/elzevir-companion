--[[
Écrans de « Envoyer les livres absents du serveur » : liste à cocher, avancement et bilan.
L'envoi lui-même est dans `elzevirupload.lua`.

  · Aucun livre n'est coché d'avance : le dossier peut contenir des documents personnels.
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

local function confirmReset(state, prefix, callback)
    UIManager:show(ConfirmBox:new{
        text = prefix .. t("import.confirmReset"),
        cancel_text = t("button.cancel"),
        ok_text = t("button.show"),
        ok_callback = function()
            state:delSetting(IGNORED)
            state:flush()
            callback()
        end,
    })
end

--- Liste à cocher

-- `files`, `state` et `on_send(liste)` sont fournis à la création.
local Chooser = WidgetContainer:extend{ covers_fullscreen = true }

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
    local mark = file.size > Upload.MAX_SIZE and "✕" or self.checked[file.md5] and "☑" or "☐"
    return mark .. "  " .. displayName(file)
end

function Chooser:build()
    local ignored_count
    self.offered, ignored_count = split(self.files, self.state)
    local width = Screen:getWidth()

    local rows = { {
        { id = "ignore", text = t("import.ignore"), enabled_func = function() return #self:selection() > 0 end,
            callback = function() self:ignoreSelection() end },
        { id = "send", text = t("import.send", { count = #self:selection() }),
            enabled_func = function() return #self:selection() > 0 end,
            callback = function()
                local list = self:selection()
                UIManager:close(self)
                self.on_send(list)
            end },
    } }
    if ignored_count > 0 then
        table.insert(rows, { {
            text = t("import.showIgnored", { count = ignored_count }),
            callback = function() confirmReset(self.state, "", function() self:rebuild() end) end,
        } })
    end
    self.buttons = ButtonTable:new{ width = width, buttons = rows, zero_sep = true, show_parent = self }

    local items = {}
    for _i, file in ipairs(self.offered) do
        table.insert(items, {
            file = file,
            text = self:itemText(file),
            mandatory = util.getFriendlySize(file.size),
            dim = file.size > Upload.MAX_SIZE or nil,
        })
    end
    local chooser = self
    self.menu = Menu:new{
        title = t("import.title"),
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
end

function Chooser:rebuild()
    self:build()
    UIManager:setDirty(self, "ui")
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
    if file.size > Upload.MAX_SIZE then
        message(t("import.tooLarge"))
        return true
    end
    self.checked[file.md5] = not self.checked[file.md5] or nil
    item.text = self:itemText(file)
    local button = self.buttons:getButtonById("send")
    button:setText(t("import.send", { count = #self:selection() }), button.width)
    self.menu:updateItems(nil, true)
    return true
end

function Chooser:ignoreSelection()
    ignore(self.state, self:selection())
    self.checked = {}
    if #split(self.files, self.state) == 0 then
        UIManager:close(self)
        message(t("import.nothingLeft"))
    else
        self:rebuild()
    end
end

function Chooser:onCloseWidget()
    UIManager:setDirty(nil, "ui")
end

--- Propose les livres de `files` ({ path, size, name, md5 }) ; `on_send` reçoit ceux à envoyer.
function Import.choose(files, state, on_send)
    local function show()
        UIManager:show(Chooser:new{ files = files, state = state, on_send = on_send })
    end
    local offered, ignored_count = split(files, state)
    if #offered > 0 then
        show()
    elseif ignored_count > 0 then
        confirmReset(state, t("import.allIgnored", { count = ignored_count }) .. "\n\n", show)
    else
        message(t("import.nothing"))
    end
end

--- Envoi et bilan

local function failureReason(result)
    if result.unreadable then return t("import.unreadable") end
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
            { "import.removed", report.removed }, { "import.failed", #report.failed }, { "import.left", report.left } } do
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

--- Envoie ces livres, puis affiche le bilan ; `on_done` le reçoit aussi.
function Import.send(files, account, on_done)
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
    end)
end

return Import
