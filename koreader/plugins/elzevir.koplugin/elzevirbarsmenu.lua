--[[
Menus « Barre d'état du haut » et « Barre d'état du bas ». Chaque réglage s'applique aussitôt au livre ouvert.
]]

local ConfirmBox = require("ui/widget/confirmbox")
local SpinWidget = require("ui/widget/spinwidget")
local UIManager = require("ui/uimanager")

local Bars = require("elzevirbars")
local Items = require("elzevirbaritems")
local Patches = require("elzevirpatches")
local t = require("elzevirlang").t

local ITEM_LABELS = {
    title = "bars.title", chapter = "bars.chapter", author = "bars.author", clock = "bars.clock", wifi = "bars.wifi",
    battery = "bars.battery", page = "bars.page", percent = "bars.percentItem", chapter_pages = "bars.chapterPages",
    time_left = "bars.timeLeftItem",
}
local ITEM_HELP = { wifi = "bars.wifiHelp", time_left = "bars.timeLeftHelp" }
local POSITION_NAMES = { left = "bars.left", center = "bars.center", right = "bars.right" }
local POSITION_CHOICES = { left = "bars.toLeft", center = "bars.toCenter", right = "bars.toRight" }

local TAP_CHOICES = { settings = "bars.tapSettings", next = "bars.tapNext", none = "bars.tapNone" }

local BarsMenu = {}

--- Action proposée dans les gestes de KOReader.
function BarsMenu.registerAction()
    require("dispatcher"):registerAction("elzevir_toggle_bars", {
        category = "none",
        event = "ElzevirToggleBars",
        title = t("bars.toggle"),
        reader = true,
    })
end

--- Menu d'une barre. `bars` : celles du livre ouvert, ou nil. `onOldPatch` : appelé si l'ancien patch agit encore.
function BarsMenu.build(state, bars, side, onOldPatch)
    local function options() return Bars.options(state, side) end
    local function set(name, value) Bars.set(state, bars, side, name, value) end

    local function toggle(name, label, help)
        return {
            text = t(label),
            checked_func = function() return options()[name] end,
            help_text = help and t(help),
            keep_menu_open = true,
            callback = function() set(name, not options()[name]) end,
        }
    end

    local function number(name, label, param, min, max, hold_step, help)
        local function text() return t(label, { [param] = options()[name] }) end
        return {
            text_func = text,
            keep_menu_open = true,
            callback = function(menu)
                UIManager:show(SpinWidget:new{
                    title_text = t(side == "top" and "menu.topbar" or "menu.bottombar"),
                    info_text = help and t(help),
                    value = options()[name],
                    value_min = min,
                    value_max = max,
                    value_hold_step = hold_step,
                    precision = "%d",
                    keep_shown_on_apply = true, -- le livre suit derrière la fenêtre
                    callback = function(spin)
                        set(name, spin.value)
                        if menu then menu:updateItems() end
                    end,
                })
            end,
        }
    end

    local function item(id)
        local function place(position)
            local items = options().items
            items[id] = position
            set("items", items)
        end
        local choices = { {
            text = t("bars.hide"),
            radio = true,
            checked_func = function() return not options().items[id] end,
            keep_menu_open = true,
            callback = function() place(false) end,
        } }
        for _i, position in ipairs(Bars.POSITIONS) do
            table.insert(choices, {
                text = t(POSITION_CHOICES[position]),
                radio = true,
                checked_func = function() return options().items[id] == position end,
                keep_menu_open = true,
                callback = function() place(position) end,
            })
        end
        if id == "time_left" then
            choices[#choices].separator = true
            for _i, scope in ipairs{ "chapter", "book" } do
                table.insert(choices, {
                    text = t(scope == "chapter" and "bars.scopeChapter" or "bars.scopeBook"),
                    radio = true,
                    checked_func = function() return options().time_scope == scope end,
                    keep_menu_open = true,
                    callback = function() set("time_scope", scope) end,
                })
            end
        end
        return {
            text_func = function()
                local position = options().items[id]
                return t("bars.item", { item = t(ITEM_LABELS[id]), position = t(POSITION_NAMES[position] or "bars.off") })
            end,
            help_text = ITEM_HELP[id] and t(ITEM_HELP[id]),
            sub_item_table = choices,
        }
    end

    local function bottomTap()
        local choices = {}
        for _i, tap in ipairs(Bars.BOTTOM_TAPS) do
            table.insert(choices, {
                text = t(TAP_CHOICES[tap]),
                radio = true,
                checked_func = function() return options().tap == tap end,
                help_text = tap == "none" and t("bars.tapNoneHelp") or nil,
                keep_menu_open = true,
                callback = function() set("tap", tap) end,
            })
        end
        return {
            text_func = function() return t("bars.tapBottom", { action = t(TAP_CHOICES[options().tap]) }) end,
            sub_item_table = choices,
        }
    end

    local items = {}
    for _i, id in ipairs(Items.ORDER) do table.insert(items, item(id)) end

    local entries = {
        {
            text = t("bars.show"),
            checked_func = function() return Bars.isEnabled(state, side) end,
            keep_menu_open = true,
            callback = function()
                set("enabled", not Bars.isEnabled(state, side))
                if side == "top" and Patches.isRunning("topbar") then onOldPatch() end
            end,
        },
        { text = t("bars.items"), sub_item_table = items },
        number("margin", side == "top" and "bars.marginTop" or "bars.marginBottom", "pixels", 0, Bars.MAX_MARGIN, 10,
            "bars.marginHelp"),
        number("size", "bars.size", "size", Bars.MIN_SIZE, Bars.MAX_SIZE, 2),
        toggle("separator", "bars.separator"),
    }
    if side == "bottom" then table.insert(entries, toggle("progress", "bars.progress", "bars.progressHelp")) end
    table.insert(entries, side == "top" and toggle("tap", "bars.tapTop", "bars.gestureHelp") or bottomTap())
    if side == "bottom" then table.insert(entries, toggle("hold", "bars.hold", "bars.gestureHelp")) end
    table.insert(entries, toggle("images", "bars.images", side == "top" and "bars.imagesTopHelp" or "bars.imagesBottomHelp"))
    entries[#entries].separator = true
    table.insert(entries, {
        text = t("bars.native"),
        enabled_func = function() return Bars.isEnabled(state, "top") or Bars.isEnabled(state, "bottom") end,
        keep_menu_open = true,
        callback = function(menu)
            UIManager:show(ConfirmBox:new{
                text = t("bars.nativeConfirm"),
                cancel_text = t("button.cancel"),
                ok_text = t("button.continue"),
                ok_callback = function()
                    Bars.useNative(state, bars)
                    if menu then menu:updateItems() end
                end,
            })
        end,
    })

    return {
        text = t(side == "top" and "menu.topbar" or "menu.bottombar"),
        checked_func = function() return Bars.isEnabled(state, side) end,
        sub_item_table = entries,
    }
end

return BarsMenu
