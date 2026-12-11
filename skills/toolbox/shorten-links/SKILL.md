---
name: shorten-links
description: >-
  Creates, lists, edits and tracks go.sherpas.com short links (Shlink) through
  the team MCP connector, one at a time or in bulk: one link per video in a
  YouTube list, per post, per SMS, per poster. Use whenever someone asks to
  shorten a link, e.g. « raccourcir », « faire un lien court »,
  « un lien go.sherpas.com », « un lien par vidéo / par ligne de ce fichier »,
  or asks for the clicks on a link or campaign. States the conventions (slug,
  campaign, UTM, tags) and what is never shortened: a link carrying personal
  data or a token.
compatibility: >-
  Requires the team MCP connector « Sherpas data » (<mcp-repo>), signed in
  with an @sherpas.com account, which exposes the tools liens_courts_creer,
  liens_courts_lister, liens_courts_statistiques and liens_courts_modifier.
  Without it there is nothing to do here: ask the tech team for access.
---

# Liens courts go.sherpas.com

Le connecteur d'équipe crée les liens **à ton nom** : chaque lien porte le tag
`auteur:<ton email>`, posé par le connecteur d'après ta connexion. Tu ne vois et
ne modifies que les liens créés par le connecteur ; ceux faits à la main dans
l'interface web (`<shlink-host>`) lui sont invisibles. Chaque appel
est journalisé avec son auteur et ses arguments, URL comprises.

| Outil | Pour |
|---|---|
| `liens_courts_creer` | Créer 1 à 50 liens par appel, dans une campagne (une seconde de pause entre deux liens) |
| `liens_courts_lister` | Tes liens (ceux de l'équipe avec `tous=true`), filtrés par tag, avec leurs clics |
| `liens_courts_statistiques` | Les clics d'un lien (`slug`) ou d'une campagne (`tag=campagne:<nom>`) |
| `liens_courts_modifier` | Changer l'URL longue, le titre ou les tags d'un de **tes** liens |

Il n'y a pas d'outil de suppression : un lien se supprime dans l'interface web.
Si un outil répond « clé Shlink absente », le connecteur n'est pas encore
branché : le dire, ne pas chercher de contournement (pas de clé d'API à la main).

## Ce qu'on ne raccourcit jamais

Un lien court est public : n'importe qui peut le deviner ou le retransmettre, et
l'URL longue reste dans le journal du connecteur. Refuser, et dire pourquoi, si
l'URL contient :

- un jeton ou une signature : lien de réinitialisation de mot de passe, lien
  magique de connexion, lien de paiement ou de facture personnel, lien signé
  (`token=`, `signature=`, `key=`, `X-Amz-Signature=`…) ;
- une donnée personnelle : email, téléphone, nom ou identifiant d'un élève,
  d'une famille ou d'un professeur, dans le chemin ou la requête ;
- un document privé partagé « à toute personne disposant du lien ».

Ne pas non plus changer l'URL d'un lien déjà diffusé sans l'avoir confirmé : tous
ceux qui l'ont reçu atterrissent ailleurs.

## Conventions

- **Slug** (`go.sherpas.com/<slug>`) : minuscules sans accents, chiffres et
  tirets, 60 caractères au plus, lisible (`bac-maths-derivees`). Sans slug, Shlink
  en tire un au hasard, et le lot n'est plus rejouable sans doublons : donner un
  slug dès qu'il s'agit d'un lot.
- **Campagne** (obligatoire) : même forme que le slug (`youtube-bac-2026`). Elle
  devient `utm_campaign` et le tag `campagne:<nom>`, qui sert ensuite aux
  statistiques. Une campagne par appel.
- **Source** : où le lien sera posé (`youtube`, `sms`, `instagram`, `affiche`) ;
  elle devient `utm_source` (défaut `shlink`).
- **UTM** : le connecteur ajoute `utm_source`, `utm_medium=lien-court` et
  `utm_campaign` s'ils manquent, sans toucher aux paramètres déjà là.
- **Tags libres** : quelques mots utiles au tri (`maths`, `terminale`). Les
  préfixes `auteur:` et `campagne:` sont réservés au connecteur.

## Exemple : un lien par vidéo YouTube d'une liste

1. **Lire la liste.** Un CSV, un tableur exporté ou une liste collée. Repérer
   pour chaque ligne le titre et l'URL de la vidéo. Écarter les lignes sans URL
   http(s) et les signaler.
2. **Fixer la campagne et la source** avec la personne si elle ne les a pas
   données (ex. `youtube-bac-2026`, `youtube`).
3. **Proposer les slugs** depuis les titres : minuscules, accents retirés, mots
   vides retirés si c'est trop long, tirets, 60 caractères au plus ; deux titres
   qui donnent le même slug prennent `-2`, `-3`. Montrer le tableau
   `titre → slug → URL` et attendre l'accord avant de créer quoi que ce soit.
4. **Créer par lots de 25 à 30 liens** (plafond de 50 par appel) avec
   `liens_courts_creer` (`liens` = `[{url, slug, titre, tags}]`, `campagne`,
   `source`). Compter environ **1 seconde par lien** : 30 liens ont pris 32 s
   (certains clients coupent un appel à 30 s : voir l'étape 5), 500 liens font
   17 à 20 lots et environ 9 minutes. Annoncer ce délai à la personne. Une fois
   l'accord de l'étape 3 obtenu, enchaîner les lots sans redemander d'accord,
   sauf si un lot échoue ou revient en `non tenté`. Le connecteur vérifie tout le
   lot avant de créer : une URL refusée bloque le lot, corriger la ligne et
   relancer.
5. **Lire les statuts** ligne par ligne : `créé`, `existant` (déjà créé par toi
   avec la même URL : rien à faire), `erreur` (le plus souvent un slug déjà pris :
   proposer une variante, puis relancer ces lignes seulement), `non tenté` (Shlink
   a répondu 5xx et le lot s'est arrêté : s'arrêter aussi, attendre quelques
   minutes, vérifier que `go.sherpas.com` répond, puis relancer le même lot).
   Relancer un lot entier est sans risque : ce qui existe revient en `existant`.
   Si l'appel est coupé sans réponse (délai dépassé), tout ou partie du lot est
   déjà créé : relancer le **même** lot, les lignes faites reviennent en
   `existant`.
6. **Rendre le récapitulatif** :

   | Vidéo | Lien court | URL longue | Statut |
   |---|---|---|---|
   | Les dérivées en 10 min | go.sherpas.com/bac-maths-derivees | https://www.youtube.com/watch?v=…&utm_source=youtube&… | créé |

   et proposer le même tableau en CSV (`titre,lien_court,url,statut`) à coller
   dans le tableur d'origine.

Variante courante : un lien **vers sherpas.com** à poser dans la description de
chaque vidéo, pour savoir quelle vidéo amène du trafic. Même recette, avec l'URL
de la page Les Sherpas comme destination, `source=youtube`, et le slug de la
vidéo pour distinguer les liens.

## Suivre les clics

- Une campagne : `liens_courts_statistiques` avec `tag=campagne:<nom>` (nombre de
  liens, clics hors robots).
- Lien par lien : `liens_courts_lister` avec `tag=campagne:<nom>` (100 par page,
  champ `clics`), à trier en tableau du plus cliqué au moins cliqué.
- Un lien : `liens_courts_statistiques` avec `slug=<slug>`.

## Modifier un lien

`liens_courts_modifier` avec le slug et seulement ce qui change (`url`, `titre`,
`tags`). Les tags donnés remplacent les tags libres ; auteur et campagne restent.
Si l'`url` change sans UTM, ajouter `source` avec la valeur d'origine (visible
dans l'`url` du lien, `utm_source=`) : sinon `utm_source` devient `shlink`.
Le lien d'un collègue est refusé : le lui demander, ou passer par l'interface
web.
