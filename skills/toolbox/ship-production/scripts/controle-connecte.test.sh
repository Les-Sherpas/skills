#!/usr/bin/env bash
#
# Auto-test de controle-connecte.sh contre une fausse API locale : il prouve que le contrôle
# s'arrête sur une route en 4xx/5xx sans appeler les suivantes, qu'il passe quand tout répond,
# et qu'il refuse de partir sans configuration ou avec une connexion refusée.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
dir="$(mktemp -d)"
trap '{ kill "$server"; wait "$server"; } 2>/dev/null; rm -rf "$dir"' EXIT

cat >"$dir/fake.py" <<'PY'
import os, sys
from http.server import BaseHTTPRequestHandler, HTTPServer

broken = os.environ.get("BROKEN_PATH", "")
broken_status = int(os.environ.get("BROKEN_STATUS", "400"))
login = int(os.environ.get("LOGIN_STATUS", "201"))
log = open(sys.argv[2], "a", buffering=1)

class Handler(BaseHTTPRequestHandler):
    def reply(self, code):
        log.write(f"{self.command} {self.path}\n")
        self.send_response(code)
        self.send_header("Content-Length", "0")
        self.end_headers()
    def do_POST(self):
        log.write(self.rfile.read(int(self.headers.get("Content-Length", 0))).decode() + "\n")
        self.reply(login)
    def do_GET(self):
        self.reply(broken_status if broken and broken in self.path else 200)
    def log_message(self, *args):
        pass

HTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
PY

server=''
port=$((20000 + RANDOM % 20000))
export CONTROLE_USERNAME=test@example.com CONTROLE_PASSWORD='p"a ss&w=rd' CONTROLE_ANNOUNCE_ID=12 CONTROLE_CHAT_ROOM_ID=34

start() { # <BROKEN_PATH> <LOGIN_STATUS> [<BROKEN_STATUS>]
  : >"$dir/calls"
  if [ -n "${server:-}" ]; then { kill "$server"; wait "$server"; } 2>/dev/null; fi
  BROKEN_PATH="$1" LOGIN_STATUS="$2" BROKEN_STATUS="${3:-400}" python3 "$dir/fake.py" "$port" "$dir/calls" &
  server=$!
  for _ in $(seq 50); do curl -s -o /dev/null "http://127.0.0.1:$port/" && return; sleep 0.1; done
  echo "FAIL : la fausse API ne démarre pas (python3 absent ou port $port pris)" >&2; exit 1
}
run() { "$here/controle-connecte.sh" "http://127.0.0.1:$port" >"$dir/out" 2>"$dir/err"; echo $?; }
expect() { # <label> <actual> <expected>
  [ "$2" = "$3" ] || { echo "FAIL $1 : attendu $3, obtenu $2" >&2; cat "$dir/out" "$dir/err" >&2; exit 1; }
}

start "" 201
expect "tout répond" "$(run)" 0
grep -q 'username=test%40example.com&password=p%22a+ss%26w%3Drd' "$dir/calls" || { echo "FAIL : le corps de connexion n'est pas l'attendu" >&2; cat "$dir/calls" >&2; exit 1; }
grep -q 'POST /auth/public/login' "$dir/calls" || { echo "FAIL : pas de connexion" >&2; exit 1; }
grep -q 'get-calendar/12/60/plan-regular-course' "$dir/calls" || { echo "FAIL : calendrier non lu" >&2; exit 1; }
[ "$(grep -vc '^GET\|^POST /auth/public/login\|^username=' "$dir/calls")" = 0 ] || { echo "FAIL : une écriture inattendue" >&2; exit 1; }

start "plan-regular-course" 201
expect "calendrier en 400" "$(run)" 1
grep -q 'ARRÊT : GET /calendar/private/get-calendar/12/60/plan-regular-course → 400' "$dir/err" || { echo "FAIL : la route fautive n'est pas nommée" >&2; cat "$dir/err" >&2; exit 1; }
! grep -q 'init-sie-funnel' "$dir/calls" || { echo "FAIL : le contrôle a continué après l'arrêt" >&2; exit 1; }

start "payment-method" 201 503
expect "moyens de paiement en 503" "$(run)" 1
grep -q 'ARRÊT : GET /payment-method/private/get-credit-cards → 503' "$dir/err" || { echo "FAIL : le 5xx n'est pas nommé" >&2; cat "$dir/err" >&2; exit 1; }

start "" 201
expect "front en panne" "$("$here/controle-connecte.sh" "http://127.0.0.1:$port" "http://127.0.0.1:1" >/dev/null 2>"$dir/err"; echo $?)" 1
grep -q 'ARRÊT : GET http://127.0.0.1:1/ → 000' "$dir/err" || { echo "FAIL : le front injoignable n'arrête pas" >&2; cat "$dir/err" >&2; exit 1; }

expect "identifiant non numérique" "$(CONTROLE_ANNOUNCE_ID='12/../x' "$here/controle-connecte.sh" "http://127.0.0.1:$port" >/dev/null 2>&1; echo $?)" 2

expect "API en http clair" "$("$here/controle-connecte.sh" "http://api.example.com" >/dev/null 2>&1; echo $?)" 64

start "" 401
expect "connexion refusée" "$(run)" 3

expect "configuration absente" "$(CONTROLE_PASSWORD='' "$here/controle-connecte.sh" "http://127.0.0.1:$port" >/dev/null 2>&1; echo $?)" 2
echo "ok: controle-connecte.sh passe, s'arrête sur une route en 400, refuse sans configuration ni connexion"
