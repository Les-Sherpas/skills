# MCP servers for the agent

`<agent dir>/mcp.json` is the only list: an entry with `url` is HTTP, one with `command` is stdio;
`headers` and `env` are maps; `oauth {clientId, callbackPort}` makes a server's login listable. A
header value starting with `!` is a `/bin/sh -c` command whose trimmed stdout is the value (30 s,
the agent's env and cwd), and `${VAR}` expands from the agent's env — so keys belong in `0600`
files read by `!cat`, never in the JSON. No rebuild is needed; restart the core job to load a
changed file.

All the keys for these servers live in one item, `op://<vault>/<item>` (vault `<vault>`),
whose values are the raw credentials — an HTTP header is `Bearer <value>`. The item and vault are
account-specific: point the `op read`s below at whatever item holds these keys for you.

| Field id | Server | Endpoint |
|---|---|---|
| `stripe_<account-a>_ro` | `stripe-<account-a>` | `https://mcp.stripe.com/?account=<account-a>` |
| `stripe_<account-b>_ro` | `stripe-<account-b>` | `https://mcp.stripe.com/?account=<account-b>` |
| `brevo_mcp_key` | `brevo` | `https://mcp.brevo.com/v1/brevo/mcp` |
| `flock_master_key` | `flock` | `https://<flock-host>/mcp` |
| `exa_api_key` | `exa` | `https://mcp.exa.ai/mcp` |
| `grafana_service_account_token` | `grafana` | stdio `mcp-grafana`, `GRAFANA_URL` |

Both Stripe keys are `rk_live` restricted (read-only). The Grafana token is a viewer service
account. `op read` needs a signed-in CLI on your machine, not on the Mac.

Write the header files, `0600`, `Bearer`-prefixed:

```bash
put() { printf 'Bearer %s' "$2" | ssh <alias> "umask 077; mkdir -p ~/.local/share/overlord/agent/mcp-keys
  cat > ~/.local/share/overlord/agent/mcp-keys/$1"; }
put stripe-<account-a> "$(op read 'op://<vault>/<item>/<field>')"
put stripe-<account-b> "$(op read 'op://<vault>/<item>/<field>')"
put brevo         "$(op read 'op://<vault>/<item>/<field>')"
put flock         "$(op read 'op://<vault>/<item>/<field>')"
put exa           "$(op read 'op://<vault>/<item>/<field>')"
```

Grafana is a stdio server: its token goes in a raw `0600` file, and the release binary (a Go
program, no Docker needed) goes in `agent/bin`:

```bash
op read 'op://<vault>/<item>/<field>' \
  | ssh <alias> 'umask 077; cat > ~/.local/share/overlord/agent/mcp-keys/grafana'
ssh <alias> 'set -e; A=~/.local/share/overlord/agent; mkdir -p $A/bin
  curl -sL -o /tmp/mg.tgz https://github.com/grafana/mcp-grafana/releases/download/v2.5.0/mcp-grafana_Darwin_arm64.tar.gz
  tar -xzf /tmp/mg.tgz -C $A/bin mcp-grafana && chmod 755 $A/bin/mcp-grafana && rm /tmp/mg.tgz'
```

Then `mcp.json` (`0600`; replace `/Users/<user>` with the local account):

```json
{
  "mcpServers": {
    "stripe-<account-a>": {"type": "http", "url": "https://mcp.stripe.com/?account=<account-a>",
      "headers": {"Authorization": "!cat /Users/<user>/.local/share/overlord/agent/mcp-keys/stripe-<account-a>"}},
    "stripe-<account-b>": {"type": "http", "url": "https://mcp.stripe.com/?account=<account-b>",
      "headers": {"Authorization": "!cat /Users/<user>/.local/share/overlord/agent/mcp-keys/stripe-<account-b>"}},
    "brevo": {"type": "http", "url": "https://mcp.brevo.com/v1/brevo/mcp",
      "headers": {"Authorization": "!cat /Users/<user>/.local/share/overlord/agent/mcp-keys/brevo"}},
    "flock": {"type": "http", "url": "https://<flock-host>/mcp",
      "headers": {"Authorization": "!cat /Users/<user>/.local/share/overlord/agent/mcp-keys/flock"}},
    "exa": {"type": "http", "url": "https://mcp.exa.ai/mcp",
      "headers": {"Authorization": "!cat /Users/<user>/.local/share/overlord/agent/mcp-keys/exa"}},
    "posthog": {"type": "http", "url": "https://mcp.posthog.com/mcp", "oauth": {}},
    "linear": {"type": "http", "url": "https://mcp.linear.app/mcp", "oauth": {}},
    "notion": {"type": "http", "url": "https://mcp.notion.com/mcp", "oauth": {}},
    "calcom": {"type": "http", "url": "https://mcp.cal.com/mcp", "oauth": {}},
    "slack": {"type": "http", "url": "https://mcp.slack.com/mcp",
      "oauth": {"clientId": "<slack-client-id>", "callbackPort": 3118}},
    "grafana": {"type": "stdio", "command": "/bin/sh",
      "args": ["-c", "GRAFANA_SERVICE_ACCOUNT_TOKEN=$(/bin/cat /Users/<user>/.local/share/overlord/agent/mcp-keys/grafana) exec /Users/<user>/.local/share/overlord/agent/bin/mcp-grafana --transport stdio"],
      "env": {"GRAFANA_URL": "https://<grafana-host>"}}
  }
}
```

The five `oauth` entries are complete as written: the first passkey holder logs each in from
Settings › MCP logins (`overlord mcp-auth login <server>` is the CLI twin), and the server's tools
join once a token is stored. Verify the file is what Overlord reads, and that each keyed server
answers:

```bash
ssh <alias> 'zsh -lc "PATH=$HOME/.local/share/overlord/bin:$PATH ~/.local/bin/overlord mcp-auth status"'
# each of the 10 HTTP servers; the oauth five say needs-login, the keyed ones state none
curl -s -o /dev/null -w '%{http_code}\n' -X POST https://mcp.brevo.com/v1/brevo/mcp \
  -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
  -H "Authorization: $(cat ~/.local/share/overlord/agent/mcp-keys/brevo)" \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"p","version":"0"}}}'
# 200; stripe, flock and exa likewise. Grafana: run the entry's argv and send tools/list, 81 tools on 2.5.0
```

Servers that cannot be wired on a locked-down host, and why: `argocd` needs an Argo CD API token
(1Password held only a login and password; a session token expires in 24 h), `google-work` sits
behind Cloudflare Access and answers 403 from a Mac outside its tailnet, and `apify` needs an
Apify token nobody stored.
