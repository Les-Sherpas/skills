#!/usr/bin/env bash
# mep-du-jour.sh : quelles mises en prod tombent dans la période d'une vidéo du matin (heure de Paris). Exécute le script livré avec un `gh` factice.
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/../mep-du-jour.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
fails=0
check() { # description attendu obtenu
  if [ "$2" = "$3" ]; then printf 'ok   %s\n' "$1"; else printf 'FAIL %s\n  attendu : %s\n  obtenu  : %s\n' "$1" "$2" "$3"; fails=$((fails+1)); fi
}

mkdir -p "$TMP/bin" "$TMP/fx"
# Faux gh : rend la fixture du dépôt (fx/<dépôt>.releases.json, fx/<bo-repo>.runs.json, fx/run-<id>.log) et applique
# comme le vrai le tri serveur (--event, --status) puis le -q (jq), pour que le test porte sur la requête aussi.
cat > "$TMP/bin/gh" <<'STUB'
#!/usr/bin/env bash
sub="$1 $2"; shift 2
repo="" filter="" id="" event="" status=""
while [ $# -gt 0 ]; do case "$1" in -R) repo=${2#<org>/}; shift 2 ;; -q) filter=$2; shift 2 ;; --event) event=$2; shift 2 ;; --status) status=$2; shift 2 ;; --limit|--json|--workflow) shift 2 ;; --log) shift ;; *) id=$1; shift ;; esac; done
case "$sub" in
  "release list") jq -c "$filter" "$FX/$repo.releases.json" ;;
  "run list") jq -c --arg e "$event" --arg s "$status" "[.[] | select(.event == \$e and .conclusion == \$s)] | $filter" "$FX/$repo.runs.json" ;;
  "run view") cat "$FX/run-$id.log" ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$TMP/bin/gh"
# Faux `date` : le script lit le jour en cours avec `date +%F`, le test le fixe par $TODAY.
printf '#!/usr/bin/env bash\necho "$TODAY"\n' > "$TMP/bin/date"
chmod +x "$TMP/bin/date"
export FX="$TMP/fx"

rel() { echo "{\"tagName\":\"$1\",\"isDraft\":${3:-false},\"publishedAt\":\"$2\"}"; }
run() { echo "{\"databaseId\":$1,\"event\":\"${3:-workflow_dispatch}\",\"conclusion\":\"${4:-success}\",\"updatedAt\":\"$2\"}"; }
run_case() { # attendu jour_du_lancement (le script lit la veille, ou vendredi-dimanche un lundi)
  local want=$1 out; out=$(PATH="$TMP/bin:$PATH" TODAY=$2 bash "$SCRIPT" 2>&1)
  check "$DESC" "$want" "$out"
} # `attendu` commence par la ligne `periode <premier jour> <jour exclu>` que le script imprime pour la requête ops
SHA_A=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa SHA_B=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb SHA_C=cccccccccccccccccccccccccccccccccccccccc
printf 'x Commit %s is on dev (status: behind) y\n' "$SHA_A" > "$FX/run-1.log"
printf 'x Commit %s is on dev (status: behind) y\n' "$SHA_B" > "$FX/run-2.log"
printf 'x Commit %s is on dev (status: identical) y\n' "$SHA_C" > "$FX/run-3.log"
echo '[]' > "$FX/<bo-repo>.runs.json"

# 1. Lancée le matin du 24 (mardi) : la période est la veille, lundi 23. L'avant est la dernière mise en prod d'avant lundi, la fin
#    la dernière de lundi, hotfix compris. Brouillon et release hors prod ignorés ; la release du 24 (le jour du lancement) n'en est pas.
echo "[$(rel prod-12-hotfix 2026-11-23T15:00:00Z), $(rel prod-11 2026-11-23T09:00:00Z), $(rel prod-13 2026-11-23T10:00:00Z), $(rel prod-14 2026-11-23T16:00:00Z true), $(rel v2.3.0 2026-11-23T17:00:00Z), $(rel prod-10 2026-11-22T10:00:00Z), $(rel prod-15 2026-11-24T06:00:00Z)]" > "$FX/<api-repo>.releases.json"
echo '[]' > "$FX/<front-repo>.releases.json"
DESC="mardi : la veille, hotfix de fin de journée compris, release du jour exclue" run_case "$(printf 'periode 2026-11-23 2026-11-24\n<api-repo> prod-10 prod-12-hotfix')" 2026-11-24

# 2. Lundi 23 : la période va du vendredi 20 au dimanche 22. La release du lundi matin n'en est pas ; celle de jeudi est l'avant.
echo "[$(rel prod-4 2026-11-23T07:00:00Z), $(rel prod-3 2026-11-22T10:00:00Z), $(rel prod-2 2026-11-20T10:00:00Z), $(rel prod-1 2026-11-19T10:00:00Z)]" > "$FX/<api-repo>.releases.json"
DESC="lundi : du vendredi au dimanche, la release du lundi exclue" run_case "$(printf 'periode 2026-11-20 2026-11-23\n<api-repo> prod-1 prod-3')" 2026-11-23
DESC="mardi après ce lundi : la veille seule, le week-end est l'avant" run_case "$(printf 'periode 2026-11-23 2026-11-24\n<api-repo> prod-3 prod-4')" 2026-11-24

# 3. Minuit heure de Paris, en hiver (UTC+1) : 22:59:59Z est encore le 23, 23:00:00Z est déjà le 24.
echo "[$(rel prod-3 2026-11-24T10:00:00Z), $(rel prod-2 2026-11-23T23:00:00Z), $(rel prod-1 2026-11-23T22:59:59Z), $(rel prod-0 2026-11-22T10:00:00Z)]" > "$FX/<api-repo>.releases.json"
DESC="hiver : 23:59:59 à Paris est le 23" run_case "$(printf 'periode 2026-11-23 2026-11-24\n<api-repo> prod-0 prod-1')" 2026-11-24
DESC="hiver : 00:00:00 à Paris est le 24, l'avant est la release de 23:59:59" run_case "$(printf 'periode 2026-11-24 2026-11-25\n<api-repo> prod-1 prod-3')" 2026-11-25

# 4. Minuit en été (UTC+2) : le décalage suit l'heure d'été, il n'est pas figé à +1.
echo "[$(rel prod-6 2026-07-15T22:00:00Z), $(rel prod-5 2026-07-15T21:59:59Z), $(rel prod-4 2026-07-14T10:00:00Z)]" > "$FX/<api-repo>.releases.json"
DESC="été : 23:59:59 à Paris est le 15" run_case "$(printf 'periode 2026-07-15 2026-07-16\n<api-repo> prod-4 prod-5')" 2026-07-16
DESC="été : 00:00:00 à Paris est le 16" run_case "$(printf 'periode 2026-07-16 2026-07-17\n<api-repo> prod-5 prod-6')" 2026-07-17

# 5. Période sans release : la ligne des bornes seule, aucune ligne de dépôt, succès.
DESC="période sans release : les bornes seules, aucune ligne de dépôt" run_case "periode 2026-07-20 2026-07-21" 2026-07-21

# 6. BO : les runs prod verts de la période (ni push, ni échec), SHA lus dans la garde du premier repère et du dernier.
echo "[$(run 5 2026-11-24T11:00:00Z workflow_dispatch failure), $(run 4 2026-11-24T10:00:00Z push), $(run 3 2026-11-24T09:00:00Z), $(run 2 2026-11-23T10:00:00Z), $(run 1 2026-11-22T10:00:00Z)]" > "$FX/<bo-repo>.runs.json"
echo '[]' > "$FX/<api-repo>.releases.json"
DESC="BO : SHA d'avant et de fin lus dans les logs des runs prod verts" run_case "$(printf 'periode 2026-11-24 2026-11-25\n<bo-repo> %s %s' "$SHA_B" "$SHA_C")" 2026-11-25

# 7. Aucune mise en prod avant la période : on le dit, on n'invente pas de point de départ.
echo "[$(run 3 2026-11-24T09:00:00Z)]" > "$FX/<bo-repo>.runs.json"
out=$(PATH="$TMP/bin:$PATH" TODAY=2026-11-25 bash "$SCRIPT" >/dev/null 2>&1); check "aucune release avant la période : échec" 1 "$?"

[ "$fails" -eq 0 ] || { echo "$fails test(s) en échec" >&2; exit 1; }
