# Script de voix off

Ton : interne, chaleureux, enthousiaste, tutoiement collectif (« tout le monde », « on »). Énergie de changelog d'équipe.

Rythme :
- Phrases de 6 à 15 mots, une idée par phrase.
- Un bloc = une nouveauté. Longueur proportionnée à ce qu'elle change : une petite correction tient en 2 à 3 phrases, environ 13 secondes ; une nouveauté qui change un parcours famille, prof ou BO prend le temps nécessaire, sans plafond de phrases, tant que chaque phrase garde une seule idée. La vidéo du jour n'a aucune durée totale fixée : mieux vaut une vidéo plus longue où chaque nouveauté est bien expliquée qu'une durée tenue au prix d'explications bâclées.
- Environ 195 mots par minute de rendu : sert à estimer la durée d'un bloc, pas à le plafonner.
- Ponctuation qui pilote la voix : « ! » pour l'énergie, « ? » pour les questions rhétoriques, « . » pour respirer. Pas de parenthèses, pas de tirets, pas de balises.

Contenu d'un bloc : que chacun, famille, prof, support ou marketing, comprenne la nouveauté sans l'avoir vue. Les faits viennent de la description de la PR et de son issue, lues à l'étape 2 de `SKILL.md`.
1. Pour qui : la famille, le prof, l'élève, le support ou le BO.
2. Le problème qu'elle règle : la situation d'avant, en une phrase.
3. Ce qui change concrètement : le déclencheur, les délais et les chiffres, et ce que chaque public voit ensuite (écran, boutons, e-mail, note Pipedrive, bandeau).
Exemple de forme, profs de secours (les faits d'un vrai bloc sont toujours ceux de sa PR) : « Bonne nouvelle pour les familles ! Quand un prof ne répond pas à une demande d'essai sous six heures, elles n'attendent plus dans le vide. Pour un cours en ligne, la famille se voit proposer trois autres profs disponibles. Pour un cours à domicile, deux boutons apparaissent : Prendre un rendez-vous, ou Voir d'autres profs. Côté équipe, une note Pipe Draïve garde la trace. Côté prof, un bandeau signale la demande restée sans réponse. »

Structure :
1. Accroche : « Salut tout le monde ! » + l'objet en une phrase + « C'est parti ! »
2. Transitions : « Première grosse nouveauté… », « On passe à… », « Côté [équipe]… », « Bonne nouvelle pour… », « Petite exclusivité. »
3. Listes : annoncer le nombre (« Sept règles changent. »), puis « 1. », « 2. »…
4. Clôture : « Et pour finir… », « Restez branchés ! », « Merci à tous ! », « Une question ? Écrivez-moi ! »

Prononciation : nombres et sigles comme ils se disent (« J plus 1 », « cinq kilomètres », « support arobase sherpas point com ») ; phonétique pour les mots à risque (« bac-office », « Èr-col », « Pipe Draïve »). À vérifier à l'écoute : closing, farming, swap, IBAN.

Consignes de style : le moteur de VoiceStudio (OmniVoice) n'accepte dans `instruct` que des étiquettes de conception de voix, pas des consignes de lecture en texte libre. Elles sont donc ignorées : le profil de voix et la ponctuation suffisent. Les textes ci-dessous restent la référence du ton visé, pour écrire le script et pour un moteur qui les accepterait.

Voix (le présentateur) :
```
PROFIL
Une jeune femme française d'une trentaine d'années, chef de produit dans une startup d'éducation. Elle présente les nouveautés du mois à ses collègues, qu'elle connaît bien.

SCÈNE
Une vidéo interne de démonstration, regardée par les équipes support, commerciales et opérationnelles. L'ambiance est détendue et positive : on célèbre le travail de l'équipe.

CONSIGNES DE LECTURE
- Accent français standard de France, articulation nette.
- Ton chaleureux, souriant et enthousiaste, comme une collègue qui partage de bonnes nouvelles.
- Débit dynamique, un peu plus rapide qu'une conversation, sans jamais précipiter les mots.
- Énergie marquée sur les points d'exclamation, intonation montante sur les questions.
- Petite respiration à chaque point. Pause nette d'environ une seconde à chaque ligne vide, entre deux nouveautés.
- Pour les listes numérotées, annonce chaque numéro clairement, puis marque une courte pause.
- Lis exactement le texte, sans rien ajouter ni retirer.
```
