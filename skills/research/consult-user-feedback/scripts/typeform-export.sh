#!/usr/bin/env bash
# Exporte les formulaires Typeform et toutes leurs réponses en JSON, un dossier par espace.
# Usage : typeform-export.sh <dossier> [workspace_id]   (sans workspace_id : tout le compte)
# Sortie : <dossier>/<espace>/<form_id>.form.json, <form_id>.responses.json ; <dossier>/index.tsv.
# Jeton : $TYPEFORM_TOKEN ou ~/.config/typeform/token. Données personnelles : dossier en 700, hors git.
set -uo pipefail

out=${1:?usage: typeform-export.sh <dossier> [workspace_id]}
ws=${2:-}
token=${TYPEFORM_TOKEN:-$(cat ~/.config/typeform/token 2>/dev/null)}
[[ -n $token ]] || { echo "jeton Typeform absent" >&2; exit 2; }
api=${TYPEFORM_API:-https://api.typeform.com} # compte hébergé en UE : https://api.eu.typeform.com
[[ $api == https://* ]] || { echo "TYPEFORM_API doit commencer par https://" >&2; exit 2; }

get() { # get <url> <fichier> ; 3 essais sur 429/5xx/réseau, abandon sinon
  local code try
  for try in 1 2 3; do
    code=$(curl -sS --max-time 60 -o "$2.part" -w '%{http_code}' -H @- "$1" <<< "Authorization: Bearer $token") || code=000
    sleep 0.4 # quota Typeform : 2 requêtes/s
    if [[ $code == 200 ]]; then mv "$2.part" "$2"; return 0; fi
    rm -f "$2.part"; echo "HTTP $code sur $1" >&2
    [[ $code == 429 || $code == 000 || $code == 5?? ]] || break
    sleep 10
  done
  echo "abandon : erreur d'API" >&2; exit 1
}

umask 077
mkdir -p "$out" && chmod 700 "$out" && out=$(cd "$out" && pwd) || { echo "impossible de préparer $out" >&2; exit 1; }
if git -C "$out" rev-parse --is-inside-work-tree >/dev/null 2>&1 && ! git -C "$out" check-ignore -q "$out"; then
  echo "refus : $out est dans un dépôt git sans être ignoré (données personnelles)" >&2; exit 1
fi
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

get "$api/workspaces?page_size=200" "$tmp/ws.json" || exit 1
: > "$tmp/forms" # lignes TSV : form_id, espace, titre (la liste /forms ne dit pas l'espace)
while IFS=$'\t' read -r wid wsname; do
  [[ -z $ws || $ws == "$wid" ]] || continue
  page=1
  while :; do
    get "$api/forms?page_size=200&page=$page&workspace_id=$wid" "$tmp/f.json" || exit 1
    jq -r --arg w "$wsname" '.items[] | [.id, $w, (.title | gsub("[\t\n]"; " "))] | @tsv' "$tmp/f.json" >> "$tmp/forms"
    pages=$(jq -e '.page_count // 1 | numbers' "$tmp/f.json") || { echo "page_count illisible" >&2; exit 1; }
    (( page >= pages )) && break
    page=$((page + 1))
  done
done < <(jq -r '.items[] | [.id, (.id + "-" + (.name | gsub("[^A-Za-z0-9_-]+"; "-")))] | @tsv' "$tmp/ws.json")
[[ -s $tmp/forms ]] || { echo "aucun formulaire trouvé" >&2; exit 1; }

printf 'espace\tform_id\treponses\tderniere_reponse\ttitre\n' > "$out/index.tsv"
while IFS=$'\t' read -r id wsname title; do
  dir="$out/$wsname"; mkdir -p "$dir"
  get "$api/forms/$id" "$dir/$id.form.json" || exit 1
  : > "$tmp/pages"; before=""
  while :; do
    get "$api/forms/$id/responses?page_size=1000${before:+&before=$before}" "$tmp/page.json" || exit 1
    jq -e '.items | type == "array"' "$tmp/page.json" >/dev/null || { echo "réponse sans tableau .items sur $id" >&2; exit 1; }
    n=$(jq '.items | length' "$tmp/page.json")
    jq -c '.items[]' "$tmp/page.json" >> "$tmp/pages"
    (( n < 1000 )) && break
    before=$(jq -r '.items[-1].token' "$tmp/page.json")
  done
  jq -s '{items: ., total: length}' "$tmp/pages" > "$dir/$id.responses.json"
  printf '%s\t%s\t%s\t%s\t%s\n' "$wsname" "$id" "$(jq .total "$dir/$id.responses.json")" \
    "$(jq -r '[.items[].submitted_at] | max // "-"' "$dir/$id.responses.json")" "$title" >> "$out/index.tsv"
done < "$tmp/forms"
echo "$(($(wc -l < "$out/index.tsv") - 1)) formulaires exportés dans $out"
