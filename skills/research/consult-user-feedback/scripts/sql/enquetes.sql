-- Enquêtes PostHog : une ligne par enquête, réponses dédoublonnées par envoi ($survey_submission_id).
-- Pour une enquête de type « lien », une réponse est un clic sur le bouton, pas un avis.
SELECT s.name AS enquete, JSONExtractString(toString(s.questions), 1, 'type') AS question1, toDate(s.start_date) AS debut, toDate(s.end_date) AS fin,
       coalesce(r.n, 0) AS reponses, if(coalesce(r.n, 0) > 0, r.premiere, NULL) AS premiere, if(coalesce(r.n, 0) > 0, r.derniere, NULL) AS derniere, toString(s.id) AS id
FROM system.surveys s
LEFT JOIN (
  SELECT toString(properties.$survey_id) AS sid,
         count(DISTINCT coalesce(nullIf(toString(properties.$survey_submission_id), ''), toString(uuid))) AS n,
         toDate(min(timestamp)) AS premiere, toDate(max(timestamp)) AS derniere
  FROM events
  WHERE event = 'survey sent' AND timestamp > now() - INTERVAL 3 YEAR
    -- même règle que nps-par-public.sql : une réponse au NPS compte seulement avec une note
    AND (toString(properties.$survey_id) != '<POSTHOG_NPS_SURVEY_ID>' OR properties.`$survey_response_<POSTHOG_QUESTION_ID>` IS NOT NULL)
    AND coalesce(toString(person.properties.email), '') NOT ILIKE '%@sherpas.com'
  GROUP BY sid
) r ON r.sid = toString(s.id)
ORDER BY reponses DESC
LIMIT 200
