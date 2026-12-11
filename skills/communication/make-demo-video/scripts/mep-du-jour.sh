#!/usr/bin/env bash
# Ce qui est passé en production la veille (heure de Paris), par dépôt déployé : la liste de la vidéo du jour, faite le matin.
# Usage : mep-du-jour.sh        (lancé le matin : la veille ; le lundi, du vendredi au dimanche ; jamais le jour en cours)
# Première ligne : « periode <premier jour> <jour exclu> », les bornes calculées ici, à réutiliser telles quelles (requête ops comprise).
# Puis une ligne par dépôt livré sur la période : « <dépôt> <avant> <fin> »
#   avant = la dernière mise en prod d'avant la période, fin = la dernière de la période.
#   API et front : tags `prod-<n>[-hotfix]` des releases GitHub (publiées, pas brouillon). BO : SHA d'entrée de la garde du
#   run prod vert de deploy.yml (même lecture que prod-sha.sh). Les commits de la plage :
#   gh api repos/<org>/<dépôt>/compare/<avant>...<fin>
# Aucune ligne de dépôt après la ligne `periode`, code 0 : aucune mise en prod sur la période. Une lecture GitHub qui échoue
#   ou un repère de plage qui manque sort en 1, après les lignes déjà imprimées : la liste est alors incomplète.
set -uo pipefail
export TZ=Europe/Paris # fixe la lecture de `date` et de strflocaltime : les bornes sont minuit à Paris
day=$(date +%F) # aujourd'hui : la période s'arrête à minuit, la veille au soir
from=$(jq -rn --arg day "$day" '
  (($day + "T12:00:00Z") | fromdate) as $t # midi UTC : le jour calendaire, sans effet de l heure d été
  | $t - 86400 * (if ($t | strftime("%u")) == "1" then 3 else 1 end) | strftime("%F")')
echo "periode $from $day"

pick() { # stdin : [{ref, at}] -> {avant, fin} de la période, rien si elle est sans mise en prod
  jq -c --arg from "$from" --arg day "$day" '
    sort_by(.at) | map(.d = (.at | fromdate | strflocaltime("%F"))) as $r
    | [$r[] | select(.d >= $from and .d < $day)] as $j
    | if ($j | length) == 0 then empty
      else {avant: ([$r[] | select(.d < $from)] | last | .ref), fin: ($j | last | .ref)} end'
}

bo_sha() { # id d'un run prod -> SHA d'entrée imprimé par sa garde (sortie lue d'abord : `grep -m1` dans un tube + pipefail tue gh)
  local log; log=$(gh run view -R <org>/<bo-repo> "$1" --log) || return 1
  grep -m1 -o 'Commit [0-9a-f]\{40\} is on dev' <<<"$log" | cut -d' ' -f2
}

for repo in <api-repo> <front-repo> <bo-repo>; do
  if [ "$repo" = <bo-repo> ]; then
    list=$(gh run list -R "<org>/$repo" --workflow deploy.yml --event workflow_dispatch --status success --limit 100 --json databaseId,updatedAt \
      -q '[.[] | {ref: .databaseId, at: .updatedAt}]')
  else
    list=$(gh release list -R "<org>/$repo" --limit 100 --json tagName,isDraft,publishedAt \
      -q '[.[] | select((.isDraft | not) and (.tagName | test("^prod-[0-9]+(-hotfix)?$"))) | {ref: .tagName, at: .publishedAt}]')
  fi || { echo "$repo : lecture GitHub impossible" >&2; exit 1; }
  sel=$(pick <<<"$list") || { echo "$repo : liste des mises en prod illisible" >&2; exit 1; }
  [ -n "$sel" ] || continue
  avant=$(jq -r '.avant // empty' <<<"$sel") fin=$(jq -r .fin <<<"$sel")
  [ -n "$avant" ] || { echo "$repo : aucune mise en prod avant la période parmi les 100 dernières, point de départ introuvable" >&2; exit 1; }
  if [ "$repo" = <bo-repo> ]; then
    avant=$(bo_sha "$avant") && fin=$(bo_sha "$fin") && [ -n "$avant" ] && [ -n "$fin" ] \
      || { echo "$repo : SHA du run prod introuvable dans le log de sa garde" >&2; exit 1; }
  fi
  echo "$repo $avant $fin"
done
