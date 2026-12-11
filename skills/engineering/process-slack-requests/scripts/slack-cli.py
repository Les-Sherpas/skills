#!/usr/bin/env python3
"""slack-cli.py — everything process-slack-requests does on Slack, over the Web API.

The run talks to Slack only through this script: no MCP server, no other client.

Reads (JSON on stdout):
  slack-cli.py test                                   preflight: secrets decryptable, both tokens valid
  slack-cli.py reactions [--emoji NAME] [--cursor C]  reactions.list: the user's own reactions
  slack-cli.py search <query> [--count N] [--page N]  search.messages
  slack-cli.py history <channel> [--limit N] [--oldest <ts>]
  slack-cli.py replies <channel> <thread-ts> [--limit N]
  slack-cli.py message <channel> <ts>                 one message, with its reactions
  slack-cli.py permalink <channel> <ts>               chat.getPermalink
  slack-cli.py file <file-id> [--dest <path>]         files.info, plus the bytes when --dest is given
  slack-cli.py users                                  users.list — id, name, email, bot or not

Writes:
  slack-cli.py dm <user-id> <text>
  slack-cli.py post <channel> <text> [--thread-ts <ts>]
  slack-cli.py edit <channel> <ts> <text>
  slack-cli.py react <channel> <ts> <emoji> [--as bot|user]
  slack-cli.py unreact <channel> <ts> <emoji> [--as bot|user]

`<text>` is the remaining arguments joined by spaces; pass `-` instead to read it from stdin, which
keeps French multi-line replies out of shell quoting.

Each token comes from the environment when set, otherwise from secrets.yaml.enc next to the skill (not published),
decrypted with sops and the age key every builder holds. The bot token comes first:
- writes (`post`, `edit`, `react`, `unreact`, `dm`) use SLACK_BOT_TOKEN only and never fall back to
  the user; `--as user` on `react`/`unreact` is the one opt-in, for a reaction the user added;
- reads (`history`, `replies`, `message`, `permalink`, `file`, `users`) try the bot token, and use
  SLACK_USER_TOKEN only when Slack refuses the bot (not in the channel, missing scope);
- `reactions` and `search` use SLACK_USER_TOKEN only: reactions.list lists the token owner's own
  reactions, and Slack refuses search to bot tokens;
- `test` decrypts secrets.yaml.enc even when the environment holds both tokens, calls auth.test on
  each, and prints where each token came from, whether it works, and `ready`: secrets decryptable,
  a valid bot token and a valid user token.

Exit codes: 0 ok, 1 Slack error, 2 usage, 3 secrets unreadable (sops failed), 4 no token, 5 missing
scope on the token in use (the message names it), 6 `test` found the run not ready.
"""
import json
import os
import subprocess
import sys
import urllib.parse
import urllib.request
from pathlib import Path

API = "https://slack.com/api/"
FIELDS = ("id", "name", "email", "is_bot", "deleted")
SECRETS = Path(__file__).resolve().parent.parent / "secrets.yaml.enc"
KEYS = ("SLACK_BOT_TOKEN", "SLACK_USER_TOKEN")


def read_secrets():
    """(secrets, error): the decrypted secrets.yaml.enc, or why it cannot be read."""
    if not SECRETS.exists():
        return None, f"{SECRETS} does not exist"
    try:
        run = subprocess.run(
            ["sops", "-d", "--input-type", "yaml", "--output-type", "json", str(SECRETS)],
            capture_output=True, text=True,
        )
    except FileNotFoundError:
        return None, "sops is not on PATH"
    if run.returncode != 0:
        return None, run.stderr.strip() or f"sops exited {run.returncode}"
    return json.loads(run.stdout), None


def load_tokens(check=False):
    """Each token from the environment, else from secrets.yaml.enc.

    Returns (tokens, sources, secrets status). The file is decrypted only when a token is missing
    from the environment, or always with check=True; a needed but undecryptable file exits 3.
    """
    tokens, sources = {}, {}
    for key in KEYS:
        value = os.environ.get(key, "").strip()
        if value:
            tokens[key], sources[key] = value, "env"
    status = {"path": str(SECRETS)}
    if check or len(tokens) < len(KEYS):
        secrets, error = read_secrets()
        status["decryptable"] = secrets is not None
        if error:
            status["error"] = error
            if not check:
                print(f"{SECRETS} unreadable: {error}", file=sys.stderr)
                sys.exit(3)
        else:
            status["keys"] = [k for k in KEYS if str(secrets.get(k) or "").strip()]
            for key in status["keys"]:
                if key not in tokens:
                    tokens[key], sources[key] = str(secrets[key]).strip(), "secrets"
    if not tokens and not check:
        print(f"no token: {' and '.join(KEYS)} absent from the environment and {SECRETS}",
              file=sys.stderr)
        sys.exit(4)
    return tokens, sources, status


def pick(tokens, want, fallback=True):
    if want in tokens:
        return want, tokens[want]
    other = "SLACK_USER_TOKEN" if want == "SLACK_BOT_TOKEN" else "SLACK_BOT_TOKEN"
    if fallback and other in tokens:
        return other, tokens[other]
    print(f"no {want}: absent from the environment and {SECRETS}", file=sys.stderr)
    sys.exit(4)


def call(method, token, params, get=False, soft=False):
    url = API + method
    if get:
        url += "?" + urllib.parse.urlencode(params)
        data, headers = None, {}
    else:
        data, headers = json.dumps(params).encode(), {
            "Content-Type": "application/json; charset=utf-8"}
    req = urllib.request.Request(url, data=data,
                                 headers={"Authorization": "Bearer " + token, **headers})
    try:
        with urllib.request.urlopen(req, timeout=30) as res:
            out = json.loads(res.read().decode())
    except Exception as exc:  # network/HTTP failure
        print(f"{method}: {exc}", file=sys.stderr)
        sys.exit(1)
    if not out.get("ok"):
        if soft:
            return out
        error = out.get("error")
        needed = out.get("needed")
        print(f"{method}: error {error}" + (f" (needs {needed})" if needed else ""),
              file=sys.stderr)
        sys.exit(5 if error == "missing_scope" else 1)
    return out


def read(method, tokens, params):
    """Bot token first; the user token only where Slack refuses the bot. Returns (token, reply)."""
    order = [tokens[k] for k in ("SLACK_BOT_TOKEN", "SLACK_USER_TOKEN") if k in tokens]
    for token in order[:-1]:
        out = call(method, token, params, get=True, soft=True)
        if out.get("ok"):
            return token, out
    return order[-1], call(method, order[-1], params, get=True)


def emit(payload):
    print(json.dumps(payload, ensure_ascii=False, indent=1))


def text_args(args):
    if args == ["-"]:
        return sys.stdin.read().rstrip("\n")
    return " ".join(args)


def field(member, name):
    if member.get(name) is not None:
        return member.get(name)
    return (member.get("profile") or {}).get(name)


def split_flags(argv):
    flags, positional, i = {}, [], 0
    while i < len(argv):
        if argv[i].startswith("--"):
            if i + 1 >= len(argv):
                print(f"{argv[i]} needs a value", file=sys.stderr)
                sys.exit(2)
            flags[argv[i][2:]] = argv[i + 1]
            i += 2
        else:
            positional.append(argv[i])
            i += 1
    return flags, positional


# Writes go out as the app, never silently as the user. `reactions` and `search` are the user's by
# nature: reactions.list returns the token owner's own reactions, and Slack refuses search to bots.
WRITES = ("dm", "post", "edit", "react", "unreact")
USER_ONLY = ("reactions", "search")

# command -> (positional count, whether a text tail follows)
SHAPES = {
    "test": (0, False), "search": (1, False), "reactions": (0, False),
    "users": (0, False),
    "history": (1, False), "replies": (2, False), "message": (2, False),
    "permalink": (2, False), "file": (1, False),
    "dm": (2, True), "post": (2, True), "edit": (3, True),
    "react": (3, False), "unreact": (3, False),
}


def main():
    argv = sys.argv[1:]
    if not argv or argv[0] not in SHAPES:
        print(__doc__)
        sys.exit(2)
    cmd, (count, tail) = argv[0], SHAPES[argv[0]]
    flags, positional = split_flags(argv[1:])
    if len(positional) < count or (not tail and len(positional) != count):
        print(__doc__)
        sys.exit(2)

    if cmd == "test":
        tokens, sources, status = load_tokens(check=True)
        identities = []
        for name in KEYS:
            entry = {"token": name, "source": sources.get(name)}
            if name in tokens:
                me = call("auth.test", tokens[name], {}, soft=True)
                entry.update({"valid": bool(me.get("ok")), "user": me.get("user_id"),
                              "team": me.get("team_id"), "bot": bool(me.get("bot_id"))})
                if not me.get("ok"):
                    entry["error"] = me.get("error")
            else:
                entry["valid"] = False
                entry["error"] = "absent from the environment and secrets.yaml.enc"
            identities.append(entry)
        ready = (status["decryptable"]
                 and all(i["valid"] for i in identities)
                 and [i["bot"] for i in identities] == [True, False])
        emit({"secrets": status, "identities": identities, "ready": ready})
        sys.exit(0 if ready else 6)

    tokens, _, _ = load_tokens()
    if cmd in WRITES:
        wanted = "SLACK_USER_TOKEN" if flags.get("as") == "user" else "SLACK_BOT_TOKEN"
        _, token = pick(tokens, wanted, fallback=False)
    elif cmd in USER_ONLY:
        _, token = pick(tokens, "SLACK_USER_TOKEN", fallback=False)

    if cmd == "users":
        _, out = read("users.list", tokens, {"limit": flags.get("limit", "200")})
        emit({"users": [{k: field(m, k) for k in FIELDS}
                        for m in out.get("members") or []],
              "cursor": (out.get("response_metadata") or {}).get("next_cursor")})
    elif cmd == "permalink":
        _, out = read("chat.getPermalink", tokens, {"channel": positional[0],
                                                     "message_ts": positional[1]})
        emit({"permalink": out.get("permalink")})
    elif cmd == "file":
        token, out = read("files.info", tokens, {"file": positional[0]})
        info = out["file"]
        payload = {k: info.get(k) for k in ("id", "name", "title", "mimetype", "filetype",
                                            "size", "mode")}
        if "dest" in flags:
            dest = Path(flags["dest"]).expanduser()
            req = urllib.request.Request(info["url_private"],
                                         headers={"Authorization": "Bearer " + token})
            with urllib.request.urlopen(req, timeout=60) as res:
                dest.write_bytes(res.read())
            payload["dest"] = str(dest)
        emit(payload)
    elif cmd == "search":
        out = call("search.messages", token, {
            "query": positional[0],
            "count": flags.get("count", "100"),
            "page": flags.get("page", "1"),
        }, get=True)
        inner = out.get("messages", {})
        emit({"total": inner.get("total"), "matches": inner.get("matches") or [],
              "paging": inner.get("paging")})
    elif cmd == "reactions":
        params = {"limit": flags.get("limit", "100"), "full": "true"}
        if "cursor" in flags:
            params["cursor"] = flags["cursor"]
        out = call("reactions.list", token, params, get=True)
        me = call("auth.test", token, {}).get("user_id")
        want = (flags.get("emoji") or "").strip(":")
        items = []
        for item in out.get("items") or []:
            message = item.get("message") or {}
            reactions = [{"name": r.get("name"), "count": r.get("count"),
                          "users": r.get("users") or []} for r in message.get("reactions") or []]
            if want:
                mine = next((r for r in reactions if r["name"] == want), None)
                if not mine or me not in mine["users"]:
                    continue
            items.append({"channel": item.get("channel"), "ts": message.get("ts"),
                          "user": message.get("user"), "text": message.get("text"),
                          "reactions": reactions})
        emit({"items": items, "cursor": (out.get("response_metadata") or {}).get("next_cursor")})
    elif cmd in ("history", "message"):
        if cmd == "message":
            _, out = read("reactions.get", tokens, {"channel": positional[0],
                                                     "timestamp": positional[1]})
            emit({"message": out.get("message")})
            return
        params = {"channel": positional[0], "limit": flags.get("limit", "100")}
        if "oldest" in flags:
            params["oldest"] = flags["oldest"]
        _, out = read("conversations.history", tokens, params)
        emit({"messages": out.get("messages") or [],
              "cursor": (out.get("response_metadata") or {}).get("next_cursor")})
    elif cmd == "replies":
        _, out = read("conversations.replies", tokens, {
            "channel": positional[0], "ts": positional[1],
            "limit": flags.get("limit", "200"),
        })
        emit({"messages": out.get("messages") or []})
    elif cmd in ("react", "unreact"):
        channel, ts, emoji = positional
        method = "reactions.add" if cmd == "react" else "reactions.remove"
        call(method, token, {"channel": channel, "timestamp": ts,
                             "name": emoji.strip(":")})
        print(f"{cmd} :{emoji.strip(':')}: on {channel} {ts}")
    elif cmd == "dm":
        channel = call("conversations.open", token, {"users": positional[0]})["channel"]["id"]
        out = call("chat.postMessage", token, {"channel": channel,
                                               "text": text_args(positional[1:])})
        emit({"channel": out.get("channel"), "ts": out.get("ts")})
    elif cmd in ("post", "edit"):
        params = {"channel": positional[0]}
        if cmd == "post":
            params.update({"text": text_args(positional[1:])})
            if "thread-ts" in flags:
                params["thread_ts"] = flags["thread-ts"]
            out = call("chat.postMessage", token, params)
        else:
            params.update({"ts": positional[1], "text": text_args(positional[2:])})
            out = call("chat.update", token, params)
        emit({"channel": out.get("channel") or params["channel"],
              "ts": out.get("ts") or params.get("ts")})


if __name__ == "__main__":
    main()
