#!/usr/bin/env bash
#
# Contrôle connecté après une MEP API ou front : un compte de test se connecte à l'environnement
# livré et lit, sans rien écrire, les routes que les familles appellent en premier (calendrier privé
# d'un professeur, tunnel de paiement). La première route qui ne répond pas en 2xx (3xx accepté pour
# le front, qui redirige) arrête le contrôle : la release n'est pas annoncée.
#
# Aucun achat, aucune écriture : un POST de connexion (une session de plus pour le compte de test),
# puis des GET. Ajouter ici un POST, un PUT, un PATCH ou un DELETE est interdit.
#
# Usage :
#   scripts/controle-connecte.sh <url-api> [<url-front>]     # ex. https://api.sherpas.com
#
# Environnement (jamais dans le chat, jamais écrit dans un fichier) :
#   CONTROLE_USERNAME        e-mail du compte de test
#   CONTROLE_PASSWORD        son mot de passe, exporté par l'appelant depuis son gestionnaire de secrets
#   CONTROLE_ANNOUNCE_ID     annonce publique d'un professeur de test
#   CONTROLE_CHAT_ROOM_ID    conversation du compte de test avec ce professeur
#
# Une panne réseau (curl sans réponse) sort le code 000 et arrête le contrôle comme un 5xx.
#
# Sortie : 0 tout répond ; 1 une route répond hors 2xx (ARRÊT, la ligne dit laquelle) ;
# 2 configuration absente (la demander à la pilote) ; 3 connexion refusée.

set -uo pipefail

[ $# -ge 1 ] || { echo "usage : $0 <url-api> [<url-front>]" >&2; exit 64; }
api="${1%/}"
case "$api" in
  https://*|http://127.0.0.1:*|http://localhost:*) ;;
  *) echo "URL API refusée : https obligatoire, les identifiants partent sur cette URL" >&2; exit 64 ;;
esac
front="${2:-}"; front="${front%/}"

missing=()
for name in CONTROLE_USERNAME CONTROLE_PASSWORD CONTROLE_ANNOUNCE_ID CONTROLE_CHAT_ROOM_ID; do
  [ -n "${!name:-}" ] || missing+=("$name")
done
if [ "${#missing[@]}" -gt 0 ]; then
  echo "CONFIG ABSENTE : ${missing[*]} — demander le compte de test à la pilote (jamais dans le chat)" >&2
  exit 2
fi

for name in CONTROLE_ANNOUNCE_ID CONTROLE_CHAT_ROOM_ID; do
  [[ "${!name}" =~ ^[0-9]+$ ]] || { echo "CONFIG INVALIDE : $name doit être un entier" >&2; exit 2; }
done

umask 077
jar="$(mktemp)"
trap 'rm -f "$jar"' EXIT

status() { curl -sS -o /dev/null -w '%{http_code}' -m 30 -b "$jar" -c "$jar" "$@" 2>/dev/null; }

code="$(printf '%s' "$CONTROLE_PASSWORD" | status -X POST "$api/auth/public/login" \
  --data-urlencode "username=$CONTROLE_USERNAME" --data-urlencode "password@-")"
if [ "$code" != 201 ]; then
  echo "CONNEXION REFUSÉE : POST /auth/public/login → $code (identifiants du compte de test, ou connexion cassée)" >&2
  exit 3
fi
echo "  ok   POST /auth/public/login → $code"

routes=(
  "/auth/private/get-authenticated-user-infos"
  "/calendar/private/get-calendar/$CONTROLE_ANNOUNCE_ID/30/plan-trial-course"
  "/calendar/private/get-calendar/$CONTROLE_ANNOUNCE_ID/60/plan-regular-course"
  "/subscription-funnel/private/init-sie-funnel?chatRoomId=$CONTROLE_CHAT_ROOM_ID"
  "/subscription-funnel/private/init-sre-funnel?chatRoomId=$CONTROLE_CHAT_ROOM_ID"
  "/payment-method/private/get-credit-cards"
)
for route in "${routes[@]}"; do
  code="$(status "$api$route")"
  case "$code" in
    2??) echo "  ok   GET $route → $code" ;;
    *) echo "ARRÊT : GET ${route%%\?*} → $code" >&2; exit 1 ;;
  esac
done

if [ -n "$front" ]; then
  code="$(status "$front/")"
  case "$code" in
    2??|3??) echo "  ok   GET $front/ → $code" ;;
    *) echo "ARRÊT : GET $front/ → $code" >&2; exit 1 ;;
  esac
fi
echo "Contrôle connecté OK."
