---
name: herdr-dashboard
description: >-
  Installe, configure et dépanne le tableau de bord herdr des builders Les
  Sherpas : trois panes à droite de la session de l'agent, « avancement des
  chantiers » (le principal : épopées du projet 4, barres de progression par
  sous-issue, qui doit bouger sur les PR), « suivi » (tes actions et les PR à
  relire) et « board GitHub » (colonnes du projet et état des PR de l'équipe).
  Utilise ce skill quand quelqu'un veut « le tableau de bord », « les panes
  d'avancement », « le board dans herdr », veut le réinstaller, y ajouter son
  équipe, ses absences ou ses chantiers masqués, comprendre la légende d'une
  barre ou de la colonne « attend », ou quand un pane affiche une erreur ou
  épuise le quota GitHub. Pas pour modifier le board GitHub lui-même.
compatibility: >-
  herdr (multiplexeur de terminal, serveur démarré), le binaire
  `<dashboard-repo>` (tap Homebrew <org>/tap, ou `cargo install`), python3
  (lecture JSON d'install.sh), macOS ou Linux, la CLI `gh` authentifiée avec le scope `read:project` et l'accès à
  l'organisation et au projet configurés (Les-Sherpas, projet 4 par défaut).
  Le compteur d'agents optionnel ne compte que les sous-agents omp.
---

# Tableau de bord herdr

Trois panes herdr, chacun qui lance `<dashboard-repo> --panel <nom>` en boucle. Le binaire lit GitHub avec ta session
`gh` (aucun jeton à saisir) et ne modifie rien sur GitHub. Son code, sa configuration et son quota sont dans son README :
`brew info <org>/tap/<dashboard-repo>` ou `github.com/<org>/<dashboard-repo>`.

| Pane | Commande | Rafraîchi | Pour qui |
|------|----------|-----------|----------|
| Avancement des chantiers | `<dashboard-repo> --panel avancement` | 30 min | tout le monde : le pane principal |
| Suivi | `<dashboard-repo> --panel suivi` | 10 min | optionnel : ta liste d'actions, les PR à relire |
| Board GitHub | `<dashboard-repo> --panel board` | 10 min | optionnel : compteurs du projet et état des PR de l'équipe |

## Installer

```sh
HOMEBREW_GITHUB_API_TOKEN=$(gh auth token) brew install <org>/tap/<dashboard-repo>
gh auth setup-git
npx -y skills@latest add https://github.com/<org>/agent-skills.git --skill herdr-dashboard -g --yes --agent universal
~/.agents/skills/herdr-dashboard/scripts/install.sh
```

`install.sh` vérifie `<dashboard-repo>`, `gh auth status` (et le scope `read:project`) et herdr, écrit la configuration
par défaut si elle n'existe pas, puis crée les panes. Il s'arrête avec un message clair au premier prérequis manquant. Il
est idempotent : relancé, il ne crée rien de plus.

| Option | Effet |
|--------|-------|
| (aucune) | crée un workspace herdr « dashboard » : ton terminal à gauche, les panes à droite |
| `--here` | coupe le pane courant (à lancer depuis herdr) : ton agent reste à gauche, les panes viennent à droite |
| `--no-suivi` | sans le pane « suivi » |
| `--no-board` | sans le pane « board GitHub » |

Hauteurs de la colonne de droite : suivi 19 %, avancement 64 %, board 17 % (avancement seul : toute la colonne). Pour
reconstruire la disposition : ferme le workspace « dashboard » (ou les panes), relance `install.sh`. Un pane sorti avec
`q` ne repart pas tout seul ; chaque pane relance sa commande si elle plante (`until <dashboard-repo> …; do sleep 5; done`).

Rien n'est à configurer pour démarrer : sans fichier, tu vois l'organisation Les-Sherpas, le projet 4, ton login
GitHub (`gh api user`) et aucun autre prénom que les logins.

## Lire le pane « avancement »

Un chantier est une issue ouverte du projet qui a des sous-issues et dont la parente est absente ou fermée. Une ligne
par chantier : nom, barre, %, fait/total, date du dernier mouvement, qui attend. Sous un chantier, une ligne indentée
(2 espaces de plus par niveau) par sous-issue qui est elle-même parente.

| Élément | Sens |
|---------|------|
| `█` vert | ticket terminal fermé |
| `█` bleu | fusionné, pas encore en prod (colonne Merged ou Deployed) |
| `▓` magenta | en revue (In review, Reviewed) |
| `▒` jaune | en cours (In progress) |
| `░` | à faire |
| `%` et `fait/total` | tickets terminaux fermés / total ; les tickets fermés « non planifiés » et la colonne `cancelled` sortent du calcul |
| date | dernier mouvement d'un ticket du chantier |
| nom grisé | rien en revue, en cours ou fusionné, et rien bougé depuis 7 jours |
| groupes | par contributeur (les assignés de l'épopée, toi d'abord), le plus avancé en premier |
| `⏸` | la personne est absente (config `absences`) |

Colonne « attend » (qui doit bouger), pour les PR ouvertes qui ferment un ticket du chantier :

| Situation | Qui attend |
|-----------|-----------|
| relecteur demandé, pas de revue | le relecteur |
| approuvée sur le dernier commit, pas fusionnée | toi (c'est à toi de fusionner) |
| changements demandés | l'auteur |
| brouillon, ou sans relecteur demandé | personne |
| sous-ticket ouvert cité par une ligne de ton fichier d'actions | toi |
| sous-ticket « To Do » sans PR | « à lancer » |
| sous-ticket listé dans le fichier des attentes externes | le prénom indiqué |
| aucun des cas | « personne » |

Ne sont pas affichés : les chantiers vides, masqués, ou à 100 % (seulement comptés dans le pied), et les parentes à
100 %. Pane trop court : les sous-lignes sautent d'abord (les dernières en premier), puis les titres de groupe, puis
la légende ; un chantier de premier niveau n'est jamais coupé. Touches : `r` rafraîchit tout de suite, `q` quitte.
`<dashboard-repo> --audit` (à la main, une fois) liste les épopées ouvertes de l'organisation absentes de la vue (hors
du projet, masquées, vides).

## Les deux autres panes

**Suivi** : ce qui t'attend, en quatre groupes (« À décider », « À faire », « À approuver », « À envoyer »), puis
« PR à toi » (PR où ta relecture est demandée, tes PR à CI rouge). Les groupes viennent de ton fichier d'actions
(`actions_file`), une ligne par action :

```
- [type] action · échéance · lien · créé JJ/MM
```

`type` vaut `décider`, `faire`, `approuver` ou `envoyer` ; l'échéance est `JJ/MM` (ou `JJ/MM 10h`) ou `—` ; le lien est
libre. Une ligne dont le lien est une PR fusionnée ou approuvée sur son dernier commit est retirée du fichier par le
pane. Une notification macOS silencieuse rappelle les « À décider » toutes les 10 minutes.

**Board** : pour chaque colonne (En cours, En revue, Fusionnées pas en prod), le nombre de PR et d'issues du projet ;
puis, par personne de l'équipe, les relectures demandées, ses PR et issues ouvertes et cinq compteurs : `✓` fusionnables
(approuvée par un humain sur le dernier commit, CI verte, sans conflit), `↺` approbation perdue après un push, `✎`
changements demandés, `✗` CI rouge, `⚠` PR « critique · … » sans revue humaine. Le bloc « À fusionner » liste les PR
fusionnables ; une PR dont le corps dit « ne pas fusionner avant le JJ/MM » en est exclue jusqu'à cette date.

## Configurer

Fichier : `~/.config/<dashboard-repo>/config.json` (variable `SHERPAS_DASHBOARD_CONFIG` pour un autre chemin ; elle est
reprise par les panes si elle est posée au moment d'`install.sh`). Toutes les clés sont optionnelles ; une clé inconnue
est refusée avec un message. Les chemins relatifs se lisent depuis le dossier du fichier.

| Clé | Défaut | Rôle |
|-----|--------|------|
| `org` | `"Les-Sherpas"` | organisation GitHub |
| `project_number` | `4` | numéro du projet (board) de l'organisation |
| `login` | `null` | ton login GitHub ; `null` = le compte de `gh` |
| `team` | `{}` | `{"login-github": "Prénom"}` : prénoms affichés, et personnes du pane board (toi d'abord, puis l'ordre du fichier) |
| `absences` | `{}` | `{"Prénom": {"from": "2026-10-29", "until": "2026-11-02"}}`, bornes optionnelles : `⏸` pendant l'absence |
| `masks` | `[]` | fragments de titre (casse ignorée) des chantiers à ne pas afficher, ex. `["outillage des agents"]` |
| `actions_file` | `"actions.md"` | ta liste d'actions (format ci-dessus) ; absente = vide |
| `external_waits_file` | `"external-waits.txt"` | une ligne `depot#numéro Prénom` (ex. `<front-repo>#4350 Kim`) : le ticket attend cette personne hors équipe tech ; `#` commence un commentaire |
| `agents_counter` | `null` | commande optionnelle (liste d'arguments) qui écrit sur stdout un JSON `{"total", "objectif", "sessions_au_travail", "sous_agents"}` ; le pied de « suivi » affiche alors « Agents n au travail » (en rouge `?` si la commande échoue). `null` = pas de compteur ; le skill en fournit une (« Compteur d'agents » ci-dessous) |

Exemple :

```json
{
  "team": {"ton-login": "Toi", "login-d-un-collegue": "Collègue"},
  "absences": {"Collègue": {"until": "2026-11-02"}},
  "masks": ["chantier abandonné"],
  "agents_counter": ["python3", "/Users/<toi>/.agents/skills/herdr-dashboard/scripts/agents_counter.py", "--objectif", "8"]
}
```

Le fichier est lu au démarrage d'un pane : après un changement, tape `q` dans le pane puis ↑ Entrée (relance la
commande), ou relance `install.sh` après avoir fermé le workspace.

### Compteur d'agents

`scripts/agents_counter.py [--objectif N]` (dans le dossier du skill ; `~` n'est pas développé dans `agents_counter`,
donne donc le chemin absolu) écrit le JSON attendu par `agents_counter` :

| Champ | Source |
|-------|--------|
| `sessions_au_travail` | agents de `herdr agent list` au statut `working` (un agent qui a fini son tour et attend n'est pas compté) |
| `sous_agents` | sous-agents omp en cours sous un agent de `herdr agent list` : omp écrit chaque sous-agent dans `<session>/<Nom>.jsonl` à côté du fichier de session que herdr donne (`agent_session.value`), un dossier plus bas pour un sous-agent imbriqué. Un sous-agent est fini quand son fichier contient `session_exit`, un `yield` réussi, ou une réponse du modèle sans appel d'outil ; un fichier inachevé et intouché depuis une heure est celui d'un sous-agent tué avec sa session |
| `total` | `sessions_au_travail + sous_agents` |
| `objectif` | `--objectif N`, le nombre d'agents au travail visé (défaut 0) |

Seuls les sous-agents omp sont lus ; ceux d'un autre agent (Claude Code…) comptent 0. herdr qui ne répond pas fait
sortir la commande en erreur (`?` dans le pane). `agents_counter.py --test` rejoue le calcul sur une sortie fixe.

## Quota GitHub

Les trois panes utilisent l'API GraphQL, dont le quota est de **5 000 points par heure et par compte, partagé avec
toutes tes sessions d'agents** (`gh`, MCP, scripts). Un rafraîchissement de l'avancement coûte environ 20 points, un du
board ou du suivi quelques points au plus ; au rythme ci-dessus le tableau de bord pèse moins de 100 points par heure.
Ne raccourcis pas les intervalles : ils sont fixés dans le binaire (`Panel::refresh`), à 10 minutes l'avancement a déjà
consommé l'essentiel du quota le 23/10. Quand le quota est épuisé, les panes gardent le dernier affichage et montrent
l'erreur en rouge ; vérifie-le avec `gh api rate_limit --jq .resources.graphql`.

## Dépanner

| Symptôme | Cause et geste |
|----------|----------------|
| `install.sh` : « <dashboard-repo> not found » | installe le binaire (commande ci-dessus), puis relance |
| `install.sh` : « gh is not signed in » ou « no project scope » | `gh auth login`, puis `gh auth refresh -s read:project` |
| Pane : `config.json: unknown key …` ou `invalid JSON` | corriger le fichier ; le pane relance seul |
| Ligne rouge « ⚠ … » en haut d'un pane | erreur GitHub (502, quota, réseau) : le dernier affichage est gardé, le pane réessaie |
| Un chantier manque dans l'avancement | `<dashboard-repo> --audit` dit pourquoi (masqué, vide, hors projet) |
| Un prénom s'affiche comme un login | l'ajouter dans `team` |
| Autre organisation ou autre projet | `org` et `project_number` ; le champ du projet doit s'appeler `Status` |
| `install.sh` ne fait rien | la disposition existe déjà (message) : ferme le workspace « dashboard » pour la refaire |
| Un pane, sans herdr | `<dashboard-repo> --once` affiche les trois panneaux en texte brut (appelle GitHub) |
