-- Enregistrements des 90 derniers jours (durée de conservation) par public et par zone de la première page.
SELECT public, zone, count() AS sessions, countIf(actif_ms >= 60000) AS actives_60s,
       toDate(min(debut)) AS premiere, toDate(max(debut)) AS derniere
FROM (
  SELECT r.session_id, r.debut, r.actif_ms,
         if(toString(p.properties.userType) IN ('student', 'teacher'), toString(p.properties.userType), 'inconnu') AS public,
         multiIf(r.first_url ILIKE '%student-qualification%', 'qualification', r.first_url ILIKE '%/messages%', 'messagerie',
                 r.first_url ILIKE '%/tableau-de-bord%', 'tableau-de-bord', 'autre') AS zone
  FROM (
    SELECT session_id, any(person_id) AS pid, argMin(first_url, start_time) AS first_url,
           min(start_time) AS debut, sum(active_milliseconds) AS actif_ms
    FROM session_replay_events
    WHERE start_time > now() - INTERVAL 90 DAY
    GROUP BY session_id
  ) r
  LEFT JOIN persons p ON p.id = r.pid
  WHERE coalesce(toString(p.properties.email), '') NOT ILIKE '%@sherpas.com'
)
GROUP BY public, zone
ORDER BY sessions DESC
