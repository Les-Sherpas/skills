#!/usr/bin/env bash
# Site, BO et overlord en local, sur la version EN PRODUCTION. Site et BO sont branchés sur l'API factice de capture.mjs (:8788) ;
# overlord tourne sur son propre faux démon (`just web-fake` : vrai binaire, état jetable, données fictives d'un scénario).
# Usage : apps.sh install | start | overlord-install | overlord-start [scénario] | stop
#   install          : copies de travail dédiées dans ~/.cache/make-demo-video (git worktree, jamais le clone du collègue), npm ci,
#                      sur le commit qui tourne en prod : front = dernière release GitHub (tag prod-<n> ou prod-<n>-hotfix, posé par deploy.yml),
#                      BO = SHA imprimé par la garde du dernier run prod vert de deploy.yml (il n'a ni tag ni label). Lecture via `gh`.
#   start            : site sur http://localhost:8080, BO sur http://localhost:6006 ; attend qu'ils répondent.
#   overlord-install : copie de travail d'overlord sur sa dernière release vX.Y.Z, bun install de web/, compilation du faux démon.
#   overlord-start   : l'app web d'overlord sur http://localhost:5174 (faux démon :17391, contrôle :17392), scénario `busy` par défaut ;
#                      `?scenario=<nom>` dans l'URL d'une capture change de scénario.
#   stop             : arrête tout ce que ce script a lancé.
# Variables : SHERPAS_FRONT_REPO, SHERPAS_BO_REPO = clones git de <front-repo> et <bo-repo> (obligatoires pour install) ;
#             OVERLORD_REPO = clone git de <org>/overlord (obligatoire pour overlord-install) ; NPM_AUTH_TOKEN pour les paquets privés.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
C=~/.cache/make-demo-video
STUB=http://localhost:8788
mkdir -p "$C"

is_ours() { # le pid tourne depuis nos copies de travail (sortie lue d'abord : `grep -q` dans un tube + pipefail serait aléatoire)
  local cwd; cwd=$(lsof -a -p "$1" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p')
  [[ "$cwd" == "$C"/* ]]
}

ours() { # pids qui écoutent sur ce port ET tournent depuis nos copies de travail
  for pid in $(lsof -ti "tcp:$1" -sTCP:LISTEN 2>/dev/null); do
    is_ours "$pid" && echo "$pid"
  done
  return 0
}

wait_port() { # port nom fichier_log [secondes, 180 par défaut]
  local max=${4:-180}
  for _ in $(seq 1 "$max"); do
    curl -s -o /dev/null "http://localhost:$1" && { echo "$2 prêt : http://localhost:$1"; return 0; }
    sleep 1
  done
  echo "$2 ne répond pas sur :$1 après $max s, voir $3" >&2; return 1
}

prod_copy() { # nom clone -> copie de travail $C/<nom>, détachée sur la version en prod
  local name=$1 repo=$2 sha
  sha=$("$HERE/prod-sha.sh" "$name" "$repo" || true)
  [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || { echo "$name : version en prod introuvable via gh (connecté ? droits sur <org>/$name ?)" >&2; exit 1; }
  git -C "$repo" fetch -q origin "$sha"
  if [ -d "$C/$name" ]; then git -C "$C/$name" checkout -q --detach "$sha"
  else git -C "$repo" worktree add -q --detach "$C/$name" "$sha"; fi
}

free_ports() { # ports… : refuse de démarrer sur un port qu'une autre app tient
  for port in "$@"; do
    if lsof -ti "tcp:$port" -sTCP:LISTEN >/dev/null 2>&1; then
      echo "Le port $port est déjà pris par une autre app (ton serveur de dev ?) : arrête-la d'abord." >&2; exit 1
    fi
  done
}

stop_apps() { # "ports" "apps" : arrête nos serveurs, d'abord par leur pid enregistré (arrêt propre), puis par leurs ports
  local ports=$1 apps=$2 pid pids left
  for app in $apps; do # un pid enregistré avant un redémarrage peut avoir été réattribué : on vérifie qu'il est à nous
    pid=$(cat "$C/$app.pid" 2>/dev/null || true)
    if [ -n "$pid" ] && is_ours "$pid"; then kill "$pid" 2>/dev/null || true; fi
    rm -f "$C/$app.pid"
  done
  for port in $ports; do pids=$(ours "$port"); [ -z "$pids" ] || kill $pids 2>/dev/null || true; done
  for _ in $(seq 1 20); do # un serveur tué met quelques secondes à rendre son port
    left=""; for port in $ports; do left+=$(ours "$port"); done
    [ -z "$left" ] && break
    sleep 0.5
  done
}

SITE_BO_PORTS="8080 6006" OVERLORD_PORTS="5174 17391 17392"

case "${1:-}" in
install)
  for pair in "<front-repo>:${SHERPAS_FRONT_REPO:?SHERPAS_FRONT_REPO = chemin du clone <front-repo>}" \
              "<bo-repo>:${SHERPAS_BO_REPO:?SHERPAS_BO_REPO = chemin du clone <bo-repo>}"; do
    name=${pair%%:*} repo=${pair#*:}
    prod_copy "$name" "$repo"
    (cd "$C/$name" && HUSKY=0 npm ci --no-audit --no-fund --loglevel=error)
    echo "$name (en prod) : $(git -C "$C/$name" log -1 --format='%h %cr %s')"
  done
  # Valeurs publiques uniquement (elles sont déjà dans le code servi aux visiteurs) ; l'API pointe sur la fausse.
  cat > "$C/<front-repo>/.env.local" <<EOF
NEXT_PUBLIC_API_URL=$STUB/
NEXT_PUBLIC_FRONT_URL=http://localhost:8080
NEXT_PUBLIC_CDN_URL=https://<cdn-id>.cloudfront.net/
NEXT_PUBLIC_CDN_CLOUDIMAGE_URL=https://<cloudimage-token>.cloudimg.io/v7/
NEXT_PUBLIC_S3_URL=https://<bucket>.s3.<region>.amazonaws.com/
NEXT_PUBLIC_GOOGLE_API_KEY=demo
NEXT_PUBLIC_GTM_ID=
NEXT_PUBLIC_STRIPE_PUBLIC_KEY=pk_test_demo
NEXT_PUBLIC_STRIPE_SHERPA_DOM_PUBLIC_KEY=pk_test_demo
NEXT_PUBLIC_POSTHOG_KEY=phc_demo
NEXT_PUBLIC_POSTHOG_HOST=$STUB
EOF
  cat > "$C/<bo-repo>/.env.local" <<EOF
REACT_APP_API_URL=$STUB
REACT_APP_FRONT_URL=http://localhost:8080
REACT_APP_STRIPE_BASE_URL=https://dashboard.stripe.com/test
REACT_APP_PIPEDRIVE_BASE_URL=https://example.pipedrive.com
REACT_APP_STRIPE_SHERPA_DOM_PUBLIC_KEY=pk_test_demo
REACT_APP_GOOGLE_API_KEY=demo
EOF
  ;;
start)
  for name in <front-repo> <bo-repo>; do
    [ -d "$C/$name/node_modules" ] || { echo "Lance d'abord : apps.sh install" >&2; exit 1; }
  done
  stop_apps "$SITE_BO_PORTS" "site bo"
  free_ports $SITE_BO_PORTS
  (cd "$C/<front-repo>" && nohup npx next dev -p 8080 > "$C/site.log" 2>&1 & echo $! > "$C/site.pid")
  (cd "$C/<bo-repo>" && PORT=6006 BROWSER=none nohup npm run dev > "$C/bo.log" 2>&1 & echo $! > "$C/bo.pid")
  wait_port 8080 site "$C/site.log"
  wait_port 6006 BO "$C/bo.log"
  ;;
overlord-install)
  repo=${OVERLORD_REPO:?OVERLORD_REPO = chemin du clone <org>/overlord}
  prod_copy overlord "$repo"
  (cd "$C/overlord/web" && bun install --frozen-lockfile)
  # La compilation que `just web-fake` lance au démarrage, faite ici une fois pour toutes (plusieurs minutes la première fois).
  (cd "$C/overlord" && cargo build --locked -p overlord --bin overlord -p overlord-testkit --bin fake-omp)
  echo "overlord (dernière release) : $(git -C "$C/overlord" describe --tags --exact-match 2>/dev/null || true) $(git -C "$C/overlord" log -1 --format='%h %cr %s')"
  ;;
overlord-start)
  [ -d "$C/overlord/web/node_modules" ] || { echo "Lance d'abord : apps.sh overlord-install" >&2; exit 1; }
  stop_apps "$OVERLORD_PORTS" overlord
  free_ports $OVERLORD_PORTS
  (cd "$C/overlord/web" && nohup bun e2e/fake/run.ts "${2:-busy}" > "$C/overlord.log" 2>&1 & echo $! > "$C/overlord.pid")
  wait_port 5174 overlord "$C/overlord.log" 600
  ;;
stop)
  stop_apps "$SITE_BO_PORTS $OVERLORD_PORTS" "site bo overlord"
  echo "site, BO et overlord arrêtés"
  ;;
*) echo "Usage : apps.sh install | start | overlord-install | overlord-start [scénario] | stop" >&2; exit 1 ;;
esac
