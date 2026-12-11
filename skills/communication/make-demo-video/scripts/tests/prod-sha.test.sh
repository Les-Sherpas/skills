#!/usr/bin/env bash
# prod-sha.sh : quelle version est en prod. Exécute le script livré avec un `gh` et un `git` factices.
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/../prod-sha.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
fails=0
check() { # description attendu obtenu
  if [ "$2" = "$3" ]; then printf 'ok   %s\n' "$1"; else printf 'FAIL %s\n  attendu : %s\n  obtenu  : %s\n' "$1" "$2" "$3"; fails=$((fails+1)); fi
}

mkdir -p "$TMP/bin" "$TMP/repo"
# Faux gh : rend les fixtures et applique le -q (jq) exactement comme le vrai, pour que le test porte sur la requête aussi.
cat > "$TMP/bin/gh" <<'STUB'
#!/usr/bin/env bash
sub="$1 $2"; shift 2
filter=""
while [ $# -gt 0 ]; do case "$1" in -q) filter=$2; shift 2 ;; *) shift ;; esac; done
case "$sub" in
  "release list") jq -r "$filter" <<<"$(jq -c '[.[]|{tagName:.,isDraft:false}]' < "$GH_RELEASES")" ;;
  "run list") jq -r "$filter" <<<"$(cat "${GH_RUNS:-/dev/null}")" ;;
  "run view") cat "${GH_LOG:-/dev/null}" ;;
  *) exit 1 ;;
esac
STUB
cat > "$TMP/bin/git" <<'STUB'
#!/usr/bin/env bash
[ "$1" = "-C" ] && shift 2
case "$1" in
  fetch) exit 0 ;;
  rev-parse) ref=${!#}                        # git rev-parse --verify -q "<tag>^{commit}"
    case "$ref" in *'^{commit}') ref=${ref%'^{commit}'} ;; esac
    grep -m1 "^$ref " "$GIT_TAGS" | cut -d' ' -f2 ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$TMP/bin/gh" "$TMP/bin/git"

SHA_A=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
SHA_B=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
run_case() { # attendu args…
  local want=$1; shift
  local out; out=$(PATH="$TMP/bin:$PATH" bash "$SCRIPT" "$@" 2>/dev/null)
  check "$DESC" "$want" "$out"
}

# 1. La release prod la plus récente gagne, même si des releases hors prod sont plus récentes.
echo '["prod-952","v2.3.0","prod-950"]' > "$TMP/releases.json"
printf 'prod-952 %s\nprod-950 %s\n' "$SHA_A" "$SHA_B" > "$TMP/tags"
export GH_RELEASES="$TMP/releases.json" GIT_TAGS="$TMP/tags"
DESC="front : la release prod la plus récente" run_case "$SHA_A" <front-repo> "$TMP/repo"

# 2. Un hotfix prod (prod-<n>-hotfix) est pris pour ce qu'il est : la version en ligne.
echo '["prod-953-hotfix","prod-952"]' > "$TMP/releases.json"
printf 'prod-953-hotfix %s\nprod-952 %s\n' "$SHA_B" "$SHA_A" > "$TMP/tags"
DESC="front : un hotfix prod est la version en ligne" run_case "$SHA_B" <front-repo> "$TMP/repo"

# 3. Aucune release prod : échec explicite, pas un SHA inventé.
echo '["v2.3.0","notes"]' > "$TMP/releases.json"
DESC="front : aucune release prod -> échec" run_case "" <front-repo> "$TMP/repo"

# 3b. overlord : la release vX.Y.Z la plus récente ; une préversion ou une release d'un autre motif ne compte pas.
echo '["v1.6.0-rc.1","notes","v1.5.0","v1.4.0"]' > "$TMP/releases.json"
printf 'v1.5.0 %s\nv1.4.0 %s\n' "$SHA_A" "$SHA_B" > "$TMP/tags"
DESC="overlord : la release vX.Y.Z la plus récente" run_case "$SHA_A" overlord "$TMP/repo"
echo '["prod-12","v1.6.0-rc.1"]' > "$TMP/releases.json"
DESC="overlord : aucune release vX.Y.Z -> échec" run_case "" overlord "$TMP/repo"

# 3c. mimic : passerelle (mimic-v) et app (proxyd-v) ont des versions liées ; la plus récente des deux gagne.
echo '["mimic-v1.3.0","notes","proxyd-v1.2.0"]' > "$TMP/releases.json"
printf 'mimic-v1.3.0 %s\nproxyd-v1.2.0 %s\n' "$SHA_A" "$SHA_B" > "$TMP/tags"
DESC="mimic : la release mimic/proxyd la plus récente" run_case "$SHA_A" mimic "$TMP/repo"
echo '["notes","proxyd-v1.2.0"]' > "$TMP/releases.json"
DESC="mimic : la release de l'app compte aussi" run_case "$SHA_B" mimic "$TMP/repo"
echo '["v1.2.0"]' > "$TMP/releases.json"
DESC="mimic : aucune release mimic/proxyd -> échec" run_case "" mimic "$TMP/repo"

# 4. BO : SHA lu dans la garde du dernier run prod vert.
echo '[{"databaseId":44044870495,"event":"workflow_dispatch","conclusion":"success"}]' > "$TMP/runs.json"
printf 'xxx Commit %s is on dev (status: identical) yyy\n' "$SHA_B" > "$TMP/log.txt"
export GH_RUNS="$TMP/runs.json" GH_LOG="$TMP/log.txt"
DESC="BO : SHA de la garde du dernier run prod" run_case "$SHA_B" <bo-repo> "$TMP/repo"

# 5. BO : aucun run prod vert -> échec.
export GH_RUNS=/dev/null
DESC="BO : aucun run prod vert -> échec" run_case "" <bo-repo> "$TMP/repo"

# 6. Dépôt inconnu : refusé.
DESC="dépôt inconnu -> échec" run_case "" <api-repo> "$TMP/repo"

[ "$fails" -eq 0 ] || { echo "$fails test(s) en échec" >&2; exit 1; }
