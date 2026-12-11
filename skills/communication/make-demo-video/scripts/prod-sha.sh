#!/usr/bin/env bash
# Version EN PRODUCTION d'un dépôt Sherpas : ce que les collègues voient en ligne ou ont installé, jamais la tête de dev.
# Usage : prod-sha.sh <front-repo>|<bo-repo>|overlord|mimic <clone local>
#   front    = commit du tag de la release prod-<n> / prod-<n>-hotfix la plus récente (gh release list ne rend pas le commit,
#              d'où git rev-parse sur le tag ; une release hors prod ne doit pas détourner la version capturée).
#   BO       = SHA imprimé par la garde du dernier run prod vert de deploy.yml (ni tag ni label en ligne).
#   overlord = commit de la release vX.Y.Z la plus récente : la seule chose que son installeur et ses mises à jour installent.
#   mimic    = commit de la release mimic-vX.Y.Z ou proxyd-vX.Y.Z la plus récente (passerelle et app Mimic, versions liées).
# Sort un SHA de 40 caractères, ou 1 (l'appelant explique quoi faire).
set -uo pipefail
name=$1 repo=${2:?clone local du dépôt}

release_sha() { # motif des tags -> commit de la plus récente des releases publiées (pas brouillon) dont le tag le suit
  local tag
  tag=$(gh release list -R "<org>/$name" --limit 30 --json tagName,isDraft \
    -q "first(.[]|select((.isDraft|not) and (.tagName|test(\"$1\"))))|.tagName") || exit 1
  [ -n "$tag" ] || exit 1
  git -C "$repo" fetch -q --tags origin || exit 1 # un tag prod-<n>-hotfix peut viser un commit hors dev
  git -C "$repo" rev-parse --verify -q "$tag^{commit}"
}

case "$name" in
  <front-repo>) release_sha '^prod-[0-9]+(-hotfix)?$' ;;
  overlord) release_sha '^v[0-9]+\\.[0-9]+\\.[0-9]+$' ;;
  mimic) release_sha '^(mimic|proxyd)-v[0-9]+\\.[0-9]+\\.[0-9]+$' ;;
  <bo-repo>)
    run=$(gh run list -R "<org>/$name" --workflow deploy.yml --limit 30 --json databaseId,event,conclusion \
      -q 'first(.[]|select(.event=="workflow_dispatch" and .conclusion=="success"))|.databaseId') || exit 1
    [[ "$run" =~ ^[0-9]+$ ]] || exit 1
    log=$(gh run view -R "<org>/$name" "$run" --log) || exit 1 # sortie lue d'abord : `grep -m1` dans un tube + pipefail tue gh (141)
    grep -m1 -o 'Commit [0-9a-f]\{40\} is on dev' <<<"$log" | cut -d' ' -f2 ;;
  *) echo "dépôt inconnu : $name" >&2; exit 1 ;;
esac
