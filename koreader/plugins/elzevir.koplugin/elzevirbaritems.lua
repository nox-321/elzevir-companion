--[[
Éléments des barres de lecture (`elzevirbars.lua`) : ce que chacun affiche, et la place qu'il prend.
Les nombres sont ceux de la barre d'état de KOReader : libellés de page, passages non linéaires masqués.
]]

local datetime = require("datetime")

local t = require("elzevirlang").t

local WIFI_ICON = "\u{ECA8}" -- celle de la barre d'état de KOReader
local WIFI_MAX_AGE_S = 30

local Items = {}

--- Ordre du menu, et ordre d'affichage dans une même position.
Items.ORDER = {
    "title", "chapter", "author", "clock", "wifi", "battery", "page", "percent", "chapter_pages", "time_left",
}

-- Seuls ces textes sont raccourcis quand la place manque.
Items.SHRINKABLE = { title = true, chapter = true, author = true }

-- Peuvent changer sans que la page change.
Items.TIMED = { clock = true, wifi = true, battery = true }

-- Page, nombre de pages, et numéro du passage non linéaire (0 : le livre lui-même).
local function position(ui)
    local document, page = ui.document, ui:getCurrentPage()
    if document:hasHiddenFlows() then
        local flow = document:getPageFlow(page)
        return document:getPageNumberInFlow(page), document:getTotalPagesInFlow(flow), flow
    end
    return page, document:getPageCount(), 0
end

--- Part du livre lue, de 0 à 1.
function Items.progress(ui)
    local page, pages = position(ui)
    return pages > 0 and math.min(1, page / pages) or 0
end

--- Débuts de chapitre, de 0 à 1.
function Items.chapterMarks(ui)
    local marks, document = {}, ui.document
    local _page, pages, flow = position(ui)
    local hidden_flows = document:hasHiddenFlows()
    for _i, page in ipairs(ui.toc:getTocTicksFlattened()) do
        if not hidden_flows then
            table.insert(marks, page / pages)
        elseif document:getPageFlow(page) == flow then
            table.insert(marks, document:getPageNumberInFlow(page) / pages)
        end
    end
    return marks
end

local wifi_on, wifi_checked_at

--- Le Wi-Fi a changé d'état : ne pas attendre.
function Items.forgetWifi()
    wifi_checked_at = nil
end

local function isWifiOn()
    local now = os.time()
    if not wifi_checked_at or now < wifi_checked_at or now - wifi_checked_at >= WIFI_MAX_AGE_S then
        wifi_on = require("ui/network/manager"):isWifiOn()
        wifi_checked_at = now
    end
    return wifi_on
end

local TEXTS = {
    title = function(ui)
        local props = ui.doc_props or {}
        return props.display_title or props.title
    end,
    author = function(ui)
        return ((ui.doc_props or {}).authors or ""):gsub("\n", ", ")
    end,
    chapter = function(ui) return ui.toc:getTocTitleByPage(ui:getCurrentPage()) end,
    clock = function() return datetime.secondsToHour(os.time(), G_reader_settings:isTrue("twelve_hour_clock")) end,
    wifi = function() return isWifiOn() and WIFI_ICON or nil end,
    battery = function()
        local Device = require("device")
        if not Device:hasBattery() then return end
        local power = Device:getPowerDevice()
        local level = power:getCapacity()
        return power:getBatterySymbol(power:isCharged(), power:isCharging(), level) .. level .. "%"
    end,
    page = function(ui)
        if ui.pagemap and ui.pagemap:wantsPageLabels() then
            return ("%s / %s"):format(ui.pagemap:getCurrentPageLabel(true), ui.pagemap:getLastPageLabel(true))
        end
        local page, pages, flow = position(ui)
        return (flow == 0 and "%d / %d" or "[%d / %d]"):format(page, pages)
    end,
    percent = function(ui) return t("bars.percent", { percent = ("%.0f"):format(Items.progress(ui) * 100) }) end,
    chapter_pages = function(ui)
        local page = ui:getCurrentPage()
        return t("bars.pagesLeft", { count = ui.toc:getChapterPagesLeft(page) or ui.document:getTotalPagesLeft(page) })
    end,
    time_left = function(ui, options)
        if not ui.statistics then return end
        local page = ui:getCurrentPage()
        local pages = options.time_scope == "chapter" and ui.toc:getChapterPagesLeft(page, true)
            or ui.document:getTotalPagesLeft(page)
        local duration = ui.statistics:getTimeForPages(pages)
        return duration and t("bars.timeLeft", { duration = duration })
    end,
}

-- Livre inventé des aperçus.
local SAMPLES = {
    title = function() return t("sample.title") end,
    author = function() return t("sample.author") end,
    chapter = function() return t("sample.chapter") end,
    clock = TEXTS.clock,
    wifi = function() return WIFI_ICON end,
    battery = TEXTS.battery,
    page = function() return "87 / 214" end,
    percent = function() return t("bars.percent", { percent = 41 }) end,
    chapter_pages = function() return t("bars.pagesLeft", { count = 12 }) end,
    time_left = function(options)
        local format = G_reader_settings:readSetting("duration_format", "classic")
        local seconds = options.time_scope == "chapter" and 9 * 60 or 194 * 60
        return t("bars.timeLeft", { duration = datetime.secondsToClockDuration(format, seconds, true) })
    end,
}

--- Texte d'un élément dans un aperçu, sans livre ouvert.
function Items.sample(id, options)
    return SAMPLES[id](options)
end

--- Part lue et repères des chapitres d'un aperçu.
function Items.sampleProgress()
    return 0.41, { 0, 0.11, 0.2, 0.33, 0.45, 0.57, 0.66, 0.8, 0.91 }
end

--- Texte d'un élément pour la page affichée ; nil s'il n'y a rien à montrer.
function Items.text(id, ui, options)
    local text = TEXTS[id](ui, options)
    return text and text ~= "" and text or nil
end

--- Mise en place

--- Largeurs accordées aux trois groupes. Le centre reste au milieu de l'écran ; les côtés ont au moins un tiers
--- de la place s'ils en ont besoin.
function Items.share(left, center, right, total, gap)
    if center == 0 then
        if left > 0 and right > 0 and left + right + gap > total then
            local half = math.floor((total - gap) / 2)
            if left <= half then
                right = total - gap - left
            elseif right <= half then
                left = total - gap - right
            else
                left, right = half, half
            end
        end
        return math.min(left, total), 0, math.min(right, total)
    end
    local side = math.min(math.max(left, right), math.floor(total / 3))
    if side > 0 then side = side + gap end
    center = math.min(center, total - 2 * side)
    local room = math.max(0, math.floor((total - center) / 2) - gap)
    return math.min(left, room), center, math.min(right, room)
end

--- Largeurs de chaque élément d'un groupe pour tenir dans `max` ; 0 : pas affiché. Les titres se partagent ce que
--- les autres laissent ; s'il n'y a pas assez pour eux, puis pour les autres, les derniers cèdent la place.
function Items.fit(items, max, gap)
    local widths, shrinkable, room = {}, {}, max + gap
    for i, item in ipairs(items) do
        if item.shrinkable then table.insert(shrinkable, i) else
            widths[i] = item.width + gap <= room and item.width or 0
            if widths[i] > 0 then room = room - widths[i] - gap end
        end
    end
    -- Du plus court au plus long : ce qu'un titre court n'utilise pas profite aux suivants.
    table.sort(shrinkable, function(a, b) return items[a].width < items[b].width end)
    for rank, i in ipairs(shrinkable) do
        local width = math.min(items[i].width, math.floor(room / (#shrinkable - rank + 1)) - gap)
        widths[i] = (width == items[i].width or width >= 4 * gap) and width or 0
        if widths[i] > 0 then room = room - widths[i] - gap end
    end
    return widths
end

return Items
