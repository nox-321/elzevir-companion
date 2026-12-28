-- Tests des pages d'envoi des livres et du bilan. Depuis koreader : luajit tests/import_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

local MB = 1024 * 1024
local asked, dialogs, uploads = nil, {}, {}
package.loaded["util"] = { getFriendlySize = tostring }
package.loaded["elzevirlang"] = { t = function(key, params) return key .. (params and params.count and ":" .. params.count or "") end }
package.loaded["elzevirnet"] = { explain = function() return "expliqué" end }
package.loaded["elzevirdialog"] = {
    confirm = function(options) asked = options end,
    show = function(options)
        options.change = function(self, changes) for key, value in pairs(changes) do self[key] = value end end
        options.close = function(self) self.closed = true end
        table.insert(dialogs, options)
        return options
    end,
}
package.loaded["elzevirupload"] = { start = function(files, _account, on_file, on_done, force)
    uploads = { files = files, on_file = on_file, on_done = on_done, force = force }
    return function() uploads.cancelled = true end
end }
package.loaded["elzevirtitles"] = { fromName = function(file) return ((file.name:match("([^/]+)$")):gsub("%.[^.]*$", "")) end }
local Import = require("elzevirimport")

local data = {}
local state = {
    readSetting = function(_, key) return data[key] end,
    saveSetting = function(_, key, value) data[key] = value end,
    delSetting = function(_, key) data[key] = nil end,
    flush = function() end,
}

-- Fenêtre simulée : les blocs restent des tables.
local sent, page, build
local selection
local win = { app = { state = state }, stack = { "home", "sync", "send" }, back = function(self) table.remove(self.stack) end }
win.blocks = {
    row = function(_, options) return options end,
    section = function(_, title) return { section = title } end,
    text = function(_, text) return { text = text } end,
    buttons = function(_, buttons) return buttons end,
}
function win:update() page = build(self, selection) end
function win:isShowing(id) return self.stack[#self.stack] == id end
function win:go(id) table.insert(self.stack, id) build = Import.removedPage self:update() end
local function open(files, removed)
    selection = { files = files, removed = removed, checked = {}, on_send = function(list, force) sent = { list = list, force = force } end }
    win.stack, build, sent, asked = { "home", "sync", "send" }, Import.page, nil, nil
    win:update()
end
local function row(title)
    for _, block in ipairs(page.blocks) do if block.title == title then return block end end
end
local function book(md5, name, size) return { md5 = md5, name = name or md5 .. ".epub", size = size or 1 } end

open({}, {})
assert(page.blocks[1].text == "import.nothing" and not page.footer and #page.blocks == 1)

-- Rien de coché d'avance ; cocher, puis envoyer.
open({ book("a", "Romans/Phare.epub"), book("b"), book("e", "e.epub", 101 * MB), book("f", "f.cbz", 300 * MB), book("g", "g.cbz", 300 * MB + 1) }, {})
assert(row("Phare").check == false and row("Phare").sub == "Romans" and not page.footer[2].tap and page.footer[2].label == "import.send:0")
assert(row("e").check == "no" and not row("e").tap and row("f").tap and not row("g").tap, "limite de chaque format")
row("Phare").tap()
row("f").tap()
row("b").tap()
row("b").tap()
assert(row("Phare").check and not row("b").check and page.footer[2].label == "import.send:2")
page.footer[2].tap()
assert(#sent.list == 2 and sent.list[1].md5 == "a" and not sent.force and #win.stack == 2 and not asked)

-- Titres et auteurs ; à défaut, le nom du fichier et son dossier. Fiches identiques : le fichier en plus.
local function card(md5, name, title, authors)
    local file = book(md5, name)
    file.title, file.authors = title, authors
    return file
end
open({ card("a", "x/1.epub", "Le Phare", "Ana Un"), card("b", "2.epub", "Seul"), card("c", "x/3.epub"),
    card("d", "4.epub", "Double", "Bob"), card("e", "y/4.cbz", "Double", "Bob") }, {})
assert(row("Le Phare").sub == "Ana Un" and row("Seul").sub == nil and row("3").sub == "x" and row("Double").sub == "Bob\n4.epub")

-- Tout cocher, sauf ce qui est trop gros ; puis tout décocher.
open({ book("a"), book("b"), book("e", "e.epub", 101 * MB) }, {})
assert(row("import.checkAll").value == "2" and row("import.checkAll").check == false)
row("a").tap()
row("import.checkAll").tap()
assert(page.footer[2].label == "import.send:2" and not selection.checked.e and row("import.uncheckAll").check == true)
row("b").tap()
assert(row("import.checkAll"), "un livre décoché : il en reste à cocher")
row("import.checkAll").tap()
row("import.uncheckAll").tap()
assert(page.footer[2].label == "import.send:0" and next(selection.checked) == nil)
open({ book("a") }, {})
assert(not row("import.checkAll"), "un seul livre : inutile")

-- Ignorer, puis réafficher.
data.inventory_last = { received = 3, absent = 2 }
open({ book("a"), book("b") }, { book("c") })
row("a").tap()
page.footer[1].tap()
assert(not row("a") and row("b") and data.ignored_books.a and data.inventory_last.absent == 1 and page.footer[2].label == "import.send:0")
assert(row("import.showIgnored").value == "1" and row("import.removedTitle").value == "1")
row("import.showIgnored").tap()
assert(data.ignored_books.a, "se confirme")
asked.on_ok()
assert(row("a") and not data.ignored_books and data.inventory_last.absent == 2 and not row("import.showIgnored"))

-- Livres supprimés : leur page, et une confirmation.
row("import.removedTitle").tap()
row("c").tap()
page.footer[2].tap()
assert(not sent and asked.ok == "import.putBack")
asked.on_ok()
assert(sent.force and sent.list[1].md5 == "c" and win.stack[#win.stack] == "sync", "les deux pages sont quittées")

-- Avancement et bilan.
local reported
Import.send({ book("a"), book("b") }, {}, function(report) reported = report end, true)
uploads.on_file(1, book("a"))
uploads.on_file(2, book("b"))
assert(#dialogs == 1 and dialogs[1].progress == 0.5 and dialogs[1].dismissable == false and uploads.force)
dialogs[1].buttons[1].callback()
assert(uploads.cancelled)
local function report(changes)
    local all = { added = 0, present = 0, restored = 0, removed = 0, left = 0, failed = {} }
    for key, value in pairs(changes) do all[key] = value end
    return all
end
uploads.on_done(report{ added = 1, interrupted = true, left = 1 })
assert(dialogs[1].closed and dialogs[2].title == "import.interrupted" and #dialogs[2].lines == 2 and reported.added == 1)
local failed = {}
for i = 1, 8 do failed[i] = { file = book("l" .. i), result = { code = 413 } } end
failed[1].result = { rar = true }
failed[2].result = { code = 400, data = { error = "Fichier abîmé" } }
local summary = Import.summary(report{ failed = failed })
assert(summary.after:find("l1\nimport.rar", 1, true) and summary.after:find("l2\nFichier abîmé", 1, true)
    and summary.after:find("l3\nimport.refusedSize", 1, true) and summary.after:find("list.more:2", 1, true) and not summary.after:find("l7", 1, true))
summary = Import.summary(report{ stopped = true, result = { code = 401 } })
assert(summary.title == "import.stopped" and summary.text == "expliqué")

print("envoi des livres : OK")
