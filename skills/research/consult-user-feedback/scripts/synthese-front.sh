#!/usr/bin/env bash
# Compte les thèmes des conversations Front étiquetées, par public et par période ; écrit la synthèse chiffrée.
# Usage : synthese-front.sh <dossier>/front <fichier_sortie> [jour_recent AAAA-MM-JJ]
# Entrées : conversations.jsonl (front-export.sh), etiquettes.jsonl ({"conv_id","themes":[id…]}),
#           scripts/aircall-taxonomie.json (ids et définitions). Sortie : comptes seulement, aucun texte de message.
set -uo pipefail

dir=${1:?usage: synthese-front.sh <dossier>/front <fichier_sortie> [jour_recent]}
cible=${2:?usage: synthese-front.sh <dossier>/front <fichier_sortie> [jour_recent]}
recent=${3:-2026-09-15}
command -v jq >/dev/null || { echo "jq absent" >&2; exit 2; }
[[ $recent =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "jour_recent invalide : $recent" >&2; exit 2; }
here=$(cd "$(dirname "$0")" && pwd)
# Même taxonomie que les appels Aircall : les deux sources restent comparables.
tax=$here/aircall-taxonomie.json
for f in "$dir/conversations.jsonl" "$dir/etiquettes.jsonl" "$tax"; do [[ -s $f ]] || { echo "absent ou vide : $f" >&2; exit 2; }; done
jq -e -s 'all(.[]; (.conv_id | type) == "string" and (.themes | type) == "array" and all(.themes[]; type == "string"))' \
  "$dir/etiquettes.jsonl" >/dev/null || { echo "etiquettes.jsonl invalide : chaque ligne {\"conv_id\": chaîne, \"themes\": [chaînes]}" >&2; exit 2; }
exportes=$(jq -r .conv_id "$dir/conversations.jsonl" | sort -u | wc -l)
etiquetes=$(jq -r .conv_id "$dir/etiquettes.jsonl" | sort -u | grep -cxFf <(jq -r .conv_id "$dir/conversations.jsonl"))
inconnus=$(jq -r --slurpfile tax "$tax" '.themes[] | select(. as $i | $tax[0] | map(.id) | index($i) | not)' "$dir/etiquettes.jsonl" | sort -u)
[[ -z $inconnus ]] || { echo "thèmes hors taxonomie dans etiquettes.jsonl : $inconnus" >&2; exit 2; }
jq -e -s 'all(.[]; (.themes | any(startswith("famille."))) and (.themes | any(startswith("prof."))) | not)' "$dir/etiquettes.jsonl" >/dev/null \
  || { echo "etiquettes.jsonl : conversation à la fois famille.* et prof.*, public ambigu" >&2; exit 2; }
echo "$exportes conversations exportées, $etiquetes étiquetées" >&2
(( etiquetes > 0 )) || { echo "aucune étiquette ne correspond aux conversations exportées" >&2; exit 2; }
(( etiquetes == exportes )) || echo "attention : $((exportes - etiquetes)) conversations sans étiquette, exclues des comptes" >&2

# Écriture atomique : un échec laisse la synthèse précédente intacte.
sortie=$(jq -rn --arg recent "$recent" --arg today "$(date +%F)" --slurpfile tax "$tax" \
  --slurpfile res "$dir/conversations.jsonl" --slurpfile etq "$dir/etiquettes.jsonl" '
  def public: if . == "profs" then "profs" elif . == "familles" or . == "prospects" then "familles" else "inconnu" end;
  # Des familles écrivent aussi dans la boîte des profs : le public suit le préfixe des thèmes.
  def qui($b): if any(.[]; startswith("famille.")) then "familles" elif any(.[]; startswith("prof.")) then "profs" else ($b | public) end;
  def masque: if . == 0 then "0" elif . < 5 then "moins de 5" else tostring end;
  ($etq | map({key: (.conv_id | tostring), value: .themes}) | from_entries) as $e
  | [$res | unique_by(.conv_id | tostring)[] | select($e[.conv_id | tostring]) | .boite as $b | ($e[.conv_id | tostring]) as $th | {p: ($th | qui($b)), recent: (.jour >= $recent), jour, themes: $th}] as $c
  | ($c | map(.jour) | min) as $d1 | ($c | map(.jour) | max) as $d2
  | def n($p; $r): [$c[] | select(.p == $p and .recent == $r)] | length;
    def t($id; $p; $r): [$c[] | select(.p == $p and .recent == $r and (.themes | index($id)))] | length;
  "# Front — thèmes des conversations du support — synthèse chiffrée générée le \($today)",
  "",
  "Générée par `scripts/synthese-front.sh`, ne pas éditer à la main. Source : messages entrants des boîtes partagées du support (familles et prospects, profs), échantillon des conversations les plus récentes de chaque jour et de chaque boîte (front-export.sh), du \($d1) au \($d2), \($c | length) conversations étiquetées. Public selon les thèmes (famille ou prof), à défaut selon la boîte. « Récent » : depuis le \($recent) (plateforme changée, à privilégier). Plusieurs thèmes possibles par conversation : les totaux dépassent n. Comptes de 1 à 4 masqués.",
  "",
  "| Thème | Familles récent (n = \(n("familles"; true) | masque)) | Familles avant (n = \(n("familles"; false) | masque)) | Profs récent (n = \(n("profs"; true) | masque)) | Profs avant (n = \(n("profs"; false) | masque)) |",
  "|---|---|---|---|---|",
  ($tax[0][] | . as $t | "| \($t.definition) (`\($t.id)`) | \(t($t.id; "familles"; true) | masque) | \(t($t.id; "familles"; false) | masque) | \(t($t.id; "profs"; true) | masque) | \(t($t.id; "profs"; false) | masque) |"),
  "",
  "Boîte sans public connu : \(n("inconnu"; true) + n("inconnu"; false) | masque) conversations, non détaillées."
') || { echo "échec du calcul de la synthèse" >&2; exit 1; }
tmp=$(mktemp "$(dirname "$cible")/.front.XXXXXX") && printf '%s\n' "$sortie" > "$tmp" && chmod 644 "$tmp" && mv "$tmp" "$cible" \
  || { rm -f "${tmp:-}"; echo "écriture impossible : $cible" >&2; exit 1; }
