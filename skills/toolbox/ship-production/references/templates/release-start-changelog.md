# Modèle — mise en production en cours (#changelog)

À envoyer sur `#changelog`, juste après le début #builders et avant le premier dispatch. Ce
fichier **est** le message : on remplit les `{{…}}`, on ne recompose pas les phrases.

```
⚠️ **Mise en production en cours**

Attention : nous mettons en ligne une nouvelle version {{de la plateforme|de l'API|du site|du back-office|de l'API et du back-office|…}} maintenant. Cela devrait durer environ {{n}} minutes, fin prévue vers {{HH:MM}}.
```

## Ce que le message doit porter

- **Rien de technique** : ni SHA, ni PR, ni dépôt. Toute l'entreprise le lit ; le contenu
  arrive avec le changelog.
- **La durée** est la somme des durées de run du périmètre (`references/repos.md`), arrondie
  au-dessus ; **l'heure de fin** est l'heure d'envoi plus cette durée.
- **« La plateforme »** quand le périmètre est les trois applications ; sinon le nom de ce
  qui part, en clair.
