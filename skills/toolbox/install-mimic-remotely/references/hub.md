# Server mode: headless hub in Docker

Verified 2026-12-07 with proxyd 1.8.4 (`ghcr.io/<org>/proxyd:1.8.4`,
`sha256:d1d54bdde…`). A hub is one container serving every client; there is no `Mimic.app`, no
Menu Bar and no GUI. Use it when this Mac is a pool gateway (one person's hub, or the team's).

### 10.1 Run it

```bash
docker run -d --name mimic-hub --restart unless-stopped \
  -p 127.0.0.1:8080:8080 -v mimic_hub:/data \
  --cap-drop ALL --security-opt no-new-privileges:true \
  ghcr.io/<org>/proxyd:1.8.4
```

The image is `FROM scratch`, `USER 65534:65534`, entrypoint `/proxyd hub serve --listen
0.0.0.0:8080`; there is no shell, so `docker exec mimic-hub /proxyd …` is the only way in. State
is `/data` (named volume): instance keys, provider keys, accounts, settings, and the gateway's own
`sk-local-…` key.

The image is private: `docker login ghcr.io` once with a `read:packages` token over stdin, then
`docker logout ghcr.io` when you are done pulling — Docker keeps it in plaintext in
`~/.docker/config.json`.

In a compose project keep `container_name: mimic-hub` (the documented commands assume it) and the
volume **external**, or an existing hub comes back with an empty `overlord_mimic_hub` volume:

```yaml
  mimic-hub:
    image: ghcr.io/<org>/proxyd:1.8.4
    container_name: mimic-hub
    restart: unless-stopped
    ports: ["127.0.0.1:8080:8080"]
    volumes: ["mimic_hub:/data"]
    cap_drop: [ALL]
    security_opt: ["no-new-privileges:true"]
volumes:
  mimic_hub: { external: true, name: mimic_hub }
```

### 10.2 Instance keys

```bash
docker exec mimic-hub /proxyd hub instance add <name>     # prints sk-hub-… once
docker exec mimic-hub /proxyd hub instance list
docker exec mimic-hub /proxyd hub instance remove <name>
```

One key per client. Overlord consumes it as its `mimic_key` Docker secret
(`install-overlord-remotely` §13); joined Macs paste it into Mimic's hub window. Move the key over
stdin into a `0600` file, never on the command line.

### 10.3 Control API

`http://127.0.0.1:8080/control/*`, `Authorization: Bearer <sk-hub-…>`:

| Route | Method | Body / result |
|---|---|---|
| `/control/providers` | GET, POST | POST needs `name`, `kind`, `baseUrl`, `auth`, `enabled`, `models` |
| `/control/providers/{id}` | PUT | edit the provider |
| `/control/providers/{id}/key` | PUT | `{"key":"…"}` → `{"hasKey":true}` |
| `/control/providers/{id}/test` | POST | `{}` → `{"ok":true,"status":200}` |
| `/control/status` | GET | `running`, `accounts`, `fallbackReady`, `autoRouter` |
| `/control/settings/auto-router` | PUT | `{"mode":"off"\|"shadow"\|"canary"\|"on"}` |
| `/control/settings/routing-strategy` | PUT | `{"strategy":"planner"\|"round-robin"}` |
| `/control/oauth/start` | POST | `{}` → `{"url":…}` |
| `/control/oauth/finish` | POST | `{"code":"<code>#<state>","label":…}` → `{"active":<id>}` |

An OpenRouter provider body that worked (read the model ids from the live catalog first —
`GET https://openrouter.ai/api/v1/models`; a per-machine key can be pinned to one model, in which
case map every Claude family to it):

```json
{"name":"OpenRouter","kind":"anthropic","preset":"openrouter",
 "baseUrl":"https://openrouter.ai/api","auth":"bearer","enabled":true,
 "models":{"default":"deepseek/deepseek-v4.1-flash-1017",
           "opus":"deepseek/deepseek-v4.1-flash-1017",
           "sonnet":"deepseek/deepseek-v4.1-flash-1017",
           "haiku":"deepseek/deepseek-v4.1-flash-1017"}}
```

OAuth: `POST /control/oauth/start` replaces any pending flow; open the URL, sign in, paste the
`<code>#<state>` into `finish`. The account is added and activated; the hub gateway then starts.

### 10.4 Empty-hub semantics (read before debugging clients)

- `/healthz` answers `{"status":"ok"}` with `x-mimic-hub: 1`, no key, always.
- `/control/*` needs an instance key; a refused key answers `401` + `x-mimic-hub-refused: 1`.
- Gateway paths (`/v1/*`, `/claude-code/*`) answer
  `503 {"error":{"message":"the hub has no account connected"}}` until the **first Anthropic
  account** exists — that account starts the gateway. `/readyz` answers **404** in that state.
- A configured OpenRouter provider makes `fallbackReady: true`, but fallback only serves when
  pooled accounts are locked; it does not start the gateway. Clients still get 503.
- `/status` and `/requests` are served on the proxy port to a gateway key, and only once the
  gateway runs.

### 10.5 Accounts without the browser

```bash
docker exec -i mimic-hub /proxyd backup import - < backup.json     # {"accountsAdded":n,…}
docker exec mimic-hub /proxyd backup export - > backup.json
```

Backups carry live OAuth tokens: `0600`, delete after the import, and never import another
person's accounts into a colleague's hub.

### 10.6 Joining a Mac to a hub

A Mac points at a hub through its own control API; the body is `{url, name, key}`, and `key` is the
`sk-hub-…` minted inside the hub (§10.2). `POST /hub/check` names the accounts the join would
delete; `POST /hub/join` performs it; `POST /hub/leave` undoes it.

```bash
D="$HOME/Library/Application Support/SherpasProxy"
TOKEN=$(python3 -c "import json;print(json.load(open('$D/control.json'))['token'])")
PORT=$(python3 -c "import json;print(json.load(open('$D/control.json'))['port'])")
curl -s -X POST -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"url":"https://hub.example.com","name":"<mac-name>","key":"sk-hub-…"}' \
  "http://127.0.0.1:$PORT/hub/check"
```

- Joining **deletes the Mac's accounts**; move them to the hub first (export, import on the hub).
- While joined, `/backup/export` answers `409`: `while this Mac is joined to a hub, backups run on
  the server: proxyd backup export`.
- A key exists only where the hub runs: `/hub/instances` is loopback-only, so from an SSH session to
  a joined Mac there is no route that mints one. A missing key is a human task, not a retry.
- A revoked key answers `401` with `x-mimic-hub-refused: 1`.

### 10.7 Failure modes

| Symptom | Cause | Fix |
|---|---|---|
| `docker exec … sh` → not found | scratch image has no shell | call `/proxyd` directly |
| clients get 503, `/control/status` shows `accounts: []` | no Anthropic account yet | OAuth start/finish, or backup import |
| `/readyz` → 404 | gateway not started (same cause) | connect the first account |
| compose recreated `overlord_mimic_hub` | volume not external | declare `external: true, name: mimic_hub` |
| `POST /control/providers` → 401 | used a `sk-local-…` client key or the wrong instance key | instance key from `hub instance add` |
| `PUT /providers/{id}/key` → 422 | body must be `{"key":"…"}` | send the key alone |
| provider test fails with the pinned model | key restricted to one model id | read the live catalog and map all families to it |
| two hubs, one pool | same Anthropic accounts enrolled twice | one hub per pool; revoke the duplicate |

### 10.8 Upgrading a deployed hub

The team's hub runs as a Kubernetes StatefulSet in `<infra-repo>`
(`apps/mimic-hub/kustomization.yaml`), which pins `ghcr.io/<org>/proxyd` by its **index
digest**, not by tag — the digest covers both `linux/arm64` and `linux/amd64`. Upgrading is a
digest bump: read the release's digest (`docker buildx imagetools inspect
ghcr.io/<org>/proxyd:<version>`), replace the `sha256:…` in the kustomization, update the
version string in that repo's README, and let the StatefulSet roll. Verified 2026-12-07 (1.8.2 →
1.8.3): the pod came back reporting the new version and joined Macs kept working.

Confirm which version actually runs from the hub itself, not from the manifest:

```bash
docker exec mimic-hub /proxyd hub instance list   # and the hub's own /control/status
```

A client Mac's `Mimic.app` and the hub are versioned separately; a Mac joined to the hub still runs
its own app build, so "the hub is on 1.8.3" says nothing about the Mac's cask.
