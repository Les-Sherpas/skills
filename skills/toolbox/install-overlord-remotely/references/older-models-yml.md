# Older runtimes: a hand-written models.yml

`models.yml` in the agent dir is the only source of providers; only `api: anthropic-messages`
providers are usable. `apiKey` is a literal, the name of an environment variable, or a
`!command` whose trimmed stdout is the key (10 s, `/bin/sh -c`). The default model is the first
model of the first usable provider; a selector elsewhere is `provider/id`.

```bash
ssh <alias> 'bash -s' <<'EOS'
set -e
D="$HOME/Library/Application Support/SherpasProxy"
T=$(python3 -c "import json;print(json.load(open('$D/control.json'))['token'])")
P=$(python3 -c "import json;print(json.load(open('$D/control.json'))['port'])")
A="$HOME/.local/share/overlord/agent"
mkdir -p "$A"
curl -s -H "Authorization: Bearer $T" "http://127.0.0.1:$P/status" \
  | python3 -c "import json,sys;print(json.load(sys.stdin)['apiKey'])" > "$A/mimic-key"
chmod 600 "$A/mimic-key"
cat > "$A/models.yml" <<'YAML'
providers:
  mimic:
    baseUrl: http://127.0.0.1:8787
    api: anthropic-messages
    apiKey: "!cat ~/.local/share/overlord/agent/mimic-key"
    models:
      - id: claude-opus-5-5
      - id: claude-sonnet-5-5
      - id: claude-haiku-5-5
YAML
chmod 600 "$A/models.yml"
EOS
```

`/status.apiKey` is **null until the proxy is running**, which needs an account. Writing it then
produces a 5-byte file holding `null` and a provider that still says `not ready` — check the length
(`wc -c`) and only write `models.yml` once Mimic reports `proxyRunning: true`. A fresh install also
has no workspace key, so the `overlord config set --id mimic.url` the doctor suggests answers
`no workspace key` over SSH; on those runtimes `models.yml` is the route that works.

Use Mimic's **configured** proxy port (default `8787`), not the ephemeral one a proxy started
without a port binds; if `/status.proxyUrl` shows another port, set it with
`PUT /settings/proxy-port {"port":8787}` first (see the Mimic skill). Then:

```bash
ssh <alias> 'zsh -lc "~/.local/bin/overlord doctor --host"'
```

`native provider: not ready` must be gone. Restart the core job if the daemon was already
running: `launchctl kickstart -k gui/$(id -u)/io.spare-cycles.overlord.core`.
