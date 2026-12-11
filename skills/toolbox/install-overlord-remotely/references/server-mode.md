# Server mode: headless Docker stack

Verified 2026-12-07 against a Mac that only exists on a Headscale tailnet: runtime 7.0.0
(`overlord:local` built from the private repo checkout), macOS 27.2 arm64, Colima 0.10.3, Docker
29.10, compose 5.8.1. No `Overlord.app`, no LaunchAgents: one `docker compose` stack, state in
named volumes.

| Piece | Server mode |
|---|---|
| runtime | `overlord:local`, built from the `<org>/overlord` checkout |
| state | volumes `overlord_home` (agent dir, state db) and `overlord_vigie_home` |
| web app | `overlord` container on `127.0.0.1:7380`, published through Caddy over HTTPS |
| models | `mimic-hub` on the compose network (`install-mimic-remotely` §10) |
| to-dos | `vigie` container (§13.7), wired by tokens written into Overlord's state dir |
| reachability | `tailscale` sidecar joined to the control plane (Headscale here) |

The compose file, `docker/vigie.Dockerfile` and `docker/vigie-fetch` live in the repo
(`<org>/overlord`), with vigie behind a `vigie` profile: a bare `up` runs `overlord` +
`tailscale`, `--profile vigie` adds the container. A box deployed before that profile existed keeps
its own unprofiled copy under `~/overlord-docker` and never picks up repo changes; a profiled run
and the unprofiled one behave identically, so leave it until the deploy is pointed at the repo.

### 13.1 Host toolchain and the VM

```bash
ssh <alias> 'sudo softwareupdate -i "Command Line Tools for Xcode <ver>"'
ssh <alias> 'zsh -lc "brew install colima docker docker-compose docker-buildx gh jq"'
ssh <alias> 'zsh -lc "colima start --cpu 6 --memory 12 --disk 80 --vm-type vz --mount-type virtiofs"'
ssh <alias> 'zsh -lc "brew services start colima"'
```

Compose v2 is a Docker CLI plugin here: without
`{"cliPluginsExtraDirs":["/opt/homebrew/lib/docker/cli-plugins"]}` in `~/.docker/config.json`,
`docker compose` is not found even though the formula is installed. `brew services start colima`
puts the VM under launchd (`sh.brew.colima`, `colima start -f`), so it returns at login; stop a
hand-started VM first (`colima stop`) or the two drivers fight over the same socket.

Non-login SSH shells have no Homebrew PATH: append
`export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:$PATH"` to `~/.zshenv` (read by
non-interactive zsh, unlike `.zprofile`/`.zshrc`) or prefix every one-liner with `zsh -lc`.

### 13.2 Images

Build once with `docker compose build` (Rust, ~10 min) or copy a matching pair:

```bash
ssh <builder> 'docker save overlord:local vigie:local | gzip -1' \
  | ssh <alias> 'gzip -d | docker load'
```

49 s for 515 MB between two Macs on the same tailnet. Build args `OVERLORD_UID=$(id -u)` and
`OVERLORD_GID=$(id -g)` must be the host account: the daemon reads the `0400` secret files mounted
from `~/.config/overlord/secrets`, and a mismatch makes them unreadable.

### 13.3 Secrets and `.env`

```bash
ssh <alias> 'cd ~/overlord-docker && docker/vault-secret init'
# then, from stdin, never on the command line:
printf '%s' "$MIMIC_KEY" | ssh <alias> 'cd ~/overlord-docker && docker/vault-secret set mimic'
```

`vault-secret init` creates all three files empty at `0400`; empty `op_master_password` and
`bw_master_password` still mount (the vault integration simply has nothing to unlock). `.env` holds
ids only: `OVERLORD_UID`, `OVERLORD_GID`, `OVERLORD_WORKSPACE`, `OVERLORD_SECRETS_DIR`, `TZ`,
`OVERLORD_WEB_SUBJECT` (the web app's subject; defaults to the owner login), `TS_HOSTNAME`, `TS_TAILNET`.

### 13.4 Mimic hub wiring

Run the hub in the same stack (`install-mimic-remotely` §10), keep `container_name: mimic-hub`,
and give Overlord its instance key as the `mimic_key` secret as above. The proxyd image is private:
`docker login ghcr.io` with a `read:packages` token over stdin once, and `docker logout ghcr.io`
when pulls are done — Docker stores it in plaintext in `~/.docker/config.json`. Then
`OVERLORD_MIMIC_URL=http://mimic-hub:8080` resolves on the compose network. If the hub is a
service in the same project, its volume must stay external or an existing hub loses its keys. Mint
the instance key inside the hub and stage it as the secret over stdin:

```bash
docker exec mimic-hub /proxyd hub instance add <name>     # prints sk-hub-… once
printf '%s' "$KEY" | ssh <alias> 'cd ~/overlord-docker && docker/vault-secret set mimic'
```

A key works only where it was minted: the hub's `sk-hub-…` is 71 characters and answers
`401 invalid api key` against a Mac's `127.0.0.1:8787`; that Mac's own `local-key`/`/status.apiKey`
is 41 and answers there. When a provider says `not ready`, read `wc -c < <state>/mimic-key` — 4
means the file holds `null`, i.e. the hub had no account yet.

### 13.5 Joining a Headscale control plane

```bash
TS_EXTRA_ARGS=--login-server=https://headscale.example
TS_HOSTNAME=overlord-<name>
TS_TAILNET=<zone>            # e.g. nodes.example.com
```

Preauth key (Headscale API, `Authorization: Bearer <headscale api key>`):

```json
POST /api/v1/preauthkey
{"user": <numeric id>, "reusable": false, "ephemeral": false,
 "expiration": "…Z", "aclTags": ["tag:overlord-<name>"]}
```

`user` is a **uint64 id**, not a name (`"sherpas"` → `proto: invalid value for uint64 field user`),
and Headscale only accepts `aclTags` the key's user owns in `tagOwners`. The node then shows under
`tagged-devices` with the tag, not under the user — expected.

**ACL policy is `mode: database`, and it bites.** `GET /api/v1/policy` returns HJSON with `//`
comments, so `jq -r '.policy'` fails; a failed parse piped back into
`PUT /api/v1/policy` sends `{"policy":""}` and blanks the ACLs for every node until restored. Do
not parse and rewrite it with `jq`. Keep a copy of the previous policy, edit it as text in Python
(`json.dumps` for the body), and PUT strict JSON:

```python
policy = json.loads(strict_previous_policy)      # or build it once, comments dropped
policy["tagOwners"]["tag:overlord-<name>"] = ["<service-user>@"]
policy["acls"].append({"action": "accept", "dst": ["tag:overlord-<name>:443"],
                       "src": ["<viewer-a>@", "<viewer-b>@"]})
body = json.dumps({"policy": json.dumps(policy)})
```

Then check `GET /api/v1/policy` answers and the node list still shows the same online count.

### 13.6 TLS without Tailscale-managed certificates

Headscale does not implement the certificate API: `tailscale cert` answers
`500 … your Tailscale account does not support getting TLS certs`, so a serve config with
`"HTTPS": true` never issues. Keep the serve config but forward raw TCP, and terminate TLS in
Caddy inside Overlord's network namespace:

```json
{"TCP": {"443": {"TCPForward": "127.0.0.1:443"}}}
```

```dockerfile
# docker/caddy.Dockerfile
FROM caddy:2-builder AS builder
RUN xcaddy build --with github.com/caddy-dns/route53
FROM caddy:2
COPY --from=builder /usr/bin/caddy /usr/bin/caddy
```

```caddyfile
https://{$SITE_ADDRESS} {
	tls {
		dns route53 {
			wait_for_route53_sync true
			route53_max_wait 180s
		}
	}
	reverse_proxy 127.0.0.1:7380
}
```

- The route53 plugin defaults `wait_for_route53_sync` to **false**. Without it Let's Encrypt
  validates while Route53 still answers `NXDOMAIN looking up TXT for _acme-challenge…`; with it,
  issuance takes ~40 s after a ~35 s `xcaddy` build.
- Credentials: mount a `0600` file read-only at `/root/.aws/credentials`; never put
  `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY` in the container environment (`docker inspect`
  shows them).
- **One IAM user for the whole fleet:** `route53:ChangeResourceRecordSets` restricted by
  `route53:ChangeResourceRecordSetsNormalizedRecordNames` to `_acme-challenge.*.<zone>` and
  `route53:ChangeResourceRecordSetsRecordTypes` `TXT`, plus `ListHostedZones`,
  `ListHostedZonesByName`, `ListResourceRecordSets` and `GetChange` (on `change/*`). Every new
  `overlord-<name>` reuses the credential and issues its own certificate; never ship a wildcard
  private key to every Mac (or terminate TLS centrally instead).
- Compose: `network_mode: service:overlord`, `depends_on: overlord {condition: service_started,
  restart: true}` (the namespace dies with Overlord), `cap_drop: [ALL]`,
  `cap_add: [NET_BIND_SERVICE]`.

### 13.7 Vigie

`vigied` refuses a non-loopback listener unless `vigie.json` carries `"listen_public": true`;
without it the container restart-loops with `listen 0.0.0.0:8790 is not a loopback address`. First
start, capture the one-time output:

```bash
ssh <alias> 'cd ~/overlord-docker && docker compose run -T --rm --no-deps vigie vigie init --standalone' \
  > /tmp/vigie-init.txt    # contains: service token, webhook key
```

Both secrets are printed once and never again. Overlord stores the **raw** service token as
`$OVERLORD_STATE_DIR/vigie-token` and sends it as `Bearer`; Vigie keeps only its sha256 in
`<vigie-state>/service-token.sha256`, so verify the pairing by hashing, never by eye. The webhook
key is stored raw on both sides. Stage both into the container's state dir, `0600`:

```bash
printf '%s' "$SERVICE_TOKEN" | ssh <alias> 'cd ~/overlord-docker &&
  docker compose exec -T overlord sh -c "umask 077; cat > \$OVERLORD_STATE_DIR/vigie-token"'
printf '%s' "$WEBHOOK_KEY" | ssh <alias> 'cd ~/overlord-docker &&
  docker compose exec -T overlord sh -c "umask 077; cat > \$OVERLORD_STATE_DIR/vigie-webhook-key"'
```

Then set `OVERLORD_VIGIE_ENABLED=on` and `OVERLORD_VIGIE_URL=http://vigie:8790` in
`~/.config/overlord/overlordd.json` (those JSON keys, not `vigie.enabled`/`vigie.url`), and point
`OVERLORD_MIMIC_URL` at the hub.

**A DNS-name client needs no watchdog.** Vigie reaches `overlord:7380` by name over the compose
bridge and Overlord reaches `vigie:8790` the same way — unlike the tailscale sidecar, which shares
Overlord's network namespace and dies with it. A plain `depends_on: [overlord]` list does **not**
recreate the dependent when Overlord is recreated; `depends_on: {overlord: {condition:
service_started, restart: true}}` does (verified: `restart: true` followed a recreate, a plain list
did not). Neither follows an out-of-compose restart (`docker restart`, an OOM kill) — that is what
a host-side watchdog is for.

The scheduler pauses until Overlord connects: `vigie health` reports `scheduler: paused: backend`
until Overlord's `backend.switched` event arrives, and `vigie init --standalone` is what removes
that pause for a Vigie with no Overlord to import from. Do not "fix" the pause by hand.

`docker compose exec vigie vigie health` must say `db ok`, `scheduler running`; `mimic` keeps
answering the hub's 503 until an account exists.

### 13.8 Verify and enroll

| Check | Command | Expect |
|---|---|---|
| healthz | `curl -s http://127.0.0.1:7380/healthz` | `{"ok":true}` |
| TLS through the tailnet | `curl --socks5-hostname 127.0.0.1:1057 -sS -w '%{http_code} %{ssl_verify_result}' https://<name>.<zone>/healthz` | `200 0` |
| node | `docker exec <project>-tailscale-1 tailscale status --json` | `DNSName: <name>.<zone>.`, `Online: true` |
| vigie | `docker compose exec vigie vigie health` | `ok: true`, `db ok` |
| enroll token | `docker compose exec overlord sh -c 'test -s "$OVERLORD_STATE_DIR/web-enroll-token"'` | exit 0 until the passkey exists |

Doctor inside the container lists what the image does not carry (`rustup`, `cargo`, `vigie`,
`mimic`, `lavish-axi`, `fd TOO OLD` — Debian 8.6 against 10.4); those are not failures of this
install. `provider: not ready: … 503 the hub has no account connected` is the hub's empty state,
not Overlord's.

`docker compose exec overlord overlord-enroll-url` prints the first `OVERLORD_WEB_ORIGINS` entry
plus `#token=…`. Open it on a device that can reach the tailnet, create the passkey, and never echo
the token into a transcript.

### 13.9 Server-mode failure modes

| Symptom | Cause | Fix |
|---|---|---|
| `ssh … 'docker'` → `command not found` | non-login shell PATH | `~/.zshenv` export, or `zsh -lc` |
| `docker compose` → not a command | CLI plugin dir not configured | `cliPluginsExtraDirs` |
| socket busy / two Colima drivers | hand-started VM plus brew service | `colima stop`, then `brew services start colima` |
| ACME `NXDOMAIN looking up TXT` | plugin returns before Route53 sync | `wait_for_route53_sync true` |
| ACME `Incorrect TXT` right after an earlier failure | negative cache from the NXDOMAIN | wait out the zone's SOA minimum (900 s here) or pre-create a placeholder TXT |
| `tailscale cert` → 500 | Headscale has no cert API | TCP forward + Caddy |
| `vigied` exits with `not a loopback address` | `listen_public` missing | add it to `vigie.json` |
| provider not ready / 503 | hub has no Anthropic account | hub OAuth or backup import (§10 there) |
| 443/vigie lost when Overlord restarts | shared network namespace | `depends_on … restart: true` on tailscale and caddy |
| enroll URL points at `localhost` | `OVERLORD_WEB_ORIGINS` unset | set `TS_HOSTNAME`/`TS_TAILNET` or `OVERLORD_WEB_ORIGIN` explicitly |
| an edited service is ignored by `docker compose up` | the deploy names explicit services (`overlord vigie`), so the others are never touched | include the service in the deploy command, or `up -d` the whole stack |
| a dependent is not recreated with Overlord | a plain `depends_on` list does not cascade | add `restart: true` to that dependent's `depends_on` |
| `scheduler: paused: backend` on `vigie health` | Overlord has not sent `backend.switched` yet | wire the token and URL, restart core; `vigie init --standalone` removes the pause when there is no Overlord |
| vigie unreachable after a host reboot | the tailscale sidecar lost its namespace or route | restart the tailscale container; its login lives in the state volume |
| `overlord` container OOM-killed, or Docker disk full | the Colima VM is sized too small for the daemon's cargo builds | `colima stop && colima start --memory <N>`, cap the container, clear the VM's Docker disk |
| `overlord → vigie` answers 401 | expected: vigied requires the service token | wire `vigie-token`; do not "fix" the 401 |
