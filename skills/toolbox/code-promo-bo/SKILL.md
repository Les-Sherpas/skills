---
name: code-promo-bo
description: >-
  Aide un admin non technique à créer un code promo interne dans l'écran
  « Codes promo » du back-office Les Sherpas : il décrit l'offre en français, le
  skill pose seulement les questions qui changent le prix (cumul avec la grille
  de durée, public, dates, durée de la remise), remplit le formulaire champ par
  champ avec les tranches, montre ce que la famille paie selon sa durée
  d'engagement, passe une checklist des pièges, puis, une fois « Créer le code »
  cliqué, relit le code en prod en lecture seule et le compare à la demande. À
  utiliser pour « créer un code promo », « code promo au BO », « paramétrer une
  offre », « adhésion offerte », « −X % le premier mois », « un code pour une
  campagne / un influenceur / un partenaire ». Ne crée ni ne modifie jamais un
  code lui-même ; pas pour les codes Stripe.
compatibility: >-
  Sert l'écran « Codes promo » de <bo-repo> (`src/components/promo-code/`), à
  ouvrir avec un compte admin. La vérification finale lit `promo_code` et
  `promo_code_tier` en SELECT seul, avec un accès SQL de lecture à la prod
  (skill `<db-access-skill>` s'il est installé) ; sans accès, elle repose
  sur une capture d'écran de la fiche du code.
---

# Créer un code promo au BO

L'admin clique, le skill prépare et contrôle. Il ne crée, ne modifie, ne désactive aucun code : ni par l'API, ni par SQL
(la prod n'est lue qu'avec des `SELECT`). Parler à l'admin en français simple : pas de `stackingMode`, pas de `tier`.

## Ce que le moteur fait (source : `promo-code-rule.ts` de l'API)

À re-vérifier dans le code si l'API a bougé depuis : `src/promo-code/promo-code-rule.ts` et `promo-code-internal.service.ts`
(<api-repo>, branche `dev`). Les valeurs ci-dessous en viennent.

- **Grille de durée** (remise de base, sans code) : 0 % sous 6 mois, 8 % de 6 à 8 mois, 10 % de 9 à 11 mois, 12 % à
  12 mois (`quantityDiscountRate` de la toolbox).
- **Cumul.** `best` : la famille a `max(grille, points du code)`. `bonus` : `grille + points du code`.
- **Durée de la remise.** « Toute la vie » : le taux du code court jusqu'à la fin de l'engagement. « Premier mois » /
  « Trois premiers mois » : le taux du code court sur les N premières mensualités payées, puis la grille revient
  (un cron repose le taux d'avant). Si le code ne change pas le taux (grille ≥ code en `best`), il n'y a rien à défaire.
- **Tranche retenue** : parmi les tranches de la formule et du public de la famille, celle dont « Dès (mois) » est le plus
  grand sans dépasser l'engagement. Aucune tranche applicable → le code est refusé à cette famille (« ne donne rien à
  cette formule ou à cette durée »). Les stages (SAI, SIE, SIAIC) n'ont jamais de remise.
- **Public.** « Famille déjà adhérente » = le payeur a une adhésion en cours ; sinon « Nouvelle famille ». Un code qui n'a
  que des tranches « Nouvelle famille » est refusé aux adhérents, et inversement.
- **Adhésion.** Elle coûte 80 € en SRE (`user_membership_phase.price` = 8000 centimes ; `FDA_CONFIG` de la toolbox donne
  aussi 16 000 brut pour SRAIC, avec 50 % de crédit d'impôt). **Ne jamais coder ce prix en dur dans une réponse :** le relire
  (`SELECT price FROM user_membership_phase ORDER BY id DESC LIMIT 5` en lecture seule, ou `FDA_CONFIG`) avant de convertir.
  « X € offerts sur l'adhésion » = `X / prix × 100` %, en entier (0 à 100). Un adhérent n'a pas d'adhésion à payer :
  mettre 0 sur les tranches « Famille déjà adhérente ».
- **Plafond d'utilisations** : global, tous foyers confondus, une utilisation par abonnement. Pas de limite par famille : la
  même famille peut réutiliser le code sur un autre abonnement. Le compte est indicatif (deux paiements simultanés peuvent
  le dépasser).
- **Dates.** Jours de Paris, premier jour inclus, dernier jour inclus (le BO enregistre minuit Paris du lendemain, exclu).
  Après la fin, un code déjà saisi pendant la fenêtre reste payable « Paiement accepté après la saisie » heures (ou après le
  cours d'essai s'il est plus tard) ; on ne peut plus le saisir.
- **Plafond de remise** : la commission des Sherpas ne peut pas devenir négative, soit au plus 47 points en ligne, 50 à domicile
  et en SRAIC. En `bonus`, ce plafond s'applique au total grille + code **au paiement de la famille**, alors que le BO ne
  contrôle que les points du code : à 12 mois la grille ajoute 12, donc ne pas dépasser 35 points en ligne, 38 à domicile
  et en SRAIC.

## Déroulé

### 1. Laisser l'admin décrire l'offre

Demander : « Décris l'offre comme tu la dirais à un collègue : pour qui, combien, jusqu'à quand, pour quelle occasion. »
Ne rien remplir avant d'avoir lu la réponse. Extraire ce qui est déjà dit (public, montants, dates, nom du code).

### 2. Ne poser que les questions qui changent le prix

Une question à la fois, chacune avec une recommandation, seulement si la réponse manque :

| Question | Recommandation par défaut |
|---|---|
| **Cumul** : la remise s'ajoute-t-elle à la grille de durée (bonus), ou la famille a-t-elle la plus favorable des deux (best) ? | `best` : plus simple à expliquer et à budgéter ; `bonus` seulement si l'admin veut récompenser aussi l'engagement long. |
| **Public** : nouvelles familles, familles déjà adhérentes, ou les deux ? | Une seule population par code, sauf demande explicite : un code pour les deux a deux jeux de tranches à contrôler. |
| **Dates** : premier et dernier jour, et la formule d'engagement visée | Dernier jour inclus, aligné sur le nom du code. |
| **Durée de la remise** : toute la vie, premier mois, trois premiers mois | Ne jamais laisser le défaut « toute la vie » par oubli : demander. |

Ne pas questionner ce qui a un défaut sans effet sur le prix : type (Campagne par défaut), 48 h de paiement après la
saisie, sans plafond, actif. Les annoncer dans la sortie, l'admin corrige s'il veut. Les formules visées (SRE en ligne, à
domicile, SRAIC) : toutes par défaut, sauf mention contraire. Convertir « X € offerts » en % avec le prix relu, et dire le
calcul ; si le résultat n'est pas entier (ex. 30 € = 37,5 %), proposer l'entier le plus proche et son effet.

### 3. Sortie : le formulaire, champ par champ

Écran **Codes promo → Nouveau code promo**. Reprendre les libellés exacts du BO :

| Champ du BO | Valeur à saisir |
|---|---|
| Code | `…` (3 à 32 lettres, chiffres ou tirets ; le BO met en majuscules) |
| Libellé affiché à la famille | `…` |
| Type | Campagne / Influence / Affiliation / Partenariat |
| Premier jour (inclus, heure de Paris) | jj/mm/aaaa |
| Dernier jour (inclus) | jj/mm/aaaa |
| Paiement accepté après la saisie (heures) | … (48 par défaut) |
| Plafond d'utilisations (vide = sans) | … ou vide |
| Cumul avec la grille de durée | La plus favorable (grille ou code) / Bonus (grille + points du code) |
| Durée de la remise sur l'abonnement | Toute la vie de l'abonnement / Premier mois / Trois premiers mois |
| Actif | coché / décoché |

Puis les **Tranches** (un clic sur « Ajouter une tranche » par ligne) :

| Formule | Public | Dès (mois) | Remise abonnement (points) | Adhésion offerte (%) |
|---|---|---|---|---|
| SRE en ligne / SRE à domicile / SRAIC | Nouvelle famille / Famille déjà adhérente | 0 | … | … |

Une ligne par formule × public voulu, avec « Dès (mois) » = 0 pour la même remise à toutes les durées ; ajouter des lignes
« Dès » 6, 9, 12 seulement si la remise change avec l'engagement. Deux lignes ne peuvent pas avoir la même formule, le même public
et le même « Dès ».

Enfin **ce que la famille paie selon sa durée d'engagement**, en % du prix sans remise (100 − taux), pour une formule :

| Engagement | Grille | Mois 1 à N | Ensuite |
|---|---|---|---|
| moins de 6 mois | 0 % | … % | … % |
| 6 à 8 mois | 8 % | … % | … % |
| 9 à 11 mois | 10 % | … % | … % |
| 12 mois | 12 % | … % | … % |

« N » = la durée de la remise ; « Ensuite » = la grille seule (« toute la vie » : une seule colonne, le taux du code).
Ajouter une ligne « adhésion » : prix relu → montant payé. Si les tranches diffèrent selon la durée, une table par palier.

### 4. Checklist des pièges (à passer ligne par ligne, avant le clic)

- [ ] **Le libellé est montré aux familles.** Ni prénom d'un membre de l'équipe, ni numéro de ticket, ni mot interne (« sales »,
      « campagne Q4 »). Il décrit l'offre : « Adhésion offerte et 5 % sur les 3 premiers mois ».
- [ ] **Le dernier jour est inclus** et correspond au nom du code (`…1NOV` → dernier jour le 01/11, pas le 31/10 ni le 02/11).
- [ ] **Best ou bonus** relu avec l'admin, avec le tableau des prix sous les yeux. `bonus` : points du code ≤ 35 en ligne, 38 à
      domicile et SRAIC, sinon le paiement de la famille peut être refusé alors que le BO a accepté le code.
- [ ] **Public cohérent avec les tranches.** Un code qui n'a que « Nouvelle famille » est refusé à un adhérent, et inversement ;
      une ligne « Dès 0 » par formule et public offerts, sinon une durée courte n'a aucune remise.
- [ ] **Durée de la remise** choisie à la main (le défaut est « toute la vie »).
- [ ] **Adhésion** : % calculé avec le prix relu ; 0 pour « Famille déjà adhérente ».
- [ ] **Le texte du code** : un code que l'API envoie par son nom (ex. `<CODE_HARD_CODED_IN_API>`) doit être écrit exactement ainsi ; le
      texte ne peut plus changer dès la première utilisation. Un code qui existe déjà au BO ou comme code Stripe actif est refusé.
- [ ] **Actif** coché au lancement ; décocher plus tard rend le texte à Stripe. Les codes promo internes ne marchent que si leur
      drapeau est allumé : si un code reste refusé en `notFound`, demander à l'équipe technique.

### 5. Après « Créer le code » : vérifier en lecture seule

Le BO affiche « Code … créé » et ouvre la fiche. Relire ce qui a été enregistré, sans rien changer :

```sql
SELECT code, label, kind, startsAt, endsAt, paymentGraceHours, isActive, maxRedemptions,
       stackingMode, discountedInstallments, createdAt
FROM promo_code WHERE code = 'LECODE';

SELECT t.formula, t.audience, t.fromDuration, t.subscriptionRate, t.membershipPercentOff
FROM promo_code_tier t JOIN promo_code c ON c.id = t.promoCodeId
WHERE c.code = 'LECODE' ORDER BY t.formula, t.audience, t.fromDuration;
```

Sans accès SQL de lecture, demander la capture de la fiche du code au BO (champs et tranches visibles).

Comparer à la demande, champ par champ, dans un tableau « demandé / enregistré / OK ? » :

- `startsAt` et `endsAt` sont en UTC : le premier jour inclus = `startsAt` en heure de Paris (minuit) ; le dernier jour inclus =
  `endsAt` en heure de Paris moins un jour (hiver UTC+1, été UTC+2). Exemple : dernier jour 31/12/2026 → `endsAt`
  = 2026-12-31 23:00:00 UTC.
- `stackingMode` `best`/`bonus` ; `discountedInstallments` `NULL` (toute la vie), 1 ou 3 ; `maxRedemptions` `NULL` = sans plafond.
- Chaque tranche : formule, public, `fromDuration`, `subscriptionRate`, `membershipPercentOff` ; aucune tranche en trop ni manquante.

Tout écart : dire lequel, le corriger se fait par l'admin dans le BO (écran de modification, sauf le texte du code une fois
utilisé), puis relire. Aucune écriture SQL, jamais.

## Deux exemples du 30/10

Les valeurs notées † n'étaient pas dans la demande : les redemander à l'admin, ne pas les recopier.

### `EXAMPLE1NOV` : adhésion offerte + 5 % sur 3 mois, bonus, nouvelles familles

| Champ | Valeur |
|---|---|
| Code | `EXAMPLE1NOV` |
| Libellé affiché à la famille | Adhésion offerte et 5 % de remise sur les 3 premiers mois † |
| Type | Influence † |
| Premier jour / Dernier jour | 30/10/2026 † / 01/11/2026 (le nom dit le 1er novembre, inclus) |
| Paiement après saisie / Plafond | 48 h † / vide † |
| Cumul / Durée de la remise | Bonus / Trois premiers mois |
| Actif | coché |

Tranches : SRE en ligne, SRE à domicile, SRAIC † × « Nouvelle famille » × Dès 0 × **5** points × **100** % (80 € offerts sur
une adhésion à 80 € = 100 % ; relire le prix, et pour SRAIC voir plus haut).

| Engagement | Grille | Mois 1 à 3 | Ensuite |
|---|---|---|---|
| moins de 6 mois | 0 % | 95 % du prix | 100 % |
| 6 à 8 mois | 8 % | 87 % | 92 % |
| 9 à 11 mois | 10 % | 85 % | 90 % |
| 12 mois | 12 % | 83 % | 88 % |

Adhésion : 0 € au lieu de 80 €. Piège de l'exemple : « bonus » ajoute les 5 points à la grille ; en « best » le même code ne
donnerait rien dès 6 mois (la grille y vaut déjà 8 % ou plus).

### `<CODE_HARD_CODED_IN_API>` : 20 % le premier mois, best, adhérents seulement

| Champ | Valeur |
|---|---|
| Code | `<CODE_HARD_CODED_IN_API>` (nom écrit en dur côté API : à l'identique) |
| Libellé affiché à la famille | −20 % le premier mois sur une deuxième matière † |
| Type | Campagne † |
| Premier jour / Dernier jour | 30/10/2026 † / 31/12/2026 (inclus) |
| Paiement après saisie / Plafond | **168** h / vide † |
| Cumul / Durée de la remise | La plus favorable / Premier mois |
| Actif | coché |

Tranches : SRE en ligne, SRE à domicile, SRAIC † × « Famille déjà adhérente » × Dès 0 × **20** points × **0** % (un adhérent n'a
pas d'adhésion). Aucune tranche « Nouvelle famille » : le code est refusé à une nouvelle famille, voulu ici.

| Engagement | Grille | Mois 1 | Ensuite |
|---|---|---|---|
| moins de 6 mois | 0 % | 80 % du prix | 100 % |
| 6 à 8 mois | 8 % | 80 % | 92 % |
| 9 à 11 mois | 10 % | 80 % | 90 % |
| 12 mois | 12 % | 80 % | 88 % |

Vérification : `endsAt` = 2026-12-31 23:00:00 UTC, `paymentGraceHours` = 168, `stackingMode` = `best`, `discountedInstallments` = 1,
trois lignes `existing` à 20 / 0.
