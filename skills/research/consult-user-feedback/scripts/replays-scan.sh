#!/usr/bin/env bash
# Classe un échantillon de sessions PostHog avec Replay Vision et régénère references/posthog-replays.md.
# Usage : replays-scan.sh <brut> [--depuis <resultats.json>]
#   <brut>/posthog/replays-echantillon.tsv (de posthog-export.sh) en entrée ; --depuis relit un résultat
#   déjà obtenu (aucun appel d'API, aucun crédit dépensé).
# Sortie : <brut>/posthog/replays-resultats.json (600) puis references/posthog-replays.md (comptages anonymes,
#   cellules de 1 à 4 masquées, jamais d'identifiant de session ni de texte du modèle).
# Jeton : $POSTHOG_API_KEY (scope session_recording:read + Replay Vision). Données personnelles : sessions d'élèves
#   mineurs dans <brut> (700, hors git) ; le fichier de références n'en contient aucune.
set -uo pipefail

raw=${1:?usage: replays-scan.sh <brut> [--depuis <resultats.json>]}
from=""
if [[ ${2:-} == --depuis ]]; then from=${3:?--depuis demande un fichier}; elif [[ -n ${2:-} ]]; then echo "argument inconnu : $2" >&2; exit 2; fi
here=$(cd "$(dirname "$0")" && pwd)
refs="$here/../references"
dir="$raw/posthog"
sample="$dir/replays-echantillon.tsv"
[[ -f $sample ]] || { echo "absent : $sample (lancer posthog-export.sh)" >&2; exit 1; }
if git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1 && ! git -C "$dir" check-ignore -q "$dir"; then
  echo "refus : $dir est dans un dépôt git sans être ignoré (données personnelles)" >&2; exit 1
fi
[[ -z $from || -f $from ]] || { echo "introuvable : $from" >&2; exit 1; }
key=${POSTHOG_API_KEY:-}
if [[ -z $from ]]; then
  [[ -n $key ]] || { echo "POSTHOG_API_KEY absente" >&2; exit 2; }
  host=${POSTHOG_HOST:-https://<posthog-host>}
  [[ $host == https://* || $host =~ ^http://(127\.0\.0\.1|localhost):[0-9]+$ ]] || { echo "POSTHOG_HOST doit commencer par https://" >&2; exit 2; }
  api="$host/api/projects/${POSTHOG_PROJECT:-<POSTHOG_PROJECT>}/vision/requests/"
fi

umask 077
tmp=$(mktemp -d); trap 'rm -rf "$tmp" "$refs"/posthog-replays.md.part' EXIT
today=$(date +%Y-%m-%d)

call() { # call <GET|POST> <url> <fichier_sortie> [corps] ; 3 essais sur 429/5xx/réseau
  local code try
  for try in 1 2 3; do
    code=$(curl -sS --max-time 120 -X "$1" -o "$3" -w '%{http_code}' -H @- -H 'Content-Type: application/json' ${4:+-d @"$4"} "$2" <<< "Authorization: Bearer $key") || code=000
    [[ $code == 200 || $code == 201 ]] && return 0
    echo "HTTP $code sur $2" >&2
    [[ $code == 429 || $code == 000 || $code == 5?? ]] || return 1
    sleep 10
  done
  return 1
}

if [[ -z $from ]]; then
  n=$(( $(wc -l < "$sample") - 1 ))
  (( n >= 1 && n <= 200 )) || { echo "échantillon vide ou de plus de 200 sessions ($n)" >&2; exit 1; }
  # La clé dépend des sessions et du classifieur : un échantillon refait ne retombe pas sur une requête périmée.
  khash=$(tail -n +2 "$sample" | cut -f3 | cat - "$here/replays-classifieur.json" | sha256sum | cut -c1-12)
  # Au-delà de ~100 scans en cours, PostHog renvoie les sessions en « skipped » ; une nouvelle requête (autre clé)
  # réutilise les réponses déjà obtenues et classe les sautées : 3 tours au plus.
  for round in 1 2 3; do
    tail -n +2 "$sample" | cut -f3 | jq -R . | jq -s --slurpfile c "$here/replays-classifieur.json" --arg k "consult-user-feedback-$today-$khash-$round" \
      '{session_ids: ., inline: $c[0], idempotency_key: $k, reference: "consult-user-feedback"}' > "$tmp/body" || exit 1
    call POST "$api" "$tmp/created" "$tmp/body" || { echo "abandon : création refusée" >&2; exit 1; }
    id=$(jq -er '.id' "$tmp/created") || { echo "réponse sans id" >&2; exit 1; }
    for ((i = 0; i < 120; i++)); do
      call GET "$api$id/" "$tmp/status" || { echo "abandon : erreur d'API" >&2; exit 1; }
      st=$(jq -r '.status' "$tmp/status")
      [[ $st == completed ]] && break
      case $st in failed | error | cancelled | canceled) echo "abandon : classification $st" >&2; exit 1 ;; esac
      sleep "${POSTHOG_POLL:-30}"
    done
    [[ $(jq -r '.status' "$tmp/status" 2>/dev/null) == completed ]] || { echo "abandon : classification non terminée" >&2; exit 1; }
    skipped=$(jq '[.sessions[] | select(.state == "skipped" or (.scan_outcome // "" | startswith("skipped")))] | length' "$tmp/status")
    [[ $skipped == 0 ]] && break
    echo "tour $round : $skipped sessions sautées (limite de PostHog)" >&2
  done
  (( skipped == 0 )) || echo "attention : $skipped sessions toujours sautées après 3 tours, comptées comme non classées" >&2
  chmod 700 "$dir"
  mv "$tmp/status" "$dir/replays-resultats.json" && chmod 600 "$dir/replays-resultats.json" && from="$dir/replays-resultats.json"
fi

jq -R -s 'split("\n")[1:] | map(select(length > 0) | split("\t") | {public: .[0], zone: .[1], sid: .[2], jour: .[3]})' "$sample" > "$tmp/sample.json" || exit 1
jq -r --slurpfile s "$tmp/sample.json" --slurpfile c "$here/replays-classifieur.json" --arg today "$today" '
  def lab: {erreur_ou_ecran_vide: "Erreur ou écran vide", action_sans_effet: "Action sans effet", chargement_long: "Chargement bloquant (> 10 s)",
    cherche_sans_trouver: "Cherche sans trouver", abandon_en_cours: "Abandon d'\''un parcours en cours", saisie_refusee: "Saisie refusée ou étape bloquée",
    affichage_mobile_casse: "Affichage mobile cassé", visio_inaccessible: "Visio inaccessible", rien_a_signaler: "Rien à signaler", indetermine: "Indéterminé", autre: "autre étiquette"};
  ($c[0].scanner_config.tags) as $tags
  | ([.sessions[] | select(.state == "succeeded") | {key: .session_id, value: (.scanner_result.model_output.tags // [])}] | from_entries) as $res
  | [$s[0][] | select($res[.sid] != null) | . + {tags: $res[.sid]}] as $rows
  | ($s[0] | length) as $N | ($rows | length) as $S
  # n par colonne et $S sont publiés : si une colonne ou $N - $S est masquée, $S et $N - $S le sont aussi (sinon déduction par soustraction).
  | ([("student", "teacher", "inconnu") as $x | [$rows[] | select(.public == $x)] | length]
     + [("qualification", "messagerie", "tableau-de-bord", "autre") as $x | [$rows[] | select((if (.zone | IN("qualification", "messagerie", "tableau-de-bord")) then .zone else "autre" end) == $x)] | length]
     + [$N - $S] | any(. >= 1 and . <= 4)) as $hide
  | (if $hide then "non communiqué" else ($S | tostring) end) as $Stxt
  | (if $hide then "non communiqué" else ($N - $S | tostring) end) as $Ntxt
  | ([$s[0][].jour] | [min, max]) as $d
  # Les deux tableaux découpent les mêmes sessions : une ligne (n ou étiquette) dont une cellule vaut 1 à 4 dans un
  # des deux tableaux se retrouverait par différence avec l autre. On la masque entièrement dans les deux tableaux.
  | def zk: if (.zone | IN("qualification", "messagerie", "tableau-de-bord")) then .zone else "autre" end;
  def hit($t): if $t == "autre" then (.tags | any(. as $x | $tags | index($x) | not)) else (.tags | index($t) != null) end;
  def cells($t): [(("student", "teacher", "inconnu") as $x | [$rows[] | select(.public == $x and hit($t))] | length),
                  (("qualification", "messagerie", "tableau-de-bord", "autre") as $x | [$rows[] | select(zk == $x and hit($t))] | length)];
  (reduce ($tags[], "autre") as $t ({}; .[$t] = (cells($t) | any(. >= 1 and . <= 4)))) as $tm0
  # rien_a_signaler et indetermine sont exclusifs : publiés à côté d une ligne masquée, ils la donneraient par soustraction de n.
  | ($tm0 | any(.)) as $anym
  | ($tm0 | with_entries(if .key | IN("rien_a_signaler", "indetermine") then .value = (.value or $anym) else . end)) as $tm
  | def table(key; $cols; $labels):
    ([$cols[] | . as $x | [$rows[] | select(key == $x)]]) as $g
    | "| Friction | " + ([range(0; $cols | length) | $labels[.] + " (n = " + (if $hide then "masqué" else ($g[.] | length | tostring) end) + ")"] | join(" | ")) + " |",
      "|---|" + ([$cols[] | "---|"] | join("")),
      (($tags[], "autre") as $t | "| " + (lab[$t] // $t) + " | " + ([range(0; $cols | length) | if $tm[$t] then "masqué" else ([$g[.][] | select(hit($t))] | length | tostring) end] | join(" | ")) + " |");
  "# PostHog — frictions vues dans les enregistrements — synthèse chiffrée générée le \($today)\n",
  "Générée par `scripts/replays-scan.sh`, ne pas éditer à la main. Classifieur Replay Vision (`scripts/replays-classifieur.json`, modèle \($c[0].model)) sur un échantillon stratifié de \($N) sessions d'\''au moins 60 s actives, du \($d[0]) au \($d[1]) ; \($Stxt) classées, \($Ntxt) non classées (échec, trop courtes). Plusieurs étiquettes possibles par session : les totaux peuvent dépasser n.\n",
  "## Par public",
  table(.public; ["student", "teacher", "inconnu"]; ["Familles et élèves", "Profs", "Sans profil"]),
  "\n## Par zone (première page de la session)",
  table(if (.zone | IN("qualification", "messagerie", "tableau-de-bord")) then .zone else "autre" end; ["qualification", "messagerie", "tableau-de-bord", "autre"]; ["qualification", "messagerie", "tableau-de-bord", "autre"])
' "$from" > "$refs/posthog-replays.md.part" 2> "$tmp/err" || { cat "$tmp/err" >&2; exit 1; }
mv "$refs/posthog-replays.md.part" "$refs/posthog-replays.md" && echo "écrit : $refs/posthog-replays.md"
