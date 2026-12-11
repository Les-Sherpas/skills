#!/usr/bin/env bash
#
# Préflight d'une release en production : les dépendances sont-elles là ?
#
# Une ligne par dépendance, avec le remède quand elle manque. Sortie non nulle
# dès qu'une dépendance bloquante est absente — la release ne commence pas sur un
# préflight rouge.
#
# Rien ici n'est propre à une personne : les dépôts, les environnements, le
# store de skills et les canaux sont ceux de l'organisation. Ce qui dépend de la
# machine se règle par variable d'environnement.
#
# Usage :
#   scripts/preflight.sh [api] [front] [bo]    # le périmètre ; sans argument, les trois
#   AWS_PROFILE=<profil en lecture> scripts/preflight.sh api    # si la chaîne
#       d'identifiants par défaut réclame un MFA interactif
#   SKILLS_STORES="/un/store /un/autre" scripts/preflight.sh
#
# Sans -e : on veut aller au bout et tout rapporter, pas s'arrêter au premier échec.

set -uo pipefail

ORG=Les-Sherpas
AWS_REGION=eu-west-3
SKILLS_STORES="${SKILLS_STORES:-$HOME/.agents/skills}"
COMPANION_SKILLS=(post-deploy-changelog)

# Une app = son dépôt, et l'environnement EB où lire son SHA en ligne. Le BO publie sur S3
# et se prouve par son run : il ne demande pas AWS.
APPS=("$@")
[ "${#APPS[@]}" -eq 0 ] && APPS=(api front bo)
REPOS=()
EB_ENVS=()
for app in "${APPS[@]}"; do
  case "$app" in
    api) REPOS+=(<api-repo>) EB_ENVS+=(prod-<api-env>-v2) ;;
    front) REPOS+=(<front-repo>) EB_ENVS+=(prod-<front-env>) ;;
    bo) REPOS+=(<bo-repo>) ;;
    *) printf 'app inconnue : %s (api, front ou bo)\n' "$app" >&2; exit 2 ;;
  esac
done

fail=0
ok() { printf '  OK   %s\n' "$1"; }
warn() { printf '  WARN %s\n       → %s\n' "$1" "$2"; }
bad() { printf '  FAIL %s\n       → %s\n' "$1" "$2"; fail=1; }
info() { printf '  ·    %s\n' "$1"; }
section() { printf '\n%s\n' "$1"; }

section "Outils (périmètre : ${APPS[*]})"
bins=(gh)
[ "${#EB_ENVS[@]}" -gt 0 ] && bins+=(aws)
for bin in "${bins[@]}"; do
  if command -v "$bin" >/dev/null 2>&1; then
    ok "$bin présent ($(command -v "$bin"))"
  else
    bad "$bin absent" "installer $bin, puis relancer ce préflight"
  fi
done
if command -v git >/dev/null 2>&1; then
  info "git présent — utile seulement pour lancer la garde du dépôt à blanc"
else
  info "git absent — sans clone local, la garde du dépôt s'exécute de toute façon dans le run"
fi

section "GitHub (dispatch des workflows)"
if gh auth status >/dev/null 2>&1; then
  ok "gh authentifié ($(gh api user --jq .login 2>/dev/null || echo 'compte inconnu'))"
else
  bad "gh non authentifié" "gh auth login"
fi
for repo in "${REPOS[@]}"; do
  if gh api "repos/$ORG/$repo" --jq .full_name >/dev/null 2>&1; then
    ok "accès à $ORG/$repo"
  else
    bad "accès refusé à $ORG/$repo" "vérifier le compte actif (gh auth status) et l'accès au dépôt"
  fi
done

if [ "${#EB_ENVS[@]}" -gt 0 ]; then
  section "AWS (lecture du SHA en ligne)"
  for env_name in "${EB_ENVS[@]}"; do
    out="$(aws elasticbeanstalk describe-environments --region "$AWS_REGION" \
      --environment-names "$env_name" --no-include-deleted \
      --query 'Environments[0].[Status,VersionLabel]' --output text 2>&1 </dev/null)" && {
      ok "$env_name : $(printf '%s' "$out" | tr '\t' ' ')"
      continue
    }
    bad "$env_name illisible" "aucun identifiant AWS en lecture utilisable ($(printf '%s' "$out" | tr -s '[:space:]' ' ')) — AWS_PROFILE=<profil en lecture>"
  done
fi

case " ${APPS[*]} " in
  *" api "*|*" front "*)
    section "Contrôle connecté (compte de test, phase 5 bis)"
    absent=()
    for name in CONTROLE_USERNAME CONTROLE_PASSWORD CONTROLE_ANNOUNCE_ID CONTROLE_CHAT_ROOM_ID; do
      [ -n "${!name:-}" ] || absent+=("$name")
    done
    for name in CONTROLE_ANNOUNCE_ID CONTROLE_CHAT_ROOM_ID; do
      [ -z "${!name:-}" ] || [[ "${!name}" =~ ^[0-9]+$ ]] || absent+=("$name (entier attendu)")
    done
    if [ "${#absent[@]}" -eq 0 ]; then
      ok "compte de test configuré"
    else
      bad "variables absentes : ${absent[*]}" "demander le compte de test à la pilote (jamais dans le chat), l'exporter, puis relancer : sans lui, la phase 5 bis ne peut pas passer"
    fi
    ;;
esac

case " ${APPS[*]} " in
  *" front "*)
    section "Contrat front → API (champs envoyés que l'API en ligne ne connaît pas)"
    live_sha() {
      aws elasticbeanstalk describe-environments --region "$AWS_REGION" --environment-names "$1" \
        --no-include-deleted --query 'Environments[0].VersionLabel' --output text </dev/null 2>/dev/null |
        sed -nE 's/.*-([0-9a-f]{40})-.*/\1/p'
    }
    api_live="$(live_sha prod-<api-env>-v2)" front_live="$(live_sha prod-<front-env>)"
    if [ -z "$api_live" ] || [ -z "$front_live" ]; then
      bad "SHA en ligne de l'API ou du front illisible" "AWS_PROFILE=<profil en lecture>, puis relancer"
    else
      out="$("$(dirname "$0")/contrat-front-api.sh" "$api_live" "$front_live" dev 2>&1)"
      code=$?
      what="$(printf '%s\n' "$out" | awk -F'\t' '{printf "%s (%s, envoyé par %s) ", $1, $2, $3}')"
      case "$code: ${APPS[*]} " in
        0:*) ok "aucun champ du front absent de l'API en ligne" ;;
        1:*" api "*) warn "le front envoie des champs que seule l'API à livrer connaît : $what" \
          "livrer l'API AVANT le front, et la vérifier en ligne avant de dispatcher le front" ;;
        1:*) bad "le front envoie des champs absents de l'API en ligne : $what" \
          "livrer d'abord l'API qui les porte (api dans le périmètre), ou retirer ces champs du front" ;;
        *) bad "contrat illisible (code $code : $out)" \
          "vérifier gh auth status ; plage tronquée : comparer les DTO et les corps à la main avec un clone" ;;
      esac
    fi
    ;;
esac

section "Skills compagnons"
for COMPANION_SKILL in "${COMPANION_SKILLS[@]}"; do
  found=""
  for store in $SKILLS_STORES; do
    if [ -f "$store/$COMPANION_SKILL/SKILL.md" ]; then
      found="$store"
      break
    fi
  done
  if [ -n "$found" ]; then
    ok "$COMPANION_SKILL présent ($found)"
  else
    warn "$COMPANION_SKILL introuvable dans : $SKILLS_STORES" "gh auth setup-git && npx -y skills@latest add https://github.com/<org>/agent-skills.git --skill $COMPANION_SKILL -g --yes --agent universal (le vrai test reste de pouvoir le charger)"
  fi
done

if [ "$fail" -eq 0 ]; then
  printf '\nPréflight OK.\n'
else
  printf '\nDépendances manquantes : corriger chaque FAIL avant de commencer.\n'
fi
exit "$fail"
