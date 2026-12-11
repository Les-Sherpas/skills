---
name: install-mimic-remotely
description: >-
  Installs and configures Mimic (Les-Sherpas' Menu Bar Claude gateway) on another person's Mac over
  SSH, including Macs reachable only through a Tailscale SOCKS proxy. Covers the private Homebrew tap
  and cask, launching the app, driving proxyd's control API, importing the Mac user's Claude Code
  OAuth credential from the login keychain without printing it, starting the proxy, rtk-proxy
  compression, auto routing, connecting local clients (omp, Claude Code in VS Code, OpenCode, Copilot
  Chat), and the server mode (a headless hub in Docker). Use when asked to install Mimic on a
  colleague's or fleet Mac, import Claude Code credentials into Mimic, start or stop the proxy,
  enable rtk or headroom compression, enable auto routing, or wire a coding client to Mimic.
  Triggers: install mimic, put my Anthropic credentials into Mimic, start the proxy, rtk-proxy, auto
  routing, connect claude code in vscode, omp status bar.
compatibility: >-
  Subject: Mimic 1.8.4 (cask <org>/tap/mimic, arm64, macOS 26+; the headless hub image
  ghcr.io/<org>/proxyd is references/hub.md), proxyd's control API and rtk-proxy 1.3.0,
  Mimic's client connectors and OpenRouter's provisioning API. Verified end to end 2026-12-04 on a
  remote Mac (macOS 26.5.2/arm64); the hub upgrade 2026-12-07. The control API is unversioned and
  internal: try the likely method and read the 405/422 text when a route or body shape is rejected.
---

# Install Mimic remotely

Mimic is a Menu Bar app (`LSUIElement`) wrapping two binaries: `Mimic` (Swift UI) and `proxyd`
(Rust gateway). There is no CLI for accounts or settings; everything goes through the local
HTTP control API whose port and bearer token live in `control.json`. The hard parts are not the
install — they are (a) reaching a Mac that is only on the tailnet, (b) getting an Anthropic
account into proxyd when the only credential is locked in the login keychain, and (c) verifying
each step, because the menu bar UI cannot be inspected over SSH.

**Two modes.** Workstation (steps 0-9): cask, `Mimic.app`, control API on a random loopback port.
Server mode (§10): one headless hub container that serves every joined client, driven entirely
through `docker exec … /proxyd` and `http://127.0.0.1:8080/control/*`.

Placeholders in angle brackets (`<alias>`, `<node>`, `<ip>`, `<remote-user>`, `<tap-owner>`) are
values to substitute, not shell syntax. All commands below run from your machine unless
prefixed with `ssh <alias>`.

## 0. Preconditions

- `ssh <target> 'sw_vers -productVersion; uname -m'` → macOS ≥ 26, `arm64`.
- Homebrew present at `/opt/homebrew/bin/brew`.
- Write access to the Mac as the user who owns the Claude Code login.
- If the Mac is on a tailnet you only reach through a SOCKS proxy, set `--proxy` host below.

## 1. Reach the Mac

**Confirm it is the person's own Mac before installing anything.** A device whose name contains the
person (`overlord-<name>`, `<name>-ci`) is usually a server or an agent box, not the laptop they sit at;
so is a peer shown under `tagged-devices` rather than their user in `tailscale status`. A real
laptop: `stat -f%Su /dev/console` equals `whoami`, and the account has a populated GUI profile
(`/Applications`, `~/Library/Application Support`). Installing on the wrong one is expensive to
undo — see the revert notes under Cleanup.

Find the node, its MagicDNS name, and whether its login keychain user matches `ssh`:

```bash
tailscale status | grep -i '<name>'
tailscale --socket=<tailscaled.sock> status --json \
  | jq -r '.Peer[] | select(.HostName=="<node>") | .DNSName'
nc -zv -w 5 -X 5 -x 127.0.0.1:1057 <node>.nodes.example.com 22
```

Add a scoped host entry (SOCKS proxy needed when the daemon runs with `--tun=userspace-networking`):

```sshconfig
Host <alias> <node> <node>.nodes.example.com
  HostName <node>.nodes.example.com
  User <remote-user>
  IdentityFile ~/.ssh/id_ed25519_work
  IdentitiesOnly yes
  ProxyCommand nc -X 5 -x 127.0.0.1:1057 %h %p
```

If the peer is active but the proxy answers `nc: connection failed, SOCKS error 1`, the SOCKS route
is broken, not the Mac: try the same host on the office LAN (`<office-lan-cidr>` in the Sherpas fleet)
with `HostKeyAlias <tailnet ip>` — its key is already in `known_hosts` under that IP, so no
fingerprint prompt. Add it as a second alias (`Host <alias>-lan`, `HostName <lan-ip>`) rather
than editing the SOCKS one.

Trust the host name with the fingerprint already known for its IP, then verify:

```bash
grep '^<ip> ssh-ed25519 ' ~/.ssh/known_hosts \
  | sed 's/^<ip> /<node>.nodes.example.com /' >> ~/.ssh/known_hosts
ssh -o BatchMode=yes <alias> 'hostname; whoami'
```

`hostname` gives the Mac name (`<mac-name>.local`), `whoami` the local account
(`<local-account>`); the two differ, and the local account is what keychain queries need.

## 2. Install Mimic

The tap is private, so use SSH for the tap and a GitHub token for the release asset:

```bash
ssh <alias> 'export PATH="/opt/homebrew/bin:$PATH"
  brew tap <org>/tap git@github.com:<org>/homebrew-tap.git
  brew install --cask <org>/tap/mimic'
```

On a fresh Mac `brew tap … git@github.com:` fails with `Host key verification failed` (no GitHub
host key, and often no key the tap accepts). Clone over HTTPS with the token instead, through a
throwaway `GIT_ASKPASS`, then point the remote at the clean URL:

```bash
ssh <alias> 'bash -s' <<'EOS'
TAPDIR="/opt/homebrew/Library/Taps/<org>/homebrew-tap"
[ -d "$TAPDIR" ] || { mkdir -p "$(dirname "$TAPDIR")"
  printf '#!/bin/sh\ncase "$1" in *sername*) echo x-access-token;; *) cat "$HOME/.brew-token";; esac\n' > /tmp/askpass.sh
  chmod 700 /tmp/askpass.sh
  GIT_ASKPASS=/tmp/askpass.sh git -c credential.helper= clone \
    https://github.com/<org>/homebrew-tap.git "$TAPDIR"; rm -f /tmp/askpass.sh; }
git -C "$TAPDIR" remote set-url origin https://github.com/<org>/homebrew-tap.git
EOS
```

An existing checkout can be stale: one from before the cask existed has `Formula/` only, and
`brew install` answers `Cask 'mimic' is unavailable`. `git -C "$TAPDIR" pull --ff-only` fixes it.

The cask downloads `Mimic-<version>.zip` from `<org>/homebrew-tap` releases through a
GitHub-release-asset download strategy, so it needs `HOMEBREW_GITHUB_API_TOKEN` — or gh
credentials — for a user who can read that private repo. The variable is
`HOMEBREW_GITHUB_API_TOKEN`; there is no `HOMEBREW_ACCESS_TOKEN`. Mint it from the account that
owns the tap.

**Homebrew 7 loads environment files — `~/.homebrew/brew.env`, `${PREFIX}/etc/homebrew/brew.env`,
`/etc/homebrew/brew.env` — and a value there beats the environment.** They are not shell files:
every line must be a bare `NAME=value`, with **no `export` and no quotes**. Homebrew keeps
`export HOMEBREW_GITHUB_API_TOKEN=` as a literal name and the quotes as part of the value, and then
reports `GitHub API Error: Bad credentials` for a token that is perfectly good. A stale PAT in that
file shadows the exported one the same way. Verified on 7.0.20: `export …='tok'` → `credentials_type:
none` / `Bad credentials`; the bare line, same token → `env_token` / download OK.

The supported token is the 1Password item `<item>` (vault `<vault>`). Stage it over stdin,
write the one bare line, and prove which credential brew resolves:

```bash
op read 'op://<vault>/<item>/<field>' | ssh <alias> 'umask 077; cat > ~/.brew-token'
ssh <alias> 'umask 077; p="$HOME/.homebrew/brew.env"; t=$(cat ~/.brew-token); mkdir -p "${p%/*}"
  printf "HOMEBREW_GITHUB_API_TOKEN=%s\n" "$t" > "$p"; chmod 600 "$p"; rm -f ~/.brew-token'
ssh <alias> 'PATH=/opt/homebrew/bin:$PATH brew ruby -e "puts GitHub::API.credentials_type"'
# env_token = brew.env is what brew used; github_cli_token / keychain_username_password = a gh login or a stored PAT won
ssh <alias> 'PATH=/opt/homebrew/bin:$PATH brew fetch --cask --force <org>/tap/mimic'
# `brew fetch` downloads for real, so `✔︎ Cask mimic (x.y.z)` proves the credential; `brew info` may answer from cache
```

That same value is what the Mimic updater reads from the login keychain as `com.sherpas.mimic.github`;
write that item from the Aqua session, never over SSH (§4).

`brew install` from a non-login shell does not load `.zshrc`; run it through `zsh -ic` so a shell
export is present (a `brew.env` value needs neither):

```bash
ssh <alias> 'zsh -ic "export PATH=\"/opt/homebrew/bin:\$PATH\"; brew install --cask <org>/tap/mimic"'
```

Launch and confirm both processes:

```bash
ssh <alias> 'open -a /Applications/Mimic.app; sleep 2; pgrep -fl -i "Mimic|proxyd"'
```

**Then read the two processes' `HOME`; it is what the client connectors resolve.** `open -a` from an
SSH session inherits that session's environment, so on a Mac where SSH lands as a different account
than the console owner, `proxyd` still starts as the right user but with the *SSH user's* `HOME`, and
`GET /clients` lists `/Users/<ssh-user>/…` — every connector then writes into the wrong home:

```bash
ssh <alias> 'for p in $(pgrep -f "Mimic.app/Contents/MacOS/(Mimic|proxyd)"); do ps eww -o command= -p $p | tr " " "\n" | grep ^HOME=; done'
```

`launchctl asuser <uid> …` fixes it but needs root, and from SSH on macOS 26/27 it fails with
`Could not switch to audit session … Operation not permitted`. As the console owner `open -a` is
enough — kill the app and reopen it with the right `HOME`: `pkill -u <owner> -f Mimic.app/Contents;
launchctl asuser <uid> sudo -H -u <owner> env HOME=/Users/<owner> open -a /Applications/Mimic.app`.
A `brew upgrade --cask` reopens the app itself and keeps the right `HOME`; there, only the check.

## 3. Drive proxyd's control API

State dir `~/Library/Application Support/SherpasProxy` (override with `SHERPAS_PROXY_HOME`):
`control.json` holds `{"port":…,"token":…}` and every call needs `Authorization: Bearer <token>`.
`GET /status` reports accounts, `proxyRunning`/`proxyUrl`, compression, the auto router and usage.

## 4. Get an Anthropic account in

Accounts arrive through a backup import or proxyd's own OAuth; there is no `POST /accounts`. A
Claude Code grant lives in the login keychain, which a plain SSH session cannot read.

On an **update**, read `/status.accounts` before touching the keychain: `brew upgrade --cask` keeps
the accounts (they live in the state dir, not the app bundle), so the keychain read is only for a
fresh install or an empty list.

The route table, the backup schema, the Aqua-session keychain read and the import recipe are in
`references/accounts-and-control-api.md`.

## 5. Start the proxy and prove traffic

```bash
ssh <alias> 'bash -s' <<'EOS'
D="$HOME/Library/Application Support/SherpasProxy"
TOKEN=$(python3 -c "import json;print(json.load(open('$D/control.json'))['token'])")
PORT=$(python3 -c "import json;print(json.load(open('$D/control.json'))['port'])")
curl -s -m 30 -X POST -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{}' \
  "http://127.0.0.1:$PORT/proxy/start"; echo
S=$(curl -s -m 10 -H "Authorization: Bearer $TOKEN" "http://127.0.0.1:$PORT/status")
URL=$(printf '%s' "$S" | python3 -c "import json,sys;print(json.load(sys.stdin)['proxyUrl'])")
KEY=$(printf '%s' "$S" | python3 -c "import json,sys;print(json.load(sys.stdin)['apiKey'])")
curl -s -o /dev/null -w "readyz=%{http_code}\n" "$URL/readyz"
curl -s -m 60 "$URL/v1/messages" -H "x-api-key: $KEY" -H "anthropic-version: 2023-06-01" \
  -H "content-type: application/json" \
  -d '{"model":"claude-haiku-5-5","max_tokens":4096,"messages":[{"role":"user","content":"say hi"}]}' \
  | head -c 300
EOS
```

A `200` with a `msg_…` id means the account works. `proxyUrl` is `http://127.0.0.1:<port>` and
is local-only; `proxyPort` in `/status` can read `0` while the URL is valid. A `tool_result`
message must be preceded by an assistant `tool_use` or Anthropic answers `400` — that is not a
proxy fault.

Two smoke-test traps, both of which look like a broken install: `max_tokens` must be **4096 or more**
once the auto router or a thinking model is on, or Anthropic answers `thinking.enabled.budget_tokens:
Input should be greater than or equal to 1024`; and the model must be an explicit id (`claude-haiku-5-5`),
because an alias `/v1/models` advertises (`sonnet`, `auto`) can be refused upstream with
`{"type":"not_found_error","message":"model: sonnet"}`.

## 6. rtk-proxy compression (optional)

Mimic runs the compressor as a child process and tells you how to install it when missing:
`rtk-proxy is not installed: mkdir -p ~/.local/bin && curl -fsSL https://github.com/rtk-ai/rtk/releases/latest/download/rtk-proxy-<arch>-apple-darwin.tar.gz | tar -xz -C ~/.local/bin rtk-proxy`.
Arch is `aarch64`. There is no Homebrew formula; proxyd looks it up on
`/opt/homebrew/bin`, `/usr/local/bin`, `~/.local/bin`, `~/.cargo/bin`.

```bash
ssh <alias> 'mkdir -p ~/.local/bin &&
  curl -fsSL https://github.com/rtk-ai/rtk/releases/latest/download/rtk-proxy-aarch64-apple-darwin.tar.gz \
  | tar -xz -C ~/.local/bin rtk-proxy && chmod +x ~/.local/bin/rtk-proxy &&
  ~/.local/bin/rtk-proxy --version'
```

Activate (`POST` returns `405`; the route is `PUT` and the body field is `tool`, not
`compression`):

```bash
curl -s -X PUT -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"tool":"rtk"}' "http://127.0.0.1:$PORT/settings/compression"
```

Verify `/status.compression` reports `{"selected":"rtk","state":"ready"}`, `pgrep -fl rtk-proxy`
shows `rtk-proxy start --bind … --compression balanced …`, and a request carrying a large
`tool_result` logs `"compression":{"tool":"rtk","applied":true,"before":98313,"after":5391,…}`.
RTK is lossy: omitted tool-result lines are unrecoverable.

## 7. Auto routing (optional)

```bash
curl -s -X PUT -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"mode":"on"}' "http://127.0.0.1:$PORT/settings/auto-router"
```

`/status.autoRouter` must show `mode: on` and `embedding.state: ready` (built-in
`potion-base-8M-int8`; a non-empty `embedding_model` would select a different one). Cohorts
`routed`/`control` stay at 0 turns while the pool has one account — the router needs a second
account/provider to choose from. This is distinct from `routing-strategy`
(`planner`/`round-robin`), which picks among pooled accounts.

## 8. Connect local clients

`GET /clients` reports each connector's target file and state:

```json
{"clients":[
 {"id":"omp","name":"omp","file":"/Users/<user>/.omp/agent/models.yml",
  "state":{"state":"not-connected"},"owned":false,"literalKey":false,
  "note":"Reads the key from Mimic's local-key file. Use it as mimic/<model>."},
 {"id":"opencode","name":"OpenCode","file":"/Users/<user>/.config/opencode/opencode.jsonc",
  "state":{"state":"not-connected"},"owned":false,"literalKey":false},
 {"id":"claude-vscode","name":"Claude Code (VS Code)",
  "file":"/Users/<user>/Library/Application Support/Code/User/settings.json",
  "state":{"state":"not-connected"},"owned":false,"literalKey":true},
 {"id":"copilot","name":"Copilot Chat",
  "file":"/Users/<user>/Library/Application Support/Code/User/chatLanguageModels.json",
  "state":{"state":"not-connected"},"owned":false,"literalKey":true}],
 "ompExtension":"missing"}
```

Connect with `POST` (`PUT` answers `405`); the reply is the updated client with
`state: {"state":"connected","managed":true}` and `owned: true`. `owned` records that Mimic wrote
the entry and may remove it on disconnect; `literalKey` says the key is pasted into the file
rather than read from `local-key-<client>`.

```bash
ssh <alias> 'bash -s' <<'EOS'
D="$HOME/Library/Application Support/SherpasProxy"
TOKEN=$(python3 -c "import json;print(json.load(open('$D/control.json'))['token'])")
PORT=$(python3 -c "import json;print(json.load(open('$D/control.json'))['port'])")
for c in omp claude-vscode; do
  curl -s -X POST -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{}' \
    "http://127.0.0.1:$PORT/clients/$c/connect"; echo
done
curl -s -X PUT -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"on":true}' \
  "http://127.0.0.1:$PORT/omp-extension"; echo
EOS
```

**omp (`models.yml`).** Adds a `mimic` provider to `~/.omp/agent/models.yml`:
`baseUrl: http://127.0.0.1:<proxy port>`, `api: anthropic-messages`,
`apiKey: "!cat '<state>/local-key-omp'"`, and models `claude-opus-5-5`, `sonnet-5-5`,
`fable-5-2`, `haiku-5-5` plus `auto`, `auto-eco`, `auto-max` (the router aliases). A running
omp session reads this file at startup only, so restart omp.

**omp status bar.** `PUT /omp-extension {"on":true}` → `{"ompExtension":"installed"}`; it writes
`~/.omp/agent/extensions/mimic-status.ts` (not `~/.omp/extensions/`). `{"on":false}` removes it.
The extension polls `GET /status` with the bearer token from `control.json` and
`GET /requests?session=` for the model the `auto` router served; it is a status row, not a
proxy setting.

**Claude Code in VS Code.** Writes `claudeCode.environmentVariables` into the VS Code **User**
`settings.json`:

```json
[{"name":"ANTHROPIC_BASE_URL","value":"http://127.0.0.1:<port>"},
 {"name":"ANTHROPIC_AUTH_TOKEN","value":"sk-local-…"}]
```

The token equals `local-key-claude-vscode` (never `local-key`). The terminal `claude` is
unaffected, and the VS Code window needs a reload. Copilot Chat instead edits
`chatLanguageModels.json` and leaves `chat.agentHost.byokModels.enabled` to you.

**Port mismatch is the classic breakage.** Connectors are written with the *configured* proxy
port (default `8787`), while a proxy started without one binds an ephemeral port — `/status`
then shows `proxyUrl: http://127.0.0.1:55978` and `proxyPort: 0`, and every client points at a
dead `8787`. Fix the port and let Mimic restart the proxy, then verify each client's own key:

```bash
curl -s -X PUT -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"port":8787}' "http://127.0.0.1:$PORT/settings/proxy-port"   # -> {"port":8787,"url":"…8787"}
# then, per client key:
curl -s "$URL/v1/messages" -H "x-api-key: $(cat "$D/local-key-omp")" \
  -H "anthropic-version: 2023-06-01" -H "content-type: application/json" \
  -d '{"model":"claude-haiku-5-5","max_tokens":4,"messages":[{"role":"user","content":"say hi"}]}'
```

Expect `/readyz` 200 and a `msg_…` id per key (`local-key-omp`, `local-key-claude-vscode`), and
`/clients` back with `connected` plus `ompExtension: installed`.

## 9. OpenRouter fallback (optional)

Mimic's fallback providers serve when every pooled account is locked. `/status.fallbackReady`
reports whether one is armed; it is `false` with no provider.

**Mint a per-machine key from the management key.** Only a management (provisioning) key can
list and create keys under `/api/v1/keys`; an inference key cannot. Keep the management key in a
secret store, never in the repo, a shell profile or a transcript.

```bash
# 1Password: session token in OP_SESSION_<shorthand>, from `op signin --raw`
op account list
op item list --format=json | jq -r '.[] | select(.title|test("openrouter";"i")) | [.id,.title] | @tsv'
MGMT="$(op item get <item-id> --fields credential --reveal)"

RESP=$(curl -s -X POST https://openrouter.ai/api/v1/keys \
  -H "Authorization: Bearer $MGMT" -H "Content-Type: application/json" \
  -d '{"name":"mimic - <person>"}')
printf '%s' "$RESP" | jq '{key_len:(.key|length), data:.data}'
KEY=$(printf '%s' "$RESP" | jq -r .key)
curl -s -H "Authorization: Bearer $KEY" https://openrouter.ai/api/v1/key | jq '.data.label'
```

The response's `data` carries `hash`, `label` (`sk-or-v1-<redacted>`), `limit` and `usage`; the key
itself appears once. Name one key per machine so revocation stays surgical, and never reuse a
key across Macs.

**Read the model id from the live catalog**, because aliases move:

```bash
curl -s https://openrouter.ai/api/v1/models \
  | jq -r '.data[] | select(.id|test("deepseek")) | .id' | grep -i flash
```

`deepseek/deepseek-v4.1-flash` is the 4.1 Flash slug. `~deepseek/deepseek-flash-latest` is a
floating alias, not 4.1-specific, and no `…-v4.1-flash-latest` id exists — do not invent one.

**Register the provider.** `POST /providers` requires `name` and answers `id: p-…`,
`hasKey: false`, `status: {"state":"noKey"}`. Presets: `openrouter`, `deepseek`, `ollama`,
`groq`, `cerebras`, `google`, `custom`.

```bash
BODY='{"name":"OpenRouter","kind":"anthropic","preset":"openrouter",
 "baseUrl":"https://openrouter.ai/api","auth":"bearer","enabled":true,
 "models":{"default":"deepseek/deepseek-v4.1-flash",
           "opus":"deepseek/deepseek-v4.1-flash",
           "haiku":"deepseek/deepseek-v4.1-flash"}}'
curl -s -X POST -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d "$BODY" "http://127.0.0.1:$PORT/providers"
```

A family left unmapped (`opus`, `sonnet`, `haiku`) fails when a client asks for it; map all of
them to the same model when the fallback must answer every Claude request. Then set the key and
test:

```bash
curl -s -X PUT -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"key":"<openrouter key>"}' "http://127.0.0.1:$PORT/providers/$PID/key"   # {"hasKey":true}
curl -s -X POST -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{}' "http://127.0.0.1:$PORT/providers/$PID/test"                          # {"ok":true,"status":200}
```

**Keep the key off the ssh command line** — it would land in `ps` and shell history. Write it to
a 0600 file over stdin, read it remotely, delete it, and compare hashes instead of printing:

```bash
printf '%s' "$KEY" | ssh <alias> 'umask 077; cat > ~/.or.key'
# remote: ORKEY=$(cat ~/.or.key); PUT it; rm -f ~/.or.key
sha256sum '<local key file>'                      # equals the provider-keys value
python3 -c "import json,hashlib,os;p=os.path.expanduser('~/Library/Application Support/SherpasProxy/provider-keys.json');print(hashlib.sha256(json.load(open(p))['<provider id>'].encode()).hexdigest())"
```

Verify `/status.fallbackReady` is `true`, `/providers` shows `hasKey: true` with `status:
{"state":"ok"}`, and the OpenRouter key list holds exactly one key named `mimic - <person>`.

## 10. Server mode: headless hub in Docker

One container serving every joined Mac, driven through `docker exec … /proxyd` and
`http://127.0.0.1:8080/control/*`. The full runbook — running the image, instance keys, the control
API, empty-hub semantics, importing accounts without a browser, joining a Mac, upgrading a deployed
hub and the hub failure table — is `references/hub.md`.

## Failure modes

| Symptom | Cause | Fix |
|---|---|---|
| `security` exit 36 / `errSecInteractionNotAllowed` | read from SSH session, keychain locked there | run via `open` a `.command` in the Aqua session |
| `The specified item could not be found` from a GUI-launched helper | wrong keychain search list or item ACL | use Terminal `.command`, query with `-s` and the local account name |
| `brew install` 404 on the cask asset | no `HOMEBREW_GITHUB_API_TOKEN` / wrong account | mint token from tap owner, run brew via `zsh -ic` |
| `GitHub API Error: Bad credentials` with a token that works in curl | `~/.homebrew/brew.env` holds `export NAME=…` or quotes, so the value carries them and the name is `export …`; or a stale PAT shadows the environment (step 2) | rewrite the file as one bare `NAME=value`; `brew ruby -e 'puts GitHub::API.credentials_type'` says who won |
| `GET /clients` lists `/Users/<ssh-user>/…` | the app was opened from an SSH session and inherited its `HOME` (step 2) | kill and reopen with `HOME` of the console owner, then re-check `ps eww … HOME=` |
| `thinking.enabled.budget_tokens: Input should be greater than or equal to 1024` | smoke test with a small `max_tokens` while thinking or the auto router is on | `max_tokens: 4096` (step 5) |
| `{"type":"not_found_error","message":"model: sonnet"}` on a healthy proxy | an alias `/v1/models` advertises is not accepted upstream | name the explicit id (`claude-haiku-5-5`) |
| `Could not switch to audit session … Operation not permitted` | `launchctl asuser` from SSH needs root; macOS 26/27 refuses it | as console owner `open -a` is enough; run the `asuser` form from a root shell only |
| `Cask 'mimic' is unavailable: …/Casks/mimic.rb does not exist` | stale tap checkout (Formula-only, pre-cask) | `git -C "$(brew --repository <org>/tap)" pull --ff-only` |
| backup import → `account <id> has no token` | Claude Code credential present but logged out (empty tokens) | no grant to import; OAuth in Settings › Accounts |
| `POST /clients/{id}/connect` → `connect an Anthropic account first` | no account, so no proxy and no `apiKey` | add an account, start the proxy, then connect |
| control API `405` | wrong method (`POST` vs `PUT`) | probe with `PUT`; read the 422 text for the required field |
| `POST /accounts` empty | no such route | import a backup or run the OAuth flow |
| `/usage` empty | proxy never served or no account | check `/status.proxyRunning` and `accounts` |
| compression `state: starting` forever | `rtk-proxy` not on PATH | install to `~/.local/bin` |
| clients point at `:8787` but proxy is on `:55978` | proxy started without a configured port | `PUT /settings/proxy-port {"port":8787}`, then verify each key |
| `PUT /clients/{id}/connect` → `405` | connect is `POST` | use `POST` with `{}` |
| `~/.omp/extensions` does not exist | extension lives under the agent dir | check `~/.omp/agent/extensions/mimic-status.ts` |
| VS Code still calls api.anthropic.com | window not reloaded | reload the VS Code window |
| `POST /providers` → 422 `missing field name` | body needs `name` (and a model mapping) | send the preset fields above |
| `PUT /providers/{id}/key` → 422 `missing field key` | body must be `{"key":"…"}` | set the key after creating the provider |
| `fallbackReady: false` | no enabled provider with a key | add one and `POST …/test` |
| fallback answers `model_unsupported` | requested family not mapped | set `opus`/`sonnet`/`haiku` to the fallback id |
| `brew install --cask mimic` runs from a non-login shell and finds no token | `bash -s` has no `.zshrc`, so a shell export is absent | run it through `zsh -ic`, or set `~/.homebrew/brew.env` (step 2) |
| hub `/control/*` → 401 with `x-mimic-hub-refused: 1` | the key is not the one this hub minted, or was revoked | re-mint with `hub instance add`; a Mac's `sk-local-…` never works here |
| hub upgraded in gitops but the pod still reports the old version | the digest was not bumped, or the StatefulSet did not roll | check the pinned `sha256:` digest and the pod's restart (§10.8) |

## Cleanup and safety

- Delete `~/.tmp-kc`, any `/tmp/mimic-import.json`, and exported backups that contain tokens;
  `shred -u` or `rm -f` immediately after the import.
- Never echo `access_token`, `refresh_token`, `apiKey`, or the control token into a transcript;
  print lengths, keys, ids, and redacted structures instead.
- Keep `control.json` and `accounts.json` readable only by the user (`drwx------` state dir).
- Do not delete `/tmp` backups before the import response confirms `accountsAdded`.
- Reverting a wrong-machine install: quit the app, then `brew uninstall --cask --zap mimic` (its zap
  list holds `~/Library/Application Support/SherpasProxy` and the preference plist), and `rm
  ~/.local/bin/rtk-proxy ~/.omp/agent/extensions/mimic-status.ts`. Plain `brew uninstall` keeps the
  proxy token and accounts behind.
- Server mode: the `/data` volume holds live OAuth refresh tokens; anyone with the Docker socket
  can read it, so cap the host's Docker access accordingly. `docker login ghcr.io` for the private
  image leaves a plaintext credential behind — log out once pulls are done.
- Warn the owner before duplicating their Claude Code grant into Mimic (rotation can log them
  out) and before enabling lossy compression.

