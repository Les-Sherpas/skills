#!/usr/bin/env bash
#
# Auto-test de contrat-front-api.sh avec un faux `gh` : il rejoue front#5678 (un champ que seul
# `dev` de l'API accepte, envoyé par le front) et prouve qu'un commentaire, une variable du même nom,
# un champ déplacé, une clé de décorateur ou le client généré ne bloquent pas, et qu'une plage
# incomplète est illisible (sortie 2) plutôt que lue comme vide.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT

# Faux gh : `gh api repos/<org>/<repo>/compare/... --jq <filtre>` rend la fixture du dépôt.
cat >"$dir/gh" <<'SH'
#!/usr/bin/env bash
repo="${2#repos/<org>/}"; repo="${repo%%/*}"
jq -r "$4" "$FIXTURES/$repo.json"
SH
chmod +x "$dir/gh"
export PATH="$dir:$PATH" FIXTURES="$dir"

files() { # <fichier> <patch> → {"files":[…]} d'un fichier
  printf '{"files":[{"filename":"%s","changes":1,"patch":"%s"}]}' "$1" "$2"
}
dto=src/auth/x/public-verify-login-code-body.dto.ts
query=src/x/private-list-query.dto.ts
jq -n --arg dto "$dto" --arg query "$query" '{files: [
  {filename: $dto, changes: 1, patch: "@@ -1,2 +1,4 @@\n+  @ApiProperty({\n+    description: \"code\",\n+  })\n+  readonly promoCode?: string;\n-  movedField!: string;\n+  movedField!: string;"},
  {filename: $query, changes: 1, patch: "@@ -1 +1,7 @@\n+  kind?:\n+    | \"a\"\n+    | \"b\";\n+  page: number = 1;\n+  readonly limit = 10;\n+  @IsOptional() tag?: string;\n+  @Type(() => Number) size = 5;"},
  {filename: "src/x/service.ts", changes: 1, patch: "+  readonly other?: string;"}]}' >"$dir/<api-repo>.json"

fail=0
check() { # <nom> <code attendu> <sortie attendue> <patch du front> [fichier du front]
  files "${5:-shared/API/signupV2/signupV2Api.ts}" "$4" >"$dir/<front-repo>.json"
  out="$("$here/contrat-front-api.sh" a b 2>/dev/null)"
  code=$?
  if [ "$code" -eq "$2" ] && [ "$out" = "$3" ]; then
    printf 'ok   %s\n' "$1"
  else
    printf 'FAIL %s : code %s (attendu %s), sortie [%s] (attendue [%s])\n' "$1" "$code" "$2" "$out" "$3"
    fail=1
  fi
}

sent=$'promoCode\t'"$dto"$'\tshared/API/signupV2/signupV2Api.ts'
check "corps qui envoie le champ (front#5678)" 1 "$sent" '+    ...(promoCode && { promoCode }),'
check "clé explicite" 1 "$sent" '+  promoCode: readPromoCodeCookie(),'
check "commentaire seul" 0 '' '+// l API ne connaît pas encore promoCode,'
check "variable, paramètre ou argument du même nom" 0 '' \
  '+export const write = (promoCode: string) => {\n+  const code = promoCode.trim();\n+  save(a, promoCode, b);'
check "champ déplacé dans le DTO" 0 '' '+  movedField: 1,'
check "clé d'un décorateur du DTO" 0 '' '+  description: 1,'
check "client généré seul" 0 '' '+  promoCode?: string;' src/openapi/les-sherpas/api/models/body.ts
check "fichier de test" 0 '' '+  promoCode: 1,' shared/API/signupV2/signupV2Api.test.ts
check "clé entre guillemets" 1 "$sent" "+  const body = { 'promoCode': code };"
check "paramètre posé par set" 1 "$sent" "+  url.searchParams.set('promoCode', code);"
kind=$'kind\t'"$query"$'\tshared/API/signupV2/signupV2Api.ts'
check "champ au type multiligne, envoyé en URL" 1 "$kind" '+  get(`/list?kind=${k}`);'
check "champ d'un fichier qui n'est pas un DTO" 0 '' '+  other: 1,'
check "champ avec valeur par défaut" 1 "$(printf 'page\t%s\tshared/API/signupV2/signupV2Api.ts' "$query")" '+  const q = { page: 2 };'
check "champ readonly avec valeur par défaut" 1 "$(printf 'limit\t%s\tshared/API/signupV2/signupV2Api.ts' "$query")" '+  const q = { limit: 2 };'
check "champ après un décorateur sur la même ligne" 1 "$(printf 'tag\t%s\tshared/API/signupV2/signupV2Api.ts' "$query")" '+  const q = { tag: 2 };'
check "champ après un décorateur à flèche" 1 "$(printf 'size\t%s\tshared/API/signupV2/signupV2Api.ts' "$query")" '+  const q = { size: 2 };'

printf '{"files":[{"filename":"shared/API/big.ts","changes":900}]}' >"$dir/<front-repo>.json"
"$here/contrat-front-api.sh" a b >/dev/null 2>&1
[ $? -eq 2 ] && echo "ok   diff absent : illisible" || { echo "FAIL diff absent : sortie 2 attendue"; fail=1; }

jq -n '{files: [range(300) | {filename: "f\(.).ts", changes: 1, patch: "+x"}]}' >"$dir/<front-repo>.json"
"$here/contrat-front-api.sh" a b >/dev/null 2>&1
[ $? -eq 2 ] && echo "ok   300 fichiers : illisible" || { echo "FAIL 300 fichiers : sortie 2 attendue"; fail=1; }

"$here/contrat-front-api.sh" a >/dev/null 2>&1
[ $? -eq 2 ] && echo "ok   usage" || { echo "FAIL usage : sortie 2 attendue"; fail=1; }
exit "$fail"
