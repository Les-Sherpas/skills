# Modèle — fin de release (#builders)

À envoyer sur `#builders`, **après** la vérification du dernier dépôt du périmètre. Un seul
message pour toutes les applications livrées. Tout ce qu'il contient doit avoir été lu, pas
déduit : le label vient d'Elastic Beanstalk, l'URL du run du run lui-même.

```
✅ **Release en production terminée : {{API, front, back-office | sous-ensemble livré}}**

**{{API|Front}}** — tourne sur `{{sha-court}}` depuis {{HH:MM}} (label EB `{{label-lu-dans-AWS}}`). Run vert en {{n}} min : {{URL du run}}. Instances `Ready` / `Green`, toutes sur la nouvelle version. Tag `prod-{{n}}`.

**Back-office** — tourne sur `{{sha-court}}` (publication S3, run {{URL}}) : il n'a pas de label de version à lire.

{{Au besoin — application hors périmètre : Le {{back-office|front|API}} n'a pas bougé (`{{sha-court}}`).}}

{{Plusieurs applications livrées : Les {{n}} applications sont alignées sur le `dev` du jour.}}
```

Garder les blocs des applications livrées, retirer les autres.

## Ce que le message doit porter

- **Le SHA en ligne et le label l'un à côté de l'autre** : le label est la preuve, un SHA
  seul ne prouve rien.
- **L'état des trois dépôts**, y compris celui qui n'a pas bougé dans cette release — sinon
  « et le front ? » arrive dans le fil.
- **Le tag du run** quand le dépôt en pose un.
- Plusieurs dépôts dans la même release se terminent par la phrase qui dit qu'ils sont
  alignés : c'est la question que tout le monde se pose.

Ce message ne se poste pas sur un run rouge, ni sur une vérification incomplète : l'incident
se rapporte tel quel, en nommant ce qui a bougé et ce qui n'a pas bougé.
