#!/usr/bin/env bash
# Installs the herdr dashboard: checks the tools, writes the default config, builds the pane layout.
# The panes run the `<dashboard-repo>` binary (Homebrew tap <org>/tap, or `cargo install`).
#
#   install.sh [--here] [--no-suivi] [--no-board]
#
#   --here       split the current herdr pane (HERDR_PANE_ID) instead of creating a "dashboard" workspace;
#                the current pane stays on the left
#   --no-suivi   no "suivi" pane (your actions and PRs to review)
#   --no-board   no "board" pane (GitHub board counters and team PR state)
#
# Idempotent: when the dashboard already exists (the "dashboard" workspace, or with --here the pane
# "Avancement des chantiers" in the current tab), nothing is created.
set -uo pipefail

here=0 suivi=1 board=1
for arg in "$@"; do
  case "$arg" in
    --here) here=1 ;;
    --no-suivi) suivi=0 ;;
    --no-board) board=0 ;;
    -h|--help) sed -n '2,12p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "install.sh: unknown option $arg (see --help)" >&2; exit 2 ;;
  esac
done

die() { echo "install.sh: $*" >&2; exit 1; }

# 1. Tools
# Absolute path: the panes' shell inherits the herdr server's PATH, which may predate the install.
bin="$(command -v <dashboard-repo>)" || die "<dashboard-repo> not found: HOMEBREW_GITHUB_API_TOKEN=\$(gh auth token) brew install <org>/tap/<dashboard-repo>"
"$bin" --help 2>&1 | grep -q -- '--panel' || die "$bin does not run or has no --panel: brew upgrade <dashboard-repo>"
command -v python3 >/dev/null || die "python3 not found (install.sh reads herdr's JSON answers with it)"
command -v gh >/dev/null || die "gh (GitHub CLI) not found: brew install gh"
auth="$(gh auth status 2>&1)" || die "gh is not signed in: run 'gh auth login' (then retry)"$'\n'"$auth"
if grep -q "Token scopes" <<<"$auth" && ! grep -q "project" <<<"$auth"; then
  die "the gh token has no project scope: run 'gh auth refresh -s read:project'"
fi
command -v herdr >/dev/null || die "herdr not found"
herdr workspace list >/dev/null 2>&1 || die "herdr is installed but its server does not answer: start herdr once, then retry"
((here)) && [[ -z "${HERDR_PANE_ID:-}" ]] && die "--here needs to run inside a herdr pane (HERDR_PANE_ID is empty)"

# 2. Default config, only when there is none (every key is optional; see the README of <dashboard-repo>)
config="${SHERPAS_DASHBOARD_CONFIG:-$HOME/.config/<dashboard-repo>/config.json}"
if [[ ! -e "$config" ]]; then
  mkdir -p "$(dirname "$config")" && cat >"$config" <<'JSON' || die "cannot write the default config: $config"
{
  "org": "Les-Sherpas",
  "project_number": 4,
  "login": null,
  "team": {},
  "absences": {},
  "masks": [],
  "actions_file": "actions.md",
  "external_waits_file": "external-waits.txt",
  "agents_counter": null
}
JSON
  echo "config written: $config"
fi

# 3. Layout
json() { python3 -c 'import json, sys; d = json.load(sys.stdin)["result"]; print(eval(sys.argv[1], {"d": d, "sys": sys}))' "$@"; }
ratio() { python3 -c 'import sys; print(round(int(sys.argv[1]) / int(sys.argv[2]), 3))' "$1" "$2"; }
quote() { printf '%q' "$1"; }

env_prefix=""
[[ -n "${SHERPAS_DASHBOARD_CONFIG:-}" ]] && env_prefix="SHERPAS_DASHBOARD_CONFIG=$(quote "$SHERPAS_DASHBOARD_CONFIG") "

if ((here)); then
  # Idempotent: the dashboard is already in the tab of the current pane.
  herdr pane list --workspace "${HERDR_WORKSPACE_ID:-}" \
    | json 'any(p.get("label") == "Avancement des chantiers" and p["tab_id"] == sys.argv[2] for p in d["panes"])' "${HERDR_TAB_ID:-}" | grep -q True \
    && { echo "The dashboard is already installed in this tab: nothing to do."; exit 0; }
  left="$HERDR_PANE_ID"
else
  # Idempotent: the "dashboard" workspace already exists (close it to rebuild the layout).
  herdr workspace list | json 'any(w.get("label") == "dashboard" for w in d["workspaces"])' | grep -q True \
    && { echo "The \"dashboard\" workspace already exists: nothing to do."; exit 0; }
  created="$(herdr workspace create --label dashboard --no-focus --cwd "$HOME")" || die "cannot create the workspace"
  left="$(json 'd["root_pane"]["pane_id"]' <<<"$created")" || die "unexpected answer from herdr workspace create"
fi

# Top to bottom, with their height weight: suivi 19, avancement 64, board 17.
names=() panels=() weights=()
((suivi)) && { names+=("Suivi"); panels+=(suivi); weights+=(19); }
names+=("Avancement des chantiers"); panels+=(avancement); weights+=(64)
((board)) && { names+=("Board GitHub"); panels+=(board); weights+=(17); }

total=0
for w in "${weights[@]}"; do total=$((total + w)); done

# The right column: its top pane is the right half of `left`; each next pane splits the previous one downwards.
# The pane being split holds all the space left for itself and the panes below, so it keeps weight / remaining.
split() { # direction ratio pane
  local out
  out="$(herdr pane split "$3" --direction "$1" --ratio "$2" --no-focus)" || die "pane split failed"
  json 'd["pane"]["pane_id"]' <<<"$out" || die "unexpected answer from herdr pane split"
}
start() { # pane index
  herdr pane rename "$1" "${names[$2]}" >/dev/null || die "pane rename failed"
  herdr pane run "$1" "until ${env_prefix}$(quote "$bin") --panel ${panels[$2]}; do sleep 5; done" >/dev/null || die "pane run failed"
}

pane="$(split right 0.54 "$left")" || exit 1
start "$pane" 0
remaining=$total
for ((i = 1; i < ${#names[@]}; i++)); do
  pane="$(split down "$(ratio "${weights[i-1]}" "$remaining")" "$pane")" || exit 1
  remaining=$((remaining - weights[i-1]))
  start "$pane" "$i"
done

echo "Dashboard installed: ${names[*]}. Config: $config"
