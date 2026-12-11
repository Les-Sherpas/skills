#!/usr/bin/env bash
# Passe en « Deployed ✅ » sur le projet GitHub 4 (Les-Sherpas) les PR livrées par une release,
# et les issues qu'elles ferment.
#
# Usage : board-deployed.sh <repo> <sha-avant> <sha-après> [--dry-run]
#   <repo>       <api-repo> | <front-repo> | <bo-repo>
#   <sha-avant>  le SHA qui était en ligne avant la release (état des lieux, phase 1)
#   <sha-après>  le SHA vérifié en ligne après la release (phase 5)
#
# Les PR se lisent dans la plage par l'API de comparaison : un commit de squash porte « (#n) »
# dans son titre. Une PR (ou une issue) absente du projet y est ajoutée, pour qu'aucun livrable
# ne manque au board. Les éléments déjà « Deployed ✅ » ou « cancelled » ne sont pas touchés.
set -euo pipefail

ORG=Les-Sherpas
PROJECT_ID=<PROJECT_NODE_ID>
STATUS_FIELD=<STATUS_FIELD_ID>
DEPLOYED=434386a1

repo=${1:?repo}; before=${2:?sha-avant}; after=${3:?sha-après}; dry=${4:-}

# Un squash dont le titre ne finit pas par « (#n) » (titre de PR finissant par « (2/5) »…) échappe
# à la lecture du titre : pour ces commits-là, on demande à GitHub la PR qui l'a introduit.
prs=$(gh api "repos/$ORG/$repo/compare/$before...$after" --paginate \
  --jq '.commits[] | (.commit.message | split("\n")[0] | capture("\\(#(?<n>[0-9]+)\\)$")?.n) // "sha:\(.sha)"' |
  while read -r x; do
    if [ "${x#sha:}" != "$x" ]; then
      gh api "repos/$ORG/$repo/commits/${x#sha:}/pulls" --jq '.[] | select(.merged_at != null) | .number'
    else
      echo "$x"
    fi
  done | sort -un)
[ -z "$prs" ] && { echo "aucune PR dans la plage $before...$after"; exit 0; }

set_deployed() { # $1 = node id du contenu, $2 = libellé
  local node=$1 label=$2 item status
  item=$(gh api graphql -f query="query{node(id:\"$node\"){... on PullRequest{projectItems(first:10){nodes{id project{id}fieldValueByName(name:\"Status\"){... on ProjectV2ItemFieldSingleSelectValue{name}}}}} ... on Issue{projectItems(first:10){nodes{id project{id}fieldValueByName(name:\"Status\"){... on ProjectV2ItemFieldSingleSelectValue{name}}}}}}}" \
    --jq ".data.node.projectItems.nodes[]|select(.project.id==\"$PROJECT_ID\")|\"\(.id) \(.fieldValueByName.name // \"\")\"" | head -1)
  status=${item#* }; item=${item%% *}
  case "$status" in "Deployed ✅"|cancelled) echo "  = $label déjà « $status »"; return;; esac
  if [ -n "$dry" ]; then echo "  ~ $label : « ${status:-hors projet} » → Deployed ✅ (à blanc)"; return; fi
  if [ -z "$item" ]; then
    item=$(gh api graphql -f query="mutation{addProjectV2ItemById(input:{projectId:\"$PROJECT_ID\",contentId:\"$node\"}){item{id}}}" --jq .data.addProjectV2ItemById.item.id)
  fi
  gh api graphql -f query="mutation{updateProjectV2ItemFieldValue(input:{projectId:\"$PROJECT_ID\",itemId:\"$item\",fieldId:\"$STATUS_FIELD\",value:{singleSelectOptionId:\"$DEPLOYED\"}}){projectV2Item{id}}}" >/dev/null
  echo "  ✓ $label : « ${status:-hors projet} » → Deployed ✅"
}

for n in $prs; do
  pr=$(gh api graphql -f query="query{repository(owner:\"$ORG\",name:\"$repo\"){pullRequest(number:$n){id merged closingIssuesReferences(first:10){nodes{id number repository{name}}}}}}" --jq '.data.repository.pullRequest')
  [ "$(jq -r .merged <<<"$pr")" = true ] || { echo "  ! $repo#$n n'est pas fusionnée, ignorée"; continue; }
  set_deployed "$(jq -r .id <<<"$pr")" "$repo#$n"
  jq -r '.closingIssuesReferences.nodes[] | "\(.id) \(.repository.name)#\(.number)"' <<<"$pr" | while read -r id label; do
    set_deployed "$id" "  issue $label"
  done
done
