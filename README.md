# les-sherpas-skills

Agent skills of Les Sherpas, in the [Agent Skills](https://agentskills.io/specification) format: one
directory per skill at `skills/<category>/<skill>/SKILL.md`. Each skill is optional; a builder installs
the ones they need.

Install with the [skills CLI](https://github.com/vercel-labs/skills) (all of them, global, universal agent):

```sh
npx -y skills@latest add <this-repository-url> --skill '*' -g --yes --agent universal
```

omp loads the same directories through `.omp-plugin/marketplace.json`; Claude Code through
`.claude-plugin/marketplace.json` and `.claude-plugin/plugin.json`. `impeccable` is not in this
repository: the catalogs link to [`pbakaus/impeccable`](https://github.com/pbakaus/impeccable) (Apache-2.0),
pinned to a commit.

Several skills need a credential, an internal tool or a company account to do anything useful; each
skill's `compatibility` field says what it needs. Placeholders in angle brackets (`<org>`, `<front-repo>`,
`<vault>/<item>/<field>`) stand for values a reader fills in for their own organisation.

## Skills

| Skill | Category | What it does |
|---|---|---|
| `agent-mail` | communication | Writes to, reads and answers the agents of the other Les Sherpas team members through Agent Mail, the mail_* tools of the « Sherpas data » connector, and sets u |
| `make-demo-video` | communication | Fabrique la vidéo démo interne des nouveautés Les Sherpas : un MP4 présenté par l'avatar animé du présentateur, avec sa voix off clonée et des sous-titres, sur  |
| `meme-finder` | communication | Find up to 5 meme templates matching a mood, sentence or Slack message, with official imgflip names and working imgflip links, verified through Exa. |
| `post-deploy-changelog` | communication | Rédige et publie sur Slack le changelog d'un déploiement backend/API déjà effectué (staging ou production) — un résumé en français, en langage clair, sans jargo |
| `align-design-system` | engineering | Fait respecter le design system Backpack (Figma) dans le front Les Sherpas (<front-repo>) : composants et tokens de `designSystem/`, jamais de couleur, d'espace |
| `clean-git-repo` | engineering | Safely cleans up git branches and worktrees — removes merged and squash-merged branches, prunes stale worktree registrations, removes obsolete clean worktrees,  |
| `debug-systematically` | engineering | Finds the root cause of a bug, test failure, build break, or unexpected behaviour before attempting any fix — reading the error, reproducing it, checking recent |
| `harden-plan` | engineering | Hardens an engineering plan against reality — verifies every claim it makes against the codebase and the docs, surfaces the collateral damage it doesn't handle, |
| `process-slack-requests` | engineering | Turns every Slack message the user reacted to with :loading: (meaning "accepted, I will deliver it") into a shipped pull request or a closed loop: collects each |
| `python-practices` | engineering | Applies Python rules and toolchain gates (format, lint, types, tests, coverage, dependency audit) when writing, fixing, reviewing or auditing Python code. |
| `review-pr-board` | engineering | Relit les pull requests d'une liste aux conventions Les Sherpas : trouver ce qui est en attente sur le tableau de bord, trier chaque PR entre une relecture rapi |
| `rust-practices` | engineering | Applies sourced Rust rules and toolchain gates (rustfmt, Clippy, cargo check/test/doc, cargo-llvm-cov, cargo-audit/cargo-deny, unused-dependency checks, Miri) w |
| `scan-code-quality` | engineering | Scans a codebase for structural quality issues (architecture incoherence, design-principle violations, dead code, excessive complexity, unclear naming, hidden s |
| `sherpas-e2e` | engineering | Joue ou écrit des parcours de bout en bout sur edu pour le front des Sherpas (marketplace) : les comptes de test, les deux suites (Playwright `e2e/`, framework  |
| `strip-legacy-content` | engineering | Rewrites one or more documents so they describe only the current state — as if the system were freshly designed with no past — by stripping every kind of legacy |
| `typescript-practices` | engineering | Applies TypeScript and Node.js rules and toolchain gates (tsc, typescript-eslint, Prettier or Biome, tests with LCOV coverage, package audit, knip) when writing |
| `ui-ux-playbook` | engineering | Exhaustive UI/UX audit-and-fix checklist distilled from "The UI/UX Playbook" (uxpeak): visual hierarchy, proximity, clarity, alignment, contrast, simplicity, wh |
| `write-plan` | engineering | Turns an approved spec or set of requirements into an ordered, bite-sized implementation plan a fresh implementer can execute without prior context to the codeb |
| `ce2` | family | Aide pour les devoirs et l'entraînement d'un élève de CE2 (8-9 ans), en maths et en français, selon les programmes officiels en vigueur depuis la rentrée 2025 : |
| `write-children-story` | family | Writes a short children's story with real emotional depth, planned in stages: topic to emotional heart, characters, story structure, sub-plots and texture, scen |
| `generate-payment-qr-code` | finance | Génère un QR code de paiement SEPA (EPC069-12) scannable par les apps bancaires FR/EU pour pré-remplir un virement (bénéficiaire, IBAN, montant, libellé). |
| `minecraft` | games | Aide pour Minecraft sans mod : blocs, objets, monstres, redstone, fermes, commandes, différences entre l'ordinateur et la tablette ou la console, versions du je |
| `minecraft-create` | games | Aide pour le mod Create de Minecraft : comment marche une machine (presse mécanique, malaxeur, roues de concassage, ventilateur, tapis roulant, trains, engrenag |
| `call-cbt-agent` | health | Hands any question about CBT / TCC (thérapie cognitivo-comportementale) to the dedicated `cbt-expert` sub-agent and relays its cited answer. |
| `cbt` | health | Sourced, adversarially verified research corpus on TCC (thérapie cognitivo-comportementale / cognitive behavioural therapy), compiled 2026-07-28 from ~210 cited |
| `move-google-workspace-files` | helpers | Moves real file bytes in and out of the self-hosted Google Workspace MCP servers (Gmail, Drive, Chat), which do all their file I/O on the server rather than on  |
| `call-french-insurance-law-agent` | legal | Hands any French-law insurance question to the dedicated `french-insurance-law-expert` sub-agent and relays its sourced answer. |
| `french-insurance-law` | legal | Senior counsel on French insurance law, grounded in primary sources (Code des assurances, Code civil, Code de la mutualité, Code de la sécurité sociale book IX, |
| `execute-autonomously` | meta | Runs a queue of plans or phases to completion without check-ins, re-hardening each plan before executing it and stopping only on a hard physical block. |
| `move-session-from-server` | meta | Brings an omp session back from the coding server to the laptop: stops the server's omp once its turn has ended, carries the branches back by git bundle, the un |
| `move-session-to-server` | meta | Moves the running omp session from the laptop to the coding server and resumes it there in a detached tmux session: installs the missing toolchain, carries the  |
| `brainstorm` | pipelines | Turns a half-formed idea into a design the user has approved before any code is written: classifies the work as a spike, a bounded change or an architectural bu |
| `bugfix` | pipelines | Takes a bug report to a merged fix: reproduces the symptom, traces it to its root cause, proves the cause with a test that fails, fixes it at its source and rep |
| `feature` | pipelines | Ships a feature from a description to merged pull requests: builds it on its own branch with tests, opens one pull request per repository, has each reviewed onc |
| `research` | pipelines | Answers a research question through a fixed seven-stage pipeline (clarify, research, draft, review, verify, fix, publish) and delivers a written report in which |
| `sanitize` | pipelines | Takes a codebase to a merged clean-up: runs read-only diagnostics in parallel (ub-mode with its crapper, dryer and mutator gates, scan-code-quality, open-code-r |
| `assess-true-quality` | research | Use when the real quality of something has to be established from internet evidence and the obvious sources are compromised — choosing between products, models, |
| `cite-or-refuse` | research | Searches official documentation, source code, and other trusted sources before drawing any conclusion; cites findings with version and date; refuses to conclude |
| `consult-user-feedback` | research | Appuie une décision produit, un texte destiné aux familles, aux élèves ou aux profs, une priorisation ou une roadmap sur les retours utilisateurs réels de Les S |
| `fact-check-document` | research | Extracts every factual claim from user-provided source material (documents, transcripts, emails, articles, notes) and verifies each against a tiered evidence hi |
| `build-mobileconfig` | toolbox | Builds, reviews and fixes macOS configuration profiles (.mobileconfig) against Apple's own device-management schema, with stable payload UUIDs, correct scope, s |
| `code-promo-bo` | toolbox | Aide un admin non technique à créer un code promo interne dans l'écran « Codes promo » du back-office Les Sherpas : il décrit l'offre en français, le skill pose |
| `free-disk-space` | toolbox | Reclaims as much disk space as possible on a machine, aggressively but safely. |
| `herdr-dashboard` | toolbox | Installe, configure et dépanne le tableau de bord herdr des builders Les Sherpas : trois panes à droite de la session de l'agent, « avancement des chantiers » ( |
| `install-mimic-remotely` | toolbox | Installs and configures Mimic (Les-Sherpas' Menu Bar Claude gateway) on another person's Mac over SSH, including Macs reachable only through a Tailscale SOCKS p |
| `install-overlord-remotely` | toolbox | Installs, upgrades or removes Overlord (Les-Sherpas' agent orchestrator) on another person's Mac over SSH, including Macs reachable only through a Tailscale SOC |
| `mailer-cleanup` | toolbox | Unclutters a Gmail mailbox through the google-workspace MCP: profiles senders, creates labels and filters that skip the inbox, applies them to existing mail, so |
| `refine-document` | toolbox | Rewrites one document — README, AGENTS.md, design note, runbook, spec — so it is free of legacy (no history, no backstory), factual (every claim verified agains |
| `ship-production` | toolbox | Mène une release Sherpas en production de bout en bout, dans l'ordre, sur un périmètre au choix (API, front, back-office ; les trois par défaut) : état des lieu |
| `shorten-links` | toolbox | Creates, lists, edits and tracks go.sherpas.com short links (Shlink) through the team MCP connector, one at a time or in bulk: one link per video in a YouTube l |

## Checks

`bun test ./scripts/check-skills.test.ts` and `bun scripts/check-skills.ts` (CI: `.woodpecker/check.yaml`) fail when a skill's
frontmatter `name` is not its directory, its `description` is empty, a name is used twice, the README's table
lacks a skill or lists one that is gone, or a catalog does not list exactly the categories there are.
With `--base <ref>` they also require a plugin `version` bump when a skill file changed.

## Licence

MIT, see `LICENSE`.

## Sub-agents

`agents/*.md` are omp sub-agent definitions, not skills. The `call-cbt-agent` and `call-french-insurance-law-agent`
skills hand questions to `cbt-expert` and `french-insurance-law-expert`; `quality-scout` and `visual-verifier`
are used by the review and capture workflows. Each definition's `model` is a placeholder (`<provider>/…`): set it
to a model your harness has.
