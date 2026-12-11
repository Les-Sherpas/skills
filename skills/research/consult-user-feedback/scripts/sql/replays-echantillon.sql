-- Échantillon stratifié (200 au plus, limite d'une requête Replay Vision) de sessions d'au moins 60 s actives,
-- tirées au hasard de façon reproductible (cityHash64) sur 90 jours, hors comptes @sherpas.com et hors veille.
-- Sortie : identifiants de session, à garder dans <brut> (700, hors git).
SELECT public, zone, session_id, toDate(debut) AS jour
FROM (
  SELECT r.session_id AS session_id, r.debut AS debut,
         if(toString(p.properties.userType) IN ('student', 'teacher'), toString(p.properties.userType), 'inconnu') AS public,
         multiIf(r.first_url ILIKE '%student-qualification%', 'qualification', r.first_url ILIKE '%/messages%', 'messagerie',
                 r.first_url ILIKE '%/tableau-de-bord%', 'tableau-de-bord', 'autre') AS zone,
         row_number() OVER (PARTITION BY public, zone ORDER BY cityHash64(r.session_id)) AS rang
  FROM (
    SELECT session_id, any(person_id) AS pid, argMin(first_url, start_time) AS first_url,
           min(start_time) AS debut, sum(active_milliseconds) AS actif_ms
    FROM session_replay_events
    WHERE start_time > now() - INTERVAL 90 DAY AND start_time < now() - INTERVAL 1 DAY
    GROUP BY session_id
    HAVING actif_ms >= 60000
  ) r
  LEFT JOIN persons p ON p.id = r.pid
  WHERE coalesce(toString(p.properties.email), '') NOT ILIKE '%@sherpas.com'
)
WHERE (public = 'student' AND ((zone = 'messagerie' AND rang <= 30) OR (zone = 'tableau-de-bord' AND rang <= 25)
                               OR (zone = 'qualification' AND rang <= 25) OR (zone = 'autre' AND rang <= 15)))
   OR (public = 'teacher' AND ((zone = 'messagerie' AND rang <= 30) OR (zone = 'tableau-de-bord' AND rang <= 25)
                               OR (zone = 'autre' AND rang <= 20)))
   OR (public = 'inconnu' AND zone = 'qualification' AND rang <= 30)
ORDER BY public, zone, session_id
LIMIT 200
