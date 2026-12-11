# proxyd's control API, and getting an Anthropic account in

## Contents

- [Drive proxyd's control API](#drive-proxyds-control-api)
- [Get an Anthropic account in](#get-an-anthropic-account-in)


## Drive proxyd's control API

State directory: `~/Library/Application Support/SherpasProxy` (override with
`SHERPAS_PROXY_HOME`). `control.json` holds `{"port":…,"token":…}`; every call needs
`Authorization: Bearer <token>`.

```bash
ssh <alias> 'bash -s' <<'EOS'
D="$HOME/Library/Application Support/SherpasProxy"
TOKEN=$(python3 -c "import json;print(json.load(open('$D/control.json'))['token'])")
PORT=$(python3 -c "import json;print(json.load(open('$D/control.json'))['port'])")
mimic() { curl -s -m 10 -H "Authorization: Bearer $TOKEN" "$@"; }
mimic "http://127.0.0.1:$PORT/status" | python3 -m json.tool | head -n 40
EOS
```

Known routes (methods matter; wrong method → `405` with an empty body):

| Route | Method | Body |
|---|---|---|
| `/status` | GET | — (accounts, active, proxyRunning/Url, compression, autoRouter, usage) |
| `/providers` | GET, POST | POST body needs `name`; returns `id p-…`, `hasKey`, `status` |
| `/providers/{id}/key` | PUT | `{"key":"…"}` → `{"hasKey":true}` |
| `/providers/{id}/test` | POST | `{}` → `{"ok":true,"status":200}` |
| `/backup/export`, `/backup/import` | POST | `{"path":"/abs/file.json"}` |
| `/proxy/start`, `/proxy/stop` | POST | `{}` |
| `/settings/compression` | PUT | `{"tool":"off"\|"rtk"\|"headroom"}` |
| `/settings/auto-router` | PUT | `{"mode":"off"\|"shadow"\|"canary"\|"on"}` |
| `/settings/routing-strategy` | PUT | `{"strategy":"planner"\|"round-robin"}` |
| `/accounts/{id}/activate` | POST | `{}` |
| `/clients` | GET | — (`clients[]`, `ompExtension: missing\|installed`) |
| `/clients/{id}/connect`, `/clients/{id}/disconnect` | POST | `{}` |
| `/omp-extension` | PUT | `{"on":true\|false}` |
| `/settings/proxy-port` | PUT | `{"port":8787}` (restarts the proxy on that port) |
| `/usage`, `/usage/best-reset` | GET | — (empty until the proxy has served) |

There is no `POST /accounts`; accounts arrive through `/backup/import` or the OAuth flow
(`/accounts/{id}/oauth/start` → browser → `/oauth/finish` with the pasted code). The status
`apiKey` is the proxy's own `sk-local-…` key clients send as `x-api-key`; it is never forwarded
to Anthropic.

Backup schema (`mimic-backup`, version 1):

```json
{"format":"mimic-backup","version":1,"exported_at":"2026-12-04T09:39:33Z",
 "settings":{},"accounts":[{"id":"<16 hex>","label":"<email>","added_at":1796377185936,
 "access_token":"…","refresh_token":"…","expires_at":1796387786841,
 "client_id":"9d1c250a-e61b-44d9-88ed-5944d1962f5e","scope":"user:inference …"}],
 "active":"<16 hex>","provider_keys":{}}
```

Export first and read the shape rather than guessing. Import answers
`{"accountsAdded":n,"accountsUpdated":n,"accountsKept":n,...}` and replaces settings and
providers, so export before importing anything non-empty.

## Get an Anthropic account in

**Check sources first.** No `sk-ant-…` API key on disk means Claude Code's OAuth grant is the
only credential. It lives in the login keychain:

```bash
ssh <alias> 'security find-generic-password -s "Claude Code-credentials"'   # metadata only
```

The payload is `{"claudeAiOauth":{accessToken, refreshToken, expiresAt, scopes,
subscriptionType, accountUuid, organizationUuid}}`.

**Why plain SSH fails:** the secret read returns `errSecInteractionNotAllowed` (OSStatus
-25308, `security` exits 36) because the SSH session's security session cannot prompt and the
login keychain is not unlocked for it. `security unlock-keychain` needs the login password;
`osascript -e 'do shell script …'` from SSH runs in the same session and fails the same way.

**Working read:** run the command in the Aqua session through LaunchServices, where the login
keychain is unlocked. Terminal via `open <file>.command` is the reliable trigger; an
`osacompile`d app may be blocked.

```bash
ssh <alias> 'bash -s' <<'EOS'
mkdir -p ~/.tmp-kc && chmod 700 ~/.tmp-kc
cat > ~/.tmp-kc/read.command <<'CMD'
#!/bin/zsh
/usr/bin/security find-generic-password -s "Claude Code-credentials" -w > "$HOME/.tmp-kc/creds.json" 2> "$HOME/.tmp-kc/err.txt"
exit 0
CMD
chmod +x ~/.tmp-kc/read.command
open ~/.tmp-kc/read.command
sleep 5
python3 -c "import json,os;d=json.load(open(os.path.expanduser('~/.tmp-kc/creds.json')));print('keys',list(d['claudeAiOauth']))" \
  || head -c 200 ~/.tmp-kc/err.txt
EOS
```

Rules: never print the secret, never copy it off the Mac, `chmod 600` anything that holds it,
and delete the temp directory as soon as the import succeeds.

**Check the payload is live before building anything.** The keychain item can exist while Claude
Code is logged out: both `accessToken` and `refreshToken` are then empty strings, and an import
fails with `account <id> has no token` (Mimic 1.8.4 still reads the snake_case fields, so that error
is an empty token, not a schema mismatch). Print lengths, never the tokens:

```bash
ssh <alias> 'python3 -c "
import json,os
j=json.load(open(os.path.expanduser(\"~/.tmp-kc/creds.json\")))[\"claudeAiOauth\"]
print(\"access\",len(j.get(\"accessToken\") or \"\"),\"refresh\",len(j.get(\"refreshToken\") or \"\"))"'
```

`access 0 refresh 0` means there is no grant to move: use Mimic's own OAuth (Settings › Accounts)
or stop and report. A long-expired access token is fine if the refresh token is present — Mimic
refreshes on first use.

**Build and import the backup on the remote Mac.** `client_id` is Claude Code's public OAuth
client; `expires_at` is epoch **milliseconds**; `scope` is the space-joined scope list; the label
can come from `GET https://api.anthropic.com/api/oauth/profile` with the access token.

```bash
ssh <alias> 'bash -s' <<'EOS'
set -e
D="$HOME/Library/Application Support/SherpasProxy"
TOKEN=$(python3 -c "import json;print(json.load(open('$D/control.json'))['token'])")
PORT=$(python3 -c "import json;print(json.load(open('$D/control.json'))['port'])")
python3 - <<'PY'
import json, os, secrets, time, urllib.request
j = json.load(open(os.path.expanduser("~/.tmp-kc/creds.json")))["claudeAiOauth"]
at, rt, exp = j["accessToken"], j["refreshToken"], int(j.get("expiresAt") or 0)
if exp and exp < 10**12: exp *= 1000
label = "Claude Code"
try:
    req = urllib.request.Request("https://api.anthropic.com/api/oauth/profile",
                                 headers={"Authorization": f"Bearer {at}"})
    with urllib.request.urlopen(req, timeout=6) as r: p = json.load(r)
    def find(o):
        if isinstance(o, dict):
            if isinstance(o.get("email"), str): return o["email"]
            for v in o.values():
                e = find(v)
                if e: return e
        elif isinstance(o, list):
            for v in o:
                e = find(v)
                if e: return e
    label = find(p) or label
except Exception:
    pass
aid = secrets.token_hex(8)
backup = {"format": "mimic-backup", "version": 1,
          "exported_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
          "settings": {}, "provider_keys": {},
          "accounts": [{"id": aid, "label": label, "added_at": int(time.time() * 1000),
                        "access_token": at, "refresh_token": rt, "expires_at": exp,
                        "client_id": "9d1c250a-e61b-44d9-88ed-5944d1962f5e",
                        "scope": " ".join(j.get("scopes") or [])}],
          "active": aid}
p = "/tmp/mimic-import.json"
open(p, "w").write(json.dumps(backup)); os.chmod(p, 0o600)
print("built", aid, "label", label, "expires_in_s", int(exp/1000 - time.time()))
PY
curl -s -m 30 -X POST -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"path":"/tmp/mimic-import.json"}' "http://127.0.0.1:$PORT/backup/import"; echo
rm -f /tmp/mimic-import.json
EOS
```

Verify: `/status` shows the account id and `active` equals it, and `accounts.json` holds the
tokens. The profile call above doubles as proof the access token is live.

**Rotation risk:** Mimic and Claude Code then hold the same authorization. OAuth refresh tokens
rotate; whichever refreshes first invalidates the other's copy, so Claude Code can later demand
a fresh login ("an account works on one Mac at a time"). Prefer Mimic's own browser OAuth when
the goal is coexistence.
