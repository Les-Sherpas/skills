# Modèle — début de release (#builders)

À envoyer sur `#builders`, juste avant le premier dispatch. Ce fichier **est** le message : on
remplit les `{{…}}`, on ne recompose pas les phrases. Un seul message pour tout le périmètre :
un bloc par application livrée, dans l'ordre des dispatchs.

```
🚀 **Release en production : {{API, front, back-office | sous-ensemble livré}}**

Je lance les déploiements en production depuis `dev`, maintenant, l'un après l'autre :

**{{API|Front|Back-office}}** — `{{sha-court}}`, {{n}} commits depuis la dernière mise en production ({{date}}). Côté visible : {{#PR (libellé court)}}, {{#PR (libellé court)}} ; le reste en CI / tests / documentation ({{#PR}}).
{{API uniquement, s'il y a des migrations : {{n}} migrations passent au déploiement ({{effet observé : colonne instantanée, index sur une petite table, nouvelle table}}) : aucun blocage d'écriture attendu.}}

{{Bloc répété pour chaque application livrée.}}

{{Au besoin — application hors périmètre ou déjà à jour : Le {{back-office|front|API}} n'est pas concerné{{ : il tourne déjà sur le `dev` du jour (`{{sha-court}}`, déployé à {{HH:MM}})}}.}}

Je poste ici dès que tout est terminé (~{{durée totale}} min de runs).
```

## Ce que le message doit porter

- **Par application livrée, le SHA et ce qu'il contient** en une ligne : les numéros de PR
  suffisent, et ils se regroupent — côté visible d'un côté, CI / tests / documentation de
  l'autre.
- **Une application non concernée se dit ici**, dans ce message : sinon la question se pose
  dans le fil.
- **La ligne sur les migrations ne s'écrit que pour l'API**, et seulement après avoir lu les
  fichiers de migration. Elle dit ce que le déploiement fera aux écritures — jamais au jugé.
- **« Je poste ici dès que tout est terminé »** engage : la fin se poste réellement après la
  vérification du dernier dépôt, pas à la fin d'un run.

Le message part **juste avant** le premier dispatch, pas la veille : c'est une annonce de
début, sa valeur est d'être vraie au moment où on la lit.
