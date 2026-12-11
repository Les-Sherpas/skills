# Grosse feature : sa vidéo dédiée

Une grosse feature (exemple de référence : le parrainage) ne tient pas dans un passage de la vidéo de release : elle y garde un passage court, et elle a en plus sa propre vidéo, qui montre tous ses outils et leur fonctionnement.

## Repérer une grosse feature (étape 2)

Grosse feature : au moins 5 PR rattachées à son épopée (sous-issues comprises), ou au moins 3 demandes distinctes dans Slack, ou l'utilisateur la nomme ainsi. Pour chaque nouveauté, dans `<travail>/grosses-features/` :

1. **L'épopée.** Pars de la PR de la nouveauté : `gh pr view <url> --json closingIssuesReferences` donne l'issue qu'elle ferme. Remonte ses parents tant qu'ils parlent encore de la feature :
   `gh api graphql -f url=<issue> -f query='query($url:URI!){resource(url:$url){... on Issue{parent{url title}}}}'`
   Un programme qui regroupe plusieurs features (« Chantier 6 ») n'est pas son épopée. Puis :
   `gh api graphql -f url=<épopée> -F query=@$SKILL_DIR/scripts/epopee.graphql > <slug>-epopee.json`
   (sous-issues sur deux niveaux et PR qui les ferment, tous dépôts Les-Sherpas). L'URL passée est celle de l'issue épopée : pour toute autre URL, le script refuse le décompte, et l'étape 4 s'applique.
2. **Les demandes Slack.** Cherche le nom de la feature et ses variantes (parrainage, parrain, filleul, code parrain, sponsoring), sans borne de date : une demande d'avant l'épopée compte aussi. Limite la recherche aux canaux publics (un `in:#<canal>` par canal public où la feature se discute) si l'outil de recherche sait le faire ; sinon écarte, avant de l'ouvrir, tout résultat dont le canal est privé ou un message direct (`is_private` ou `is_im` vrai dans les résultats de `search.messages`, identifiant de canal en `D…`). Lis chaque fil public trouvé. Une demande = une question distincte : quelqu'un réclame la fonctionnalité ou s'interroge sur son fonctionnement, y compris en réponse à une annonce — trois collègues qui posent chacun leur question sous la même annonce font trois demandes. Ne comptent pas : les annonces sans question, les bots et alertes, les échanges entre builders sur une PR ou un déploiement. Écris `<slug>-demandes.json` :
   `[{"fil": "<permalien du message>", "question": "<la question reformulée>"}, …]`
   `fil` est le permalien copié depuis Slack (« Copier le lien » sur le message) : il porte `thread_ts` pour une réponse, ce qui la rattache à son fil ; jamais un lien reconstruit à la main. Une entrée par question ; la même question reposée dans le même fil (à la casse et à la ponctuation près) ne compte qu'une fois. Reformule : aucun nom de collègue, aucun nom, e-mail, montant ou situation d'une famille ou d'un prof. Un canal privé ou un message direct ne se lit jamais : ni pour le décompte, ni pour les questions fréquentes. Le script refuse un permalien en `D…` (message direct) ou `G…` (groupe privé) ; un canal privé moderne porte un identifiant en `C…`, indistinguable du lien, d'où la restriction de recherche ci-dessus.
3. **Le décompte**, relisible dans le dossier de travail :
   `node $SKILL_DIR/scripts/grosse-feature.mjs "<nom>" --epopee <slug>-epopee.json --demandes <slug>-demandes.json >> <travail>/grosses-features.md`
   Ajoute `--nommee` si l'utilisateur l'a nommée grosse feature. Le script compte les PR distinctes (une PR fermée sans fusion ne compte pas), les demandes distinctes (une par question d'un fil), et écrit le verdict.
4. **Outil absent ou décompte impossible** (`gh` non connecté ou aveugle sur un dépôt, URL qui n'est pas celle d'une issue épopée — le script refuse alors une réponse partielle, tronquée, ou plus profonde que les deux niveaux de sous-issues qu'il lit, plutôt que de sous-compter —, pas de recherche Slack) : dis-le, et demande à l'utilisateur si la nouveauté est une grosse feature. Ne compte jamais zéro à la place d'un décompte non fait. Sa réponse « oui » se passe en `--nommee` ; une réponse « non » s'écrit telle quelle dans `grosses-features.md`.

Montre `grosses-features.md` avec le script à l'étape 3 : l'utilisateur valide le verdict en même temps.

## Dans la vidéo de release

La grosse feature y garde un passage court, un bloc comme les autres, qui se termine par « La vidéo complète suit ! ». Le détail et les questions fréquentes vont dans la vidéo dédiée.

## La vidéo dédiée

Même chaîne que la vidéo de release (étapes 3 à 9) : script validé, voix du présentateur, vraies captures, rendu, assemblage. Dossier `~/Downloads/<slug>-demo-work/`, sortie `~/Downloads/<slug>-demo.mp4`. 5 minutes au plus ; au-delà, une vidéo par public (`<slug>-famille-demo.mp4`, `<slug>-prof-demo.mp4`, `<slug>-bo-demo.mp4`), chacune avec son accroche et les questions de son public.

### Inventaire, avant le script

Dans `<travail>/inventaire.md`, depuis le code de la version en production (étape 2), une ligne par élément, avec la capture qui le montrera ou la raison pour laquelle il ne se filme pas :
- chaque écran où la feature apparaît, pour chaque public (famille et élève, prof, visiteur) : route, états à montrer (vide, rempli) ;
- le back-office : les réglages (ce qui se règle, où) et les suivis (listes, fiches, compteurs) ;
- les e-mails et notifications envoyés : le mailer de l'API (`<api-repo>/src/<module>/…mailer.ts`), l'id de son modèle (`<api-repo>/src/mail/mail.config.ts`), le déclencheur et le destinataire ; le « Catalogue des notifications » du BO (`#/notification-catalog`) les liste avec leur canal.

Montre l'inventaire avec le script : c'est ce que l'utilisateur valide comme « tous les outils ».

### Captures

- **Écrans du site et du BO** : comme à l'étape 4 de `SKILL.md`, sur l'API factice, avec les données fictives.
- **E-mails** : leur vrai HTML, la version active du modèle SendGrid dont l'id est dans `mail.config.ts` :
  `curl -s -H "Authorization: Bearer $SENDGRID_API_KEY" https://api.sendgrid.com/v3/templates/<id> | jq -r '.versions[] | select(.active == 1) | .html_content' > emails/<nom>.html`
  (clé en lecture seule, droit « Template Engine »). Remplace chaque variable `{{…}}` par la donnée fictive que le mailer y mettrait (famille Martin, élève Anaïs, prof Julie, `@example.com`), garde la branche `{{#if}}` du cas filmé, ne change rien d'autre. Capture-le avec un shot `{"app": "fichier", "path": "emails/<nom>.html"}` ; la barre d'adresse de la séquence affiche son objet (`subject` de la même version). Sans accès SendGrid, demande au collègue l'HTML du **modèle**, variables `{{…}}` non résolues, et remplis-les des mêmes données fictives : un e-mail réellement reçu par une famille ou un prof ne se filme jamais, même transféré. Si seul un e-mail envoyé est disponible, la voix dit l'e-mail, jamais redessiné.
- **Notifications** : celle qui s'affiche sur le site (cloche, messagerie) se capture comme un écran. Un SMS ou une notification push sans écran : sa fiche du catalogue des notifications (vraie capture du BO local sur l'API factice, comme ci-dessus), et la voix dit ce qu'elle annonce.

### Plan

1. `00-intro` : ce qu'est la feature, pour qui, ce qu'elle apporte.
2. Famille et élève : un bloc par écran, dans l'ordre du parcours.
3. Prof : pareil.
4. Back-office : les réglages, puis les suivis.
5. E-mails et notifications, dans l'ordre où ils partent.
6. Questions fréquentes, tirées des demandes relevées dans `grosses-features.md` (dossier de la vidéo de release), les plus posées d'abord : un bloc par question, la question en titre de séquence, la réponse dans la voix, sur la capture qui y répond (déjà faite) ou une carte comme la section support (`references/habillage.md`).
7. Fin.

La pastille de chaque séquence dit le public (« Site · Famille », « Site · Prof », « Back-office »).

## Exemple : le parrainage

- Décompte : épopée <org>/<api-repo>#4409 « Parrainage V3 », 6 PR fusionnées dans deux dépôts (<api-repo> et <infra-repo>) : grosse feature.
- Release : un bloc « Parrainage » qui finit par « La vidéo complète suit ! ».
- Inventaire, à relever dans le code de la version en production : côté famille, la page Parrainage (`/sponsoring`, sans filleul puis avec filleuls), l'arrivée par le lien court `sherpas.com/parrainage/<code>`, le code saisi à l'inscription ; côté prof, sa page de parrainage (sans famille puis avec familles) ; côté BO, la ressource « Parrainage » et le catalogue des notifications ; les e-mails de `<api-repo>/src/sponsoring-internal/` (découverte du parrainage, abonnement démarré côté parrain et côté filleul, rappel avant expiration de la récompense).
- Questions fréquentes, par exemple : « Un prof touche-t-il sa prime pour un élève ou pour un prof qu'il amène ? »
