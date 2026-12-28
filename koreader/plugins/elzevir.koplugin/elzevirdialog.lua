--[[
Boîte de dialogue du module : question, avancement ou bilan. Elle s'affiche par-dessus la fenêtre des réglages, la
bibliothèque ou un livre.

  · Un appui à côté, ou la touche Retour, vaut le bouton marqué `cancel`, ou l'unique bouton. Sans effet sur une boîte sans
    bouton (`Dialog.busy`), ni avec `dismissable = false`.
  · Un texte trop long pour l'écran se lit par pages, dans la boîte.
]]

local Device = require("device")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local Screen = Device.screen
local UIManager = require("ui/uimanager")
local logger = require("logger")

local Blocks = require("elzevirblocks")
local Draw = require("elzevirdraw")
local t = require("elzevirlang").t

local px = Draw.px

local TEXT_SIZES = { 38, 35, 32 }

local Dialog = InputContainer:extend{ name = "elzevir_dialog", disable_double_tap = true }

--- Options : { title, text, lines = { { nom, valeur } }, progress = 0 à 1, after = texte de fin, buttons = { { label,
--- primary, cancel, callback } }, dismissable }. Un bouton ferme la boîte, puis appelle `callback`. Des boutons aux libellés
--- trop longs pour tenir côte à côte vont l'un sous l'autre.
function Dialog:init()
    self.touches, self.text_page = {}, 1
    if Device:hasKeys() then
        self.key_events.Back = { { Device.input.group.Back } }
        self.key_events.NextPage = { { Device.input.group.PgFwd } }
        self.key_events.PreviousPage = { { Device.input.group.PgBack } }
    end
    if Device:hasDPad() then
        self.key_events.FocusNext = { { { "Down", "Right" } } }
        self.key_events.FocusPrevious = { { { "Up", "Left" } } }
        self.key_events.Press = { { "Press" } }
    end
    self:layout()
end

-- Ligne « nom … valeur » d'un bilan.
function Dialog:lineBlock(entry)
    local name_style = { size = 37, color = Draw.DARK, line_height = 0.1 }
    local value_style = { size = 38, bold = true, align = "right" }
    local value_width = math.min(Draw.width(entry[2], value_style), math.floor(self.inner / 2))
    local name_width = self.inner - value_width - px(30)
    local name_height = Draw.boxHeight(entry[1], name_width, name_style)
    local height = math.max(px(72), name_height + px(18))
    return { height = height, paint = function(bb, x, y, width)
        Draw.paintBox(bb, x, y + math.floor((height - name_height) / 2), entry[1], name_width, name_style)
        Draw.line(bb, x + width, y + height / 2, entry[2], value_style, value_width)
        bb:paintRect(x, y + height - 1, width, 1, Draw.GRAY)
    end }
end

function Dialog:progressBlock()
    return { height = px(86), paint = function(bb, x, y, width)
        local height, top = px(34), y + px(26)
        local radius = math.floor(height / 2)
        bb:paintBorder(x, top, width, height, px(3), Draw.BLACK, radius)
        local done = math.floor(width * math.min(1, self.progress))
        if done > height then bb:paintRoundedRect(x, top, done, height, Draw.BLACK, radius) end
    end }
end

function Dialog:layout()
    Draw.measure()
    local screen_width, screen_height = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = screen_width, h = screen_height }
    self.width = math.min(screen_width - px(150), px(1254))
    self.inner = self.width - px(116)
    local blocks, body = Blocks.new(self.inner), {}
    local fixed = px(50) + px(40)

    if self.title then
        self.title_style = { size = 46, bold = true, line_height = 0.15 }
        self.title_height = Draw.boxHeight(self.title, self.inner, self.title_style) + px(26)
        fixed = fixed + self.title_height
    end
    for _i, entry in ipairs(self.lines or {}) do table.insert(body, self:lineBlock(entry)) end
    if self.progress then table.insert(body, self:progressBlock()) end
    if self.after then table.insert(body, blocks:text(self.after, { before = 24, after = 0 })) end
    if self.buttons and #self.buttons > 0 then
        local list = {}
        for _i, button in ipairs(self.buttons) do
            table.insert(list, { label = button.label, primary = button.primary, tap = function() self:choose(button) end })
        end
        if blocks:fitButtons(list) then
            table.insert(body, blocks:buttons(list, { before = 34, after = 0 }))
        else
            for i, button in ipairs(list) do table.insert(body, blocks:buttons({ button }, { before = i == 1 and 34 or 20, after = 0 })) end
        end
    end
    for _i, block in ipairs(body) do fixed = fixed + block.height end

    -- Le texte prend ce qui reste ; plus petit, puis par pages, s'il déborde.
    self.text_height, self.text_pages = 0, 1
    if self.text and self.text ~= "" then
        local room = screen_height - px(80) - fixed - px(16)
        for _i, size in ipairs(TEXT_SIZES) do
            self.text_style = { size = size, line_height = 0.3 }
            self.text_height = Draw.boxHeight(self.text, self.inner, self.text_style)
            if self.text_height <= room then break end
        end
        if self.text_height > room then
            self.text_pager = px(100)
            self.text_room = math.max(px(200), room - self.text_pager)
            local box = Draw.box(self.text, self.inner, self.text_style, self.text_room)
            self.text_pages = math.ceil(box:getAllLineCount() / box:getVisLineCount())
            box:free()
            self.text_height = self.text_room + self.text_pager
        end
        fixed = fixed + self.text_height + px(16)
    end
    self.body = body
    self.frame = Geom:new{ x = math.floor((screen_width - self.width) / 2),
        y = math.max(0, math.floor((screen_height - fixed) / 2)), w = self.width, h = fixed }
    self.ges_events = {}
    for name, gesture in pairs{ Tap = "tap", Swipe = "swipe", Hold = "hold" } do
        self.ges_events[name] = { GestureRange:new{ ges = gesture, range = self.dimen } }
    end
end

-- Cadre, et bord blanc autour.
function Dialog:region()
    local border = px(14)
    return Geom:new{ x = self.frame.x - border, y = math.max(0, self.frame.y - border), w = self.frame.w + 2 * border,
        h = math.min(self.dimen.h, self.frame.h + 2 * border) }
end

--- Peinture

function Dialog:touch(x, y, width, height, action)
    table.insert(self.touches, { area = Geom:new{ x = x, y = y, w = width, h = height }, action = action })
end

function Dialog:paintText(bb, x, y)
    if self.text_pages == 1 then return Draw.paintBox(bb, x, y, self.text, self.inner, self.text_style) end
    local box = Draw.box(self.text, self.inner, self.text_style, self.text_room)
    for _i = 2, self.text_page do box:scrollDown() end
    box:paintTo(bb, x, y)
    box:free()
    local top, width, height = y + self.text_room + px(10), px(150), px(84)
    for _i, step in ipairs{ -1, 1 } do
        local possible = self.text_page + step >= 1 and self.text_page + step <= self.text_pages
        local button_x = step == -1 and x or x + self.inner - width
        Draw.button(bb, button_x, top, width, height, { label = step == -1 and "‹" or "›", dim = not possible, size = 50 })
        if possible then self:touch(button_x, top, width, height, function() self:turn(step) end) end
    end
    Draw.line(bb, x + self.inner / 2, top + height / 2, t("window.page", { page = self.text_page, pages = self.text_pages }),
        { size = 33, align = "center" })
end

function Dialog:paintTo(bb)
    if self.dimen.w ~= Screen:getWidth() or self.dimen.h ~= Screen:getHeight() then self:layout() end
    self.touches = {}
    local function touch(...) self:touch(...) end
    local frame, outer = self.frame, self:region()
    bb:paintRoundedRect(outer.x, outer.y, outer.w, outer.h, Draw.WHITE, px(40))
    bb:paintBorder(frame.x, frame.y, frame.w, frame.h, px(6), Draw.BLACK, px(30))
    local x, y = frame.x + px(58), frame.y + px(50)
    if self.title then
        Draw.paintBox(bb, x, y, self.title, self.inner, self.title_style)
        y = y + self.title_height
    end
    if self.text_height > 0 then
        self:paintText(bb, x, y)
        y = y + self.text_height + px(16)
    end
    for _i, block in ipairs(self.body) do
        block.paint(bb, x, y, self.inner, touch)
        y = y + block.height
    end
    local focused = self.focus and self.touches[self.focus]
    if focused then
        local area, gap = focused.area, px(12)
        bb:paintBorder(area.x - gap, area.y - gap, area.w + 2 * gap, area.h + 2 * gap, px(5), Draw.BLACK, px(30))
    end
end

--- Gestes et touches

function Dialog:turn(step)
    local page = math.max(1, math.min(self.text_page + step, self.text_pages))
    if page == self.text_page then return end
    self.text_page = page
    UIManager:setDirty(self, "ui", self:region())
end

function Dialog:choose(button)
    self:close()
    if button.callback then button.callback() end
end

function Dialog:dismiss()
    if self.dismissable == false or not self.buttons or #self.buttons == 0 then return end
    for _i, button in ipairs(self.buttons) do
        if button.cancel or #self.buttons == 1 then return self:choose(button) end
    end
    self:close()
end

function Dialog:onTap(_arg, ges)
    for i = #self.touches, 1, -1 do
        if self.touches[i].area:contains(ges.pos) then
            self.touches[i].action()
            return true
        end
    end
    if not self.frame:contains(ges.pos) then self:dismiss() end
    return true
end

function Dialog:onSwipe(_arg, ges)
    if ges.direction == "west" or ges.direction == "north" then
        self:turn(1)
    elseif ges.direction == "east" or ges.direction == "south" then
        self:turn(-1)
    end
    return true
end

function Dialog:onHold() return true end -- luacheck: ignore self
function Dialog:onBack() self:dismiss() return true end
function Dialog:onNextPage() self:turn(1) return true end
function Dialog:onPreviousPage() self:turn(-1) return true end

function Dialog:moveFocus(step)
    if #self.touches == 0 then return end
    self.focus = ((self.focus or (step > 0 and 0 or 1)) + step - 1) % #self.touches + 1
    UIManager:setDirty(self, "ui", self:region())
end

function Dialog:onFocusNext() self:moveFocus(1) return true end
function Dialog:onFocusPrevious() self:moveFocus(-1) return true end
function Dialog:onPress()
    local touch = self.focus and self.touches[self.focus]
    if touch then touch.action() end
    return true
end

-- KOReader tourne l'écran après cet événement.
function Dialog:onSetRotationMode()
    UIManager:nextTick(function() if not self.closed then UIManager:setDirty(self, "full") end end)
end

--- Ouverture et fermeture

function Dialog:onShow()
    self.closed = false
    UIManager:setDirty(self, "ui", self:region())
    return true
end

function Dialog:onCloseWidget()
    self.closed = true
    UIManager:setDirty(nil, "ui", self:region())
end

function Dialog:close()
    if not self.closed then UIManager:close(self) end
end

--- Change des options d'une boîte affichée (texte, avancement…). Sans effet si elle est fermée.
function Dialog:change(options)
    if self.closed then return end
    UIManager:close(self)
    for name, value in pairs(options) do self[name] = value end
    self.text_page = 1
    self:layout()
    UIManager:show(self)
end

--- Raccourcis

function Dialog.show(options)
    local dialog = Dialog:new(options)
    UIManager:show(dialog)
    return dialog
end

--- Message à lire. `title` et `after_close` sont facultatifs.
function Dialog.message(text, title, after_close)
    return Dialog.show{ title = title, text = text, buttons = { { label = t("button.close"), primary = true, callback = after_close } } }
end

--- Question : { title, text, cancel, ok, on_cancel, on_ok, dismissable }.
function Dialog.confirm(options)
    return Dialog.show{
        title = options.title,
        text = options.text,
        dismissable = options.dismissable,
        buttons = {
            { label = options.cancel or t("button.cancel"), cancel = true, callback = options.on_cancel },
            { label = options.ok, primary = true, callback = options.on_ok },
        },
    }
end

--- La même, dans une coroutine : vrai si la réponse est oui.
function Dialog.ask(options)
    local co = coroutine.running()
    local function answer(value)
        return function()
            UIManager:nextTick(function()
                local ok, problem = coroutine.resume(co, value)
                if not ok then logger.warn("elzevir: suite d'une question interrompue", problem) end
            end)
        end
    end
    options.on_cancel, options.on_ok = answer(false), answer(true)
    Dialog.confirm(options)
    return coroutine.yield()
end

--- Affiche `text` pendant l'exécution (bloquante) de `func`, dont elle renvoie les résultats.
function Dialog.busy(text, func)
    local dialog = Dialog.show{ text = text }
    UIManager:forceRePaint()
    local ok, a, b, c = pcall(func)
    dialog:close()
    if not ok then error(a, 0) end
    return a, b, c
end

function Dialog.restartNow()
    if not Device:canRestart() then return Dialog.message(t("dialog.restartByHand")) end
    UIManager:broadcastEvent(require("ui/event"):new("Restart"))
end

--- Dit que le redémarrage de KOReader est nécessaire, et le propose si l'appareil sait le faire.
function Dialog.restart(text, title)
    if not Device:canRestart() then return Dialog.message(text, title) end
    return Dialog.confirm{
        title = title,
        text = text,
        cancel = t("button.later"),
        ok = t("button.restart"),
        on_ok = Dialog.restartNow,
    }
end

return Dialog
