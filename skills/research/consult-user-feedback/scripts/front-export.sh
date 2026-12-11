#!/usr/bin/env bash
# Exporte un échantillon de conversations Front des boîtes partagées du support : par jour, les
# <par_jour> plus récentes de chaque boîte, avec le texte des messages entrants (citations retirées,
# e-mails et téléphones masqués, 1 500 caractères au plus).
# Usage : front-export.sh <dossier> [jour_min AAAA-MM-JJ] [par_jour]
# Sortie : <dossier>/front/conversations.jsonl (conv_id, boite, jour, texte).
# Jeton : $FRONT_API_TOKEN (lecture seule : conversations, messages, boîtes). Données personnelles :
# dossier en 700, hors git.
set -uo pipefail

out=${1:?usage: front-export.sh <dossier> [jour_min] [par_jour]}
depuis=${2:-2026-06-01}
par_jour=${3:-4}
[[ $depuis =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "jour_min invalide : $depuis" >&2; exit 2; }
[[ $par_jour =~ ^[1-9][0-9]?$ ]] || { echo "par_jour invalide : $par_jour" >&2; exit 2; }
[[ -n ${FRONT_API_TOKEN:-} ]] || { echo "FRONT_API_TOKEN absente" >&2; exit 2; }
for c in curl jq; do command -v $c >/dev/null || { echo "$c absent" >&2; exit 2; }; done

# Boîtes partagées retenues (identifiant Front:public) ; Test et Marketing sont écartées.
boites="<inbox-id>:familles <inbox-id>:profs <inbox-id>:prospects"

[[ $out = /* ]] || out=$PWD/$out
anc=$out; while [[ ! -d $anc ]]; do anc=$(dirname "$anc"); done
if git -C "$anc" rev-parse --is-inside-work-tree >/dev/null 2>&1 && ! git -C "$anc" check-ignore -q "$out/front"; then
  echo "refus : $out/front est dans un dépôt git sans être ignoré (données personnelles)" >&2; exit 1
fi
umask 077
mkdir -p "$out/front" && chmod 700 "$out/front" && out=$(cd "$out/front" && pwd) || { echo "impossible de préparer $out" >&2; exit 1; }

trap 'rm -f "$out/.page" "$out/.msg" "$out/conversations.jsonl.part" "$out/conversations.jsonl.new"' EXIT
erreurs=0; r429=0
# GET sur l'API Front ; attend sur 429, abandonne après 5 erreurs de suite.
api() {
  local code body
  while :; do
    body=$(curl -s --connect-timeout 10 --max-time 60 -w '\n%{http_code}' -H @<(printf 'Authorization: Bearer %s\n' "$FRONT_API_TOKEN") "https://api2.frontapp.com$1") || body=$'\n000'
    code=${body##*$'\n'}; body=${body%$'\n'*}
    if [[ $code == 429 ]]; then (( ++r429 > 30 )) && { echo "API Front : 429 persistant" >&2; exit 1; }; sleep 20; continue; fi
    r429=0
    if [[ $code == 200 ]]; then erreurs=0; printf '%s' "$body"; return 0; fi
    case $code in
      401|403) echo "API Front : $code sur $1 (jeton ?)" >&2; exit 1 ;;
      404) echo "API Front : 404 sur $1, ignorée" >&2; return 1 ;;
    esac
    (( ++erreurs >= 5 )) && { echo "API Front : 5 erreurs de suite (dernière $code sur $1)" >&2; exit 1; }
    sleep 5
  done
}

part=$out/conversations.jsonl.part
: > "$part"
debut=$(TZ=UTC date -j -f "%F %T" "$depuis 00:00:00" +%s 2>/dev/null || date -u -d "$depuis" +%s)
fin=$(date +%s)
for paire in $boites; do
  inb=${paire%%:*} public=${paire#*:}
  for (( j = debut; j < fin; j += 86400 )); do
    jour=$(date -u -r "$j" +%F 2>/dev/null || date -u -d "@$j" +%F)
    q=$(jq -rn --arg i "$inb" --arg a "$j" --arg b "$((j + 86400))" '"inbox:\($i) after:\($a) before:\($b)" | @uri')
    # Pas de $(api …) dans un for : un exit dans une sous-commande n'arrêterait pas le script.
    api "/conversations/search/$q?limit=$par_jour" > "$out/.page" || exit 1
    ids=$(jq -r '._results[].id' "$out/.page") || { echo "réponse de recherche illisible ($jour)" >&2; exit 1; }
    for cnv in $ids; do
      api "/conversations/$cnv/messages?limit=20" > "$out/.msg" || continue
      jq -c --arg c "$cnv" --arg b "$public" --arg d "$jour" '
        [._results[] | select(.is_inbound and (.author == null)
          and ([(.recipients // [])[] | select(.role == "from") | (.handle // "") | test("sherpas|noreply|no-reply|mailer-daemon"; "i")] | any | not))
          | (.text // "") | split("\n") | map(select(test("^\\s*>") | not)) | join("\n")
          # Coupe au début de la citation (Gmail, Outlook, transfert), même au milieu d une ligne.
          | sub("(_{10,}|-{5,} ?(Original|Message)|\\bDe ?: [^\\n]*\\n?[^\\n]*Envoy|\\bFrom: [^\\n]*\\n?[^\\n]*Sent|\\bLe [^\\n]{0,160}a écrit ?:|\\bOn [^\\n]{0,160}wrote ?:|Envoyé (à partir|de mon)).*$"; ""; "p")]
        | map(select(test("\\S"))) | join("\n---\n")
        | gsub("[\\w.+-]+@[\\w-]+\\.[\\w.-]+"; "[e-mail]")
        | gsub("(\\+33|0033)[\\s.-]*(\\(0\\))?[\\s.-]*[1-9](?:[\\s.-]*\\d{2}){4}|0[1-9](?:[\\s.-]*\\d{2}){4}"; "[téléphone]")
        | gsub("\\s+"; " ") | .[:1500] as $t
        | select($t | length >= 40)
        | {conv_id: $c, boite: $b, jour: $d, texte: $t}' "$out/.msg" >> "$part" || { echo "réponse illisible pour $cnv" >&2; exit 1; }
    done
  done
done
rm -f "$out/.page" "$out/.msg"
# Une conversation active plusieurs jours sort dans plusieurs fenêtres : garder son dernier jour.
jq -c -s 'group_by(.conv_id) | map(max_by(.jour)) | sort_by(.jour) | .[]' "$part" > "$out/conversations.jsonl.new" \
  || { echo "dédoublonnage impossible" >&2; exit 1; }
mv "$out/conversations.jsonl.new" "$out/conversations.jsonl" && rm -f "$part"
echo "$(wc -l < "$out/conversations.jsonl") conversations dans $out/conversations.jsonl"
