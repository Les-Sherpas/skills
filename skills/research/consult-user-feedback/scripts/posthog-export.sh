#!/usr/bin/env bash
# Exporte de PostHog les réponses libres du NPS in-app et l'échantillon de sessions à classer.
# Usage : posthog-export.sh <dossier>
# Sortie : <dossier>/posthog/nps-texte.tsv, <dossier>/posthog/replays-echantillon.tsv (public, zone, session_id, jour).
# Jeton : $POSTHOG_API_KEY (voir posthog-sql.sh). Données personnelles : réponses libres, dossier en 700, hors git.
set -uo pipefail

out=${1:?usage: posthog-export.sh <dossier>}
here=$(cd "$(dirname "$0")" && pwd)
[[ -n ${POSTHOG_API_KEY:-} ]] || { echo "POSTHOG_API_KEY absente" >&2; exit 2; }

umask 077
mkdir -p "$out/posthog" && chmod 700 "$out/posthog" && out=$(cd "$out/posthog" && pwd) || { echo "impossible de préparer $out" >&2; exit 1; }
if git -C "$out" rev-parse --is-inside-work-tree >/dev/null 2>&1 && ! git -C "$out" check-ignore -q "$out"; then
  echo "refus : $out est dans un dépôt git sans être ignoré (données personnelles)" >&2; exit 1
fi

for f in nps-texte replays-echantillon; do
  "$here/posthog-sql.sh" "$here/sql/$f.sql" > "$out/$f.tsv.part"; rc=$?
  if (( rc )); then rm -f "$out/$f.tsv.part"; exit "$rc"; fi
  mv "$out/$f.tsv.part" "$out/$f.tsv"
  echo "$(($(wc -l < "$out/$f.tsv") - 1)) lignes dans $out/$f.tsv"
done
