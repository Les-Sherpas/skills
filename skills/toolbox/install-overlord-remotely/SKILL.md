---
name: install-overlord-remotely
description: >-
  Installs, upgrades or removes Overlord (Les-Sherpas' agent orchestrator) on another person's Mac
  over SSH, including Macs reachable only through a Tailscale SOCKS proxy, and on the machine you are
  already on. Covers the private Homebrew tap and cask, the two GitHub identities, the bundled
  installer and its doctor tool gate, the macOS 26 LaunchServices shim (-10669), the PATH traps of a
  non-login SSH shell, the pipeline skills, pointing the agent at Mimic's proxy, its mcp.json and
  first-passkey enrollment, the full revert, and the server mode (a headless Docker compose stack).
  Use when asked to install, upgrade or uninstall Overlord on a colleague's or fleet Mac, fix
  "Overlord.app cannot be opened", give Overlord a model provider, point it at a different Mimic,
  merge another Mac's MCP servers and skills into its agent, or install its pipeline skills.
  Triggers: install overlord, uninstall overlord, overlord cask, overlord doctor, 10669, pipeline
  skills, models.yml, enroll passkey.
compatibility: >-
  Subject: Overlord 5.2.0-7.0.0 (cask <org>/tap/overlord, arm64; the headless Docker path is
  references/server-mode.md), its LaunchAgents (raven is gone as of 7.0.0), the installer bundled in
  Overlord.app, doctor --host and the agent's models.yml. Verified 2026-12-04 end to end on a remote
  Mac (macOS 26.5.2/arm64) and 2026-12-07 locally (macOS 27.2.1/arm64), including the full revert
  and the server mode.
---

# Install Overlord remotely

Overlord runs a main session and its agent sessions on one Mac and coordinates them over their
workspace's mail. It is one Rust binary, `overlord`, under LaunchAgents (`core` and `upgrade`), behind a web app
on `127.0.0.1:7380` that `Overlord.app` opens. The hard parts are not the install — they are
(a) reaching a Mac that is only on the tailnet, (b) the two different GitHub identities it needs,
and (c) verifying each step, because the app is a launcher and the daemon is what matters.

**Two install modes.** Workstation (steps 0-12): the cask, `Overlord.app`, the LaunchAgents,
the passkey at `http://localhost:7380`. Server (§13): no cask, no LaunchAgents, one Docker compose
stack whose state lives in named volumes and whose web origin is an HTTPS tailnet name. Pick
server mode when the Mac is a box nobody sits in front of; the rest of the document is
workstation mode.

**Installing on the machine you are on** (the user says "this laptop", "not remotely"): run every
command here directly, with no `ssh <alias>` and no `zsh -lc` wrapper. Export
`PATH="/opt/homebrew/bin:$HOME/.local/share/overlord/bin:$PATH"` once per shell, and skip step 1.
Scope a GitHub token to one command with `GH_TOKEN="$(gh auth token -u <login>)"` as in step 2; the
bundled installer tries every logged-in gh account, active one first, so it needs none from you.
Mimic is usually already running on that Mac: do not quit it without the user's agreement (step 5
and the failure table say why).

Three directories, and the state is the only one worth backing up:

| Directory | Default | Holds |
|---|---|---|
| runtime | `~/.local/share/overlord` | `versions/<X.Y.Z>`, `current`, `bin/overlord`, the bundled bun |
| state | `~/.local/state/overlord` | database, logs, `web-enroll-token`, `upgrade/` |
| agent | `~/.local/share/overlord/agent` | `models.yml`, `mcp.json`, `AGENTS.md`, sessions |

Port: `7380` (daemon API). Logs: `$OVERLORD_STATE_DIR/logs/{core,daemon,upgrade,session-host}.log` (raven is gone as of 6.6.0).

Placeholders in angle brackets (`<alias>`, `<node>`, `<remote-user>`, `<tap-reader>`,
`<runtime-reader>`) are values to substitute, not shell syntax. All commands run from your
machine unless prefixed with `ssh <alias>`.

Two PATH traps, both hit in practice:

- `ssh <alias> 'bash -s'` is a **non-login** shell: no `/opt/homebrew/bin`, so bare `brew`, `gh`,
  `just`, `docker` from Homebrew die with `command not found`. Use `zsh -lc` (or absolute paths)
  for anything that lives in Homebrew. One-line fix for every future one-liner: append
  `export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:$PATH"` to `~/.zshenv`
  (read by non-interactive zsh too, unlike `.zprofile`/`.zshrc`). The heredoc steps here only use `/usr/bin`, `python3` and
  `curl`, which is why they work as `bash -s`.
- `overlord doctor --host` needs the runtime bin on PATH for `bun` (it is
  `~/.local/share/overlord/bin/bun`, a symlink into `current/.bun`). Plain
  `zsh -lc '~/.local/bin/overlord doctor --host'` reports `bun … MISSING` and exits 1 on a healthy
  install. Always:
  `zsh -lc 'PATH=$HOME/.local/share/overlord/bin:$PATH ~/.local/bin/overlord doctor --host'`.
  The installer and the LaunchAgents set that PATH themselves; only manual runs need it.

## 0. Preconditions

- `ssh <target> 'sw_vers -productVersion; uname -m'` → macOS ≥ 13, `arm64`.
- Homebrew at `/opt/homebrew/bin/brew` — see the PATH traps above, a non-login SSH shell does not
  have it.
- The SSH user is an admin and owns the GUI session (`stat -f%Su /dev/console` equals `whoami`).
- If the Mac is on a tailnet you only reach through a SOCKS proxy, set the proxy below.

## 1. Reach the Mac

**Confirm the target is the person's own Mac.** A hostname or peer named after the person
(`overlord-<name>`) is usually a server or agent box, and a peer filed under `tagged-devices` rather
than under their own user is not the laptop they use. A laptop has a GUI account: `stat -f%Su
/dev/console` equals `whoami`, and `~/Library/Application Support` holds their apps' state. Ask if
two devices both look plausible; installing on the wrong Mac means a full uninstall there.

```sshconfig
Host <alias> <node> <node>.nodes.example.com
  HostName <node>.nodes.example.com
  User <remote-user>
  IdentityFile ~/.ssh/id_ed25519_work
  IdentitiesOnly yes
  ProxyCommand nc -X 5 -x 127.0.0.1:1057 %h %p
```

```bash
nc -z 127.0.0.1 1057 && echo "proxy up"
ssh -o BatchMode=yes <alias> 'hostname; whoami; sw_vers -productVersion; uname -m'
```

If the peer is online but the proxy fails with `nc: connection failed, SOCKS error 1`, the route is
down, not the Mac: use the office LAN address (`<office-lan-cidr>` in this fleet) in a second alias
with `HostKeyAlias <tailnet ip>`, whose key is already in `known_hosts` — no fingerprint prompt.

`hostname` gives the Mac name, `whoami` the local account — the two differ, and the local account
is what keychain and LaunchAgent queries need. The ssh config's `User` can differ too (an alias
`User <user>` landed in an account named `<local-account>`): trust `whoami`, not the alias.

## 2. The two GitHub identities

Overlord needs two reads, and they are often the same token — but **check what exists before
minting one**: there is frequently no runtime-scoped token at all (the `Tech Admin` vault held
tap-scoped PATs only, two of them with an empty `credential`). An item whose *title* promises tap
or release access is not evidence: `op item get <id> --format=json` shows `len=0` on a concealed
field until you pass `--reveal`.

| What | Repo | Used by | 1Password |
|---|---|---|---|
| Tap + app asset | `<org>/homebrew-tap` (private) | `brew install --cask` | `HOMEBREW_TAP_READ`, vault `<vault>` |
| Runtime release | `<org>/overlord` (private) | the installer, the upgrade job, `doctor` | the same token, once its repository access carries that repo |

Prove the one token against both repos before installing anything:

```bash
op read 'op://<vault>/<item>/<field>' > ~/.tap-token   # 0600, delete after
T=$(cat ~/.tap-token)
GH_TOKEN=$T gh api repos/<org>/homebrew-tap --jq .full_name
GH_TOKEN=$T gh api repos/<org>/overlord/releases/latest --jq .tag_name   # 404 = widen it
```

A 404 on the runtime is a scope gap, not a broken account: the token's owner widens it at
<https://github.com/settings/personal-access-tokens> (Repository access → Only select repositories →
add `<org>/overlord`), and **the token value does not change**. Until then, step 5's
tap-release fallback is the only way to install the runtime.

The installer and the upgrade job try gh's logged-in accounts **first**, then the login-Keychain
item `io.spare-cycles.overlord.github` (its `tokens()` reads `security find-generic-password -s
io.spare-cycles.overlord.github -w`). A stale `hosts.yml` is worse than no account at all —
`X Failed to log in … The token in default is invalid` shadows a good Keychain item — so run
`gh auth logout -h github.com -u <login>` before adding that item.

Scope every token to one command with `GH_TOKEN=…`; never change the machine's globally active
gh account, and never write a token into a shell profile. On the remote, write tokens over stdin
to a `0600` file, use them, delete them:

```bash
printf '%s' "$TOKEN" | ssh <alias> 'umask 077; cat > ~/.tmp-token'
```

The remote's own account may be able to read the tap over SSH (`git ls-remote
git@github.com:<org>/homebrew-tap.git HEAD`) while being unable to read the runtime repo —
that is the normal case, and it is why the two tokens exist.

## 3. Install Mimic first, if it is missing

Overlord's agent needs an `anthropic-messages` provider; Mimic's proxy is the one Les-Sherpas
uses. Before installing Overlord, check:

```bash
ssh <alias> 'ls -d /Applications/Mimic.app "$HOME/Library/Application Support/SherpasProxy/control.json" 2>&1'
```

Missing? Run the `install-mimic-remotely` skill first (it installs the cask, imports the Mac
user's existing grant or runs Mimic's own OAuth, starts the proxy and connects clients). If that
skill is unavailable, install the cask with step 4's `HOMEBREW_GITHUB_API_TOKEN`, open the app
and add an Anthropic account in its window:

```bash
ssh <alias> 'zsh -lc "brew install --cask <org>/tap/mimic && open -a /Applications/Mimic.app"'
```

Either way, note the proxy URL and key for step 8:

```bash
ssh <alias> 'bash -s' <<'EOS'
D="$HOME/Library/Application Support/SherpasProxy"
T=$(python3 -c "import json;print(json.load(open('$D/control.json'))['token'])")
P=$(python3 -c "import json;print(json.load(open('$D/control.json'))['port'])")
curl -s -H "Authorization: Bearer $T" "http://127.0.0.1:$P/status" \
  | python3 -c "import json,sys;d=json.load(sys.stdin);print('proxyUrl',d['proxyUrl']);print('key_len',len(d['apiKey']));print('accounts',len(d['accounts']))"
EOS
```

## 4. Install the cask

The tap is private; the cask's `url` is a GitHub release asset, so `brew` needs
`HOMEBREW_GITHUB_API_TOKEN` from the tap reader for that one command.

```bash
printf '%s' "$(gh auth token -u <tap-reader>)" | ssh <alias> 'umask 077; cat > ~/.brew-token'
ssh <alias> 'zsh -lc '"'"'export HOMEBREW_GITHUB_API_TOKEN="$(cat ~/.brew-token)"; rm -f ~/.brew-token
  brew tap <org>/tap git@github.com:<org>/homebrew-tap.git 2>/dev/null || true
  brew install --cask <org>/tap/overlord'"'"''
```

`GitHub API Error: Bad credentials` here is nearly always `~/.homebrew/brew.env`: Homebrew 7 sources
that file, and its `HOMEBREW_GITHUB_API_TOKEN` beats the one exported for the command, so a stale PAT
in it fails a perfectly good token. Replace that one line (the Mimic skill's step 2 has the exact
rewrite) and check which credential brew resolves with
`brew ruby -e "puts GitHub::API.credentials_type"` (`env_token` means yours won). A tap checkout old
enough to lack `Casks/` makes the cask "unavailable"; `git -C "$(brew --repository
<org>/tap)" pull --ff-only` fixes that.

Homebrew is the source of truth for the version: pull the tap, read the cask, install that version
and report it.

```bash
git -C "$(brew --repository <org>/tap)" pull --ff-only
brew info --cask <org>/tap/overlord | head -1
```

The cask's postflight queues its version for the runtime's upgrade job once a runtime exists, so
`brew upgrade --cask <org>/tap/overlord` moves both (verified 6.6.0 → 7.0.0: the runtime
switched about 30 s later, `/healthz` carrying the new commit). Do not use `Formula/overlord.rb`
(stale, 4.x). The cask is bumped only when a release is published with its assets: when it lags
the version the user expects, see the failure table's "cask is behind" row.

## 5. Install the runtime

The app bundles its own copy of the installer; run it directly over SSH. The app is only a
launcher, and step 6 is about the app — check with `file` there rather than assuming a fix is
needed.

```bash
ssh <alias> 'zsh -lc "/Applications/Overlord.app/Contents/Resources/install"'
```

It downloads `overlord-<X.Y.Z>-darwin-arm64.tar.gz` with `gh`, checks `SHA256SUMS`, installs
`versions/<X.Y.Z>`, flips `current`, then runs `overlord doctor --host`. **A missing tool stops
the install before the LaunchAgents are loaded.** The gate covers `git gh just cargo bun uv ocr
sops age yq jq rg fd launchctl`; `bun` ships with the runtime, the rest come from Homebrew:

```bash
ssh <alias> 'zsh -lc "brew install uv sops age yq ripgrep fd rust"'
```

`brew install` can upgrade a shared dependency under an existing formula — the observed breakage
is `node` linking a stale `llhttp` (`Library not loaded: …/libllhttp.9.4.dylib`), which kills
`npx` and therefore the skills step. Fix with `brew reinstall node`.

`FAILED cargo: rustup: exit 1 error: rustup is not installed at '/Users/<user>/.cargo'` is not a
blocker and needs no `brew install rust`: doctor's own install path repairs it on the next
`doctor --host` run, so do not chase it during the first pass.

Then rerun the installer. Success ends with:

```
install: io.spare-cycles.overlord.{core,upgrade} loaded; state /Users/<user>/.local/state/overlord, API port 7380
```

**No token that reads the runtime repo? Use the tap release.** The tap also publishes
`overlord-v<X.Y.Z>` carrying `overlord-<X.Y.Z>-darwin-arm64.tar.gz` and `SHA256SUMS`, readable with
`HOMEBREW_TAP_READ`:

```bash
ssh <alias> 'bash -s' <<'EOS'
set -e; v=9.3.0; d=$(mktemp -d); cd "$d"
GH_TOKEN=$(cat ~/.tap-token) gh release download "overlord-v$v" -R <org>/homebrew-tap \
  -p "overlord-$v-darwin-arm64.tar.gz" -p SHA256SUMS
shasum -a 256 -c <(grep "overlord-$v-darwin-arm64.tar.gz" SHA256SUMS)
tar -xzf "overlord-$v-darwin-arm64.tar.gz"
"$d/overlord-$v/bin/overlord" upgrade --install "$d/overlord-$v-darwin-arm64.tar.gz" \
  --sums "$d/SHA256SUMS" --root "$HOME/.local/share/overlord" --activate
EOS
```

Then run the installer: with `$root/current` in place it skips its own download (`[ "$latest" = 1 ]
|| [ ! -e "$root/current" ]`) and only installs the app, the pins and the LaunchAgents.

A `native provider: not ready` line is not fatal — it is step 8. With Mimic running, the tool gate
prints `FAILED mimic: Mimic is running: quit it, then run this again` (and `mismatch` when its
version differs from the pin); the install still completes, see the failure table.

## 6. Fix Overlord.app on macOS 26 (error -10669) — only when the launcher is a script

**Check both files first; never shim blindly.** A cask that ships a Mach-O `Contents/MacOS/Overlord`
next to a bash `Contents/Resources/launcher.sh` is already in the shimmed shape, and the shim recipe
is destructive on it. One command tells the layouts apart:

```bash
ssh <alias> 'file /Applications/Overlord.app/Contents/MacOS/Overlord \
  /Applications/Overlord.app/Contents/Resources/launcher.sh; \
  head -1 /Applications/Overlord.app/Contents/Resources/launcher.sh'
```

A main executable that is a `Bourne-Again shell script` is the only case that needs the shim;
reinstall the cask when the main executable is Mach-O and `launcher.sh` is missing or binary. The
minimal proof and the full shim recipe are in `references/app-macos26-shim.md`.

## 7. Pipeline skills

**On 9.x this step is history.** `packaging/pipeline-skills.txt` and the `just
overlord-install-skills` recipe are gone (9.3.0 answers `error: justfile does not contain recipe
'overlord-install-skills'`), and `~/.local/share/overlord/bin/just` does not exist — use the
Homebrew `just`, or nothing. The skills now arrive as an omp plugin from the marketplace the daemon
already configures (`omp plugin marketplace list` → `overlord-skills  <org>/overlord-skills`):

```bash
ssh <alias> 'zsh -lc "omp plugin install overlord-skills@overlord-skills"'
ssh <alias> 'zsh -lc "omp plugin list | grep overlord"'
```

`omp plugin discover overlord-skills` prints `overlord-skills@1.0.1` (name@version), and the daemon
composes that with the marketplace name into `overlord-skills@1.0.1@overlord-skills`, a three-part
target omp refuses (`Plugin "overlord-skills@1.0.1" not found in marketplace "overlord-skills"`, then
an npm fallback that 404s on `registry.npmjs.org/overlord-skills`). That is a composition bug, not a
broken marketplace: install `name@marketplace` by hand and the log line stops. The old six-skill
recipe, `references/pipeline-skills.md`, matters only for 7.x runtimes.

## 8. Point the agent at Mimic

On 6.6.0 and 7.0.0 (both verified) `models.yml` is **generated by overlordd**, header `# Generated
by overlordd from mimic.url; edits are overwritten.`: never hand-write it. It is built from two
inputs, and `doctor` says `provider: not ready: Mimic is not set up` until both exist:

| Input | Where | Value |
|---|---|---|
| address | `OVERLORD_MIMIC_URL` in `~/.config/overlord/overlordd.json` | `http://127.0.0.1:8787` |
| key | `<state>/mimic-key`, `0600` | the proxy key, one word |

`mimic.url` is only the name Settings and `overlord config` show: **the JSON key is
`OVERLORD_MIMIC_URL`**. `{"mimic.url": …}` is silently ignored (observed: the daemon kept saying
"not set up"). Test the key first, exactly as the daemon does, then write both and restart core:

```bash
D="$HOME/Library/Application Support/SherpasProxy"; S="$HOME/.local/state/overlord"
T=$(jq -r .token "$D/control.json"); P=$(jq -r .port "$D/control.json")
( umask 077; curl -s -H "Authorization: Bearer $T" "http://127.0.0.1:$P/status" | jq -r .apiKey | tr -d '\n' > "$S/mimic-key" )
wc -c < "$S/mimic-key"    # 41 for a local key; 4 means `null`: the proxy is not running
curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer $(cat "$S/mimic-key")" \
  -H 'anthropic-version: 2023-06-01' 'http://127.0.0.1:8787/v1/models?limit=1000'    # 200
f=~/.config/overlord/overlordd.json; mkdir -p "${f%/*}"; [ -s "$f" ] || echo '{}' > "$f"
jq '. + {"OVERLORD_MIMIC_URL": "http://127.0.0.1:8787"}' "$f" | ( umask 077; cat > "$f.new" ) && mv "$f.new" "$f"
launchctl kickstart -k gui/$(id -u)/io.spare-cycles.overlord.core
```

`doctor` must then say `provider: ok (Mimic at http://127.0.0.1:8787 lists N models)`, and the agent
dir appears with `models.yml` in it. The key is the proxy's own: the `local-key*` files and
`/status.apiKey` (41 characters) work against `127.0.0.1:8787`; `hub-key` (71 characters) is the
shared hub's and answers `401 invalid api key` there.

The web form (`/setup`, "Connect Mimic") does the same thing, but its API,
`POST /api/setup/models/mimic`, is accepted only from the owner's passkey session: the CLI with the
`api-token` is refused with `only the owner's session connects Mimic through the API`, so the files
above are the agent's route. The form can also fail without a word: in a recording the key field
emptied after **Connect**, no error showed, and `web_audit` held no `setup.models` row from the
owner (`sqlite3 ~/.local/state/overlord/state.db "select * from web_audit order by id desc limit 5"`).
Do not debug it: write the files, and have the owner reload `/setup`. When the owner has to paste a
key, put it on the clipboard with `pbcopy`; never print it.

### Older runtimes: a hand-written models.yml

Before 6.6.0 the agent dir's `models.yml` is the only source of providers. The provider block, the
`!command` key form and the `apiKey` pitfalls are in `references/older-models-yml.md`.

## 9. MCP servers for the agent

`<agent dir>/mcp.json` is the only list: `url` is HTTP, `command` is stdio, `headers`/`env` are maps,
and `oauth {clientId, callbackPort}` makes a server's login listable. A header value starting with
`!` is a `/bin/sh -c` command whose stdout is the value, so keys live in `0600` files read by `!cat`.
All the keys come from one 1Password item; the table of fields, the write commands, the full
`mcp.json` and the per-server verification are in `references/mcp-servers.md`.

**Checked 2026-12-10: the item has no `flock_master_key`** (`op item get … --format=json` lists
`stripe_<account-a>_ro`, `stripe_<account-b>_ro`, `brevo_mcp_key`, `exa_api_key`,
`grafana_service_account_token` and nothing else, and its notes name only those five servers). Skip
`flock` rather than hunting for the field; the `oauth` five (`posthog`, `linear`, `notion`, `calcom`,
`slack`) need no key and stay.

## 9b. vigie, the to-do manager (workstation)

`doctor` carries a `vigie` row (`need=vigie`) and prints `overlord doctor --host --fix --tool vigie`
when it is missing — but that fix downloads `gh:<org>/vigie@v<pin>/vigie-aarch64-apple-darwin.tar.gz`
and **no token in 1Password reads it** (`<org>/vigie` and `<org>/vigie` both 404, the
installer's own `tokens()` included). The row is `need=vigie`, not hard: the daemon starts and the
provider answers without it.

Missing, side-load the build the pin names (the `binary vigie` row of `packaging/pins.lock`) from a
Mac that has it, then wire the service:

```bash
tar -cz -C ~/.local/share/overlord/tools vigie-<X.Y.Z> \
  | ssh <alias> 'tar -xzf - -C ~/.local/share/overlord/tools'
ssh <alias> 'cd ~/.local/share/overlord && ln -sfn ../tools/vigie-<X.Y.Z>/vigie bin/vigie &&
  ln -sfn ../tools/vigie-<X.Y.Z>/vigied bin/vigied && bin/vigie --version'
ssh <alias> 'zsh -lc "~/.local/share/overlord/bin/vigie init --service" > /tmp/vigie-init.txt'
```

**`vigie init` prints the service token and the webhook key once and never again.** Capture stdout
to a `0600` file (never a terminal you might lose); recovering means wiping `~/.local/state/vigie`
and `~/.config/vigie` and starting over. Then write the five inputs and bootstrap the agent:

```bash
ssh <alias> 'bash -s' <<'EOS'
set -e
python3 - <<'PY'
import os, re
s = open(os.path.expanduser("~/.vigie-init.txt")).read()
g = lambda l: re.search(rf"^{l}:\s*(\S+)\s*$", s, re.M).group(1)
S = os.path.expanduser("~/.local/state/overlord")
for n, v in (("vigie-token", g("service token")), ("vigie-webhook-key", g("webhook key"))):
    p = os.path.join(S, n); open(p, "w").write(v); os.chmod(p, 0o600)
PY
D="$HOME/Library/Application Support/SherpasProxy"; S="$HOME/.local/state/overlord"
T=$(jq -r .token "$D/control.json"); P=$(jq -r .port "$D/control.json")
umask 077; curl -s -H "Authorization: Bearer $T" "http://127.0.0.1:$P/status" \
  | jq -r .apiKey | tr -d '\n' > "$HOME/.local/state/vigie/mimic-key"
f="$HOME/.config/overlord/overlordd.json"
jq '. + {"OVERLORD_VIGIE_URL": "http://127.0.0.1:8790", "OVERLORD_VIGIE_ENABLED": "on"}' "$f" > "$f.new"
mv "$f.new" "$f"; chmod 600 "$f"
launchctl bootstrap gui/$(id -u) "$HOME/Library/LaunchAgents/com.spare-cycles.vigied.plist"
launchctl kickstart -k gui/$(id -u)/io.spare-cycles.overlord.core
EOS
```

Read `vigie.json` rather than assuming the port (`listen` defaults to `127.0.0.1:8790`, not the
`7381` other documents show); `delivery.webhook.url` must be `http://127.0.0.1:7380/api/vigie/events`.
Verify: `vigie health` → `db ok`, `mimic ok`, `scheduler running`; `doctor --host` →
`vigie <pin> <pin> <pin> ok`. Delete `~/.vigie-init.txt` once both tokens are in the state dir.

## 10. Enroll the first passkey

The web app signs in with passkeys only. The one-time token is
`$OVERLORD_STATE_DIR/web-enroll-token`, and the launcher opens
`http://localhost:7380/enroll#token=<token>` — the token sits in the **fragment**, so it never
reaches the server. Opening the app is enough:

```bash
ssh <alias> 'open -a /Applications/Overlord.app'
```

To put the page in a named browser rather than the default one, build the same URL (never echo the
token):

```bash
ssh <alias> 'bash -s' <<'EOS'
T=$(tr -d '[:space:]' < "$HOME/.local/state/overlord/web-enroll-token")
open -a "Google Chrome" "http://localhost:7380/enroll#token=$T"
EOS
```

`open -a` from the SSH session lands in the Mac's Aqua session — verified by reading the Chrome
window's tabs back. `/enroll` answers `200` whether or not a passkey exists, so it proves nothing;
count them instead:

```bash
ssh <alias> 'sqlite3 ~/.local/state/overlord/state.db "select count(*) from web_passkeys"'
```

`0` = still pending: the person at the Mac creates the passkey in that browser. Do not print the
token. The count only moves while the owner is physically there, and a fresh install can already
read `1` if they got there first — count before and after, and never treat a lone `1` as your proof.

## 11. Verify

| Check | Command | Expect |
|---|---|---|
| Runtime | `cat ~/.local/share/overlord/current/version.json` and `brew info --cask <org>/tap/overlord \| head -1` | `version` equals the cask version; report it |
| Daemon | `curl -s http://127.0.0.1:7380/healthz` | `{"ok":true,"commit":"…"}` |
| Jobs | `launchctl list \| grep spare-cycles` | `core` with a pid, `upgrade` with `-`; `raven` only if this runtime installs it (6.6.0 loads just `core` and `upgrade`) |
| Cask | `ssh <alias> 'zsh -lc "brew list --cask --versions overlord"'` | the cask version (bare `brew` in `bash -s` is not found) |
| Provider | `zsh -lc 'PATH=$HOME/.local/share/overlord/bin:$PATH ~/.local/bin/overlord doctor --host'` | every tool `ok`, `provider: ok (Mimic at <url> lists N models)`; older runtimes say `native provider: ok (mimic lists N models)` |
| Skills | the loop in step 7 | no `MISSING` |
| MCP | `overlord mcp-auth status` | every HTTP server of `mcp.json`; `needs-login` only on the `oauth` ones |
| Passkey | the `web_passkeys` count in step 10 | `1` after the owner enrolls; `0` means still pending |
| App | `open -a /Applications/Overlord.app; echo $?` | `0` and a tab; the launcher exits at once, so `pgrep Overlord.app` proves nothing |

`upgrade` shows `state = not running` between runs: it is a one-shot job, not a daemon.

## 12. Upgrade, rollback, uninstall

- `overlord upgrade --ref <X.Y.Z>` hands a version to the upgrade job; `--apply` runs it now,
  `--rollback` returns to the previous version, `--cancel` stops a pending countdown.
- Auto-upgrade is **off** by default; the daemon's `upgrade-advise` job only pins the newest
  release. Turn it on from the web app's Upgrade dialog or settings page.
- A changed LaunchAgent template stops an upgrade with exit 3: run the installer again.
- **The upgrade job needs the same credential the installer does** — gh, or Keychain item
  `io.spare-cycles.overlord.github`; an exported `HOMEBREW_GITHUB_API_TOKEN` in your shell does not
  reach it. Without one, `upgrade/latest.json` records `no way to read GitHub: …` and the runtime
  stays put. Read that file and `current/version.json` together: they have disagreed with a cask that
  had already moved, so "the cask moves both" is a tendency, not a rule — prove the credential, then
  prove the version.
- `brew uninstall --cask overlord` removes only the app; the runtime and jobs stay.
  `/Applications/Overlord.app/Contents/Resources/uninstall` boots the jobs out. `just remove` from
  a checkout removes the runtime and `~/.local/bin/overlord`. State stays.
- **Full revert** (the install landed on the wrong Mac, or the owner wants it gone). Order
  matters: the app carries the uninstaller, so boot the jobs out **before** removing it.
  1. `/Applications/Overlord.app/Contents/Resources/uninstall` boots `io.spare-cycles.overlord.*`
     out of launchd. Check: `launchctl list | grep spare-cycles` prints nothing.
  2. `brew uninstall --cask overlord`.
  3. `rm -rf ~/.local/share/overlord ~/.local/state/overlord ~/.local/bin/overlord`. The agent dir
     holds sessions and is the big one (a live install measured ~800 MB); nothing outside these
     three paths belongs to Overlord.
  4. Undo what you added for access: `brew untap <org>/tap`, `rm ~/.config/gh/hosts.yml`
     (only if you staged an identity there), `~/.brew-token`, `~/.runtime-token`, `~/.tmp-token`.
  5. Mimic, only if the owner wants it gone too: `brew uninstall --cask --zap mimic` (its zap list
     holds `~/Library/Application Support/SherpasProxy` and the preference plist), then
     `rm ~/.local/bin/rtk-proxy ~/.omp/agent/extensions/mimic-status.ts`. Plain `brew uninstall`
     keeps the proxy token and accounts behind.

  Verify the end state: `brew list --cask | grep -i -e overlord -e mimic` empty, `launchctl list |
  grep spare-cycles` empty, `pgrep -fl 'overlord|proxyd|vigied'` empty, and none of the three
  `~/.local/{share,state}/overlord` directories exists.
- **A wrong-machine install costs two reverts**, and that is the usual failure: an `~/.ssh/config`
  alias named after a person (`overlord-<name>`) points at their **server**, not their laptop, and
  a peer filed under `tagged-devices` is a box. Confirm with `stat -f%Su /dev/console` equalling
  `whoami` before touching anything, and run the full revert on the machine you hit by mistake
  *and* on the intended one before installing anywhere.
- Removing `~/.config/overlord/overlordd.json` or unloading the LaunchAgents is not an uninstall:
  the runtime keeps running under whatever job still references it. The app's `uninstall` is what
  boots the jobs out.
- Server mode has no app and no `uninstall`: `docker compose down -v` removes the stack and its
  volumes. The host's `~/.config/overlord/secrets` and the Colima VM are separate and survive it.

## 13. Server mode: headless Docker stack

No cask and no LaunchAgents: one `docker compose` stack whose state lives in named volumes, with a
Tailscale sidecar, Caddy TLS and a vigie container. The full runbook — host toolchain and the Colima
VM, images, secrets, Mimic-hub wiring, Headscale ACLs, TLS without the Tailscale cert API, vigie
wiring and the server-mode failure table — is `references/server-mode.md`. Use it when the Mac is a
box nobody sits in front of.

## Failure modes

| Symptom | Cause | Fix |
|---|---|---|
| `open -a` → `-10669` | app's main executable is a bash script (macOS 26) | check both files in step 6, then shim and re-sign |
| `open -a` returns 0, no window, no tab, no `Overlord.app` process | 5.2.0+ app was shimmed: main executable is Mach-O while `Resources/launcher.sh` is missing or binary | `brew reinstall --cask overlord` (`HOMEBREW_GITHUB_API_TOKEN` from `<tap-reader>`) |
| `brew: command not found` under `ssh … 'bash -s'` | non-login shell has no `/opt/homebrew/bin` | `zsh -lc`, or `/opt/homebrew/bin/brew` |
| `doctor` exits 1 with `bun … MISSING` on a healthy install | interactive shell lacks `~/.local/share/overlord/bin` on PATH | prepend it, see PATH traps |
| `brew install` 404 on the cask asset | no `HOMEBREW_GITHUB_API_TOKEN`, or a token that cannot read the tap | mint from `<tap-reader>`, run brew through `zsh -lc` |
| `GitHub API Error: Bad credentials` though the token works in curl | `~/.homebrew/brew.env` shadows the exported token | replace that line, see the Mimic skill's step 2 |
| `Cask 'overlord' is unavailable` | stale tap checkout without `Casks/` | `git -C "$(brew --repository <org>/tap)" pull --ff-only` |
| Doctor says `mimic … mismatch` yet the install completes | doctor pins a different Mimic than the one installed (found 1.8.4 and 1.8.5, pinned 1.8.2) | informational. `doctor --host --fix --tool mimic` installs the **pin**, so it downgrades a newer Mimic, and it refuses while Mimic runs. Do not downgrade the gateway the session runs through: bump the `app mimic` row of `packaging/pins.lock` in `<org>/overlord` (version and the zip's sha256, which the tap cask carries) |
| `overlord config set --id mimic.url` → `no workspace key`; setup API → `only the owner's session connects Mimic through the API` | a fresh install has no workspace, and the setup call needs the owner's browser session | write `OVERLORD_MIMIC_URL` and `mimic-key` (step 8) |
| `provider: not ready: Mimic is not set up` although `overlordd.json` holds the address | the JSON key is `mimic.url` instead of `OVERLORD_MIMIC_URL` | rename the key, kickstart core (step 8) |
| Settings › Connect Mimic empties the key and shows nothing | the form failed silently; no `setup.models` row from the owner in `web_audit` | step 8's files, not the form |
| The cask is behind: the cask and the installer stay on 6.6.0 while v7.0.0 is tagged | the release was tagged with no assets: `release build` ran on the self-hosted runner on coding-server, whose `node` died in `bun run gen` with `Library not loaded: …/libllhttp.9.4.dylib` (Homebrew had upgraded llhttp), so no tarball or zip existed and the tap was never bumped; the installer skips an asset-less release | `brew reinstall node` on the runner if still broken, then `gh workflow run "release build" -R <org>/overlord -f tag=vX.Y.Z` (about 3 min, needs push on that repo) and `gh workflow run "Homebrew tap" -R <org>/overlord -f tag=vX.Y.Z -f publish=true`, pull the tap, `brew upgrade --cask <org>/tap/overlord` |
| `overlord version` reports `up_to_date: true` while a newer tag exists | it reports the newest *installable* release, and a tag with no assets is skipped (row above) | trust the cask and `version.json` (step 4), not `version` |
| `overlord version` is slow or stale | it fetches GitHub unless told not to | `overlord version --no-fetch` reads the installed tree only |
| `overlord config set --project <path> --id <id>` → `unexpected argument '--project <path>'` | `--project` takes a workspace *name*, and 5.x has no `config get` subcommand | `overlord config set --id <id> --project <name> --value <v>`; read ids from `overlord config get` |
| usage bar empty although `provider: ok` | with no `control.json` on the same host, Overlord reads Mimic's `/status` through the **gateway** (`mimic.url` + key), not the control token | write `<state>/mimic-key` (step 8); the same key then serves `/status` and `/requests` on the proxy port |
| `skills: missing do, research, …` after installing 7.0.0 | it persisted after the install and after the cask upgrade; the installer says each session's launch writes the skills, and 7.0.0 ships them in `current/skills`; not verified that it clears, and step 7's npx installs were not run on 7.0.0 | informational |
| `install: gh could not read <org>/overlord with any account` | remote gh authed to an account without the runtime repo | `gh auth login --with-token` with `<runtime-reader>` |
| `install: overlord doctor --host found a missing tool` | tool gate | `brew install uv sops age yq ripgrep fd rust` |
| `npx` dies with `Library not loaded: libllhttp` | `brew install` upgraded llhttp under node | `brew reinstall node` |
| `native provider: not ready` | `models.yml` names no `anthropic-messages` provider | step 8 |
| Agent answers 401/403 | Mimic proxy key stale or wrong port | re-read `/status.apiKey`, pin `:8787` |
| `MISSING do research bugfix feature campaign sanitize` | recipe points at `<org>/agent-skills` | install from `<org>/agent-skills` |
| `launchctl bootstrap … failed` | a previous `--disabled` install left the job disabled | `launchctl enable gui/$(id -u)/io.spare-cycles.overlord.<job>`, rerun the installer |
| App opens but no browser tab | shimmed app (see row above), default browser blocked, or `/healthz` never answered | `file` both launcher paths, check `$OVERLORD_STATE_DIR/logs/`, then open the URL in a named browser as in step 10 |
| MCP server says `needs login` | `oauth` entry with no stored token | Settings › MCP logins → Login, or `overlord mcp-auth login <server>` |
| An edited `mcp.json` changes nothing | an agent process reads the file once, at start | restart the core job, then a session |
| MCP server tools missing while `/healthz` is fine | that server failed to start; the reason is a warning notice in the session | re-run the step 9 checks for that entry |
| `doctor` says `vigie … ok` but to-dos do nothing | that row is the runtime shipping the `vigie` tools, not a running `vigied` | workstation mode needs `vigie init` and the `com.spare-cycles.vigied` LaunchAgent; server mode needs §13.7 |
| A staged helper arrives empty, or `s: command not found` / `cmd: command not found` in its place | a piped `bash -s` here-string is consumed by the script's own `read`, so every later argument line runs as a command | pass data over a file, not the pipe: write it with `scp`/`sudo -u <owner> tee`, then `ssh -n … cat file` |
| `cmd/command: No such file or directory` while the first `cat > /tmp/cmd` "worked" | the first pipeline stage failed and the redirect created a bogus `command` file; `sudo -u <owner> cat > x` also truncates the data file | use `sudo -u <owner> tee` for staging, and check `wc -c` before `chmod +x` |
| `security find-generic-password … The specified item could not be found` or `-25300` from SSH although 1Password/Keychain shows the item | an SSH (non-Aqua) session's `security` has no login keychain, and a GUI-launched helper gets a different search list | run the read inside the Aqua session: `launchctl asuser $(id -u) sudo -u <owner> …` is not enough; use `open -a Terminal ~/cmd.command`, or write a plist/`bash -c` helper the owner launches |
| Fine-grained PAT → `404` on `repos/<org>/<repo>` while `curl -u <login>` proves the token valid | a fine-grained token lists repos explicitly; a repo it does not name answers 404, not 403 | API cannot edit a fine-grained PAT's repositories: the owner must widen it in the browser, or use a classic token with `repo` |
| `upgrade/latest.json` says `no way to read GitHub: …` and the runtime stays on an older version than the cask | the upgrade job needs gh **or** Keychain item `io.spare-cycles.overlord.github`; tokens are not inherited by the LaunchAgent | put the token in that Keychain item (or `gh auth login`), then `launchctl kickstart -k gui/$(id -u)/io.spare-cycles.overlord.upgrade`; confirm `current/version.json` equals the cask |
| `doctor` says `vigie` missing and `--fix` gets `404` on `<org>/vigie` | no token reads that repo, and the row is `need=vigie`, not hard | §9b: side-load the pinned tool and run `vigie init --service` |
| MCP servers or skills merged from another omp do not appear | the agent dir is an omp home: `mcp.json` needs a core restart, and skills live under the agent's own skills dir | restart the core job, then a session; re-check `overlord mcp-auth status` |

## Cleanup and safety

- Delete `~/.brew-token`, `~/.tmp-token`, any `/tmp/ovl-shim.c`, and the shim's source after use.
  An aborted shim leaves `Contents/Resources/launcher.sh` behind; on a 5.2.0+ app that file is
  the real launcher — restore it with `brew reinstall --cask overlord`, never by deleting it.
- A secret is never printed: GitHub tokens, Mimic's `apiKey`, `web-enroll-token`, Vigie's service
  token and webhook key, a hub instance key. Print lengths (`wc -c`) and ids instead, and stage a
  secret over stdin into a `0600` file rather than passing it as an argument.
- A `0600` file beats a shell variable for anything a daemon reads: `~/.brew-token`,
  `~/.runtime-token`, `<state>/mimic-key`, `<state>/vigie-token`.
- Overlord's agent dir holds sessions and grows (~800 MB seen); it is inside
  `~/.local/share/overlord`, so a full revert deletes it — back it up first if the sessions matter.
- `models.yml` and the key file it reads are `0600`. In server mode the secrets are the
  `vault-secret` files (`0400`) and, until the node has joined, `TS_AUTHKEY` in `.env` (0600):
  delete that line and `docker compose up -d` once `tailscale status` shows the node, because the
  state volume keeps the login.
- Server mode leaves an edited `~/.zshenv` (PATH) and possibly a plaintext `ghcr.io` credential in
  `~/.docker/config.json`; undo the login with `docker logout ghcr.io` when pulls are done.
- Warn the owner before enabling auto-upgrade (it restarts the daemon) and before running
  `just remove` (it deletes the runtime, not the state).

