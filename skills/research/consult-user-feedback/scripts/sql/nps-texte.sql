-- Réponses libres du NPS in-app, sans identifiant de personne. Données personnelles possibles dans le texte :
-- la sortie va dans <brut> (700, hors git), jamais dans references/.
SELECT public, note, toStartOfMonth(ts) AS mois, replaceRegexpAll(texte, '[\\n\\r\\t]+', ' ') AS texte
FROM (
  SELECT coalesce(nullIf(toString(properties.$survey_submission_id), ''), toString(uuid)) AS envoi,
         argMax(toInt(properties.`$survey_response_<POSTHOG_QUESTION_ID>`), timestamp) AS note,
         argMax(coalesce(toString(properties.`$survey_response_<POSTHOG_QUESTION_ID>`), ''), timestamp) AS texte,
         argMax(coalesce(nullIf(toString(person.properties.userType), ''), 'inconnu'), timestamp) AS public,
         max(timestamp) AS ts
  FROM events
  WHERE event = 'survey sent' AND properties.$survey_id = '<POSTHOG_NPS_SURVEY_ID>'
    AND coalesce(toString(person.properties.email), '') NOT ILIKE '%@sherpas.com'
  GROUP BY envoi
)
WHERE note IS NOT NULL AND length(trim(texte)) > 0
ORDER BY public, note
LIMIT 10000 -- posthog-sql.sh échoue si PostHog signale hasMore (pas de coupe silencieuse)
