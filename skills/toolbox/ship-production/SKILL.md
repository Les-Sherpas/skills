---
name: ship-production
description: >-
  Mène une release Sherpas en production de bout en bout, dans l'ordre,
  sur un périmètre au choix (API, front, back-office ; les trois par défaut) :
  état des lieux par dépôt, annonce du début sur #builders et #changelog,
  dispatch du workflow Deploy avec le SHA de `dev`, suivi du run, vérification
  AWS du SHA en ligne, annonce de fin sur #builders, changelog sur #changelog,
  passage en « Deployed » sur le board GitHub (projet 4). `--quiet` : aucun
  message Slack. La vidéo démo n'est plus faite par release : une seule vidéo
  par jour, le matin, avec `make-demo-video`.
  Utilise ce skill dès qu'il est question de mettre en
  production — « release l'API / le BO / le front », « déploie la release en
  prod », « fais le changelog de ce qu'on vient de
  livrer » — ou de dérouler la séquence
  annonce → release → vérification → annonce → changelog, même sans le mot
  « release ». Pas pour un hotfix (un correctif seul par-dessus la prod en
  cours) : chaque dépôt porte son propre skill `ship-hotfix`.
compatibility: >-
  Les trois dépôts Les-Sherpas (<api-repo>, <bo-repo>, <front-repo>),
  la CLI `gh` authentifiée sur ces dépôts, un accès AWS en lecture à Elastic
  Beanstalk (compte <AWS_ACCOUNT_ID>, eu-west-3), un compte de test prod (phase 5 bis), le Slack Les-Sherpas
  (canaux #builders et #changelog), et le skill compagnon
  `post-deploy-changelog` (phase 7), du même dépôt, installé.
---

# Release Sherpas en production

Une release, c'est un préflight puis neuf phases (la 5 bis, le contrôle connecté, comprise), dans cet ordre. Aucune ne se saute : les
messages encadrent le déploiement, le changelog vient après la vérification, et le board
se met à jour sur ce qui est réellement en ligne.

| # | Phase | Ce qui est produit | Où |
| - | ----- | ------------------ | -- |
| 0 | Préflight | les dépendances disponibles : outils, GitHub, AWS, clones, skills | local |
| 1 | État des lieux | ce qui est en ligne, ce qui part, par dépôt du périmètre | local + AWS |
| 2 | Brouillons | les textes exacts, validés par l'utilisateur | chat |
| 3 | Début | « je lance la release » ; « attention, mise en production, fin vers HH:MM » | #builders, #changelog |
| 4 | Release | le dispatch et le run suivis jusqu'au bout, dépôt par dépôt | GitHub Actions |
| 5 | Vérification | le SHA réellement en ligne, lu dans AWS | AWS |
| 5 bis | Contrôle connecté | un compte de test lit les routes que les familles appellent en premier ; arrêt à la première réponse hors 2xx | API en ligne |
| 6 | Fin | SHA, label, run, tag, par application livrée | #builders |
| 7 | Changelog | ce qui change, en langage clair | #changelog |
| 8 | Board | les PR livrées et les issues qu'elles ferment, en « Deployed ✅ » | GitHub, projet 4 |
| 9 | Rappel vidéo | une ligne dans le récap : la vidéo du jour se fait le matin, une seule pour toutes les mises en prod de la veille | chat |

Détail des dépôts, des commandes de dispatch et de la lecture de l'état en ligne :
`references/repos.md`. Canaux et règles de forme des messages : `references/messages.md`.
Les quatre messages texte sont des **modèles à recopier**, un fichier par message :

| Message | Canal | Modèle |
| ------- | ----- | ------ |
| Début de release | #builders | `references/templates/release-start.md` |
| Mise en production en cours | #changelog | `references/templates/release-start-changelog.md` |
| Fin de release | #builders | `references/templates/release-end.md` |
| Changelog | #changelog | `references/templates/changelog.md` (le gabarit appartient à `post-deploy-changelog`) |

Une release envoie **exactement ces quatre messages**, un de chaque, quel que soit le nombre
d'applications livrées : chaque message agrège les applications du périmètre. Jamais un
message par dépôt, jamais un second message « pour compléter ».

## Périmètre et `--quiet`

L'utilisateur dit quelles applications partent : `api`, `front`, `bo` (back-office), seules ou
combinées — « release l'API et le BO », `ship-production api bo`. Sans précision, le périmètre
est **les trois**. Un dépôt hors périmètre ne se lit pas, ne se dispatche pas, et ne se cite
dans les messages #builders que pour dire qu'il n'est pas concerné.

`--quiet` : **aucun message**, sur aucun canal. Les phases 3, 6 et 7 ne postent rien, le
contrôle de messagerie du préflight se saute, et la phase 2 se réduit au go de production.
Le déploiement, son suivi et la vérification AWS restent entiers ; le résultat se rapporte
dans le chat.

## 0. Préflight — les dépendances d'abord

Avant tout, vérifier que ce dont le périmètre dépend est là : l'outillage, l'accès GitHub à
ses dépôts, un accès AWS en lecture au SHA en ligne de l'API et du front (le BO n'en demande
pas), le skill compagnon. Le script les interroge un par un, imprime le remède quand l'un
manque, et sort en erreur dès qu'une dépendance bloquante est absente. Il prend le périmètre
en arguments, sans argument les trois. `$SKILL_DIR` est la notation du dossier de ce skill —
pas une variable exportée :

```sh
$SKILL_DIR/scripts/preflight.sh api bo
```

Corriger chaque `FAIL` **avant** de commencer une phase, jamais pendant. Deux variables
d'environnement adaptent le préflight à la machine qui l'exécute : `AWS_PROFILE` quand la
chaîne d'identifiants par défaut réclame un MFA interactif, `SKILLS_STORES` quand les skills
vivent dans un autre dossier.

**Le compte de test** (API et front dans le périmètre) : la phase 5 bis a besoin de quatre variables
d'environnement, listées en tête de `scripts/controle-connecte.sh`. Le préflight les vérifie. Absentes :
les demander à la pilote, qui les fournit par son gestionnaire de secrets — le mot de passe ne se colle
jamais dans le chat ni dans un fichier.

**Le contrat front → API** (front dans le périmètre) : l'API refuse tout champ qu'elle ne connaît pas
(`forbidNonWhitelisted`), donc un front qui envoie un champ encore réservé à `dev` de l'API casse la
route dès sa mise en ligne (front#5678). Le préflight lance `scripts/contrat-front-api.sh` : les champs
ajoutés aux DTO de corps et de requête de l'API depuis son SHA en ligne, cherchés comme clés d'objet
dans le code ajouté au front depuis le sien. Un champ trouvé est un `FAIL` si l'API n'est pas du
périmètre ; avec l'API dans le périmètre, un `WARN` qui impose l'ordre : l'API d'abord, vérifiée en
ligne (phase 5), puis le front. Le rapprochement se fait par nom : un faux positif (un nom commun
repris pour autre chose) se lit dans le fichier cité et se dit à l'utilisateur, qui tranche.

**La messagerie** se contrôle par un appel, et par l'agent : les serveurs MCP vivent dans la
configuration de l'agent, hors de portée d'un script. Avant la phase 3, appeler une fois
l'outil de messagerie — lire le dernier message de chaque canal visé (#builders et #changelog). C'est le contrôle qui
prouve que le serveur répond ; sans réponse, la release ne se lance pas.

Le premier envoi est aussi le vrai test d'écriture, et il précède le dispatch : un refus se voit
donc avant que quoi que ce soit d'irréversible ait eu lieu.

## 1. État des lieux par dépôt

Une ligne par dépôt du périmètre, avec sa durée et sa façon de savoir ce qui est en ligne —
jamais une seule réponse globale : `references/repos.md` porte le tableau et les commandes.

Ce qu'il faut sortir de cette phase, pour chaque dépôt du périmètre :

- **la cible** : le SHA complet de `dev`, lu par l'API GitHub
  (`gh api repos/<org>/<repo>/commits/dev --jq .sha`), ou un commit plus ancien si
  l'utilisateur en désigne un ;
- **le SHA en ligne**, lu dans AWS ou dans le dernier déploiement prod, jamais déduit d'un tag ;
- **la plage** entre les deux, qui est le contenu du changelog (phase 7) — l'API de
  comparaison la rend (`gh api repos/<org>/<repo>/compare/<en-ligne>...<cible>`).

Tout passe par `gh`. Un clone local sert à juger à blanc avant de dispatcher : c'est une
commodité, pas une dépendance.

**Livraisons ops (<ops-repo>).** Le changelog reprend aussi ce que l'ops a livré, qui
n'a pas de commit dans la plage : les issues de `<org>/<ops-repo>` au label `ops`, au statut
« Deployed ✅ » du projet 4, avec « Vérifié en prod » = « Oui », passées en Deployed depuis la
release précédente. Une issue non vérifiée ne se prend jamais. Une seule requête GraphQL les
donne. `SINCE` se relève **ici, avant le dispatch**, et se garde pour la phase 7 :
après la release, le dernier run réussi serait la release elle-même. C'est, sur les dépôts
du périmètre, le plus ancien des derniers runs `Deploy` réussis, au format `…Z`
(`gh run list -R <org>/<repo> -w Deploy --status success -L1 --json updatedAt --jq '.[0].updatedAt'`).
`updatedAt` est la dernière modification de la fiche, pas la date exacte du passage en Deployed :
la plage est approchée, relire la liste avant de l'annoncer. Aucun résultat : aucune livraison
ops cette fois, ne rien inventer.

```sh
gh api graphql -f query='query{search(type:ISSUE,first:100,query:"repo:<org>/<ops-repo> label:ops is:issue sort:updated-desc"){nodes{... on Issue{number title url projectItems(first:5){nodes{updatedAt project{number} status:fieldValueByName(name:"Status"){... on ProjectV2ItemFieldSingleSelectValue{name}} verifie:fieldValueByName(name:"Vérifié en prod"){... on ProjectV2ItemFieldSingleSelectValue{name}}}}}}}}' |
  jq -r --arg since "$SINCE" '.data.search.nodes[] | {title,url,p:(.projectItems.nodes[]|select(.project.number==4))} | select(.p.status.name=="Deployed ✅" and .p.verifie.name=="Oui" and .p.updatedAt>=$since) | "\(.url) \(.title)"'
```

Trois verdicts possibles, et ils se disent à l'utilisateur **avant** d'annoncer quoi que
ce soit :

| Verdict | Quand | Ce qu'on fait |
| ------- | ----- | ------------- |
| Rien à livrer | la cible est déjà en ligne | on le dit, on ne redéploie pas : le même commit reconstruit le même paquet |
| Release | la cible est sur `dev` et postérieure | le déroulé complet |
| Refus | la garde refuse le SHA | on lit le message de la garde, on ne contourne jamais |

Un dépôt en retard de plusieurs jours se déploie quand même (c'est le cas normal du front,
qui part moins souvent que l'API) — la plage du changelog s'allonge d'autant.

Avant de dispatcher l'API ou le front, la garde du dépôt sait juger à blanc, si un clone du
dépôt est à portée :

```sh
DEV_REF=origin/dev .github/scripts/assert-deployable.sh check <sha-40>
```

Elle imprime `release`, ou refuse en nommant la raison. Le contrôle à blanc évite de lancer un
run pour rien : la garde du run tranche de toute façon, et un SHA qu'elle refuse fait échouer
le job `guard`, sa raison dans le log.

## 2. Brouillons, puis accord explicite

Rien ne part sans que l'utilisateur ait vu les textes. Montrer les brouillons, et
faire confirmer en même temps :

- **les textes** des quatre messages : début et fin #builders, annonce et changelog #changelog ;
- **le canal** de chacun, nommément — `#builders` est interne à l'équipe, `#changelog` parle à
  toute l'entreprise : se tromper envoie le bon texte au mauvais public ;
- **le go de production** : un déploiement prod est irréversible dans ses effets
  (les utilisateurs le reçoivent tout de suite ; l'API exécute ses migrations).
  L'accord doit porter sur cette release-ci, jamais sur une release précédente.

Une question, groupée, avec les brouillons affichés en clair : contenu, canal, go. Une
précision demandée ensuite se recompose en un nouveau brouillon, pas en une retouche
silencieuse.

## 3. Annonces de début, sur #builders puis #changelog

Juste avant le premier dispatch, pas la veille. Deux messages, un par canal, chacun couvrant
tout le périmètre.

**#builders** : un bloc par application livrée — le SHA, ce qu'il contient en une ligne (les
numéros de PR suffisent), les migrations de l'API — puis quand la fin sera annoncée. Une
application hors périmètre ou déjà à jour se dit aussi — sinon la question se pose dans le fil.
Modèle `references/templates/release-start.md`, recopié tel quel.

**#changelog** : purement informatif — une mise en production commence, elle dure tant de
minutes, fin attendue vers telle heure. Durée = somme des durées de run du périmètre
(`references/repos.md`), les dépôts partant l'un après l'autre ; heure = maintenant + durée.
Modèle `references/templates/release-start-changelog.md`, recopié tel quel.

## 4. Dispatch et suivi

Une release est un dispatch manuel du workflow `Deploy` du dépôt, depuis `dev`, avec le
SHA complet en entrée. Commande exacte par dépôt : `references/repos.md`.

- **Suivre le run** jusqu'à sa conclusion, en tâche de fond : jamais de sondage actif, et
  pas d'autre travail lancé en parallèle sur la même prod. Les durées usuelles sont dans
  `references/repos.md` (l'API ~13-16 min, le front ~28 min).
- **Un dépôt après l'autre** : chaque dépôt a son run, son tag et son label, et un run se
  suit jusqu'au bout avant de lancer le suivant.
- **Un run rouge arrête tout.** On lit les jobs en échec, on rapporte, et on ne poste pas la
  fin : un run rouge laisse la production inchangée, sauf si l'étape de déploiement a tourné
  avant l'échec — ce qui se lit dans le run.
- Le workflow ouvre un tag `prod-<numéro>` (API et front) : il sert de journal, on n'y
  touche pas à la main.

## 5. Vérification dans AWS

Un run vert atteste que le déploiement est passé ; il ne prouve pas ce que la production
exécute. La preuve est le label de version de l'environnement et la version de **chaque**
instance, relus après coup.

Des droits de lecture suffisent : cette vérification ne demande ni session d'administration
ni code MFA. Commandes, cas d'échec et ce qu'ils veulent dire : `references/repos.md`.

Ce qui compte : le SHA du label égale la cible, le statut est `Ready`, et les instances
tournent **toutes** la même version (une version mixte, c'est un déploiement roulant
arrêté à mi-chemin, et c'est un incident à traiter avant d'annoncer quoi que ce soit).

Le BO ne se lit pas dans Elastic Beanstalk : il publie un paquet statique sur S3, sans
historique de version. Sa preuve est le run de déploiement prod lui-même.

## 5 bis. Contrôle connecté (API et front)

Un SHA correct en ligne ne prouve pas que les routes répondent : le 12/11, une MEP API à 10 h 30 a mis
100 % des `GET /calendar/private/get-calendar/...` en 400 pendant deux heures, SHA et santé EB parfaits. La
seule preuve est un appel connecté, donc un compte de test. Après la vérification AWS du **dernier**
dépôt API ou front du périmètre, avant l'annonce de fin :

```sh
$SKILL_DIR/scripts/controle-connecte.sh https://api.sherpas.com https://www.sherpas.com
```

Le script connecte le compte de test, lit en `GET` le calendrier privé d'un professeur (essai et cours
régulier), les routes d'initialisation du tunnel de paiement et les moyens de paiement, puis la page
d'accueil du front. Aucun achat, aucune écriture hors la connexion. Il s'arrête à la première route
hors 2xx (3xx accepté pour la seule page du front). L'URL de l'API doit être en https : les identifiants du compte partent dessus.

| Sortie | Ce que ça veut dire | Suite |
| --- | --- | --- |
| 0 | tout répond | poursuivre : annonce de fin |
| 1 `ARRÊT : GET <route> → <code>` | une route répond hors 2xx (4xx, 5xx, redirection) | **arrêt de la release** : ni annonce de fin, ni changelog, ni board. Alerter l'utilisateur tout de suite en nommant la route et le code ; le correctif ou le retour arrière est sa décision |
| 2 | configuration absente | la demander à la pilote, relancer ; une release n'est pas annoncée sans ce contrôle |
| 3 | connexion refusée | identifiants du compte de test ou connexion cassée : le dire, ne rien annoncer |

Vaut aussi en `--quiet` (aucun message Slack, l'alerte se dit dans le chat). Une route que le compte
de test ne peut légitimement pas lire (état de sa conversation) se règle en corrigeant le jeu de test
du compte, jamais en retirant la route du script.

## 6. Annonce de fin, sur #builders

Une seule, après la vérification du **dernier** dépôt du périmètre — pas une par dépôt. Elle
porte les faits vérifiables de chaque application livrée : le SHA, le label lu dans AWS, l'URL
du run, le tag ; et l'état de celles qui n'ont pas bougé. Une release en plusieurs dépôts se
termine par une phrase qui dit qu'ils sont alignés.

Modèle `references/templates/release-end.md`, recopié tel quel.

## 7. Changelog, sur #changelog

La rédaction (langage clair, une ligne par sujet, emoji de catégorie, filtrage des
commits purement internes, brouillon avant envoi) et le gabarit du message appartiennent au
skill `post-deploy-changelog` : le charger, le suivre, et le laisser seul porter ces règles.

Les règles propres au changelog d'une release — la plage, le correctif parti plus tôt en
hotfix, la fonctionnalité derrière un drapeau éteint, un seul message pour tout le périmètre —
sont dans `references/templates/changelog.md`.

## 8. Board GitHub, projet 4

Une fois la vérification faite et le changelog posté, le board doit refléter ce qui tourne
en production : chaque PR de la plage livrée passe en **« Deployed ✅ »**, ainsi que les
issues qu'elle ferme. Une PR ou une issue absente du projet y est ajoutée. Les éléments déjà
« Deployed ✅ » ou « cancelled » ne bougent pas.

Pour chaque dépôt livré, avec la plage de l'état des lieux (SHA en ligne avant) et le SHA
vérifié en phase 5 :

```sh
$SKILL_DIR/scripts/board-deployed.sh <repo> <sha-avant> <sha-après> --dry-run   # relire
$SKILL_DIR/scripts/board-deployed.sh <repo> <sha-avant> <sha-après>
```

Le script lit les PR dans les titres des commits de squash (`(#n)`), ignore une PR non
fusionnée, et imprime chaque passage. Cette phase vaut aussi en `--quiet` : elle n'envoie
aucun message. Elle ne se fait jamais sur un run rouge ni avant la vérification AWS : le
board dit ce qui est en ligne, pas ce qui a été dispatché.

## 9. Rappel : la vidéo du jour

Une release ne fabrique pas de vidéo. Avec plusieurs mises en production par jour, il y a une seule
vidéo, le matin, avec le skill `make-demo-video` (« vidéo du jour ») : elle couvre les mises en production de
la veille. Cette phase ne fait que le dire dans le récap de fin, en chat, avec les liens des messages de la
release : « La vidéo du jour, faite le matin avec `make-demo-video`, couvrira cette release. » Rien ne la déclenche seul.

## Ce qui ne se fait jamais

- Dispatcher depuis une autre référence que `dev` — la garde refuse, et c'est elle qui a
  raison.
- Poster ou dispatcher sur un accord implicite, ou réutiliser l'accord d'une release
  précédente.
- Annoncer la fin ou le changelog d'une release dont le contrôle connecté (5 bis) n'a pas
  passé, ou le sauter parce que « le SHA est bon ».
- Redéployer un dépôt déjà à la cible pour « être sûr » : même commit, même paquet.
- Éditer un message envoyé pour le corriger, ou contourner la garde pour faire passer un
  SHA qu'elle refuse.
- Déclencher quelque chose qui n'est pas prévu par l'utilisateur parce qu'il n'y a « rien
  à faire » sur un dépôt — un dépôt à jour se constate et se dit, rien de plus.
- Poster un message de plus que prévu (un par dépôt, un « pour compléter »), ou quoi que ce soit en
  `--quiet`.
