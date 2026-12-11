---
name: consult-user-feedback
description: >-
  Appuie une décision produit, un texte destiné aux familles, aux élèves ou aux
  profs, une priorisation ou une roadmap sur les retours utilisateurs réels de
  Les Sherpas : enquêtes Typeform (satisfaction, avis in-app sur les résumés,
  quiz et l'application, départs), études Notion (entretiens, tests
  d'usabilité), NPS in-app PostHog, frictions vues dans les enregistrements
  de session PostHog, appels Aircall de plus de 10 min et messages reçus par
  le support dans Front (familles, profs).
  Utilise ce skill quand on conçoit ou arbitre une
  fonctionnalité, qu'on rédige un écran, un e-mail ou une page pour les
  utilisateurs, ou qu'on classe un backlog, et que la question est « qu'en
  disent les utilisateurs ? » ou « où bloquent-ils ? ». Ne l'utilise pas pour
  du code sans enjeu produit, du support à un utilisateur précis, ni des
  mesures d'usage (trafic, conversion, rétention).
compatibility: >-
  Synthèse lisible sans accès. Pour rafraîchir : jeton Typeform
  (forms:read, responses:read, workspaces:read) dans $TYPEFORM_TOKEN, jq et
  curl ; accès en lecture au Notion Les Sherpas (base « DB - Studies ») ; clé
  personnelle PostHog (projet <POSTHOG_PROJECT> : query:read, survey:read,
  session_recording:read, Replay Vision) dans $POSTHOG_API_KEY ; `bq` connecté
  avec lecture sur BigQuery <gcp-project>.dbt_core (appels Aircall) ; jeton
  Front en lecture seule (conversations, messages, boîtes) : $FRONT_API_TOKEN.
---

# Consulter les retours utilisateurs

Les fichiers de `references/` résument environ 3 200 réponses Typeform (2022 → 11/2026), les
études Notion retenues, le NPS in-app PostHog (2026), un échantillon d'enregistrements de
session classés, 1 484 appels Aircall de plus de 10 min et 597 conversations du support Front
(06 → 11/2026)
([sources.md](references/sources.md) fait foi pour les sources couvertes).
Ils sont anonymes et datés : la date de génération figure en tête de chaque fichier.

## Quand l'utiliser

- Concevoir ou arbitrer une fonctionnalité : quels irritants, quelles attentes, chez quel public.
- Rédiger un texte pour les utilisateurs : reprendre leurs mots et leurs inquiétudes.
- Prioriser ou construire une roadmap : peser une demande par le nombre de personnes qui l'expriment.

Pas pour : le code sans enjeu produit, le cas d'un utilisateur précis (support), les mesures
d'usage (trafic, conversion, rétention : elles viennent des analytics ou de la base).

## Comment faire

1. Choisir le public, puis lire d'abord les thèmes, ensuite les chiffres :

   | Public | Thèmes (texte libre) | Chiffres (questions fermées) |
   |---|---|---|
   | Élèves | [themes-eleves.md](references/themes-eleves.md) | [typeform-eleves.md](references/typeform-eleves.md) |
   | Familles | [themes-familles.md](references/themes-familles.md) | [typeform-familles.md](references/typeform-familles.md) |
   | Profs | [themes-profs.md](references/themes-profs.md) | [typeform-profs.md](references/typeform-profs.md) |
   | Application mobile | [themes-app.md](references/themes-app.md) | [typeform-app.md](references/typeform-app.md) |
   | NPS in-app et enregistrements (tous publics) | [themes-posthog.md](references/themes-posthog.md) | [posthog-enquetes.md](references/posthog-enquetes.md), [posthog-replays.md](references/posthog-replays.md) |
   | Appels Aircall (familles, profs ; le récent d'abord) | [themes-aircall.md](references/themes-aircall.md) | [aircall-appels.md](references/aircall-appels.md) |
   | Support Front (familles, profs ; le récent d'abord) | [themes-front.md](references/themes-front.md) | [front-conversations.md](references/front-conversations.md) |

   Entretiens et tests d'usabilité : [etudes-notion.md](references/etudes-notion.md).
   Les formulaires couverts, et ceux qui sont écartés : [sources.md](references/sources.md).
2. Croiser au moins deux sources avant d'affirmer une tendance. Un constat isolé reste une piste.
3. Si la synthèse a plus de trois mois, ou si la question porte sur une fonctionnalité plus
   récente, rafraîchir (voir plus bas) ou le signaler.

## Citer

- **Toujours n et la date** : « 37 élèves sur 301 (avis in-app sur les résumés, 03/2025 →
  10/2026) ». Jamais de pourcentage sans n.
- Signaler les petits effectifs (n < 20) et le biais de chaque source : les avis in-app viennent
  d'utilisateurs actifs, les questionnaires de départ de ceux qui partent, le NPS PostHog de ceux
  qui ont un prof (il s'affiche dans la messagerie). Un enregistrement montre ce qui bloque, pas
  pourquoi. Les appels Aircall sont surtout commerciaux ou de gestion de compte : les plaintes y
  sont sur-représentées ; le support Front reçoit surtout des demandes et des problèmes, pas des
  avis. La plateforme a changé à l'automne 2026 : privilégier les retours
  postérieurs au 15/09/2026.
- Jamais de nom, de coordonnées ni de verbatim qui identifie quelqu'un, même tiré de la source
  brute. Des élèves sont mineurs.
- Les thèmes qui reposent sur moins de 5 mentions ne sont pas consignés dans les `themes-*.md` ni
  dans `etudes-notion.md`, et les comptes de 1 à 4 s'écrivent « moins de 5 » : le public comprend
  des mineurs.

## Rafraîchir

`$SKILL_DIR` est une notation pour le dossier de ce skill, pas une variable exportée.

```bash
$SKILL_DIR/scripts/typeform-export.sh <brut>                  # tout le compte, un dossier par espace
$SKILL_DIR/scripts/synthese-typeform.sh <brut>                # régénère references/typeform-*.md
$SKILL_DIR/scripts/extraire-texte-libre.sh <brut> <texte>     # réponses libres, à lire pour les thèmes
$SKILL_DIR/scripts/synthese-posthog.sh                        # régénère references/posthog-enquetes.md
$SKILL_DIR/scripts/posthog-export.sh <brut>                   # commentaires NPS + échantillon de sessions
$SKILL_DIR/scripts/replays-scan.sh <brut>                     # classe l'échantillon, régénère posthog-replays.md
$SKILL_DIR/scripts/aircall-export.sh <brut> [AAAA-MM-JJ]      # résumés IA des appels > 10 min (BigQuery)
$SKILL_DIR/scripts/synthese-aircall.sh <brut>/aircall $SKILL_DIR/references/aircall-appels.md
$SKILL_DIR/scripts/front-export.sh <brut> [AAAA-MM-JJ] [par_jour] # messages entrants du support (Front)
$SKILL_DIR/scripts/synthese-front.sh <brut>/front $SKILL_DIR/references/front-conversations.md
```

`replays-scan.sh` dépense des crédits Replay Vision (environ 2 par session, 200 sessions au plus) :
vérifier le quota du projet avant, et relancer avec `--depuis <brut>/posthog/replays-resultats.json`
pour régénérer le fichier sans rien dépenser. Les requêtes HogQL sont dans `scripts/sql/`, la
consigne du classifieur dans `scripts/replays-classifieur.json` : la changer rend les nouveaux
comptes incomparables aux anciens.

Aircall : entre l'export et la synthèse, un agent étiquette chaque résumé de
`<brut>/aircall/resumes.jsonl` avec les thèmes de `scripts/aircall-taxonomie.json`, en le lisant
(jamais par mots-clés : un thème compte seulement si la famille ou le prof l'exprime), et écrit
`<brut>/aircall/etiquettes.jsonl` (`{"call_id","themes":[…]}`, une ligne par appel). Changer la
taxonomie rend les comptes incomparables aux anciens. La synthèse refuse un thème hors taxonomie et
signale les appels sans étiquette.

Front : même méthode et même taxonomie, sur `<brut>/front/conversations.jsonl` (étiquettes
`{"conv_id","themes":[…]}`). L'export garde, par jour et par boîte partagée, les conversations les
plus récentes, le texte des seuls messages entrants, citations retirées, e-mails et téléphones
masqués ; les noms restent dans le texte brut, à ne jamais recopier.

Les synthèses chiffrées livrées (`typeform-*.md` du dossier `references/`) ont été élaguées une fois à la main (modalités masquées regroupées tant que leur total reste identifiant, question retirée quand il ne reste plus qu'une modalité visible) ; un ré-export par `synthese-typeform.sh` applique la règle nativement.

`<brut>` et `<texte>` contiennent des données personnelles : hors de tout dépôt git, en droits
700, supprimés une fois la synthèse faite. Les thèmes (`themes-*.md`) se réécrivent à la main
à partir de `<texte>`, sous les mêmes règles de citation. Pour ajouter un formulaire, ajouter
sa ligne dans `references/formulaires.tsv`. Notion : la base « DB - Studies » est la seule utile ;
les pages d'entretien individuelles sont presque toutes vides.
