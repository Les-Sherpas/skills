---
name: review-pr-board
description: >-
  Relit les pull requests d'une liste aux conventions Les Sherpas : trouver ce qui est en
  attente sur le tableau de bord, trier chaque PR entre une relecture rapide et une relecture
  approfondie selon sa taille et le risque métier qu'elle porte, faire relire chaque PR par un
  agent indépendant dans un contexte neuf, escalader les relectures faibles, puis passer à
  `Reviewed` les PR acceptées sur le projet GitHub #4. Utilise ce skill dès qu'il s'agit de
  relire ou vérifier plusieurs PR sur nos dépôts — « relis ces PR », « regarde ce qui est en
  Ready for review », « dis-moi ce qui a besoin de mes yeux », ou un fil Slack qui en contient
  la liste. Ne remplace pas une relecture de code par un humain : il trie et prépare la décision.
compatibility: >-
  La CLI `gh` authentifiée, avec le scope `project`, et un accès en lecture aux dépôts
  Les-Sherpas ainsi qu'au projet #4. Un agent capable de lancer des sous-agents donne la
  relecture indépendante ; sans cela, la même méthode s'exécute en série. Lire une liste depuis
  Slack suppose le serveur MCP Slack.
  En option, le skill `ub-mode` (README, Install) et `uv` ajoutent sa grille à la relecture.
---

# Relire les PR Les Sherpas

Entrée : une liste de PR, ou quelque chose qui en contient une. Sortie : un verdict par PR, les
PR acceptées passées à `Reviewed` sur le tableau, et un rapport. Rien d'autre n'est écrit.

## Valeurs par défaut

| Réglage | Valeur |
| ------- | ------ |
| Dépôts | `<api-repo>`, `<bo-repo>`, `<front-repo>` (owner `Les-Sherpas`) |
| Tableau de bord | projet GitHub #4, owner `Les-Sherpas` (« ⛰ Les Sherpas - Marketplace »), champ `Status` |
| Relecteurs | un sous-agent indépendant par PR, dans un contexte neuf — jamais le contexte qui a écrit la liste |

Ce que dit l'utilisateur l'emporte toujours sur ce tableau.

## 1. Trouver les PR à relire

| Entrée | Comment la lire |
| ------ | --------------- |
| URLs, `repo#N`, `#N` seul | tel quel ; un numéro seul appartient au dépôt par défaut où il existe — s'il existe dans plusieurs, demander |
| Tableau de bord, statut « Ready for review » | `gh project item-list 4 --owner Les-Sherpas --query 'is:pr is:open status:"Ready for review"' -L 500 --format json` — la limite par défaut est 30 |
| Fil Slack | le message parent et toutes ses réponses |
| Issue ou PR GitHub | `gh issue view` / `gh pr view` avec `--comments`, plus les PR liées |
| Recherche (« mes PR ouvertes », « tout ce qu'a fait untel cette semaine ») | `gh search prs` avec les bons qualificatifs |
| Fichier local, page Notion | lire le fichier, ou le MCP de ce service |

Compter une PR citée deux fois une seule fois. Écarter les PR fusionnées ou fermées, en les
nommant dans le rapport. Si la liste est ambiguë (« les PR d'hier »), la montrer avant de lancer
la moindre relecture.

## 2. Trier : quelle profondeur pour quelle PR

- **Rapide** : petit, mécanique ou local — texte, config, renommages, champ de DTO isolé,
  tests seuls. Environ moins de 200 lignes changées.
- **Approfondie** : tout le reste, et en particulier ce qui touche :
  - les migrations ou `db/`
  - l'argent, les factures, le financement
  - l'authentification ou les permissions
  - la planification des cours et des réservations (`courseOccupiesTeacherSlot` et ses appelants)
  - les contrats entre modules et les DTO orval
  - la concurrence
  - plus d'un module à la fois

En cas de doute : approfondi. Écrire le choix et sa raison pour chaque PR — cela va dans le
rapport.

## 3. Un relecteur indépendant par PR

Nom du relecteur : `pr-<N>`, ou `pr-<repo>-<N>` si deux dépôts partagent un numéro. Chaque
relecteur travaille dans une copie du dépôt où la PR est extraite, jamais dans un checkout que
quelqu'un utilise :

```sh
gh pr checkout <N> --detach    # dans une copie du dépôt de la PR
npm ci                         # laisser finir avant de démarrer le relecteur
```

Dans un agent qui sait lancer des sous-agents, démarrer tous les relecteurs **avant** d'en
attendre un seul. Sinon, la même boucle en série.

Dans un agent qui a `herdr`, chaque relecture prend son propre worktree — jamais votre checkout
ni votre pane :

```sh
herdr worktree create --cwd <copie> --branch review/pr-<N> --label pr-<N> --no-focus
herdr agent start pr-<N> --kind omp --pane <pane_id> -- --model <modèle choisi>
herdr agent prompt pr-<N> "<brief ci-dessous, <URL> remplie>"
herdr agent wait pr-<N> && herdr agent read pr-<N> --source recent-unwrapped --lines 400
```

Sans `herdr`, la même chose dans un simple sous-agent par PR : le brief ne change pas, seul le
moyen de l'isoler change. Laisser les worktrees en place à la fin — l'utilisateur les inspecte.

### Brief du relecteur

```
Tu relis la PR <URL>, extraite dans cette copie du dépôt.
1. Lis la description de la PR, le ticket lié, l'état de la CI et les commentaires existants.
2. Vérifie la justesse par rapport à l'intention annoncée, et les cas limites.
3. Cherche le risque de perte de données ou de migration, et les problèmes de sécurité.
4. Vérifie les contrats d'API et de DTO, et le suivi des conventions d'AGENTS.md.
5. Vérifie les tests manquants ou faibles. Lance ce que la PR touche, dis exactement ce que tu
   as lancé et ce que tu n'as pas pu lancer.
5 bis. Si le skill `ub-mode` est installé et `uv` sur le `PATH` : charge ub-mode et relis le diff
   avec ses principes qui s'appliquent : un test qui échoue sans le changement (vérifie-le en le
   lançant sur la base quand c'est faisable), la cause racine et non une garde qui masque l'erreur,
   un test du comportement vu par l'appelant, la plus petite modification, une décision à un seul
   endroit, les données vérifiées à l'entrée. Lance, sur les fichiers source modifiés
   (`git diff --name-only origin/<base>...HEAD`) :
   `uvx --from git+https://github.com/unclebob/crapper crapper <fichiers>` (`--no-coverage` si
   la suite avec couverture ne tourne pas ici, et dis-le) et
   `uvx --from git+https://github.com/unclebob/dryer dryer --threshold 0.8 <fichiers>`. Une
   fonction touchée à CRAP 10 ou plus, ou un doublon introduit, est un constat. `mutator` n'est
   pas demandé. Sans ub-mode ou `uv`, relis comme avant et dis-le dans ta réponse.
6. En lecture seule : aucun push, aucun commentaire ni approbation GitHub, aucun message Slack.
7. Rends :
   - verdict : `accept`, `human-look` ou `block`
   - constats numérotés, chacun avec : gravité, fichier:ligne, preuve, correction proposée, et
     relecture humaine oui/non. Un oui nomme les fichiers ou fonctions exactes à lire et
     pourquoi — dans le constat, pas dans une liste à part.
   - confiance, et ce que tu n'as pas pu vérifier
Le seuil d'`accept` : aucun constat au-dessus du détail, CI verte, comportement vérifié en
l'exécutant. En cas de doute, le verdict est `human-look`.
```

## 4. Escalader

Un relecteur rapide qui rend une confiance faible ou un constat non trivial repasse en
approfondi avant la décision : nouveau relecteur, même copie, nom `pr-<N>-fort`. Ses constats
remplacent ceux de la relecture rapide.

## 5. Décider, puis mettre le tableau à jour

Lire chaque relecture de façon critique : le verdict est le vôtre, pas celui du relecteur. Pour
chaque PR acceptée, vérifier qu'elle est bien sur le tableau (`gh pr view <url> --json
projectItems`), puis :

```sh
gh project item-edit 4 --owner Les-Sherpas --url <url> --field Status --value Reviewed
```

Une PR absente du tableau se signale, ne s'y ajoute pas. C'est la seule écriture autorisée :
aucun push, aucun commentaire, aucune approbation, aucun message Slack. Laisser les copies de
relecture en place pour que l'utilisateur puisse les inspecter.

Fini quand chaque PR a un verdict et un statut de tableau posé ou expliqué.

## 6. Rapport

Deux tableaux, puis quelques lignes par PR.

**PR**

| PR | Dépôt | Profondeur (pourquoi) | Verdict | Risque principal | Tableau |
| -- | ----- | --------------------- | ------- | ---------------- | ------- |
| #1234 | <api-repo> | approfondie (migration) | human-look | #2 | non posé : human-look |

**Constats** — tous ceux de toutes les PR, numérotés à la suite. La relecture humaine est ici, en
colonne, jamais dans une liste à part.

| # | PR | Gravité | Emplacement | Constat et preuve | Correction proposée | Relecture humaine |
| - | -- | ------- | ----------- | ----------------- | ------------------- | ----------------- |
| 1 | #1234 | haute | `db/migrations/0042.sql:12` | supprime `invoices.funding_id` sans backfill | backfill avant la suppression | oui — lire la migration descendante et `FundingService.link` |

Une PR sans constat n'a pas de ligne. Puis 1 à 3 lignes par PR avec votre propre avis, en citant
les numéros de constats, y compris là où vous n'êtes pas d'accord avec le relecteur et dans quel
sens vous avez tranché.
