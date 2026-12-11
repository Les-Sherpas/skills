#!/usr/bin/env bash
# Exporte de BigQuery les résumés IA des appels Aircall de plus de 10 min (transcription disponible).
# Usage : aircall-export.sh <dossier> [jour_min AAAA-MM-JJ]
# Sortie : <dossier>/aircall/resumes.jsonl (call_id, jour, contact_type, ia_call_type, ia_summary).
# Accès : `bq` connecté (gcloud auth login) avec lecture sur <gcp-project>.dbt_core.
# Données personnelles : les résumés citent des prénoms (agents, enfants). Dossier en 700, hors git.
set -uo pipefail

out=${1:?usage: aircall-export.sh <dossier> [jour_min]}
depuis=${2:-2026-06-01}
[[ $depuis =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "jour_min invalide : $depuis" >&2; exit 2; }
command -v bq >/dev/null || { echo "bq absent (Google Cloud SDK)" >&2; exit 2; }
command -v jq >/dev/null || { echo "jq absent" >&2; exit 2; }

# Refuser avant de créer quoi que ce soit dans un dépôt git non ignoré.
[[ $out = /* ]] || out=$PWD/$out
anc=$out; while [[ ! -d $anc ]]; do anc=$(dirname "$anc"); done
if git -C "$anc" rev-parse --is-inside-work-tree >/dev/null 2>&1 && ! git -C "$anc" check-ignore -q "$out/aircall"; then
  echo "refus : $out/aircall est dans un dépôt git sans être ignoré (données personnelles)" >&2; exit 1
fi
umask 077
mkdir -p "$out/aircall" && chmod 700 "$out/aircall" && out=$(cd "$out/aircall" && pwd) || { echo "impossible de préparer $out" >&2; exit 1; }

bq query --project_id=<gcp-project> --use_legacy_sql=false --format=json --max_rows=100000 "
SELECT a.call_id, CAST(DATE(a.call_started_at) AS STRING) jour, a.contact_type, c.ia_call_type, c.ia_summary
FROM \`<gcp-project>.dbt_core.core_aircall\` a
JOIN \`<gcp-project>.dbt_core.core_aircall_coaching\` c USING (call_id)
WHERE a.call_duration_seconds > 600 AND a.has_transcript AND c.ia_summary IS NOT NULL
  AND DATE(a.call_started_at) >= '$depuis'
QUALIFY ROW_NUMBER() OVER (PARTITION BY a.call_id ORDER BY c.ia_generated_at DESC) = 1
ORDER BY jour" > "$out/resumes.json.part" || { rm -f "$out/resumes.json.part"; echo "échec bq" >&2; exit 1; }
jq -c '.[]' "$out/resumes.json.part" > "$out/resumes.jsonl" || { rm -f "$out/resumes.json.part" "$out/resumes.jsonl"; echo "réponse bq illisible" >&2; exit 1; }
rm -f "$out/resumes.json.part"
n=$(wc -l < "$out/resumes.jsonl")
(( n < 100000 )) || { rm -f "$out/resumes.jsonl"; echo "100 000 lignes atteintes : export tronqué, réduire la période (jour_min)" >&2; exit 1; }
echo "$n appels dans $out/resumes.jsonl"
