-- Tests de l'envoi des livres : sens des réponses, enchaînement, arrêt. Depuis koreader : luajit tests/upload_test.lua
package.path = "plugins/elzevir.koplugin/?.lua;" .. package.path

-- Fausses tâches : le test donne lui-même leur résultat.
local pending, task, cancelled
package.loaded["elzevirtask"] = {
    run = function(func, callback)
        pending, task = callback, func
        return function() pending, cancelled = nil, true end
    end,
}
local sent
package.loaded["elzevirnet"] = {
    basicAuth = function() end,
    upload = function(_url, _file, _headers, fields) sent = fields or {} return 201, { status = "added" }, {} end,
}
local Upload = require("elzevirupload")

local failures = 0
local function check(label, condition)
    if not condition then
        failures = failures + 1
        print("ÉCHEC : " .. label)
    end
end

--- Sens des réponses

local function outcome(code, status) return Upload.outcome({ code = code, data = status and { status = status } }) end
check("ajouté", outcome(201, "added") == "added")
check("présent", outcome(200, "present") == "present")
check("supprimé", outcome(409, "removed") == "removed")
check("sorti de la corbeille", outcome(200, "restored") == "restored" and outcome(201, "restored") == "stop")
check("409 sans statut", outcome(409) == "failed")
for _, code in ipairs{ 400, 413, 415, 422, 500, 507 } do check(code .. " : ce livre seulement", outcome(code) == "failed") end
for _, code in ipairs{ 401, 403, 404, 429, 502, 503, 504 } do check(code .. " : arrêt", outcome(code) == "stop") end
check("sans réponse : arrêt", outcome(nil) == "stop" and Upload.outcome(nil) == "stop")
check("page d'un portail Wi-Fi : arrêt", outcome(200) == "stop" and outcome(200, "added") == "stop")
check("fichier illisible : ce livre seulement", Upload.outcome({ unreadable = true }) == "failed")

--- Enchaînement

local files = { { name = "a.epub", path = "/absent" }, { name = "b.epub", path = "/absent" }, { name = "c.epub" }, { name = "d.epub" } }
local shown, report, count
local function start()
    shown, report, count, cancelled = {}, nil, 0, false
    return Upload.start(files, { address = "" }, function(i, file) table.insert(shown, i .. file.name:match("^[^.]+")) end, function(result)
        report, count = result, count + 1
    end)
end
local function answer(code, status) pending({ code = code, data = status and { status = status } }) end

local cancel = start()
check("un seul à la fois", #shown == 1)
answer(201, "added") answer(422) answer(200, "present") answer(409, "removed")
check("tous essayés", table.concat(shown, " ") == "1a 2b 3c 4d")
check("bilan", report and report.added == 1 and report.present == 1 and report.removed == 1 and #report.failed == 1
    and report.failed[1].file.name == "b.epub" and report.left == 0 and not report.stopped)
cancel()
check("interrompre après la fin : sans effet", count == 1 and not cancelled and not report.interrupted)

start()
answer(201, "added") answer(429)
check("arrêt : le reste n'est pas envoyé", #shown == 2 and report.stopped and report.result.code == 429 and report.left == 3)

cancel = start()
answer(201, "added")
cancel()
check("interruption", cancelled and report.interrupted and report.added == 1 and report.left == 3 and count == 1)

--- Livres supprimés

start()
task()
check("sans demande : pas de « force »", sent.force == nil)
Upload.start({ files[1], files[2] }, { address = "" }, function() end, function(result) report = result end, true)
task()
check("« force » envoyé", sent.force == "1")
answer(200, "restored") answer(201, "added")
check("bilan des livres remis", report.restored == 1 and report.added == 1 and report.removed == 0)

--- CBZ

files = { { name = "1.CBZ" }, { name = "2.cbz" }, { name = "a.epub" }, { name = "3.cbz" } }
start()
answer(415) answer(201, "added")
check("serveur antérieur aux CBZ : un seul essai, les EPUB partent", table.concat(shown, " ") == "11 3a")
check("les CBZ sont en échec, avec leur cause", report and report.added == 1 and #report.failed == 3 and not report.stopped
    and report.left == 0 and report.failed[3].file.name == "3.cbz" and report.failed[3].result.no_cbz)

start()
pending({ rar = true }) answer(422) answer(201, "added") answer(201, "added")
check("CBR ou CBZ refusé pour son contenu : ce livre seulement", #shown == 4 and report.added == 2 and #report.failed == 2
    and report.failed[1].result.rar and not report.failed[2].result.no_cbz)

local path = os.tmpname()
local function write(content)
    local file = assert(io.open(path, "wb"))
    file:write(content)
    file:close()
end
write("Rar!\26\7\0")
sent = nil
Upload.start({ { name = "x.cbz", path = path } }, { address = "" }, function() end, function() end)
check("RAR nommé .cbz : rien n'est envoyé", task().rar and sent == nil)
write("PK\3\4")
check("ZIP : envoyé", task().code == 201 and sent)
os.remove(path)

print(failures == 0 and "envoi des livres : OK" or (failures .. " échec(s)"))
os.exit(failures == 0 and 0 or 1)
