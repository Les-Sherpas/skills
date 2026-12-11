# PostHog — synthèse thématique au 13/11/2026

Deux sources du projet PostHog <POSTHOG_PROJECT>, comptes @sherpas.com exclus :

- **NPS in-app** affiché sur `/messages` (tous les 90 jours depuis le 20/05/2026) : plus de 650 notes et
  118 commentaires libres (comptes élève et profs), du 2026-05-20 au 2026-11-12. Chiffres par public :
  [posthog-enquetes.md](posthog-enquetes.md).
- **Enregistrements de session** : 200 sessions d'au moins 60 s actives, tirées au hasard par public
  et par zone (2026-09-03 → 2026-11-10), classées par un classifieur Replay
  Vision ; 184 classées (comptes élève n = 86, profs n = 68, sans profil n = 30). Comptes :
  [posthog-replays.md](posthog-replays.md).

Le public vient du profil PostHog (`userType`) : « compte élève » regroupe les élèves et les
parents qui réservent pour eux, sans les distinguer. « Sans profil » : visiteur non connecté.
Comptes faits à la lecture, « n ≈ » : un commentaire peut compter dans deux thèmes. Les thèmes de
moins de 5 mentions ne sont pas consignés.

## Contents

- NPS — familles et élèves (compte élève)
- NPS — profs
- Enquêtes « lien » : intérêt mesuré par les clics
- Enregistrements — parcours de qualification
- Enregistrements — messagerie, tableau de bord, profs
- Limites

## NPS — familles et élèves (compte élève)

444 notes, NPS 44 ; 80 commentaires.

Ce qui plaît :
- **Le prof** : pédagogie, écoute, adaptation à l'enfant, ponctualité (n ≈ 25, notes 8 à 10).
- **Facilité de la recherche et de la réservation**, site simple (n ≈ 10, notes 8 à 10).
- **Progrès de l'enfant** : notes en hausse, confiance retrouvée (n ≈ 7).
- **Réactivité du service** au téléphone et par message (n ≈ 5).

Ce qui fâche :
- **Abonnement, prélèvements et résiliation** (n ≈ 9, surtout notes 0 à 2) : engagement plus long
  que voulu, prélèvement après un arrêt demandé, résiliation qu'il faut redemander, recharge
  automatique jugée piégeuse, remboursement attendu. C'est le premier motif des notes 0.
- **Organiser les cours sur le site** : planifier, annuler un cours pas encore validé, trouver
  l'information, créneau réservé deux fois (n ≈ 5, notes 2 à 10).

Neutre : **trop tôt pour juger**, premier cours pas encore fait (n ≈ 6, notes 5 à 9).

## NPS — profs

212 notes, NPS 33 ; 38 commentaires.

- **Commission jugée trop élevée**, gains en baisse face à la hausse des tarifs et à la concurrence
  entre profs (n ≈ 7, notes 0 à 8 : même des profs satisfaits le disent).
- **Plateforme pratique** : inscription, création d'annonce, navigation, gestion de l'emploi du temps
  (n ≈ 8, notes 7 à 10).
- **Outils à améliorer** : prise en main initiale jugée complexe, messagerie peu fluide, calendrier
  (synchronisation, annulation), partage d'écran (n ≈ 6, notes 2 à 9).

## Enquêtes « lien » : intérêt mesuré par les clics

Ces enquêtes renvoient vers une vidéo, un article, un Typeform ou une prise de rendez-vous ; une
« réponse » y est un clic. Le chiffre mesure l'intérêt pour l'offre, pas un avis. Le plus marquant :
la campagne <programme> (cours à domicile) auprès des profs déjà en domicile a reçu 721 clics
(04 → 10/2025) ; celle auprès des familles sans prof <programme>, 106 en deux jours (04/2025). Le détail :
[posthog-enquetes.md](posthog-enquetes.md). Les réponses aux Typeform liés sont dans les synthèses
Typeform (« Recrutement parents » → suivi parents, « Quizz » → quiz, « Retour XP calendrier » →
calendrier).

## Enregistrements — parcours de qualification

`/funnel-student-qualification` puis `/student-qualification-recap` : 30 sessions sans profil et
25 de comptes élève classées.

- **Abandon à la création du compte** : la grande majorité des visiteurs sans profil quittent le
  parcours avant la fin, dont n ≈ 19 à l'étape de création du compte, après avoir choisi matière, niveau et
  objectifs. Plusieurs passent par la croix et la fenêtre « Voulez-vous vraiment quitter ? », puis
  parcourent l'accueil et les formules.
- **Règles de saisie du compte** : mot de passe (majuscule, caractère spécial), format du
  téléphone, code postal, e-mail déjà utilisé : plusieurs sessions de la zone qualification. Le plus
  souvent corrigé tout de suite ; un abandon suit dans quelques cas.
- **Erreur visible** (« Application error: a client-side exception has occurred », erreur à
  l'envoi de la qualification ou de l'inscription) : quelques sessions de la zone qualification.

Les moniteurs Replay Vision qui tournent en continu (« Qualification funnel - blocages et
friction ») relèvent le même type de casse : retour en arrière ou remise à zéro du formulaire.

## Enregistrements — messagerie, tableau de bord, profs

- Comptes élève hors qualification (61 sessions classées) : rien de visible dans la grande
  majorité ; erreur ou écran vide dans quelques sessions de comptes élève, tous parcours confondus.
- Profs (68 sessions classées) : la grande majorité sans friction visible ; quelques abandons d'un
  parcours en cours,
  aucun autre thème n'apparaît. Les irritants des profs viennent des enquêtes
  (commission, outils), pas des enregistrements.

## Limites

- Enregistrements : seules certaines pages déclenchent l'enregistrement (qualification,
  messagerie, révisions, tableau de bord), 10 % des sessions, gardées 90 jours. Saisies masquées.
- Exclusion de l'équipe par l'e-mail du compte (@sherpas.com) : les sessions en « connexion en
  tant que » et l'équipe non connectée restent comptées.
- Classifieur au modèle le moins cher : il compte parfois une erreur de saisie corrigée tout de
  suite comme « saisie refusée ». Il repère ce qui se voit à l'écran, pas l'intention.
- NPS : affiché sur `/messages`, donc à des utilisateurs déjà en relation avec un prof ; les
  prospects et les partants n'y répondent pas. Taux de réponse faible (≈ 6 % des personnes
  exposées).
