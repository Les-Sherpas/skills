#!/usr/bin/env bash
# Compte les thèmes des appels Aircall étiquetés, par public et par période ; écrit la synthèse chiffrée.
# Usage : synthese-aircall.sh <dossier>/aircall <fichier_sortie> [jour_recent AAAA-MM-JJ]
# Entrées : resumes.jsonl (aircall-export.sh), etiquettes.jsonl ({"call_id","themes":[id…]}),
#           scripts/aircall-taxonomie.json (ids et définitions). Sortie : comptes seulement, aucun texte d'appel.
set -uo pipefail

dir=${1:?usage: synthese-aircall.sh <dossier>/aircall <fichier_sortie> [jour_recent]}
cible=${2:?usage: synthese-aircall.sh <dossier>/aircall <fichier_sortie> [jour_recent]}
recent=${3:-2026-09-15}
command -v jq >/dev/null || { echo "jq absent" >&2; exit 2; }
[[ $recent =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "jour_recent invalide : $recent" >&2; exit 2; }
here=$(cd "$(dirname "$0")" && pwd)
tax=$here/aircall-taxonomie.json
for f in "$dir/resumes.jsonl" "$dir/etiquettes.jsonl" "$tax"; do [[ -s $f ]] || { echo "absent ou vide : $f" >&2; exit 2; }; done
jq -e -s 'all(.[]; (.call_id | type) == "string" and (.themes | type) == "array" and all(.themes[]; type == "string"))' \
  "$dir/etiquettes.jsonl" >/dev/null || { echo "etiquettes.jsonl invalide : chaque ligne {\"call_id\": chaîne, \"themes\": [chaînes]}" >&2; exit 2; }
exportes=$(jq -r .call_id "$dir/resumes.jsonl" | sort -u | wc -l)
etiquetes=$(jq -r .call_id "$dir/etiquettes.jsonl" | sort -u | grep -cxFf <(jq -r .call_id "$dir/resumes.jsonl"))
inconnus=$(jq -r --slurpfile tax "$tax" '.themes[] | select(. as $i | $tax[0] | map(.id) | index($i) | not)' "$dir/etiquettes.jsonl" | sort -u)
[[ -z $inconnus ]] || { echo "thèmes hors taxonomie dans etiquettes.jsonl : $inconnus" >&2; exit 2; }
echo "$exportes appels exportés, $etiquetes étiquetés" >&2
(( etiquetes == exportes )) || echo "attention : $((exportes - etiquetes)) appels sans étiquette, exclus des comptes" >&2

# Écriture atomique : un échec laisse la synthèse précédente intacte.
sortie=$(jq -rn --arg recent "$recent" --arg today "$(date +%F)" --slurpfile tax "$tax" \
  --slurpfile res "$dir/resumes.jsonl" --slurpfile etq "$dir/etiquettes.jsonl" '
  def public: if . == "teacher" then "profs" elif . == "student" or . == "lead" then "familles" else "inconnu" end;
  def masque: if . == 0 then "0" elif . < 5 then "moins de 5" else tostring end;
  ($etq | map({key: (.call_id | tostring), value: .themes}) | from_entries) as $e
  | [$res | unique_by(.call_id | tostring)[] | select($e[.call_id | tostring]) | {p: (.contact_type | public), recent: (.jour >= $recent), jour, themes: $e[.call_id | tostring]}] as $c
  | ($c | map(.jour) | min) as $d1 | ($c | map(.jour) | max) as $d2
  | def n($p; $r): [$c[] | select(.p == $p and .recent == $r)] | length;
    def t($id; $p; $r): [$c[] | select(.p == $p and .recent == $r and (.themes | index($id)))] | length;
  "# Aircall — thèmes des appels de plus de 10 min — synthèse chiffrée générée le \($today)",
  "",
  "Générée par `scripts/synthese-aircall.sh`, ne pas éditer à la main. Source : résumés IA des appels transcrits (BigQuery `<gcp-project>.dbt_core`), du \($d1) au \($d2), \($c | length) appels étiquetés. « Récent » : depuis le \($recent) (plateforme changée, à privilégier). Plusieurs thèmes possibles par appel : les totaux dépassent n. Comptes de 1 à 4 masqués.",
  "",
  "| Thème | Familles récent (n = \(n("familles"; true) | masque)) | Familles avant (n = \(n("familles"; false) | masque)) | Profs récent (n = \(n("profs"; true) | masque)) | Profs avant (n = \(n("profs"; false) | masque)) |",
  "|---|---|---|---|---|",
  ($tax[0][] | . as $t | "| \($t.definition) (`\($t.id)`) | \(t($t.id; "familles"; true) | masque) | \(t($t.id; "familles"; false) | masque) | \(t($t.id; "profs"; true) | masque) | \(t($t.id; "profs"; false) | masque) |"),
  "",
  "Contact non identifié (ni famille ni prof) : \(n("inconnu"; true) + n("inconnu"; false) | masque) appels, non détaillés."
') || { echo "échec du calcul de la synthèse" >&2; exit 1; }
tmp=$(mktemp "$(dirname "$cible")/.aircall.XXXXXX") && printf '%s\n' "$sortie" > "$tmp" && chmod 644 "$tmp" && mv "$tmp" "$cible" \
  || { rm -f "${tmp:-}"; echo "écriture impossible : $cible" >&2; exit 1; }
