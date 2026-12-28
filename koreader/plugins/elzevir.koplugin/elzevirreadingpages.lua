--[[
Pages « Lecture » de la fenêtre des réglages : barres du haut et du bas, éléments, préréglages. Chaque changement s'applique
aussitôt au livre ouvert (`Bars.apply`), et à l'aperçu.
]]

local Bars = require("elzevirbars")
local Dialog = require("elzevirdialog")
local Draw = require("elzevirdraw")
local Items = require("elzevirbaritems")
local Patches = require("elzevirpatches")
local Presets = require("elzevirpresets")
local Preview = require("elzevirpreview")
local t = require("elzevirlang").t

local px = Draw.px

local LABELS = {
    title = "bars.title", chapter = "bars.chapter", author = "bars.author", clock = "bars.clock", wifi = "bars.wifi",
    battery = "bars.battery", page = "bars.page", percent = "bars.percentItem", chapter_pages = "bars.chapterPages",
    time_left = "bars.timeLeftItem",
}
local HELPS = {
    title = "bars.titleHelp", chapter = "bars.chapterHelp", author = "bars.authorHelp", clock = "bars.clockHelp", wifi = "bars.wifiHelp",
    battery = "bars.batteryHelp", page = "bars.pageHelp", percent = "bars.percentHelp", chapter_pages = "bars.chapterPagesHelp",
    time_left = "bars.timeLeftHelp",
}
local BAR_NAMES = { top = "menu.topbar", bottom = "menu.bottombar" }
local TAPS = {
    settings = { title = "bars.tapSettings", sub = "bars.tapSettingsHelp" },
    next = { title = "bars.tapNext", sub = "bars.tapNextHelp" },
    none = { title = "bars.tapNone", sub = "bars.tapNoneHelp" },
}
local PRESETS = {
    minimal = { title = "presets.minimal", sub = "presets.minimalHelp", confirm = "presets.applyMinimal" },
    full = { title = "presets.full", sub = "presets.fullHelp", confirm = "presets.applyFull" },
    mine = { title = "presets.mine", sub = "presets.mineHelp" },
}

local Pages = {}

local function path(...)
    return table.concat({ ... }, " › ")
end

-- Ce que fait un appui sur la barre du bas.
function Pages.tapName(state)
    return t(TAPS[Bars.options(state, "bottom").tap].title)
end

local function set(win, side, name, value)
    Bars.set(win.app.state, win.app.bars, side, name, value)
    win:update()
end

local function preview(win, side)
    return Preview.side(Presets.now(win.app.state), side, win.blocks.width)
end

local function itemNames(options)
    local names = {}
    for _i, id in ipairs(Items.ORDER) do
        if options.items[id] then table.insert(names, t(LABELS[id])) end
    end
    return #names > 0 and table.concat(names, ", ") or t("bars.noItem")
end

function Pages.reading(win)
    local app, blocks, state = win.app, win.blocks, win.app.state
    local top, bottom = Bars.isEnabled(state, "top"), Bars.isEnabled(state, "bottom")
    local none = not top and not bottom
    local function bar(side)
        return blocks:row{ title = t(BAR_NAMES[side]), nav = true, tap = function() win:go("bar", side) end,
            sub = Bars.isEnabled(state, side) and itemNames(Bars.options(state, side)) or t("bars.disabled") }
    end
    return { title = t("page.reading"), path = "Elzevir", blocks = {
        Preview.page(Presets.now(state), { height = 520, label = t(none and "preview.none" or "preview.title") }),
        bar("top"),
        bar("bottom"),
        blocks:row{ title = t("page.presets"), value = t(PRESETS[Presets.current(state)].title), nav = true,
            tap = function() win:go("presets") end },
        blocks:row{ title = t("bars.hideByGesture"), sub = t("bars.hideByGestureHelp"), nav = true, tap = function() win:go("gestures") end },
        blocks:row{ title = t("bars.native"), sub = t("bars.nativeHelp"), dim = none, tap = not none and function()
            Dialog.confirm{ title = t("bars.nativeTitle"), text = t("bars.nativeConfirm"), ok = t("button.continue"), on_ok = function()
                Bars.useNative(state, app.bars)
                win:update()
            end }
        end or nil },
        blocks:text(t("bars.scrollNote"), { small = true }),
    } }
end

-- Une barre du haut activée attend que l'ancien patch cesse d'agir.
local function enable(win, side, enabled)
    set(win, side, "enabled", enabled)
    if side == "bottom" or not enabled or not Patches.isRunning("topbar") then return end
    if #Patches.list("topbar") > 0 then win.app:offerRetirement() else Dialog.message(t("bars.afterRestart")) end
end

function Pages.bar(win, side)
    local blocks, state = win.blocks, win.app.state
    local options, top = Bars.options(state, side), side == "top"
    local function toggle(name, title, sub)
        return blocks:row{ title = title, sub = sub, toggle = options[name], tap = function() set(win, side, name, not options[name]) end }
    end
    local enabled = Bars.isEnabled(state, side)
    local list = {
        blocks:row{ title = t("bars.show"), toggle = enabled, tap = function() enable(win, side, not enabled) end },
        blocks:row{ title = t("page.items"), sub = itemNames(options), nav = true, tap = function() win:go("items", side) end },
        blocks:row{ title = t(top and "bars.marginTop" or "bars.marginBottom"), value = t("bars.pixels", { count = options.margin }), nav = true,
            tap = function() win:go("margin", side) end },
        blocks:row{ title = t("bars.size"), value = tostring(options.size), nav = true, tap = function() win:go("size", side) end },
        toggle("separator", t("bars.separator")),
    }
    if not top then table.insert(list, toggle("progress", t("bars.progress"), t("bars.progressHelp"))) end
    table.insert(list, blocks:section(t("bars.gestures")))
    if top then
        table.insert(list, toggle("tap", t("bars.tapTop"), t("bars.tapTopHelp")))
    else
        table.insert(list, blocks:row{ title = t("bars.tapBottom"), value = Pages.tapName(state), nav = true, tap = function() win:go("tap") end })
        table.insert(list, toggle("hold", t("bars.hold"), t("bars.holdHelp")))
    end
    table.insert(list, blocks:section(t("bars.pictures")))
    table.insert(list, toggle("images", t("bars.images"), t(top and "bars.imagesTopHelp" or "bars.imagesBottomHelp")))
    return { title = t(BAR_NAMES[side]), path = path("Elzevir", t("page.reading")), pinned = preview(win, side), blocks = list }
end

local function place(win, side, id, position)
    local items = Bars.options(win.app.state, side).items
    if items[id] == position then return end
    items[id] = position
    set(win, side, "items", items)
end

function Pages.items(win, side)
    local options, list = Bars.options(win.app.state, side), {}
    for _i, id in ipairs(Items.ORDER) do
        table.insert(list, win.blocks:segments{
            title = t(LABELS[id]),
            value = options.items[id],
            choices = {
                { id = false, label = t("bars.off"), quiet = true },
                { id = "left", label = t("bars.left") },
                { id = "center", label = t("bars.center") },
                { id = "right", label = t("bars.right") },
            },
            set = function(position) place(win, side, id, position) end,
            tap = function() win:go("item", { side, id }) end,
        })
    end
    return { title = t("page.items"), path = path(t("page.reading"), t(BAR_NAMES[side])), pinned = preview(win, side), blocks = list }
end

function Pages.item(win, arg)
    local blocks, side, id = win.blocks, arg[1], arg[2]
    local options = Bars.options(win.app.state, side)
    local list = { blocks:text(t(HELPS[id])), blocks:section(t("bars.position")) }
    for _i, choice in ipairs{ { false, "bars.hide" }, { "left", "bars.toLeft" }, { "center", "bars.toCenter" }, { "right", "bars.toRight" } } do
        table.insert(list, blocks:row{ radio = options.items[id] == choice[1], title = t(choice[2]),
            tap = function() place(win, side, id, choice[1]) end })
    end
    if id == "time_left" then
        table.insert(list, blocks:section(t("bars.scope")))
        for _i, choice in ipairs{ { "chapter", "bars.scopeChapter" }, { "book", "bars.scopeBook" } } do
            table.insert(list, blocks:row{ radio = options.time_scope == choice[1], title = t(choice[2]),
                tap = function() set(win, side, "time_scope", choice[1]) end })
        end
    end
    return { title = t(LABELS[id]), path = path(t(BAR_NAMES[side]), t("page.items")), pinned = preview(win, side), blocks = list }
end

local function numberPage(win, side, title, help, stepper)
    stepper.default_label = t("bars.defaultValue", { value = stepper.default })
    return { title = title, path = path(t("page.reading"), t(BAR_NAMES[side])), pinned = preview(win, side), blocks = {
        win.blocks:stepper(stepper),
        win.blocks:text(help),
    } }
end

function Pages.margin(win, side)
    return numberPage(win, side, t(side == "top" and "bars.marginTop" or "bars.marginBottom"), t("bars.marginHelp"), {
        value = Bars.options(win.app.state, side).margin, min = 0, max = Bars.MAX_MARGIN, default = Bars.defaultMargin(), step = 10,
        unit = t("bars.pixelsUnit"), set = function(value) set(win, side, "margin", value) end })
end

function Pages.size(win, side)
    return numberPage(win, side, t("bars.size"), t("bars.sizeHelp"), {
        value = Bars.options(win.app.state, side).size, min = Bars.MIN_SIZE, max = Bars.MAX_SIZE, default = Bars.DEFAULT_SIZE, step = 2,
        unit = t("bars.sizeUnit"), set = function(value) set(win, side, "size", value) end })
end

function Pages.tap(win)
    local current = Bars.options(win.app.state, "bottom").tap
    local list = { win.blocks:text(t("bars.tapHelp")) }
    for _i, id in ipairs(Bars.BOTTOM_TAPS) do
        table.insert(list, win.blocks:row{ radio = current == id, title = t(TAPS[id].title), sub = t(TAPS[id].sub),
            tap = function() set(win, "bottom", "tap", id) end })
    end
    return { title = t("page.tap"), path = path(t("page.reading"), t(BAR_NAMES.bottom)), blocks = list }
end

-- Un préréglage : son nom, et une page qui le montre.
local function presetBlock(win, id, is_current)
    local state, texts = win.app.state, PRESETS[id]
    local style = { size = 33, color = Draw.DARK, line_height = 0.15 }
    local inner = win.blocks.width - px(80)
    local sub_height = Draw.boxHeight(t(texts.sub), inner, style)
    local page_height = px(270)
    local height = px(104) + sub_height + px(18) + page_height + px(34)
    local function apply()
        Presets.apply(state, win.app.bars, id)
        win:update()
    end
    return { height = height + px(24), paint = function(bb, x, y, width, touch)
        bb:paintBorder(x, y, width, height, px(is_current and 7 or 3), Draw.BLACK, px(24))
        Draw.radio(bb, x + px(36), y + px(58), is_current)
        Draw.line(bb, x + px(116), y + px(58), t(texts.title), { size = 44, bold = true }, width - px(156))
        Draw.paintBox(bb, x + px(40), y + px(100), t(texts.sub), inner, style)
        local scale = inner / win.dimen.w
        Preview.paintPage(bb, x + px(40), y + px(104) + sub_height + px(18), inner, page_height, Presets.look(state, id), scale)
        if is_current then return end
        touch(x, y, width, height, function()
            if id == Presets.MINE then return apply() end
            Dialog.confirm{ title = t(texts.confirm), text = t("presets.applyHelp"), ok = t("button.apply"), on_ok = apply }
        end)
    end }
end

function Pages.presets(win)
    local state = win.app.state
    local current, list = Presets.current(state), { win.blocks:text(t("presets.help"), { small = true, before = 4, after = 18 }) }
    for _i, id in ipairs(Presets.ORDER) do table.insert(list, presetBlock(win, id, current == id)) end
    if Presets.hasMine(state) then table.insert(list, presetBlock(win, Presets.MINE, current == Presets.MINE)) end
    return { title = t("page.presets"), path = path("Elzevir", t("page.reading")), blocks = list }
end

return Pages
