#!/usr/bin/env bash
# Régénère references/posthog-enquetes.md : synthèse chiffrée anonyme des enquêtes in-app PostHog.
# Usage : synthese-posthog.sh   (lancé depuis n'importe où)
# Sortie : references/posthog-enquetes.md. Aucun texte libre ; comptages de 1 à 4 masqués, NPS non détaillé sous 20 réponses.
# Jeton : $POSTHOG_API_KEY (voir posthog-sql.sh). Données personnelles : aucune dans la sortie.
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
dest="$here/../references/posthog-enquetes.md"
tmp=$(mktemp -d); trap 'rm -rf "$tmp" "$dest.part"' EXIT
"$here/posthog-sql.sh" "$here/sql/enquetes.sql" > "$tmp/enquetes.tsv" || exit $?
"$here/posthog-sql.sh" "$here/sql/nps-par-public.sql" > "$tmp/nps.tsv" || exit $?

awk -F'\t' -v today="$(date +%Y-%m-%d)" '
function m(n) { return (n >= 1 && n <= 4) ? "moins de 5" : n }
function per(a, b) { return (a == "" || b == "") ? "—" : substr(a, 1, 7) " → " substr(b, 1, 7) }
FILENAME ~ /\/nps\.tsv$/ && FNR > 1 {
  lab = ($1 == "student") ? "Familles et élèves (compte élève)" : ($1 == "teacher") ? "Profs" : ($1 == "inconnu") ? "Sans profil (non connecté)" : $1
  if ($2 < 20) hid = 1
  if ($2 < 20) nps = nps "| " lab " | moins de 20 réponses : non détaillé | — | — | — | — | — | " per($8, $9) " |\n"
  else {
    # n et le NPS sont publiés : une catégorie masquée se déduirait. On masque donc les trois catégories et le NPS.
    h = ($3 >= 1 && $3 <= 4) || ($4 >= 1 && $4 <= 4) || ($5 >= 1 && $5 <= 4)
    nps = nps "| " lab " | " $2 " | " (h ? "moins de 5 (masqué)" : $3) " | " (h ? "moins de 5 (masqué)" : $4) " | " (h ? "moins de 5 (masqué)" : $5) " | " (h ? "—" : sprintf("%.0f", $6)) " | " m($7) " | " per($8, $9) " |\n"
  }
}
# nps.tsv est lu en premier : si une ligne par public est masquée, le total du NPS (= somme des n) la révélerait.
FILENAME ~ /\/enquetes\.tsv$/ && FNR > 1 { gsub(/\|/, "/", $1); tot = ($8 == "<POSTHOG_NPS_SURVEY_ID>" && hid) ? "non communiqué" : m($5)
  all = all "| " $1 " | " ($2 == "link" ? "lien (clics)" : "avis") " | " tot " | " per($6, $7) " |\n" }
END {
  print "# PostHog — enquêtes in-app — synthèse chiffrée générée le " today "\n"
  print "Générée par `scripts/synthese-posthog.sh`, ne pas éditer à la main. Projet PostHog <POSTHOG_PROJECT>, réponses dédoublonnées par envoi, comptes @sherpas.com exclus."
  print "Une enquête de type « lien » ne recueille pas d'\''avis : une réponse y est un clic sur son bouton (intérêt, inscription à un entretien).\n"
  print "## NPS in-app (/messages, tous les 90 jours)\n"
  print "| Public | n | Promoteurs (9-10) | Passifs (7-8) | Détracteurs (0-6) | NPS | Avec commentaire | Période |"
  print "|---|---|---|---|---|---|---|---|"
  printf "%s", nps
  print "\n## Toutes les enquêtes\n"
  print "| Enquête | Nature | Réponses | Période des réponses |"
  print "|---|---|---|---|"
  printf "%s", all
}' "$tmp/nps.tsv" "$tmp/enquetes.tsv" > "$dest.part" && mv "$dest.part" "$dest" && echo "écrit : $dest"
