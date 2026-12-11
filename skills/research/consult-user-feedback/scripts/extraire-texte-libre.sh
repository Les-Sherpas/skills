#!/usr/bin/env bash
# Extrait les réponses en texte libre des formulaires retenus, un fichier TSV par public
# (form_id, date, question, réponse), pour qu'un agent en tire des thèmes anonymes.
# Les fichiers produits contiennent des données personnelles : <sortie> reste hors git, en 700.
# Les champs d'identité (e-mail, téléphone, coordonnées, nom, prénom, adresse) sont écartés,
# et e-mails et numéros sont masqués au mieux (best-effort) ; une réponse libre peut encore nommer quelqu'un : ne jamais la recopier dans le skill.
# Usage : extraire-texte-libre.sh <dossier_export> <sortie>
set -uo pipefail

src=${1:?usage: extraire-texte-libre.sh <dossier_export> <sortie>}
out=${2:?usage: extraire-texte-libre.sh <dossier_export> <sortie>}
list="$(cd "$(dirname "$0")/.." && pwd)/references/formulaires.tsv"
umask 077; mkdir -p "$out" && chmod 700 "$out" && out=$(cd "$out" && pwd) || { echo "impossible de préparer $out" >&2; exit 1; }
if git -C "$out" rev-parse --is-inside-work-tree >/dev/null 2>&1 && ! git -C "$out" check-ignore -q "$out"; then
  echo "refus : $out est dans un dépôt git sans être ignoré (données personnelles)" >&2; exit 1
fi
trap 'rm -f "$out"/*.ids' EXIT # un échec laisse un TSV partiel : le relancer après correction

for public in eleves familles profs app; do
  f="$out/texte-libre-$public.tsv"
  printf 'form_id\tdate\tquestion\treponse\n' > "$f"
  awk -F'\t' -v p="$public" 'NR>1 && $2==p {print $1}' "$list" > "$f.ids"
  while read -r id; do
    form=$(ls "$src"/*/"$id.form.json" 2>/dev/null | head -1)
    [[ -n $form ]] || { echo "formulaire $id absent de l'export" >&2; exit 1; }
    jq -r --arg id "$id" --slurpfile R "${form%.form.json}.responses.json" '
      def flat: .[] | if .type == "group" then (.properties.fields // [] | flat) else . end;
      ([.fields // [] | flat | select(.type | IN("short_text","long_text"))
        | select((.title // "") | test("\\b(nom|prénom|prenom|appelles?|appelez|e-?mail|mail|téléphone|telephone|tél|tel|portable|numéro|numero|coordonnées|coordonnees|adresse|code postal|ville|linkedin|instagram|identifiant)\\b"; "i") | not)
        | {(.id): (.title | gsub("\\s+"; " ") | .[0:100])}] | add // {}) as $Q
      | $R[0].items[] | .submitted_at[0:10] as $t
      | .answers[]? | select(.type == "text" and $Q[.field.id] != null)
      | [$id, $t, $Q[.field.id], (.text | gsub("[\t\n\r]+"; " ")
          | gsub("[\\w.%+-]+@[\\w.-]+\\.[a-zA-Z]+"; "[e-mail]")
          | gsub("(?<![0-9])((\\+[ .()-]?[0-9]|00[ .()-]?[0-9])([ .()-]?[0-9]){7,}|0[1-9]([ .-]?[0-9]{2}){4})(?![0-9])"; "[téléphone]"))] | @tsv' "$form" >> "$f" || { echo "échec jq sur $id" >&2; exit 1; }
  done < "$f.ids"
  rm -f "$f.ids"
  echo "$f : $(($(wc -l < "$f") - 1)) réponses libres"
done
