-- NPS in-app (enquête 019e4529-…, affichée sur /messages, récurrente tous les 90 jours) par public (person.userType).
-- Note : question 504a16cd-… (0 à 10) ; texte libre : question 1ca6a43b-…
SELECT public, count() AS n, countIf(note >= 9) AS promoteurs, countIf(note BETWEEN 7 AND 8) AS passifs,
       countIf(note <= 6) AS detracteurs, round(100 * (countIf(note >= 9) - countIf(note <= 6)) / count()) AS nps,
       countIf(length(trim(texte)) > 0) AS avec_texte, toDate(min(ts)) AS premiere, toDate(max(ts)) AS derniere
FROM (
  SELECT coalesce(nullIf(toString(properties.$survey_submission_id), ''), toString(uuid)) AS envoi,
         argMax(toInt(properties.`$survey_response_<POSTHOG_QUESTION_ID>`), timestamp) AS note,
         argMax(coalesce(toString(properties.`$survey_response_<POSTHOG_QUESTION_ID>`), ''), timestamp) AS texte,
         argMax(coalesce(nullIf(toString(person.properties.userType), ''), 'inconnu'), timestamp) AS public,
         max(timestamp) AS ts
  FROM events
  WHERE event = 'survey sent' AND timestamp > now() - INTERVAL 3 YEAR AND properties.$survey_id = '<POSTHOG_NPS_SURVEY_ID>'
    AND coalesce(toString(person.properties.email), '') NOT ILIKE '%@sherpas.com'
  GROUP BY envoi
)
WHERE note IS NOT NULL
GROUP BY public
ORDER BY n DESC
