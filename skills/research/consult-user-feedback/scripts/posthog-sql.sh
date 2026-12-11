#!/usr/bin/env bash
# Exécute une requête HogQL (fichier .sql) sur PostHog et l'écrit en TSV (1re ligne : colonnes).
# Usage : posthog-sql.sh <fichier.sql>
# Sortie : TSV sur la sortie standard ; null → cellule vide.
# Jeton : $POSTHOG_API_KEY (clé personnelle, scopes query:read…), jamais visible dans `ps`.
# Hôte : $POSTHOG_HOST (défaut https://<posthog-host>), projet $POSTHOG_PROJECT (défaut <POSTHOG_PROJECT>).
# Données personnelles : selon la requête (texte libre) ; la sortie est à écrire dans un dossier hors git.
set -uo pipefail

sql=${1:?usage: posthog-sql.sh <fichier.sql>}
[[ -f $sql ]] || { echo "fichier introuvable : $sql" >&2; exit 2; }
key=${POSTHOG_API_KEY:-}
[[ -n $key ]] || { echo "POSTHOG_API_KEY absente" >&2; exit 2; }
host=${POSTHOG_HOST:-https://<posthog-host>}
[[ $host == https://* || $host =~ ^http://(127\.0\.0\.1|localhost):[0-9]+$ ]] || { echo "POSTHOG_HOST doit commencer par https://" >&2; exit 2; }
url="$host/api/projects/${POSTHOG_PROJECT:-<POSTHOG_PROJECT>}/query/"

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
jq -n --rawfile q "$sql" '{query: {kind: "HogQLQuery", query: $q}, name: "consult-user-feedback"}' > "$tmp/body" || exit 1
for try in 1 2 3; do # 3 essais sur 429/5xx/réseau
  code=$(curl -sS --max-time 120 -o "$tmp/out" -w '%{http_code}' -H @- -H 'Content-Type: application/json' -d @"$tmp/body" "$url" <<< "Authorization: Bearer $key") || code=000
  [[ $code == 429 || $code == 000 || $code == 5?? ]] || break
  echo "HTTP $code sur $url" >&2; (( try < 3 )) && sleep $((10 * try))
done
jq -e '.results | type == "array"' "$tmp/out" >/dev/null 2>&1 || {
  echo "erreur PostHog (HTTP $code) : $(jq -r '.detail // empty' "$tmp/out" 2>/dev/null)" >&2; exit 1
}
jq -e '.hasMore != true' "$tmp/out" >/dev/null || { echo "résultat tronqué (hasMore) : réduire la requête ou paginer" >&2; exit 1; }
jq -r '.columns, (.results[] | map(if . == null then "" else tostring end)) | @tsv' "$tmp/out"
