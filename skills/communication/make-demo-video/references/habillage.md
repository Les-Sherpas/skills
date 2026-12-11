# Habillage des séquences

Mise en page d'une séquence (style « visite guidée ») :
- à gauche : une pastille de contexte (« Site · Famille », « Site · Prof », « Site · Élève », « Back-office », « Back-office · Sales »), puis le titre de la nouveauté et une ligne d'explication, dans un même conteneur en flux ;
- en bas à gauche : l'avatar ;
- à droite : une fenêtre de navigateur avec barre d'adresse (URL réaliste : `sherpas.com/…` pour le site, `<bo-host>/#/…` pour le BO), qui contient le vrai écran, capturé par `scripts/capture.mjs` ;
- en bas : le sous-titre, qui reprend la phrase prononcée à ce moment-là.
- Mouvement : la caméra cadre toute la zone regardée (`v.frame`, zoom 1,7× au plus) ; un repère plus grand que la fenêtre se cadre sur sa partie visible, un repère coupé par un bord demande un scroll ; un curseur clique sur le vrai bouton, la saisie se tape lettre par lettre, les modales apparaissent en fondu. Toujours un léger mouvement, jamais d'écran figé.
- Règles sans écran (relances, routage téléphonique) : schéma animé simple, boîtes et flèches qui se dessinent.
- Section support : grille de cartes, chaque carte s'illumine quand la voix l'annonce, avec le vrai message d'erreur quand il existe.
- Fin : liste « livré mais pas encore activé » en puces, puis « Merci ! » qui apparaît sur « Merci à tous ».
- Pas de musique.

Fond de la vidéo `#FBFCFC`, vert Sherpas `#3E9A67`, texte `#18181B`, accent ambre `#F59E0B` (uniquement pour encadrer un élément à regarder). Titres en Outfit 700, texte en Inter. Sous-titres : bandeau sombre arrondi, texte blanc 31 px, centré sous la fenêtre.

Les écrans sont les vraies captures du site et du BO (étape 4 de `SKILL.md`), jamais un écran redessiné. Les repères ci-dessous servent à dessiner ce qui s'ajoute par-dessus une capture (texte tapé dans un champ, petit élément animé) pour qu'il se fonde dans l'écran, et les schémas et cartes support qui n'ont pas d'écran.

Site (design system Backpack, dans `<front-repo>/designSystem/`) :
- Verts : marque `#3E9A67`, onglet actif souligné `#50C686`, fond clair `#F3FBF7`, vert foncé `#1D4730`.
- Fonds `#FFFFFF`, `#FAFAFA`, `#F4F4F5` ; textes `#27272A`, secondaire `#71717A`, titres `#18181B` ; bordures `#E4E4E7`.
- Alertes (fond / bordure / texte) : danger `#FEF2F2 / #EF4444 / #B91C1C`, attention `#FFFBEB / #F59E0B / #B45309`, info `#EFF6FF / #3B82F6 / #1D4ED8`, succès `#F0FDF4 / #22C55E / #15803D`.
- Titres Outfit 600, texte Inter 16/24 et 14/20. Rayons 4, 8, 12, 16, pilules 999.
- Bouton principal NOIR `#18181B` texte blanc, hauteur 44, rayon 8. Secondaire blanc bordé `#E4E4E7`. Liens bleus `#1D4ED8` soulignés.
- Navigation bureau : logo, « Gagnez 75 € », téléphone, « Trouver un professeur », cloche, favoris, avatar ; onglets Accueil, Messages, Agenda, Révisions, Ressources, Paramètres. Mobile : barre d'onglets en bas.

Back-office (shadcn/ui, thème neutre, dans `<bo-repo>`) :
- Barre latérale `#FAFAFA` de 288 px, groupes en petites majuscules grises : Utilisateurs ; Cours & abonnements ; Paiements ; Contenu & marketing.
- Fond `#FFFFFF`, texte `#0A0A0A`, bouton principal `#171717`, gris `#F5F5F5`, secondaire `#737373`, bordures `#E5E5E5`, rouge `#E7000B`.
- Inter, identifiants et montants en JetBrains Mono. Titre de page 26 px graisse 650. En-têtes de tableau 11 px en majuscules. Panneaux arrondis 14 px.

Données fictives uniquement sur les écrans connectés : famille Martin, élève Anaïs, prof Julie, montants inventés. Jamais de vrai nom, e-mail, IBAN ou numéro de famille, d'élève ou de compte. Les pages publiques de sherpas.com capturées en mode `prod` gardent ce que tout visiteur voit, noms et photos des profs compris, mais jamais ce qu'une famille a écrit (avis, témoignages).

## Avatar

Un seul avatar : le présentateur (`assets/presenter.svg`). Animation (dans `render(t)`) : la tête oscille légèrement (rotation de ±1,6° autour de 170, 300) ; les yeux clignent toutes les 4 s environ (écrasement vertical centré sur y = 159) ; l'ellipse de bouche, centrée sur y = 203, a une hauteur nulle au repos et s'ouvre et se ferme pendant que la voix parle. Groupes : `anna-head`, `anna-eyes`, `anna-mouth`.
