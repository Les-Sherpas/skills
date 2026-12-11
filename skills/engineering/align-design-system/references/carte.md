# Carte des tokens et des composants Backpack

Relevée sur `origin/dev` de <front-repo> et sur Figma le 28/10/2026 ; le détail, les
écarts et les décisions vivent dans l'issue de suivi
[<front-repo>#4607](https://github.com/<org>/<front-repo>/issues/4607).
Fichiers Figma : **F** = `🎒 BP-01-Foundations` (`<FIGMA_FILE_KEY_FOUNDATIONS>`), **A** = `🎒 BP-02-App web`
(`<FIGMA_FILE_KEY_APP>`). Le nœud `<node>` s'ouvre par
`https://www.figma.com/design/<fichier>/?node-id=12-34`. Le code fait foi pour ce qui existe :
`designSystem/theme.color.ts` et `designSystem/theme.tsx`.

## Contents

- [Fondations](#fondations)
- [Composants de `designSystem/`](#composants-de-designsystem)
- [Absents du design system](#absents-du-design-system)
- [Composants de `src/components/DesignSystem/`](#composants-de-srccomponentsdesignsystem)

## Fondations

| Besoin | Token | Figma |
| --- | --- | --- |
| Texte, icône | `theme.color.foreground.{default,muted,subtle,darken,emphasis}` | F `<node>` Colors |
| Fond | `theme.color.background.{default,muted,subtle,darken,emphasis}` | F `<node>` |
| Bordure (couleur) | `theme.color.border.{muted,subtle,default,darken}` | F `<node>` |
| Rôle : fond, bordure | `theme.color.{background,border}.{accent,success,attention,danger,brand}.{neutral,emphasis}` | F `<node>` |
| Rôle : texte | `theme.color.foreground.{accent,success,attention,danger,brand}` | F `<node>` |
| Teinte de palette (50→900) | `theme.palette.{primary,neutral,supporting.*}` ; pas de teinte 950 dans le code | F `<node>` |
| Texte | `<Typography variant=…>` : `title2Xl`, `titleXl`, `titleLg`, `titleMd`, `titleSm`, `titleXs`, `title2Xs`, `body2xl`, `bodyXl`, `bodyLg`, `bodyMd`, `bodySm`, et leurs `…Bold` ; échelle réduite sous `md` | F `<node>` Typography |
| Lien dans le texte | `LINK_STYLE` de `@/designSystem/theme` (accent + souligné), arrive avec <front-repo>#4608 | F `<node>` `.link` |
| Espacement | `theme.spacing(n)` = n × 8 px ; Figma va par 4 : `theme.spacing(0.5)` = 4 | F Spacings |
| Rayon | `theme.radius.{xs,sm,md,lg,full}` = 4, 8, 12, 16, 999, arrive avec #4608 | F `<node>` Containers |
| Ombre | `theme.shadow.{low,medium,high}` ; ombres vers le haut absentes ; valeurs « à trancher » dans #4607 | F `<node>` |
| Survol, focus d'un champ | `BOX_SHADOW_FIELD` de `@/designSystem/theme`, arrive avec <front-repo>#4635 ; erreur : `theme.color.border.danger.emphasis` ; désactivé : `theme.color.foreground.muted` | A Form/Hover shadow |
| Bordure complète | `theme.border.{main,error,700,success}` (pour un champ en erreur, préférer `theme.color.border.danger.emphasis`) | — |
| Dégradé | `GRADIENT_1`, `GRADIENT_3`, `PENDING_GRADIENT_COLOR`, `GRADIENT_LANDING_MOZZA` | F (Gradandé, Head) |
| Points de rupture | `theme.breakpoints.up(…)` : `xs` 320, `sm` 720, `md` 960, `lg` 1024, `xl` 1920 | F Breakpoints |

## Composants de `designSystem/`

Import `@/designSystem/<Composant>/<Composant>`. Quand la story pointe vers un ancien nœud, le bon
est celui de cette table ; repointer la story fait partie de la PR qui touche le composant.

| Composant | Nœud Figma |
| --- | --- |
| `Button`, `LinkAsButton`, `ButtonGroup` | A `<node>` ; bouton icône A `<node>` |
| `Icon` | F `<node>` |
| `Tag`, `TagButton`, `TagLink` | A `<node>` |
| `Alert` | A `<node>` (jeu de composants, sur la page `<node>`) |
| `AlertBanner` | A `<node>` |
| `Modal` | A `<node>` : contenu libre, formulaire, actions en ligne, croix de fermeture |
| `Dialog` (arrive avec <front-repo>#4639) | A `<node>` « Drawer - Dialog » : confirmation, succès ou sortie sans contenu libre ; illustration, titre et description centrés, 1 ou 2 actions empilées, sans croix. Dans un doute entre les deux : contenu → `Modal`, simple question → `Dialog`. Ne pas utiliser `Modal/ModalShell` dans un écran |
| `Form/Input/*`, `Form/Textarea`, `Form/Select`, `Form/Search` | A `<node>`, `<node>` |
| `ChoiceList` | A `<node>` |
| `Form/Checkbox` | A `<node>` |
| `Form/Radio` | A `<node>` |
| `Form/Switch` | A `<node>` |
| `Form/Toggle` | A `<node>` |
| `Avatar`, `AvatarGroup` | F `<node>` |
| `Progress`, `ProgressBar`, `Sliders`, `Collapsible`, `OpenClose`, `SeeMore`, `Sherpas`, `Funnel` | voir la story ou #4607 |

## Absents du design system

Loader, Toast, Tooltip, Pagination et d'autres existent dans Figma (A) mais pas dans
`designSystem/` : le code a des copies maison. Ne pas en ajouter une de plus : proposer le composant
dans #4607 (voir `SKILL.md`, « Il manque un composant ou un token »).

## Composants de `src/components/DesignSystem/`

L'ancien design system, importé par `@/Atoms/*`, `@/Molecules/*`, `@/Organisms/*` et encore très
utilisé (Icons 154 imports, Loader 112, Modal 111, Helper 44, Form 35, Tag 34, Alerts 32, Avatar 26,
Select 20). À ne prendre que quand `designSystem/` n'a pas l'équivalent ; un écran touché qui l'importe
pour Icon, Modal, Form, Tag, Alert ou Avatar migre vers `designSystem/`.

- Atoms : `Date`, `FormattedNumberText`, `Icons`, `Price`.
- Molecules : `Alerts`, `Avatar`, `Badge`, `Banner`, `Breadcrumb`, `Calendar`, `ChevronButton`,
  `CloseButton`, `Helper`, `Input`, `Loader`, `MessageBubble`, `Price`, `PriceWithDiscount`,
  `ProfileCard`, `Select`, `StarRating`, `Table`, `Tag`, `Textarea`, `User`, et d'autres.
- Organisms : `CourseCard`, `EmptyState`, `LayoutCard`, `Modal`, `Notification`, `Pagination`,
  `Panel`, `PriceSummary`, `ResultCard`, `SearchBar`, `SidePanel`, `Tutorial`, et d'autres.
