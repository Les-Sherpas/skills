---
name: align-design-system
description: >-
  Fait respecter le design system Backpack (Figma) dans le front Les Sherpas
  (<front-repo>) : composants et tokens de `designSystem/`, jamais de
  couleur, d'espacement ni de typographie en dur ; retrouver le cadre et le nœud
  Figma d'un écran et le lire par l'API REST ; quoi faire quand un composant ou
  un token manque (proposer une évolution du design system, jamais une copie
  locale) ; quand c'est Figma qu'il faut mettre à jour plutôt que le code ; la
  checklist de relecture (captures avant/après à côté du rendu Figma, story à
  jour, pas de feature flag pour un changement visuel). À utiliser dès
  qu'un changement touche l'interface du front — nouvel écran, composant,
  style, thème, maquette à intégrer, écran derrière un flag, « aligne sur
  Figma », « Backpack », « design system » — et pour relire une PR front.
compatibility: >-
  Dépôt <org>/<front-repo> (Next.js, MUI, design system Backpack
  dans Figma). Lecture de Figma : un jeton d'accès personnel Figma en lecture
  seule, exporté dans FIGMA_TOKEN ; curl et jq. Suivi : gh sur Les-Sherpas.
---

# Aligner le front sur le design system Backpack

Backpack est le design system des Sherpas. Il vit à deux endroits qu'on garde d'accord :

| Où | Quoi |
| --- | --- |
| Figma `🎒 BP-01-Foundations` (`<FIGMA_FILE_KEY_FOUNDATIONS>`) | couleurs, typographie, espacements, breakpoints, icônes |
| Figma `🎒 BP-02-App web` (`<FIGMA_FILE_KEY_APP>`) | composants (molécules) et écrans de l'app |
| `designSystem/` du front | `theme.color.ts`, `theme.tsx` (palette, typo, ombres, breakpoints) et les composants de base, chacun avec sa story qui porte le lien Figma (`parameters.design.url`) |
| Issue de suivi [<front-repo>#4607](https://github.com/<org>/<front-repo>/issues/4607) | les écarts partagés, tenus dans [un commentaire mis à jour](https://github.com/<org>/<front-repo>/issues/4607#issuecomment-6476360812) : « Figma à mettre à jour », « à trancher » ; les évolutions proposées |

La carte des tokens et des composants : [`references/carte.md`](references/carte.md).

Le design system évolue ; il n'est pas figé. L'alignement va dans les deux sens : tantôt on corrige le
code, tantôt c'est Figma qui est en retard sur une décision plus récente.

## Règles de code

1. **Composant d'abord.** Cherche dans `@/designSystem/*` et utilise-le tel quel, par ses props.
   L'ancien design system (`@/Atoms/*`, `@/Molecules/*`, `@/Organisms/*`, dans
   `src/components/DesignSystem/`) ne sert que quand `designSystem/` n'a pas l'équivalent (Loader,
   Helper, Table, Toast, Tooltip) ; signale alors le manque dans #4607. Un écran que tu touches et
   qui importe l'ancien alors que l'équivalent existe (Icon, Modal, Form, Tag, Alert, Avatar) migre
   vers `designSystem/`.
2. **Tokens, jamais de valeur en dur** :
   - couleur : `theme.color.{foreground,background,border}.<rôle>` (tokens sémantiques Backpack),
     sinon `theme.palette.*` ; jamais `#hex`, `rgb()`, `rgba()` ;
   - texte : `<Typography variant="bodyMd">` et les variantes `title2Xl`…`title2Xs`,
     `body2xl`…`bodySm(Bold)` ; jamais `fontSize`, `fontWeight`, `lineHeight` ni `fontFamily` à la main ;
   - espacement : `theme.spacing(n)` (pas de 8 px) ; jamais `px` libres pour marges et paddings ;
   - rayon : `theme.radius.{xs,sm,md,lg,full}` ; lien dans le texte : `LINK_STYLE` ;
   - ombre : `theme.shadow.{low,medium,high}` ; bordure : `theme.border.*` ;
     responsive : `theme.breakpoints.up('md')`.
3. **Jamais de copie locale** d'un composant du design system pour le retoucher, ni de surcharge
   `sx`/`makeStyles` qui le redessine. S'il ne convient pas, voir « Il manque un composant ou un token ».
4. **Pas de feature flag pour un changement visuel.** Un alignement sur Backpack part directement ;
   un écran déjà derrière un flag s'aligne sans toucher au flag.
5. Seule l'équipe qui tient `designSystem/` le modifie, dans une PR dédiée ; un écran consomme.

## Trouver le nœud Figma

- Composant : la story de `designSystem/<Composant>/*.stories.tsx` donne l'URL dans
  `parameters.design.url`.
- Écran : cherche le cadre par son nom dans `BP-02-App web` (commande ci-dessous), ou demande le
  lien à la personne qui a porté le sujet.
  `BP-02-App web` contient des composants et **presque aucune maquette d'écran** : sans cadre, compare
  l'écran aux composants Backpack et à la maquette HTML la plus récente ou au retour produit daté, et
  dis-le dans la PR.
- Une URL Figma `…/design/<fichier>/…?node-id=12-34` donne le fichier `<fichier>` et le nœud
  `12:34` côté API (le tiret devient deux-points).

## Lire Figma par l'API REST

Chacun utilise **son propre** jeton d'accès personnel Figma (Figma → Settings → Security → Personal
access tokens), en **lecture seule** (`file_content:read`). Range-le dans ton gestionnaire de secrets
(trousseau macOS, 1Password…), jamais dans un fichier ni un dépôt, et exporte-le pour la session :

```sh
# macOS, une fois : security add-generic-password -a "$USER" -s figma-read-only -w   (demande le jeton)
# ailleurs : export FIGMA_TOKEN depuis ton gestionnaire (op read, pass…), sans l'écrire dans un fichier
export FIGMA_TOKEN="$(security find-generic-password -a "$USER" -s figma-read-only -w)"
F=<FIGMA_FILE_KEY_APP>; C="${TMPDIR:-/tmp}/figma"; mkdir -p "$C"
api() { curl -sf -H "X-Figma-Token: $FIGMA_TOKEN" "https://api.figma.com/v1/$1"; }

# pages et cadres de premier niveau (gros : à mettre en cache, une fois)
[ -s "$C/$F.depth2.json" ] || api "files/$F?depth=2" > "$C/$F.depth2.json"
jq -r '.document.children[] | .name as $p | .children[]? | "\($p)\t\(.id)\t\(.name)"' \
  "$C/$F.depth2.json" | grep -i 'mot-clé'

# détail d'un nœud (styles, couleurs, typo, espacements de l'auto-layout)
api "files/$F/nodes?ids=12:34" > "$C/$F.12-34.json"

# rendu PNG du nœud, pour la comparaison
curl -sf "$(api "images/$F?ids=12:34&format=png&scale=2" | jq -r '.images["12:34"]')" -o figma-12-34.png
```

- `files/$F/styles` et `files/$F/components` listent styles et composants publiés.
- `files/$F/variables/local` répond 403 sans le scope `file_variables:read` (plan Enterprise) :
  lis les valeurs dans les styles et les nœuds.
- L'API limite le débit : mets en cache, ne boucle pas sur un fichier entier, demande plusieurs
  `ids` en un appel.
- Personne n'écrit dans Figma depuis le code : les mises à jour de Figma passent par la liste
  ci-dessous.

## Le code s'écarte de Figma : qui a raison ?

Avant de ramener le code sur Figma, vérifie si l'écart est un **choix délibéré et plus récent** :
une PR qui le justifie (`git log -S`, `gh pr list --search`), une décision du responsable design, une revue
design, un retour utilisateur, l'accessibilité (contraste AA, taille de cible), ou un état ou un cas
que Figma ne prévoit pas (erreur, vide, chargement, texte long, mobile).

| Constat | Action |
| --- | --- |
| Pas de raison trouvée, l'écart est un oubli | aligner le code sur Figma |
| Raison trouvée, plus récente que la maquette | **garder le code** ; ajouter l'écart à « Figma à mettre à jour » |
| Doute | **ne rien changer** ; ajouter l'écart à « à trancher » |

Chaque écart va dans la liste partagée de l'issue
[#4607](https://github.com/<org>/<front-repo>/issues/4607#issuecomment-6476360812)
(un commentaire sur l'issue si tu ne peux pas éditer la liste) avec : l'écran ou le composant, le lien du nœud Figma,
ce qui change, la raison et sa source (lien de PR, de décision, de retour), une capture du code à
côté du rendu Figma. le responsable design tranche et transmet la liste à la personne qui tient
Figma.

## Il manque un composant ou un token

1. Prends le plus proche qui existe, sans le redessiner, et dis-le dans la PR.
2. Propose l'évolution dans l'issue #4607 : le besoin, l'écran qui l'utilise, le nœud Figma s'il
   existe, la proposition (nouveau token, nouvelle variante, nouveau composant).
3. le responsable design valide. L'évolution arrive par une PR sur `designSystem/` (avec sa story
   et son lien Figma) ; l'écran l'adopte ensuite.

Jamais de valeur en dur « en attendant », jamais de copie locale du composant.

## Pièges connus

- `theme.color.ts` : l'échelle neutre est claire aux grands numéros (`neutral[900]` est un gris clair).
  Vérifie le hex, ne le devine jamais d'après le numéro (l'OCR l'a mal lu deux fois).
- Fenêtre de confirmation ou de sortie : `designSystem/Dialog` (Figma « Drawer - Dialog »). Fenêtre de
  contenu : `Modal`.
- En passant une fenêtre sur `Modal`, garde l'icône de son en-tête (titre riche de `Modal`) : décision de
  le responsable design du 29/10.
- Ombres : le code suit les élévations Figma (décision du 29/10) ; `theme.shadow.*`, jamais de
  `box-shadow` brut.
- PR empilées : le dépôt squashe ; une fois le parent mergé, rebase l'enfant avec
  `git rebase --onto origin/dev <ancienne tête du parent> <branche>` avant de le merger.
- L'ancien `src/components/DesignSystem/` est encore très importé : ne migre que ce que l'écran touche,
  dans la même PR.

## Checklist de PR et de relecture

- [ ] Captures **avant / après** à côté du **rendu Figma** du nœud correspondant (navigateur headless
      contre l'environnement de recette, ou story) ; pour un écran derrière un flag, flag forcé
      **dans le navigateur de test seulement**, jamais dans l'outil de flags.
- [ ] La liste des changements visuels, et les écarts gardés (avec leur ligne dans #4607).
- [ ] Composant de `designSystem/` touché ou créé : sa story est à jour et garde
      `parameters.design.url` vers le bon nœud.
      Les stories restent : décision du responsable design du 29/10 (elles servent aux captures et à la comparaison Figma).
- [ ] Aucune valeur en dur ajoutée :
      `git diff origin/dev -- '*.ts' '*.tsx' | grep -nE '^\+.*(#[0-9a-fA-F]{3,8}\b|rgba?\(|[0-9]+px|fontSize|fontWeight|borderRadius|boxShadow|textDecoration)'`
      doit être vide, ou chaque ligne justifiée.
- [ ] Pas de nouveau feature flag pour le visuel ; pas de copie locale de composant.
- [ ] États couverts : vide, erreur, chargement, texte long, mobile (`xs` 320, `sm` 720, `md` 960).
- [ ] Contraste AA et cibles tactiles : une règle d'accessibilité prime sur la maquette, et l'écart
      part dans « Figma à mettre à jour ».
- [ ] Revue OCR (relais local, jamais un fournisseur tiers) postée sur la PR avant la demande de relecture.
- [ ] PR en brouillon jusqu'à la validation visuelle du PO.
