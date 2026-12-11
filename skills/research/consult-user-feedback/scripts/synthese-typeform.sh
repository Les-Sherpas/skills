#!/usr/bin/env bash
# Régénère les synthèses chiffrées anonymes references/typeform-<public>.md à partir d'un export
# fait par typeform-export.sh. Ne sort que des agrégats de questions fermées (choix, échelles,
# oui/non) : jamais de texte libre, d'e-mail, de téléphone ni de champ caché (seules les plages de dates de dépôt apparaissent).
# Usage : synthese-typeform.sh <dossier_export>   (lancé depuis n'importe où)
set -uo pipefail

src=${1:?usage: synthese-typeform.sh <dossier_export>}
skill=$(cd "$(dirname "$0")/.." && pwd)
list="$skill/references/formulaires.tsv"
today=$(date +%Y-%m-%d)
tmp=$(mktemp -d); trap 'rm -rf "$tmp" "$skill"/references/*.md.part' EXIT
[[ -f $src/index.tsv ]] || { echo "pas d'index.tsv dans $src" >&2; exit 1; }

for public in eleves familles profs app; do
  out="$skill/references/typeform-$public.md"
  awk -F'\t' -v p="$public" 'NR>1 && $2==p {f=1} END {exit !f}' "$list" || { echo "aucun formulaire $public dans formulaires.tsv" >&2; exit 1; }
  {
    echo "# Typeform — $public — synthèse chiffrée générée le $today"
    echo
    echo "Générée par \`scripts/synthese-typeform.sh\`, ne pas éditer à la main. Questions fermées seulement."
    echo "« n » = répondants à la question ; plusieurs choix possibles : les totaux peuvent dépasser n."
    echo
    echo "## Contents"
    echo
    awk -F'\t' -v p="$public" 'NR>1 && $2==p {print "- " $3 " (`" $1 "`)"}' "$list"
    awk -F'\t' -v p="$public" 'NR>1 && $2==p {print $1"\t"$3}' "$list" > "$tmp/ids"
    while IFS=$'\t' read -r id sujet; do
      form=$(ls "$src"/*/"$id.form.json" 2>/dev/null | head -1)
      [[ -n $form ]] || { echo "formulaire $id absent de l'export" >&2; exit 1; }
      resp=${form%.form.json}.responses.json
      jq -r --arg sujet "$sujet" --slurpfile R "$resp" '
        def flat: .[] | if .type == "group" then (.properties.fields // [] | flat) else . end;
        def d: .[0:10];
        def fold($s; $h; $hc):
          if $h == 0 then {s: $s, h: $h}
          elif ($h >= 5 and $hc >= 2) then {s: $s, h: $h}
          elif ($s | length) > 1 then
            ($s | min_by(.c)) as $f | fold([$s[] | select(.v != $f.v)]; $h + $f.c; $hc + 1)
          else {s: $s, h: $h, bad: true} end;
        ($R[0].items) as $items
        | [.fields // [] | flat
           | select(.type | IN("multiple_choice","yes_no","opinion_scale","rating","nps","dropdown"))] as $qs
        | [$qs[] | select(.type == "dropdown") | .id] as $dids
        | "\n## \($sujet) (`\(.id)`)\n",
          (($items | length) as $n
           | if $n < 5
             then "moins de 5 réponses, du \([$items[].submitted_at] | min // "-" | d) au \([$items[].submitted_at] | max // "-" | d)."
             else "\($n) réponses, du \([$items[].submitted_at] | min // "-" | d) au \([$items[].submitted_at] | max // "-" | d).",
                  "Réponses en texte libre non reprises : \([$items[].answers[]? | select(.type == "text" and (.field.id | IN($dids[]) | not))] | length)."
             end),
          ($qs[] as $q
           | [$items[] | .submitted_at as $t | .answers[]? | select(.field.id == $q.id)
              | (if .type == "choice" then (.choice.label // empty)
                 elif .type == "choices" then (.choices.labels // [])[]
                 elif .type == "boolean" then (if .boolean then "Oui" else "Non" end)
                 elif .type == "number" then (.number | tostring)
                 elif .type == "text" then (if $q.type == "dropdown" then (.text // empty) else "autre (texte libre)" end)
                 else empty end)
              | {v: ., t: $t}] as $a
           | [$items[] | select(any(.answers[]?; .field.id == $q.id))] as $who
           | select(($who | length) >= 5) # n < 5 répondants : trop peu pour rester anonyme
           | ($a | group_by(.v) | map({v: .[0].v, c: length})
              | (if $q.type | IN("opinion_scale","rating","nps") then sort_by(.v | tonumber? // 0) else sort_by(-.c) end)) as $g
           | ([$g[].c] | add // 0) as $all
           | [$g[] | select(.c >= 5)][0:12] as $shown0
           | (($g | length) - ($shown0 | length)) as $hidCats
           | ($all - ([$shown0[].c] | add // 0)) as $hid
           | fold($shown0; $hid; $hidCats) as $r
           | select((($r.h > 0) and (($r.s | length) <= 1)) | not) # une seule modalité visible : question retirée
           | select(($r.bad // false) | not) # modalités masquées non regroupables : question retirée
           | "\n### \($q.title | gsub("\\s+"; " ") | .[0:160])\n",
             "n = \($who | length), du \([$who[].submitted_at] | min | d) au \([$who[].submitted_at] | max | d)\n",
             ($r.s[] | "- \(.c) · \(.v | gsub("\\s+"; " ") | .[0:120])"),
             (if $r.h > 0 then "- \($r.h) · autres (modalités masquées)" else empty end),
             (if $q.type | IN("opinion_scale","rating","nps") then
                ([$a[].v | tonumber?] | select(length > 0) | "- moyenne : \((add / length) * 10 | round / 10)") else empty end))
      ' "$form" || exit 1
    done < "$tmp/ids"
  } > "$out.part" || exit 1
  mv "$out.part" "$out"
  echo "$out : $(grep -c '^## .*(`' "$out") formulaires"
done
