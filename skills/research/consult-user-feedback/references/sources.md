# Sources — état au 13/11/2026

Compte Typeform Les Sherpas : 378 formulaires dans 11 espaces. **39 sont retenus** comme retours
d'utilisateurs ; leur liste fait foi dans [formulaires.tsv](formulaires.tsv) (identifiant,
public, sujet). Notion : base « DB - Studies », 13 études avec constats sur 32 (voir
[etudes-notion.md](etudes-notion.md)). PostHog (projet <POSTHOG_PROJECT>) : NPS in-app et enregistrements de
session (voir la section PostHog). Aircall : résumés IA des appels de plus de 10 min (voir la
section Aircall). Front : messages reçus par le support (voir la section Front).

## Contents

- Retenus
- Écartés
- Notion
- PostHog
- Aircall
- Front

## Retenus

| Public | Formulaires (n réponses, dernière réponse) |
|---|---|
| Élèves | avis in-app sur les résumés (301, 10/2026), les quiz (191, 11/2026) et les questions de quiz (69, 10/2026) ; feedback sur les résumés IA (231, 05/2026) ; « Les Révisions en 2026 » (47, 05/2026) ; lecture et concentration (25, 09/2026) ; QCM (39) et calendrier (39, 10/2025) ; thématiques Progression (33, 03/2025) ; accompagnement et satisfaction 2023 (29, 19) |
| Familles | satisfaction février 2026 (355, 04/2026) et février 2025 (251, 04/2025) ; bienvenue (59, 11/2026) ; départs (15) et désabonnement (moins de 5) ; suivi parents (68, 11/2025) ; valeur ajoutée (49, 03/2025) ; lecture et concentration (9, 08/2026) |
| Profs | dictaphone (49, 10/2026) ; résumés IA (96, 05/2026) ; zone de chalandise (62, 08/2025) ; quiz (71, 06/2025) ; valeur ajoutée (182, 04/2025) ; thématiques Progression (44, 01/2025) ; programme ambassadeur (143, 02/2025) ; webinars profs (12 + 8, 05/2025) ; accompagnement et satisfaction 2023 (99, 46) ; satisfaction globale 2022 (49) |
| Application | avis sur l'app mobile (411, 10/2026) et sur Sherpy (16, 09/2026) ; avis par store (37 + 12) ; satisfaction à S+3 (31, 01/2025) ; fin de bêta (7, 12/2024) |

## Écartés

- **RH** (3 formulaires) : hors sujet et données de salariés.
- **Internes à l'équipe** : CSAT Operations, IA chez les Sherpas (sondage des salariés), tests alpha de l'app (répondants salariés), gamification (sondage interne), gestion des swaps, priorisation et initiatives trimestrielles, évaluation de problématiques, grille de positionnement, mises à jour CRM, réinscription aux e-mails, valeurs de marque, taglines, formulaire de test.
- **Sales** (236 sur 238) : quiz post-formation des profs (contrôle de connaissances), formulaires de test.
- **Growth / Growth - Live** (55 formulaires, environ 17 000 réponses) : captation de leads (guides, webinars, pop-ups) ; des coordonnées, pas d'avis. Utile seulement comme volume d'intérêt par thème.
- **Marketing** : demande de devis (formulaire de contact), jeux-concours.
- **Archives 2017-2018** et retours médias 2022 : trop anciens.

## Notion

- Base « DB - Interviews/Entretiens » : 263 entrées (2022-08 → 2026-02), surtout des profs ; pages presque toutes vides, 7 transcriptions. Non synthétisée.
- Base « DB - Studies » : 32 études ; 13 avec constats écrits, 19 vides ou réduites au protocole.

## PostHog

- **Retenu, NPS in-app** (`/messages`, tous les 90 jours depuis le 20/05/2026) : plus de 650 notes, 118
  commentaires (comptes élève et profs) ; comptes @sherpas.com exclus. Chiffres :
  [posthog-enquetes.md](posthog-enquetes.md).
- **Enquêtes « lien »** (11) : pas d'avis, une réponse est un clic sur le bouton. Gardées comme
  mesure d'intérêt seulement.
- **Enregistrements** : échantillon stratifié de 200 sessions d'au moins 60 s actives
  (2026-09-03 → 2026-11-10), 184 classées par Replay Vision. 10 % des sessions sont enregistrées,
  sur certaines pages seulement, gardées 90 jours ; saisies masquées. Comptes :
  [posthog-replays.md](posthog-replays.md) ; lecture : [themes-posthog.md](themes-posthog.md).

## Aircall

- **Retenus** : appels transcrits de plus de 10 min, du 2026-06-01 (début des transcriptions dans
  BigQuery) au 2026-11-12 : 1 484 appels, chacun avec un résumé IA (`core_aircall_coaching`).
  Public selon le contact Aircall : familles (élève ou prospect) 1 244, profs 156, non identifiés
  84 (non détaillés). Étiquetés par thème : [aircall-appels.md](aircall-appels.md) ; lecture du
  récent (depuis le 2026-09-15) : [themes-aircall.md](themes-aircall.md).
- **Écartés** : appels de 10 min ou moins, sans transcription (certaines lignes n'en ont jamais
  eu) ; transcriptions brutes (les résumés suffisent et nomment moins de personnes).

## Front

- **Retenues** : les boîtes partagées du support, CSM Support (familles, environ 15 700
  conversations depuis le 2026-06-01), Supply (profs, environ 15 700) et Sales (prospects, 15).
  Échantillon : les 4 conversations les plus récentes de chaque jour et de chaque boîte, du
  2026-06-01 au 2026-11-13, puis seulement le texte des messages entrants, citations retirées,
  e-mails et téléphones masqués ; 597 conversations gardées après dédoublonnage et retrait des
  messages trop courts. Étiquetées avec la taxonomie des appels Aircall :
  [front-conversations.md](front-conversations.md) ; lecture du récent :
  [themes-front.md](themes-front.md).
- **Écartées** : boîtes Test (vide) et Marketing (campagnes) ; boîtes privées (jamais lues) ;
  messages de l'équipe, réponses automatiques, messages de moins de 40 caractères.
- **Accès** : jeton Front en lecture seule (conversations, messages, boîtes ; boîtes partagées
  seulement), rangé dans 1Password.
