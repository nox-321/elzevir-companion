--[[
Fenêtre plein écran des réglages : une pile de pages, faites de blocs (`elzevirblocks.lua`). Le contenu des pages est dans
`elzevirpages.lua` et `elzevirreadingpages.lua`.

COMMENT ÇA MARCHE
  · Une page est une fonction qui renvoie { title, path, blocks, pinned, footer, pager }. Elle est rappelée à chaque changement
    (`update`) : elle lit les réglages à ce moment, et n'en garde pas de copie.
  · Ce qui dépasse passe sur une page suivante, jamais hors de l'écran. `pinned` et `footer` restent en place ; si l'écran
    est trop bas (paysage), `pinned` défile avec le reste.
  · Une liste lue morceau par morceau (bibliothèque du serveur) tourne ses pages elle-même : `pager` = { page, pages, turn(pas),
    label }. Ses blocs doivent tenir dans `Window:room()`.
  · Tout est peint et rafraîchi en entier : sur encre électronique, une zone peinte sans être déclarée à `setDirty` garde
    l'image précédente.
  · Les zones d'appui sont relevées pendant la peinture. Avec des touches de direction, elles forment aussi la liste de ce
    qui peut être choisi.
  · Une erreur dans une page est notée dans crash.log et affichée à sa place ; la fenêtre se ferme toujours.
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

local MARGIN, HEADER, PAGER = 57, 156, 140

local Window = InputContainer:extend{
    name = "elzevir_settings",
    covers_fullscreen = true,
    disable_double_tap = true, -- deux appuis rapides sur « + » comptent pour deux
}

local current -- fenêtre ouverte

--- `app` : le module (`main.lua`) ; `pages` : nom → fonction(window, argument) ; `start` : { nom, argument }.
function Window:init()
    self.stack = { { id = self.start[1], arg = self.start[2], page = 1, data = {} } }
    self.touches = {}
    self:resize()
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
end

function Window:resize()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.ges_events = {}
    for name, gesture in pairs{ Tap = "tap", Swipe = "swipe", Hold = "hold", MultiSwipe = "multiswipe" } do
        self.ges_events[name] = { GestureRange:new{ ges = gesture, range = self.dimen } }
    end
    self.screen = nil
end

--- Navigation

function Window:top()
    return self.stack[#self.stack]
end

--- Données de la page affichée, gardées tant qu'elle est dans la pile.
function Window:data()
    return self:top().data
end

function Window:go(id, arg)
    self:leave()
    table.insert(self.stack, { id = id, arg = arg, page = 1, data = {} })
    self:update()
end

function Window:back()
    if #self.stack == 1 then return UIManager:close(self) end
    self:leave()
    table.remove(self.stack)
    self:update()
end

--- Vrai si la page `id` est celle affichée.
function Window:isShowing(id)
    return current == self and self:top().id == id
end

--- Faux une fois la fenêtre fermée.
function Window:isOpen()
    return current == self
end

-- La page affichée est quittée : `data.on_leave` arrête ce qu'elle avait lancé.
function Window:leave()
    local data = self:data()
    if data.on_leave then data.on_leave() end
    data.on_leave = nil
    self.focus = nil
end

--- Contenu

local function heightOf(blocks)
    local height = 0
    for _i, block in ipairs(blocks) do height = height + block.height end
    return height
end

--- Hauteur disponible pour les blocs d'une page qui a un `pager`, et un `footer` de hauteur `footer`.
function Window:room(footer)
    return self.dimen.h - px(HEADER) - px(24) - px(20) - px(PAGER) - (footer or 0)
end

--- Répartit `blocks` en pages de hauteur `room` au plus.
function Window.paginate(blocks, room)
    local pages, page, used = {}, {}, 0
    for i, block in ipairs(blocks) do
        local needed = block.height + (block.keep and blocks[i + 1] and blocks[i + 1].height or 0)
        if #page > 0 and used + needed > room then
            table.insert(pages, page)
            page, used = {}, 0
        end
        if not (block.space and #page == 0 and #pages > 0) then
            table.insert(page, block)
            used = used + block.height
        end
    end
    if #page > 0 or #pages == 0 then table.insert(pages, page) end
    return pages
end

function Window:build()
    Draw.measure()
    local top = self:top()
    self.blocks = Blocks.new(self.dimen.w - 2 * px(MARGIN))
    local ok, screen = xpcall(function() return self.pages[top.id](self, top.arg) end, debug.traceback)
    if not ok then
        logger.warn("elzevir: page impossible à afficher :", top.id, screen)
        screen = { title = "Elzevir", blocks = { self.blocks:text(t("window.failed")) } }
    end
    local room = self.dimen.h - px(HEADER) - px(24) - px(20) - (screen.footer and screen.footer.height or 0)
    if screen.pinned and room - screen.pinned.height < px(620) then
        table.insert(screen.blocks, 1, screen.pinned)
        screen.pinned = nil
    end
    if screen.pinned then room = room - screen.pinned.height end
    screen.pages = { screen.blocks }
    if not screen.pager and heightOf(screen.blocks) > room then screen.pages = Window.paginate(screen.blocks, room - px(PAGER)) end
    top.page = math.max(1, math.min(top.page, #screen.pages))
    self.screen = screen
end

--- Refait et redessine la page affichée.
function Window:update()
    self.screen = nil
    UIManager:setDirty(self, "ui")
end

--- Peinture

function Window:paintHeader(bb, touch)
    local width, height, screen = self.dimen.w, px(HEADER), self.screen
    local middle = math.floor(height / 2)
    if #self.stack > 1 then
        Draw.icon(bb, "gauche", px(MARGIN - 14), middle, 68)
        touch(0, 0, px(200), height, function() self:back() end)
    elseif self:top().id == "home" then
        Draw.icon(bb, "elzevir", px(MARGIN), middle, 84)
    end
    Draw.icon(bb, "fermer", width - px(MARGIN) - px(60), middle, 62)
    touch(width - px(200), 0, px(200), height, function() UIManager:close(self) end)
    local room = width - px(400)
    local size = 52
    while size > 34 and Draw.width(screen.title, { size = size, bold = true }) > room do size = size - 2 end
    if screen.path then
        Draw.line(bb, width / 2, px(42), screen.path, { size = 30, color = Draw.DARK, align = "center" }, room)
        Draw.line(bb, width / 2, px(96), screen.title, { size = size, bold = true, align = "center" }, room)
    else
        Draw.line(bb, width / 2, middle, screen.title, { size = size, bold = true, align = "center" }, room)
    end
    bb:paintRect(px(MARGIN), height - px(6), width - 2 * px(MARGIN), px(4), Draw.BLACK)
end

function Window:paintPager(bb, y, touch)
    local pager = self.screen.pager or { page = self:top().page, pages = #self.screen.pages }
    local page, count = pager.page, pager.pages
    local margin, width, height = px(MARGIN), px(330), px(104)
    for _i, step in ipairs{ -1, 1 } do
        local x = step == -1 and margin or self.dimen.w - margin - width
        local possible = step == -1 and page > 1 or step == 1 and page < count
        Draw.button(bb, x, y, width, height, { label = t(step == -1 and "window.previous" or "window.next"), dim = not possible, size = 38 })
        if possible then touch(x, y - px(8), width, height + px(16), function() self:turn(step) end) end
    end
    Draw.line(bb, self.dimen.w / 2, y + height / 2, pager.label or t("window.page", { page = page, pages = count }),
        { size = 35, align = "center" }, self.dimen.w - 2 * (margin + width) - px(20))
end

function Window:paint(bb)
    self.touches = {}
    local function touch(x, y, width, height, action, no_focus)
        table.insert(self.touches, { area = Geom:new{ x = x, y = y, w = width, h = height }, action = action, no_focus = no_focus })
    end
    if not self.screen then self:build() end
    local screen = self.screen
    local page = screen.pages[self:top().page]
    self:paintHeader(bb, touch)
    local x, y, width = px(MARGIN), px(HEADER) + px(24), self.blocks.width
    if screen.pinned then
        screen.pinned.paint(bb, x, y, width, touch)
        y = y + screen.pinned.height
    end
    for i, block in ipairs(page) do
        block.paint(bb, x, y, width, touch)
        y = y + block.height
        if block.rule and page[i + 1] and page[i + 1].rule then
            bb:paintRect(x, y - 1, width, math.max(1, px(2)), Draw.GRAY)
        end
    end
    local bottom = self.dimen.h - px(20)
    if screen.footer then
        bottom = bottom - screen.footer.height
        screen.footer.paint(bb, x, bottom, width, touch)
    end
    if #screen.pages > 1 or screen.pager and screen.pager.pages > 1 then self:paintPager(bb, bottom - px(112), touch) end
    self:paintFocus(bb)
end

function Window:paintTo(bb)
    if self.dimen.w ~= Screen:getWidth() or self.dimen.h ~= Screen:getHeight() then self:resize() end
    bb:paintRect(0, 0, self.dimen.w, self.dimen.h, Draw.WHITE)
    local ok, problem = pcall(self.paint, self, bb)
    if ok then return end
    logger.warn("elzevir: page impossible à dessiner :", self:top().id, problem)
    UIManager:nextTick(function() if current == self then UIManager:close(self) end end)
end

--- Gestes et touches

function Window:turn(step)
    local top = self:top()
    if not self.screen then return end
    if self.screen.pager then
        self.focus = nil
        local wanted = self.screen.pager.page + step
        if wanted >= 1 and wanted <= self.screen.pager.pages then self.screen.pager.turn(wanted) end
        return
    end
    local page = math.max(1, math.min(top.page + step, #self.screen.pages))
    if page == top.page then return end
    top.page, self.focus = page, nil
    UIManager:setDirty(self, "ui")
end

function Window:onTap(_arg, ges)
    for i = #self.touches, 1, -1 do -- la dernière peinte est au-dessus
        if self.touches[i].area:contains(ges.pos) then
            self.touches[i].action()
            break
        end
    end
    return true
end

function Window:onSwipe(_arg, ges)
    if ges.direction == "west" then self:turn(1) elseif ges.direction == "east" then self:turn(-1) end
    return true
end

function Window:onHold() return true end -- luacheck: ignore self

function Window:onMultiSwipe()
    UIManager:close(self)
    return true
end

function Window:onNextPage() self:turn(1) return true end
function Window:onPreviousPage() self:turn(-1) return true end
function Window:onBack() self:back() return true end

function Window:paintFocus(bb)
    local touch = self.focus and self.touches[self.focus]
    if not touch then return end
    local area = touch.area
    bb:paintBorder(area.x, area.y, area.w, area.h, px(7), Draw.BLACK, px(10))
end

function Window:moveFocus(step)
    local index = (self.focus or 0) + step
    while self.touches[index] and self.touches[index].no_focus do index = index + step end
    self.focus = self.touches[index] and index or (step > 0 and 1 or #self.touches)
    UIManager:setDirty(self, "ui")
end

function Window:onFocusNext() self:moveFocus(1) return true end
function Window:onFocusPrevious() self:moveFocus(-1) return true end
function Window:onPress()
    local touch = self.focus and self.touches[self.focus]
    if touch then touch.action() end
    return true
end

-- KOReader tourne l'écran après cet événement : tout refaire ensuite, aux nouvelles dimensions.
function Window:onSetRotationMode()
    UIManager:nextTick(function()
        if current ~= self then return end
        self:resize()
        UIManager:setDirty(self, "full")
    end)
end

--- Ouverture et fermeture

function Window:onShow()
    UIManager:setDirty(self, "flashui")
    return true
end

function Window:onCloseWidget()
    if current == self then
        self:leave()
        current = nil
    end
    UIManager:setDirty(nil, "flashui")
end

--- Ouvre la fenêtre à la page `id`, ou y va si elle est déjà ouverte.
function Window.open(app, pages, id, arg)
    if current and current.app == app then
        if current:top().id == id then
            current:top().arg = arg
            current:update()
        else
            current:go(id, arg)
        end
        return current
    end
    if current then UIManager:close(current) end
    current = Window:new{ app = app, pages = pages, start = { id, arg } }
    UIManager:show(current)
    return current
end

--- Fenêtre ouverte, ou nil.
function Window.opened()
    return current
end

--- Un réglage ou un résultat a changé : refait la page affichée, s'il y en a une.
function Window.refresh()
    if current then current:update() end
end

function Window.closeAll()
    if current then UIManager:close(current) end
end

return Window
