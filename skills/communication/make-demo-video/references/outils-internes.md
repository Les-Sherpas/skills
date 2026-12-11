# Overlord et Mimic

Deux outils internes des builders, dans `<org>/overlord` et `<org>/mimic`. Leurs nouveautés n'entrent que dans une vidéo demandée qui les nomme (« vidéo des nouveautés d'overlord »), jamais dans la vidéo du jour : elles ne servent ni au support ni au marketing.

## Version montrée

La dernière release publiée, celle que les builders installent, jamais la tête de `main` :

- **overlord** : le tag `vX.Y.Z` le plus récent. Son installeur et ses mises à jour n'installent que ses releases GitHub.
- **mimic** : le tag `mimic-vX.Y.Z` ou `proxyd-vX.Y.Z` le plus récent. La passerelle et l'app Mimic ont des versions liées.

`$SKILL_DIR/scripts/prod-sha.sh overlord <clone>` (ou `mimic <clone>`) donne son commit. La liste des nouveautés est la plage entre deux releases : `gh api "repos/<org>/<dépôt>/compare/<tag d'avant>...<tag>"`, lue comme la plage d'un changelog, avec le `CHANGELOG.md` du dépôt. `gh` tourne avec le compte qui voit le dépôt : `GH_TOKEN=$(gh auth token -u <ton compte Les-Sherpas>)`.

## Cartographier

Lis la copie de travail, sur cette release. Pour chaque nouveauté, relève l'écran et la route qui la montrent, les libellés exacts et le réglage qui l'active, s'il y en a un. Lis aussi la PR et l'issue (étape 2 de `SKILL.md`). Le public, c'est « builder » : dis ce que l'outil fait de plus pour lui, jamais son fonctionnement interne.

## Overlord : l'app web, sur données fictives

- `OVERLORD_REPO=<clone de <org>/overlord> $SKILL_DIR/scripts/apps.sh overlord-install` crée une copie de travail sur la dernière release, installe `web/` (bun, `NPM_AUTH_TOKEN` pour les paquets privés) et compile le faux démon (Rust, plusieurs minutes la première fois).
- `$SKILL_DIR/scripts/apps.sh overlord-start [scénario]` lance son harnais `just web-fake` : l'app web sur `http://localhost:5174`, connectée d'office, sur le vrai démon d'overlord avec un état jetable. Les agents, tickets, PR et mails y sont ceux du scénario, tous fictifs. Le scénario `busy` est celui par défaut. Les autres (`queue`, `attention`, `processes`, `usage`, `streaming`, `upgrade`…) sont listés dans le README d'overlord, section « A fake overlord for the web app ».
- Dans `captures.json`, un shot `"app": "overlord"` a pour `path` la route de l'app suivie de l'espace de travail fictif, `?project=%2Ftest%2Fworkspace` (sans lui, l'app n'a rien à montrer), et de `&scenario=<nom>` pour changer de scénario : `merge?project=%2Ftest%2Fworkspace&scenario=queue`. Ajoute une étape `{"wait": 3000}` : l'app lit le faux démon, pas l'API factice, et ses `mocks` ne s'y appliquent pas.
- Ne filme jamais ton overlord réel (`localhost:7380`) : ses agents, mails, dépôts et tokens sont réels.
- La barre d'adresse de la séquence montre `localhost:7380/<route>`, l'adresse que les builders ouvrent.
- Une nouveauté qu'aucun scénario ne montre passe en schéma, ou se dit dans la voix. On n'ajoute jamais un scénario pour la vidéo.

## Mimic : pas d'écran

Mimic est une app de barre de menus macOS (AppKit) avec une passerelle. La capture ne filme que des pages web, et l'app réelle affiche des comptes, des quotas et des identifiants réels. Une nouveauté de Mimic se montre donc :

- en schéma animé : boîtes et flèches, client → passerelle → Claude, avec ce qui change ;
- ou en simple phrase dans la voix.

Ne fais jamais de capture de l'app ni de son menu, et jamais de copie d'écran de `/status` ni d'un fichier de clés.

## Habillage

- Pastilles : « Overlord » et « Mimic ».
- Overlord reprend le style de son app (shadcn/ui, thème neutre, comme le BO).
- Les schémas de Mimic suivent les couleurs de la vidéo (`references/habillage.md`).
