#!/usr/bin/env bash
# Assemble une arborescence KOReader prête à copier sur la liseuse,
# exactement aux versions figées dans VERSIONS.md.
#
#   ./install.sh            # assemble dans build/device
#   ./install.sh --force    # retélécharge l'archive KOReader
#
# Sortie : build/device/applications/koreader/{plugins/{simpleui,elzevir}.koplugin
set -euo pipefail

KO_TAG="v2026.07.1"
KO_ASSET="koreader-pocketbook-${KO_TAG}.zip"
KO_SHA256="e8c97dde98678df163913233f4582bb9ae2c5876f246c397a966dde15a482fcb"
KO_URL="https://github.com/koreader/koreader/releases/download/${KO_TAG}/${KO_ASSET}"
SIMPLEUI_COMMIT="cdb3a87"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${ROOT}/build/device"
CACHE="${ROOT}/build/.cache"
SUBMODULE="${ROOT}/upstream/simpleui.koplugin"
PLUGINS="${ROOT}/koreader/plugins"

say() { printf '%s\n' "$*"; }
die() { printf 'ERREUR : %s\n' "$*" >&2; exit 1; }

# Sans initialisation le dossier existe mais il est vide : git répondrait pour le dépôt parent.
[ -e "${SUBMODULE}/.git" ] || die "sous-module absent : lancer « git submodule update --init --recursive »"

# --- 1. Vérifier que SimpleUI est bien au commit figé -------------------------
HEAD_SHA="$(git -C "$SUBMODULE" rev-parse --short=7 HEAD)"
if [ "$HEAD_SHA" != "$SIMPLEUI_COMMIT" ]; then
  die "SimpleUI est à ${HEAD_SHA}, attendu ${SIMPLEUI_COMMIT} (cf. VERSIONS.md)
       → git -C upstream/simpleui.koplugin checkout ${SIMPLEUI_COMMIT}"
fi
say "✓ SimpleUI ${SIMPLEUI_COMMIT}"

# --- 2. Récupérer et vérifier l'archive KOReader ------------------------------
mkdir -p "$CACHE"
ZIP="${CACHE}/${KO_ASSET}"
if [ "${1:-}" = "--force" ] || [ ! -f "$ZIP" ]; then
  say "↓ téléchargement de KOReader ${KO_TAG} (38 Mo)…"
  curl -fsSL --retry 3 -o "${ZIP}.part" "$KO_URL" || die "téléchargement impossible"
  mv "${ZIP}.part" "$ZIP"
fi
ACTUAL="$(sha256sum "$ZIP" | cut -d' ' -f1)"
[ "$ACTUAL" = "$KO_SHA256" ] || die "empreinte KOReader invalide
       attendu : ${KO_SHA256}
       obtenu  : ${ACTUAL}"
say "✓ KOReader ${KO_TAG} (sha256 vérifié)"

# --- 3. Assembler -------------------------------------------------------------
rm -rf "$OUT"
mkdir -p "$OUT"
unzip -q "$ZIP" -d "$OUT"
[ -d "${OUT}/applications/koreader" ] || die "archive inattendue : applications/koreader introuvable"

# SimpleUI depuis le fork figé (sans le .git du sous-module)
rm -rf "${OUT}/applications/koreader/plugins/simpleui.koplugin"
cp -a "$SUBMODULE" "${OUT}/applications/koreader/plugins/simpleui.koplugin"
rm -rf "${OUT}/applications/koreader/plugins/simpleui.koplugin/.git"

# Nos plugins
cp -a "${PLUGINS}"/*.koplugin "${OUT}/applications/koreader/plugins/"

# --- 4. Récapitulatif ---------------------------------------------------------
say ""
say "Arborescence prête : ${OUT}"
say "  KOReader   ${KO_TAG}"
say "  SimpleUI   ${SIMPLEUI_COMMIT} (fork nox-321)"
say "  Plugins    $(cd "${PLUGINS}" && ls -1d *.koplugin 2>/dev/null | tr '\n' ' ')"
say ""
say "Copier le CONTENU de ${OUT}/ sur la racine de la liseuse (fusion), puis :"
say "  1. vérifier que le menu Outils contient « Elzevir », et retirer les anciens patchs s'il le propose"
say "  2. tester un tap en haut de page (menu) AVANT de lire"
say "  3. éjecter proprement le périphérique"
