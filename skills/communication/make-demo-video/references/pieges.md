# Pièges déjà rencontrés

- Ne nomme jamais une classe CSS d'un mot court et générique (`.bo`, `.ctx`, `.card`) sans préfixe : une collision a déjà produit un grand ovale gris qui masquait tout le back-office. Préfixe chaque classe par l'identifiant de la séquence.
- Le titre et sa ligne d'explication sont dans un même conteneur en flux. Jamais de hauteur fixe pour le sous-titre, sinon ils se chevauchent quand le titre passe sur deux lignes.
- Les sous-titres reprennent ce qui est réellement dit (transcription), pas le script prévu.
- Aucun chevauchement entre deux blocs de voix : si un bloc déborde, allonge sa séquence plutôt que d'accélérer la voix au-delà du débit de `config.json`.
- Aucun tiret cadratin dans les textes à l'écran.
- Vidéo du jour : aucune durée totale imposée, elle suit ce qu'il faut pour bien expliquer chaque nouveauté. Vidéo dédiée d'une grosse feature : 5 minutes au plus, au-delà une vidéo par public.

## Moteur de voix (VoiceStudio)

- La voix vient de VoiceStudio (API sur le port de `config.json`, 3900 par défaut), moteur OmniVoice. Sa licence est non commerciale (CC-BY-NC) : usage interne validé par la personne clonée le 3 novembre 2026. Toute diffusion externe ou commerciale des vidéos demande une nouvelle validation.
- Une génération refusée en 403 `model_licence_required` : la licence d'OmniVoice n'est pas acceptée sur cette machine. Le collègue l'accepte lui-même dans le Model Catalogue de VoiceStudio ; ne l'accepte jamais à sa place.
- La première génération après l'ouverture de l'app prend environ 20 s (chargement du modèle). Ce n'est pas une panne.
- `language` attend le nom complet (`French`), pas le code `fr`.

## Captures des vrais écrans

- Les écrans connectés (famille, élève, prof connecté, back-office) passent toujours par l'API factice de `capture.mjs` (port 8788), jamais par une vraie API : ni la prod, ni la recette, ni une API locale branchée sur une copie de la prod. C'est la seule garantie qu'aucune vraie famille, aucun compte et aucune donnée de compte n'apparaît dans une vidéo. Seule exception : les pages publiques de sherpas.com, capturées telles quelles en mode `prod` (`"app": "prod"`), avec les noms et photos de profs que tout visiteur voit déjà, mais jamais ce qu'une famille a écrit (avis, témoignages).
- `capture.mjs` signale chaque route appelée sans mock : une route oubliée donne un écran à moitié vide, un « Loading » qui ne finit pas ou un message d'erreur. Corrige les mocks jusqu'à `ok`, puis regarde quand même chaque PNG.
- Les listes du BO lisent leur total dans l'en-tête `X-Total-Count` : sans lui, la pagination affiche des chiffres faux.
- Une recherche ou un filtre doit donner un autre résultat : ajoute un mock avec `query` (texte attendu dans l'URL) **avant** le mock général, sinon le premier qui correspond répond toujours la même chose.
- Les ports 8080 (site) et 6006 (BO) doivent être libres : `apps.sh start` refuse de démarrer si le serveur de dev du collègue les occupe. Il ne tue jamais un autre programme que les siens.
- Les copies de travail de `~/.cache/make-demo-video/` sont sur la version en production (lue via `gh` par `apps.sh install`), pas sur `dev` : une vidéo faite sur `dev` montrait des écrans que personne n'avait encore en ligne. Relance `apps.sh install` avant chaque vidéo, après la mise en prod.
- Cadrage (retour d'un collègue, vidéo du 17/11) : zoomer à une échelle fixe sur le centre d'un repère coupe ce qui l'entoure (bandeau coupé en haut, carte voisine coupée, bas d'écran vide). Chaque image clé de caméra vient de `v.frame(...)` avec tous les repères regardés, et un repère par zone entière (le bandeau, la carte), pas seulement le bouton dedans.
- Une nouveauté se montre avec sa vraie capture ou pas du tout : un écran redessiné en HTML n'est jamais « ce qui est en ligne », et le public le voit.
- Le texte tapé par-dessus un champ vide doit reprendre sa police et sa taille (relevées dans le code), sinon il saute au moment où l'écran passe à la capture suivante.

## Mémoire de l'ordinateur

- Ne fais jamais tourner en même temps ce qui n'est pas nécessaire : les copies locales du site et du BO (plusieurs Go) seulement pendant les captures, puis `apps.sh stop` aussitôt ; VoiceStudio seulement pour la voix, qui se génère pendant les captures.
- `render.mjs` rend au plus 3 séquences à la fois dans un seul Chromium et retombe à une seule sous le seuil de mémoire libre (`video.min_free_memory` de `config.json`) : ne lance pas plusieurs `render.mjs` en même temps.
- Vérifie la mémoire libre avant une étape lourde (`memory_pressure | grep 'free percentage'`) : sous 25 %, arrête d'abord ce qui ne sert plus.
- Une seule app de voix ouverte : quitte Voicebox s'il tourne encore.
