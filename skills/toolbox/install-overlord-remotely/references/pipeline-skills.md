# Pipeline skills

`dispatch.do-skill` needs 16 skills from `packaging/pipeline-skills.txt`. The runtime's own recipe
points at `<org>/agent-skills`, which lacks six of them (`do research bugfix feature campaign
sanitize`); those live in `<org>/agent-skills` under `skills/pipelines/`. Install the
missing six from there (the Mac's SSH key reads that repo):

`just` in that recipe is the runtime's own, at `~/.local/share/overlord/bin/just`; a Homebrew `just`
may be absent and `zsh -lc` does not add the runtime bin, so the bare form dies with
`command not found: just`. Prepend the runtime bin:

```bash
ssh <alias> 'bash -s' <<'EOS'
export PATH="$HOME/.local/share/overlord/bin:$PATH"
cd ~/.local/share/overlord/current && just overlord-install-skills
EOS
ssh <alias> 'zsh -lc "npx -y skills@1.9.1 add git@github.com:<org>/agent-skills.git \
  --skill do research bugfix feature campaign sanitize -g --yes --agent universal"'
```

Verify all 16 are present:

```bash
ssh <alias> 'bash -s' <<'EOS'
cd ~/.local/share/overlord/current
for s in $(grep -v '^#' packaging/pipeline-skills.txt); do
  [ -d "$HOME/.agents/skills/$s" ] || echo "MISSING $s"
done
EOS
```

The installer prints a warning on every upgrade until the recipe's source repo carries all 16;
re-running the two commands above is the fix.
