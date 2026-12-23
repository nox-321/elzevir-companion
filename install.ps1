# Assemble une arborescence KOReader prête à copier sur la liseuse,
# exactement aux versions figées dans device/VERSIONS.md.
# Équivalent Windows de device/install.sh : garder les deux scripts en phase.
#
#   .\device\install.bat           # assemble dans build\device (double-cliquable)
#   .\device\install.bat -Force    # retélécharge l'archive KOReader
#
# Sortie : build\device\applications\koreader\{plugins\{simpleui,elzevir}.koplugin,patches\*.lua}
#
# Compatible Windows PowerShell 5.1 et PowerShell 7. Ce fichier doit rester en UTF-8 AVEC BOM :
# sans lui, PowerShell 5.1 lit les accents dans la page de codes du système.
[CmdletBinding()]
param([switch]$Force)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
# La barre de progression ralentit énormément Invoke-WebRequest sous PowerShell 5.1.
$ProgressPreference = 'SilentlyContinue'
# Le code de sortie de git est contrôlé explicitement.
$PSNativeCommandUseErrorActionPreference = $false

$KoTag = 'v2026.07.1'
$KoAsset = "koreader-pocketbook-$KoTag.zip"
$KoSha256 = 'e8c97dde98678df163913233f4582bb9ae2c5876f246c397a966dde15a482fcb'
$KoUrl = "https://github.com/koreader/koreader/releases/download/$KoTag/$KoAsset"
$SimpleUiCommit = 'cdb3a87'

$Root = Split-Path -Parent $PSScriptRoot
$Build = Join-Path $Root 'build'
$Out = Join-Path $Build 'device'
$Cache = Join-Path $Build '.cache'
$Submodule = Join-Path $Root 'device/upstream/simpleui.koplugin'
$Patches = Join-Path $Root 'device/koreader/patches'
$Plugins = Join-Path $Root 'device/koreader/plugins'

function Say([string]$Message) { Write-Host $Message }
function Die([string]$Message) {
    $Host.UI.WriteErrorLine("ERREUR : $Message")
    exit 1
}
# Toute erreur imprévue (disque plein, fichier verrouillé…) : message lisible et code 1.
trap { Die $_.Exception.Message }

function Get-Sha256([string]$Path) {
    $algo = [System.Security.Cryptography.SHA256]::Create()
    $stream = [System.IO.File]::OpenRead($Path)
    try { return ([BitConverter]::ToString($algo.ComputeHash($stream)) -replace '-', '').ToLowerInvariant() }
    finally { $stream.Dispose(); $algo.Dispose() }
}

function Remove-Tree([string]$Path) {
    if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Recurse -Force }
}

if (-not (Get-Command git -CommandType Application -ErrorAction SilentlyContinue)) {
    Die 'git introuvable : installer Git pour Windows (https://git-scm.com/download/win)'
}
# Sans initialisation le dossier existe mais il est vide : git répondrait pour le dépôt parent.
if (-not (Test-Path -LiteralPath (Join-Path $Submodule '.git'))) {
    Die 'sous-module absent : lancer « git submodule update --init --recursive »'
}

# --- 1. Vérifier que SimpleUI est bien au commit figé -------------------------
$HeadSha = "$(git -C $Submodule rev-parse --short=7 HEAD)".Trim()
if ($LASTEXITCODE -ne 0) { Die "git n'a pas pu lire le commit de SimpleUI (code $LASTEXITCODE)" }
if ($HeadSha -ne $SimpleUiCommit) {
    Die ("SimpleUI est à $HeadSha, attendu $SimpleUiCommit (cf. device/VERSIONS.md)`n" +
        "       → git -C device/upstream/simpleui.koplugin checkout $SimpleUiCommit")
}
Say "✓ SimpleUI $SimpleUiCommit"

# --- 2. Récupérer et vérifier l'archive KOReader ------------------------------
New-Item -ItemType Directory -Force -Path $Cache | Out-Null
$Zip = Join-Path $Cache $KoAsset
if ($Force -or -not (Test-Path -LiteralPath $Zip)) {
    Say "↓ téléchargement de KOReader $KoTag (38 Mo)…"
    # PowerShell 5.1 ne propose pas toujours TLS 1.2, exigé par GitHub.
    [Net.ServicePointManager]::SecurityProtocol =
        [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $Part = "$Zip.part"
    for ($try = 1; ; $try++) {
        try {
            Invoke-WebRequest -Uri $KoUrl -OutFile $Part -UseBasicParsing
            break
        } catch {
            if ($try -gt 3) { Die "téléchargement impossible`n       $($_.Exception.Message)" }
            Start-Sleep -Seconds $try
        }
    }
    Move-Item -LiteralPath $Part -Destination $Zip -Force
}
$Actual = Get-Sha256 $Zip
if ($Actual -ne $KoSha256) {
    Die ("empreinte KOReader invalide`n" +
        "       attendu : $KoSha256`n" +
        "       obtenu  : $Actual")
}
Say "✓ KOReader $KoTag (sha256 vérifié)"

# --- 3. Assembler -------------------------------------------------------------
Remove-Tree $Out
New-Item -ItemType Directory -Force -Path $Out | Out-Null
# Plus rapide qu'Expand-Archive, surtout sous 5.1.
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::ExtractToDirectory($Zip, $Out)
$Ko = Join-Path $Out 'applications/koreader'
if (-not (Test-Path -LiteralPath $Ko -PathType Container)) {
    Die 'archive inattendue : applications/koreader introuvable'
}
$OutPlugins = Join-Path $Ko 'plugins'
$OutPatches = Join-Path $Ko 'patches'

# SimpleUI depuis le fork figé (sans le .git du sous-module)
$OutSimpleUi = Join-Path $OutPlugins 'simpleui.koplugin'
Remove-Tree $OutSimpleUi
Copy-Item -LiteralPath $Submodule -Destination $OutSimpleUi -Recurse -Force
Remove-Tree (Join-Path $OutSimpleUi '.git')

# Nos plugins
$PluginDirs = @(Get-ChildItem -LiteralPath $Plugins -Directory | Where-Object { $_.Name -like '*.koplugin' } | Sort-Object Name)
if ($PluginDirs.Count -eq 0) { Die "aucun plugin dans $Plugins" }
foreach ($dir in $PluginDirs) { Copy-Item -LiteralPath $dir.FullName -Destination $OutPlugins -Recurse -Force }

# Nos patches
New-Item -ItemType Directory -Force -Path $OutPatches | Out-Null
$PatchFiles = @(Get-ChildItem -LiteralPath $Patches -File | Where-Object { $_.Name -like '*.lua' } | Sort-Object Name)
if ($PatchFiles.Count -eq 0) { Die "aucun patch dans $Patches" }
foreach ($file in $PatchFiles) { Copy-Item -LiteralPath $file.FullName -Destination $OutPatches -Force }

# --- 4. Récapitulatif ---------------------------------------------------------
Say ''
Say "Arborescence prête : $Out"
Say "  KOReader   $KoTag"
Say "  SimpleUI   $SimpleUiCommit (fork nox-321)"
Say "  Plugins    $(($PluginDirs | ForEach-Object { $_.Name }) -join ' ')"
Say "  Patches    $(($PatchFiles | ForEach-Object { $_.Name }) -join ' ')"
Say ''
Say "Copier le CONTENU de $Out$([IO.Path]::DirectorySeparatorChar) sur la racine de la liseuse (fusion), puis :"
Say '  1. vérifier que applications/koreader/crash.log contient « Applying patch: ./patches/ »'
Say '  2. tester un tap en haut de page (menu) AVANT de lire'
Say '  3. éjecter proprement le périphérique'
