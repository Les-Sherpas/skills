#!/usr/bin/env bash
#
# Contrat front → API : le front qui part envoie-t-il un champ que l'API en ligne ne connaît pas ?
#
# L'API refuse tout champ inconnu d'un corps ou d'une requête (`forbidNonWhitelisted`) : un front
# qui envoie un champ encore réservé à `dev` de l'API casse la route en prod dès sa mise en ligne
# (front#5678, `promoCode` à l'inscription). Le contrôle lit, par l'API GitHub :
#   1. les champs ajoutés aux DTO de corps et de requête de l'API entre <api-en-ligne> et son `dev`
#      — les champs que la prod n'a pas encore ;
#   2. les lignes ajoutées au code du front entre <front-en-ligne> et <front-cible>.
# Un champ du (1) cité dans le (2) est un échec : livrer d'abord l'API qui le porte.
#
# Usage : scripts/contrat-front-api.sh <api-en-ligne-sha> <front-en-ligne-sha> [front-cible, défaut dev]
# Sortie : 0 aucun champ en cause ; 1 un champ au moins, une ligne `CHAMP\tDTO\tFICHIER FRONT` chacun ;
# 2 usage ou lecture GitHub impossible.
#
# shortcut: le rapprochement se fait par nom de champ, pas par route. Un nom déjà accepté ailleurs
# par la prod mais nouveau sur ce DTO-ci passe s'il n'est ajouté à aucun autre ; un nom repris par
# le front comme clé pour autre chose (déstructuration, type local) échoue à tort : le dire, livrer
# l'API d'abord ou passer outre en connaissance de cause. Passer au schéma OpenAPI par route quand
# l'API publiera le sien (<front-repo>#5754).

set -uo pipefail

ORG=Les-Sherpas
[ "$#" -ge 2 ] || { sed -n '13,15p' "$0" >&2; exit 2; }
api_live="$1" front_live="$2" front_target="${3:-dev}"

# Fichiers d'une plage, chacun passé à <filtre>. La comparaison rend 300 fichiers au plus et omet le
# diff d'un gros fichier : une plage incomplète est illisible (sortie 2), jamais lue comme vide.
compare_files() { # <dépôt> <base> <tête> <sélection des fichiers> <filtre d'un fichier>
  gh api "repos/$ORG/$1/compare/$2...$3" --jq "
    if (.files | length) >= 300 then error(\"plus de 300 fichiers, plage tronquée\") else .files[] end
    | select($4)
    | if .patch == null and .changes > 0 then error(\"diff absent : \(.filename)\") else . end
    | .filename as \$f | $5"
}

# Une déclaration de champ (`readonly nom:`, `nom?:`, `nom!:`, `nom = …`, `nom: type = …`, éventuellement
# après un décorateur sur la même ligne ; pas une clé `description:` d'un décorateur) ajoutée (`+`) à un
# DTO sans en être retirée (`-`) dans le même fichier : un champ déplacé n'est pas nouveau.
api_fields="$(compare_files <api-repo> "$api_live" dev '.filename | test("-(body|query)\\.dto\\.ts$")' '
  def names($sign): [ (.patch // "") | split("\n")[]
    | select(test("^\\" + $sign + "\\s*(@\\w+\\(.*\\)\\s*)*(readonly\\s+[A-Za-z_]\\w*\\s*:|(readonly\\s+)?[A-Za-z_]\\w*([?!]\\s*:|\\s*(:[^=]*)?=($|[^=>])))"))
    | capture("^.\\s*(@\\w+\\(.*\\)\\s*)*(readonly\\s+)?(?<n>[A-Za-z_]\\w*)").n ];
  (names("+") - names("-"))[] | "\(.)\t\($f)"')" || {
  echo "lecture impossible : compare <api-repo> $api_live...dev" >&2; exit 2; }

# Le client généré (`src/openapi/`) recopie les DTO de `dev` sans rien envoyer : seul l'appelant compte.
front_added="$(compare_files <front-repo> "$front_live" "$front_target" \
  '.filename | test("\\.tsx?$") and (test("\\.(test|spec)\\.|__tests__/|/tests?/|^src/openapi/") | not)' '
  (.patch // "") | split("\n")[]
  | select(startswith("+") and (test("^\\+\\s*(//|/?\\*)") | not)) | "\($f)\t\(.)"')" || {
  echo "lecture impossible : compare <front-repo> $front_live...$front_target" >&2; exit 2; }

found=0
while IFS=$'\t' read -r field dto; do
  [ -n "$field" ] || continue
  # Le champ comme clé d'objet (`champ:`, `{ champ }`, `'champ':`), argument nommé (`set('champ', …)`)
  # ou paramètre d'URL (`?champ=`) ; pas une variable ni un argument du même nom.
  q="[\"'\`]" l=$'\t\\+'
  front_file="$(printf '%s\n' "$front_added" | grep -E -- "$l(.*[{,])?[[:space:]]*$field\??[[:space:]]*[:}]|$l[[:space:]]*$field,?[[:space:]]*\$|$l.*$q$field$q[[:space:]]*[:,)]|$l.*[?&]$field=" |
    head -1 | cut -f1)"
  [ -n "$front_file" ] || continue
  printf '%s\t%s\t%s\n' "$field" "$dto" "$front_file"
  found=1
done <<<"$api_fields"
exit "$found"
