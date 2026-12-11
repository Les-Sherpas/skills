#!/usr/bin/env bash
# Vérifie que les outils locaux d'une vidéo sont là, sans rien installer. Les accès distants (recherche Slack, SendGrid) ne s'y testent pas : ils se vérifient au moment de s'en servir.
# Usage : preflight.sh                      -> une ligne par point : ok / MANQUE / option, et la commande pour corriger
#         preflight.sh install-voicestudio  -> télécharge la dernière VoiceStudio (Apple Silicon), vérifie sa signature, l'installe et l'ouvre
# Code de sortie : 0 si rien d'obligatoire ne manque, 1 sinon.
set -uo pipefail
SKILL_DIR=$(cd "$(dirname "$0")/.." && pwd)
URL=$(jq -r '.voicestudio.url' "$SKILL_DIR/config.json" 2>/dev/null || echo http://127.0.0.1:3900)
PROFILE=$(jq -r '.voicestudio.profile_name' "$SKILL_DIR/config.json" 2>/dev/null || echo le présentateur)
APP=${VOICESTUDIO_APP:-/Applications/VoiceStudio.app} # surchargeable pour tester sans toucher à l'app installée
TEAM_ID=CR8M2NTH2K # éditeur de VoiceStudio (YUPCHA SOFTWARES PRIVATE LIMITED), relevé sur la 0.5.7 notarisée

install_voicestudio() {
  [ "$(uname -m)" = arm64 ] || { echo "Mac Intel : VoiceStudio n'y fait pas tourner la voix. Il faut un Mac Apple Silicon." >&2; exit 1; }
  local dmg url tmp mnt
  url=$(curl -fsSL https://api.github.com/repos/debpalash/VoiceStudio/releases/latest \
    | jq -r '.assets[] | select(.name | test("mac-arm64\\.dmg$")) | .browser_download_url' | head -1)
  [ -n "$url" ] || { echo "DMG Apple Silicon introuvable dans la dernière version de VoiceStudio sur GitHub." >&2; exit 1; }
  tmp=$(mktemp -d); trap "rm -rf '$tmp'" EXIT # valeur figée : la variable locale n'existe plus à la sortie
  dmg="$tmp/$(basename "$url")"
  echo "Téléchargement de $(basename "$url")…"
  curl -fL --progress-bar -o "$dmg" "$url"
  mnt=$(hdiutil attach -nobrowse -readonly "$dmg" | awk -F'\t' '/\/Volumes\//{print $NF}')
  [ -d "$mnt/VoiceStudio.app" ] || { hdiutil detach "$mnt" -quiet; echo "Le DMG ne contient pas VoiceStudio.app." >&2; exit 1; }
  # Même éditeur, notarisé par Apple : sinon on n'installe pas.
  # Sorties lues d'abord : avec pipefail, `grep -q` qui s'arrête tôt ferait échouer le tube.
  local gate sig
  gate=$(spctl -a -vv "$mnt/VoiceStudio.app" 2>&1); sig=$(codesign -dv "$mnt/VoiceStudio.app" 2>&1)
  if [[ "$gate" != *"Notarized Developer ID"* || "$sig" != *"TeamIdentifier=$TEAM_ID"* ]]; then
    hdiutil detach "$mnt" -quiet
    echo "Signature inattendue : VoiceStudio n'est pas installé. Vérifie la release à la main." >&2; exit 1
  fi
  rm -rf "$APP" && cp -R "$mnt/VoiceStudio.app" "$APP" && hdiutil detach "$mnt" -quiet
  open "$APP"
  echo "VoiceStudio installé et ouvert. Attente de son API (premier lancement : jusqu'à 3 min)…"
  for _ in $(seq 1 90); do curl -fs -o /dev/null "$URL/.well-known/voicestudio-speech" && { echo "API prête sur $URL"; return 0; }; sleep 2; done
  echo "L'API ne répond pas encore sur $URL : relance preflight.sh dans une minute." >&2; return 1
}
[ "${1:-}" = install-voicestudio ] && { install_voicestudio; exit $?; }

missing=0
line() { # état point correction
  printf '%-8s %s' "$1" "$2"; [ -n "${3:-}" ] && printf '  ->  %s' "$3"; printf '\n'
  [ "$1" = MANQUE ] && missing=1; return 0
}
has() { command -v "$1" >/dev/null 2>&1; }

[ "$(uname -m)" = arm64 ] && line ok "Mac Apple Silicon" || line MANQUE "Mac Apple Silicon" "Mac Intel : la voix ne peut pas tourner sur ce Mac"
for t in ffmpeg jq; do has "$t" && line ok "$t" || line MANQUE "$t" "brew install $t"; done
node_major=$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)
[ "$node_major" -ge 20 ] && line ok "Node $node_major" || line MANQUE "Node 20+" "brew install node"
has python3.11 && line ok "Python 3.11" || line MANQUE "Python 3.11" "brew install python@3.11"
[ -d "$SKILL_DIR/node_modules/playwright" ] && line ok "Playwright" \
  || line MANQUE "Playwright" "npm install --prefix \"$SKILL_DIR\" --no-save --no-package-lock playwright@1.64.1 && npx playwright install chromium"
"$SKILL_DIR/.venv/bin/python" -c 'import faster_whisper' 2>/dev/null && line ok "faster-whisper" \
  || line MANQUE "faster-whisper" "python3.11 -m venv \"$SKILL_DIR/.venv\" && \"$SKILL_DIR/.venv/bin/pip\" install faster-whisper"

if [ ! -d "$APP" ]; then
  line MANQUE "VoiceStudio installé" "propose à l'utilisateur, puis : \"$SKILL_DIR/scripts/preflight.sh\" install-voicestudio"
elif ! curl -fs -m 5 -o /dev/null "$URL/.well-known/voicestudio-speech"; then
  line ok "VoiceStudio installé"
  line MANQUE "VoiceStudio ouvert" "open -a VoiceStudio, puis relance preflight.sh (son API met jusqu'à 1 min à démarrer)"
else
  line ok "VoiceStudio installé et ouvert ($URL)"
  curl -fs -m 10 "$URL/models" | jq -e '(.models // .)[] | select(.repo_id == "k2-fsa/OmniVoice") | .installed' >/dev/null \
    && line ok "Modèle OmniVoice" \
    || line MANQUE "Modèle OmniVoice (2,4 Go)" "curl -s -X POST $URL/models/install -H 'content-type: application/json' -d '{\"repo_id\":\"k2-fsa/OmniVoice\"}'"
  for repo in k2-fsa/OmniVoice eustlb/higgs-audio-v2-tokenizer; do
    curl -fs -m 10 "$URL/models/licenses/acceptance/$repo" | jq -e '.accepted == true or .required == false' >/dev/null \
      && line ok "Licence $repo acceptée" \
      || line MANQUE "Licence $repo" "l'utilisateur l'accepte lui-même dans le Model Catalogue de VoiceStudio (jamais à sa place)"
  done
  curl -fs -m 10 "$URL/profiles" | jq -e --arg n "$PROFILE" 'any(.[]; .name == $n)' >/dev/null \
    && line ok "Profil de voix « $PROFILE »" \
    || line MANQUE "Profil de voix « $PROFILE »" "voir SKILL.md, « Avant de commencer » (création depuis assets/voice/)"
fi

has gh && gh auth status >/dev/null 2>&1 && line ok "gh connecté (version en prod, décompte des PR)" || line option "gh connecté (copies locales, et obligatoire pour le décompte des PR d'une grosse feature)" "brew install gh && gh auth login (apps.sh install lit la version en prod via gh)"
for r in <front-repo> <bo-repo>; do
  [ -d ~/.cache/make-demo-video/$r/node_modules ] && line ok "Copie locale $r" \
    || line option "Copie locale $r (vrais écrans, version en prod)" "SHERPAS_FRONT_REPO=<clone> SHERPAS_BO_REPO=<clone> \"$SKILL_DIR/scripts/apps.sh\" install"
done
if [ -d ~/.cache/make-demo-video/overlord/web/node_modules ]; then line ok "Copie locale overlord"
elif has bun && has cargo; then line option "Copie locale overlord (son app web, dernière release)" "OVERLORD_REPO=<clone> \"$SKILL_DIR/scripts/apps.sh\" overlord-install"
else line option "bun et cargo (copie locale overlord)" "brew install oven-sh/bun/bun rustup && rustup-init -y"; fi
free=$(memory_pressure 2>/dev/null | awk -F': ' '/free percentage/{gsub("%","",$2); print $2}')
[ -n "$free" ] && { [ "$free" -ge 25 ] && line ok "Mémoire libre $free %" || line option "Mémoire libre $free %" "ferme les apps lourdes avant le rendu"; }
exit $missing
