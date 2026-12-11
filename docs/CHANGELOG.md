# Changelog

All notable changes are documented here.
Format: [Keep a Changelog](https://keepachangelog.com/en/1.0.0/)

## [Unreleased]

### Changed
- Git Ops 1.15.0 and Repo Governance 0.4.0: requested commit/push uses the
  identified current branch, including trunk unless explicit repository policy
  requires otherwise; the runner's `--allow-main` carries existing authorization.
- Review dirty scope, preserve unrelated work, choose coherent commit clusters,
  discover a matching nested repository before asking, and stop dependent
  mutations on failure. Align orientation, workstream and bundle highlights;
  retain remote freshness, conflict recovery and post-push parity checks.

## [1.16.0] — 2026-10-06

### Added
- Local companion gate (make-a-change OPF §3.5): `git-stack.sh commit|push|ship`
  block `staged-local-companion` when a `*.local.*` file or `*.local/` path is
  staged, warn `tracked-local-companion:N` when one is already tracked, and warn
  `gitignore-missing-local-pattern` when `.gitignore` lacks `*.local.*` or an
  existing `.octopus.local/` is not ignored. Pattern defined once as
  `GIT_STACK_LOCAL_COMPANION_RE` in `secret-patterns.sh`.
- `pre-commit-block-secrets.sh` blocks newly added local companions and warns on
  tracked ones.
- Hard-suite cases for staged, tracked, and `.env.local` (not a companion) paths.

### Changed
- `skills/git-ops` bumped to `v1.14.0`: "DO NOT stage local companions"
  constraint, `.gitignore` precondition, and a `references/core.md` recovery
  section. `repo-hygiene` treats untracked companions as personal files, not junk.
- Repo `.gitignore` ignores `*.local.*`, `.octopus.local/`, and `*.local/`.

## [1.15.0] — 2026-10-04

### Added
- Visual representations for active worktrees (`git-stack.sh worktrees --visual`), reporting active status (`●`/`○`), relative paths, clean/dirty state, lock status, and HEAD commit summaries in a left-border ASCII box (`┌─ WORKTREES`).
- Visual representations for branch status (`git-stack.sh branches --visual`), reporting upstream sync, ahead/behind counts, merged status, external worktree occupancy, and staleness (`┌─ BRANCHES`).
- ASCII branch hierarchy and stack topology (`git-stack.sh topology` / `tree`), calculating merge-base ancestry to visualize stacked PR branches, worktree occupancy, and upstream divergence (`┌─ BRANCH TOPOLOGY`).
- Compact summary box mode for repository state via `git-stack.sh state --visual`.
- Atomic fast-lane pipeline `git-stack.sh ship` chaining preflight checks, commit, push, and remote postcondition parity verification.

### Changed
- Transitioned to 100% universal Agent Skills standard (`skills/`): removed deprecated Claude slash command adapters (`adapters/claude/commands/`) and aligned `.claude-plugin/plugin.json` to export `"skills": "./skills/"`.
- `skills/git-ops` bumped to `v1.13.0` with visual report formats, atomic ship fast path, and densified direct negative constraints.

## [1.14.0] — 2026-08-21

### Added
- `repo-governance` skill (`v0.3.0`) — universal routing, progressive orientation, workstream selection, history classification (`PRIVATE`, `PUBLISHED_SOLO`, `SHARED`, `UNKNOWN`), and recovery flight director.
- `repo-guardrails` skill (`v0.1.0`) — operation guards, repository posture audits, proposal generation, and verified policy enforcement across `SOLO`, `TEAM`, and `PRODUCTION` profiles.
- Automated hermetic test suite and adversarial fixtures (`tests/test-suite.mjs`, `tests/hard-suite.mjs`) with 42 passing test scenarios.
- Mechanical helper subcommands in `git-stack.sh` (`classify`, `diffsum`, `conflicts`, `switch-check`) for fast, token-dense repository introspection.

### Changed
- `git-ops` skill (`v1.12.0`) refactored into a high-density, token-optimized micro-kernel focused strictly on execution and postcondition validation.
- Standardized cross-harness skill distribution and manifest alignment across Claude Code, Codex, Cursor, Antigravity, and OpenCode.

## [1.13.1] — 2026-08-13

### Fixed
- `git-stack.sh cleanup` no longer counts loose objects toward `VERDICT`. Git
  creates loose objects on every commit and packs them during routine `gc`, so
  including them made `VERDICT=DIRTY` fire on any repo touched since its last
  repack — even one with no branches, stashes, or junk to clean. A verdict that
  is effectively always DIRTY gets ignored, which is how a real forgotten stash
  slips past. `VERDICT` now reflects only what needs a human decision.

### Added
- `SUGGEST=gc` in the `cleanup` report, emitted above 500 loose objects. Loose
  objects are a tier-2 maintenance hint rather than repo dirt, so this can
  accompany `VERDICT=CLEAN`. `LOOSE_OBJECTS` and `LOOSE_SIZE` are unchanged.

## [1.13.0] — 2026-08-13

### Added
- Optional `gitleaks` escalation for secret scanning. When `gitleaks` is on
  PATH, `git-stack.sh` and the pre-commit hook run it as a second pass over the
  staged diff, adding ~170 rules and entropy detection on top of the built-in
  prefix patterns. It is never a dependency: when absent, both emit a one-line
  install hint and the built-in patterns still run.
- `src/scripts/secret-patterns.sh` — the secret regex, now defined once and
  sourced by `git-stack.sh`, `pre-commit-block-secrets.sh`, and the audit in
  `git-ops/references/core.md`. The pattern previously existed as three
  verbatim copies with nothing keeping them in step.
- Repo-wide secret audit now prefers `gitleaks detect` for full history, and
  documents `trufflehog --results=verified` as a pre-publication check where
  confirming a key is live matters more than speed.

### Fixed
- **The pre-commit hook failed open.** Git invokes hooks with `$0` pointing at
  `.git/hooks/`, so the hook could not locate its own directory; combined with
  `set -u` without `-e`, a failed source printed errors and then exited 0,
  letting every commit through unchecked. The hook now resolves symlinks to
  find its real install location and **fails closed** — if the pattern file
  cannot be loaded it blocks the commit and says why.
- `install-hooks.sh` copy-install now also copies `secret-patterns.sh`, which
  the hook sources. Copy-installing only the hook left it unable to load its
  patterns.

## [1.12.0] — 2026-08-13

### Breaking
- Commands are no longer portable adapters. `specs/commands/index.json` and
  `skills/git-ops/scripts/generate-command-skills.mjs` are removed, along with
  the `--with-command-skills`, `--uninstall-command-skills`, and `--no-<command>`
  flags on `install-harness.mjs`. Non-Claude harnesses now receive the skills
  themselves and invoke the workflows conversationally.
- Scripts moved to `src/scripts/` as the single source of truth. Paths under
  `skills/*/scripts/` are now generated copies; edit the source and run
  `node src/sync-scripts.mjs`.

### Added
- `repo-hygiene` skill — repo cleanup and space reclaim in three tiers, from the
  former `/cleanup` command plus the tiers previously in
  `git-ops/references/cleanup.md` (now `repo-hygiene/references/tiers.md`).
- `update-docs` skill — CHANGELOG entries plus README, `STATUS.md`,
  AGENTS/CLAUDE/GEMINI, and `docs/` patches. Absorbs the former `/changelog`
  command. Never commits, pushes, or tags.
- `src/sync-scripts.mjs` — distributes canonical scripts into each skill that
  needs them, so every skill runs standalone. `--check` fails on drift and is a
  release gate.

### Changed
- `git-ops` (1.9.0) absorbed the commit, push, release, wrap-up, and changelog
  workflows as script-first fast paths. Repo hygiene and documentation moved out
  to their own skills.
- The seven Claude slash commands are now thin pointers into the skills, down
  from roughly 600 lines to 76. Procedure lives in the skills; commands carry
  none of their own.
- Every `SKILL.md` uses only the six fields the Agent Skills spec allows
  (`name`, `description`, `allowed-tools`, `metadata`, `license`,
  `compatibility`), so all four skills package and upload without error.
- `install-harness.mjs` installs all four skills instead of `git-ops` alone.
- Scripts locate the repository root by searching upward for
  `.claude-plugin/plugin.json` rather than a fixed relative hop, so the same
  file works from `src/scripts/` and from any installed copy.
- Superseded `SKILL.md` snapshots moved from `skills/<name>/versions/` to
  `_archive/versions/<skill>/`. Skill folders now ship only what a runtime loads
  — `SKILL.md`, `references/`, and `scripts/`.

## [1.11.1] — 2026-08-10

### Changed
- `repo-prettifier`: Generalized layout, visual design, and information distribution principles (icons, grids, tables, banners, SVGs, collapsible output blocks, simulated execution transcripts). Removed rigid option labels in favor of flexible building blocks.

## [1.11.0] — 2026-08-10

### Added
- `git-stack.sh cleanup` — read-only repo hygiene report returning counts for
  merged/stale/unsynced/gone branches, stashes, tracked junk, packed and loose
  size. Stale window configurable via `--stale-days`.
- `git-stack.sh scan` — read-only commit report since the last tag, grouped by
  Conventional Commit type, with breaking-change and unconventional-subject
  detection.
- `repo-prettifier/references/design.md` — visual design decisions, the ten
  design patterns, tone rules, badge templates, and output format.

### Changed
- `/cleanup` and `/changelog` call the script's read-only reports instead of
  parsing raw `git branch`, `git stash list`, `git count-objects`, and
  `git log` output, keeping that output out of context.
- `repo-prettifier` `SKILL.md` reduced from ~15.3KB to ~6.7KB; design content
  now loads on demand at Phase 3.
- Trimmed the `git-ops` and `repo-prettifier` skill descriptions, which load
  every session in every project.
- Safety rules now have a single home in `git-ops/SKILL.md`; `references/core.md`
  defers to it instead of restating branch, rebase, and force-push guardrails.
- Renumbered the safety rules to a clean 1–19 and folded in the pull-request
  rules, which previously collided at 11 and 12.
- The large-file threshold is cited from `git-stack.sh` rather than duplicated
  as a hardcoded `500KB` in prose.

### Fixed
- `cleanup` size reporting split into `PACKED_SIZE` and `LOOSE_SIZE` with
  anchored `count-objects` patterns; loose-only repositories previously
  reported `0bytes` while holding real data.
- `AGENTS.md` now documents `references/cleanup.md` and all seven commands, and
  no longer describes `changelog`, `update-docs`, and `cleanup` as script-backed
  when only some are.

## [1.10.0] — 2026-07-12

### Added
- Optional Claude Code shortcut installer for project-local or user-global
  `/commit` and `/push` aliases, with dry-run, collision protection, copy or
  symlink mode, ownership metadata, and uninstall support.

### Changed
- Documentation now distinguishes canonical namespaced plugin commands
  (`/git-stack:commit`, `/git-stack:push`) from opt-in standalone aliases.
- `git-ops` now carries a concise first-use hint for offering the shortcut
  installer only when aliases are requested or missing.
- Added a single command catalog and generator-backed command-skill adapter for
  project/global non-Claude installs, with all workflows enabled by default and
  inverted `--no-*` exclusions.

## [1.9.0] — 2026-07-12

### Added
- Cross-harness installer for Claude Code, Codex, Cursor, Antigravity, and
  OpenCode. It installs the portable skill into native project/global paths and
  can render optional native runner adapters with harness-appropriate schemas.
- Cursor skill-only plugin manifest under `.cursor-plugin/plugin.json`.
- Cursor marketplace index, Antigravity `plugin.json`, and a cross-harness
  distribution guide covering native install/update/release workflows.
- Manifest auditing and bumping for Cursor plugin versions.
- `validate-distribution.mjs`: deterministic manifest/linkage audit plus native
  Claude, Codex, Antigravity, and OpenCode verification when their CLIs are
  installed.

### Changed
- `git-ops` skill version moved to standards-compatible
  `metadata.version: 1.7.0`; top-level `version` and `compatibility` are no
  longer used in skill frontmatter.
- `repo-prettifier` 1.0.1 now uses the same portable `metadata.version`
  frontmatter shape; its 1.0.0 definition is archived under `versions/`.
- Cross-platform claims now distinguish the portable Skill/script core from
  incompatible agent formats. Antigravity is skill-only because its documented
  subagents inherit the parent model; OpenCode requires a provider-qualified
  model for an optional adapter.
- Cursor adapters now require an explicit, verified small/low-cost model ID;
  the previous frontier-model default was removed.
- `git-ops` 1.7.1 records that model validity does not imply low cost and
  requires documented cost/capability evidence before choosing a default.
- `git-ops` 1.8.0 and `/release` 2.1.0 add the distribution validator as a
  mandatory pre-tag gate for plugin bundles.
- Claude's optional runner moved to `adapters/claude/agents/` and is declared
  through the Claude manifest, preventing Cursor and Antigravity from parsing a
  Claude-specific agent definition.
- Claude slash commands moved to `adapters/claude/commands/`; Antigravity now
  validates the package without converting Claude-only commands into skills.
- Claude marketplace entries no longer duplicate the plugin version. Codex and
  Cursor manifests now carry complete repository/publisher metadata; the Codex
  marketplace uses the native install policy and verified GitHub linkage.
- Empty hook stubs and the redundant Codex hook manifest field were removed.
- Archived `git-ops` v1.6.0 before the cross-harness frontmatter revision and
  v1.7.0 before correcting Cursor model selection.

---

## [1.8.0] — 2026-07-12

### Added
- `scripts/git-stack.sh`: compact cross-runtime runner for commit, push, tag,
  and release gates. It centralizes staged-secret, `.env`, absolute-path,
  large-file, identity, manifest, branch, upstream, and tag checks and emits
  parsable `KEY=value` verdicts instead of raw logs.
- Archived `git-ops` v1.5.0 under `skills/git-ops/versions/` before the v1.6.0
  workflow revision.

### Changed
- Routine `/commit`, `/push`, `/release`, and `/wrap-up` paths now run inline
  through scripts and do not spawn a sub-agent. The Claude runner remains an
  optional Sonnet adapter for explicitly delegated high-volume work and is
  capped at four turns.
- Corrected the branch guard: feature branches are the normal commit/push path;
  direct writes to `main`/`master` block unless the user explicitly overrides
  the policy. Tags still require the default/release branch.
- Documented runtime model behavior: Claude Code supports `model: sonnet` in
  plugin-agent frontmatter but environment/per-invocation settings can override
  it; Codex uses separate TOML custom-agent definitions and does not currently
  expose one portable plugin-agent format.
- Simplified `/wrap-up`: no version saves through `/push`; an explicit version
  runs `/release`, avoiding an extra tag decision on ordinary session saves.

---

## [1.7.2] — 2026-07-08

### Added
- **`git-stack-runner` subagent** (`agents/git-stack-runner.md`, model `sonnet`): runs the mechanical `commit`/`push` pre-flight sequence headlessly and executes the git writes when clean, returning a one-line verdict. Keeps noisy `git status`/`diff`/scan output and write ops off the main orchestrator's context, on a cheaper model. Owns read-only checks + clean-path writes only — every blocker decision (the `AskUserQuestion` modal) stays with the orchestrator, since a plugin agent can't ask the user.

### Changed
- `/commit` and `/push` now delegate to `git-stack-runner` by default (new "Delegate the mechanical work" section), falling back to the inline sequence when the agent is unavailable or the user wants to watch each check.
- Documented the new `agents/` directory and delegation model in AGENTS.md (structure tree + Agents section).

---

## [1.7.1] — 2026-07-08

### Added
- **Commit identity (noreply email) setup** in `references/core.md`: documents GitHub's `ID+username@users.noreply.github.com` format, the pre-2017 caveat, and a step-by-step setup flow (check existing email → https://github.com/settings/emails → tick "Keep my email addresses private" → paste the shown address → set + confirm). Never construct the ID-prefixed address — only GitHub shows it.
- Surfaced "commit identity (noreply email setup)" in the `git-ops` SKILL.md domain map so the skill routes email setup to `core.md`.

---

## [1.7.0] — 2026-07-08

### Breaking
- **Renamed skill** from `git-guard` to `git-ops` across all references, scripts, folder names, and command execution contexts.

### Added
- **Repository hygiene skill**: Added `skills/git-ops/references/cleanup.md` to support repo-wide cleanup, dead branch pruning, and large-blob purges.

### Changed
- **Token Efficiency Optimization**: Optimized all slash commands (`commit`, `push`, `wrap-up`, `update-docs`) and references (`core.md`) to drastically reduce token bloat. Streamlined duplicated rules, operating principles, blocker lists, and instructions. Kept 100% of the functional logic and commands while reducing overall instruction context sizes by **~63%** (from 53.4 KB to 19.9 KB).
- Updated documentation and helper scripts to reflect the `git-ops` renaming.

---

## [1.6.0] — 2026-05-29

### Changed
- **All slash commands reworked around one model: invocation = consent.** They run end-to-end when the change is simple and the session is clean, and stop only when something is truly off. Clarifications now use the `AskUserQuestion` interactive modal instead of inline `(yes / edit / abort)` text prompts. Instructions are phrased in positive form.
- **Reports are now left-border ASCII boxes** (`┌─` / `│` / `└─`, no right border) so they never misalign, with clearly labelled sections.
- **Blocker model unified** across `/commit`, `/push`, `/wrap-up`, `/release`: stop on personal/secret files, stale/outdated folders staged, errors, missing files, non-`main` branch, diverged remote, version/manifest mismatch, or genuine ambiguity. A simple, verified, non-breaking change on `main` runs without questions.
- `/commit` → v2.1.0: added the "simplicity test"; committing to `main` for a simple change is normal (reported as a plain branch field). DONE box now shows a `[CLEAN]`/`[INFO]` pre-flight checklist.
- `/push` → v2.2.0: same model; diverged remote / no remote are HIGH blockers; DONE box includes the pre-flight checklist.
- `/wrap-up` → v2.1.0: reframed as **close-the-session** (commit + push always) with **tagging as an opt-in release decision** — asked via modal when no version is given, run automatically when a version is. Restructured as a pipeline (`/commit` + `/push`, then `/update-docs` + bump + tag on release). Final report is a full recap: VERSION (+ reason), NEW / EDITED files, COMPONENTS + MANIFESTS bumps, CHANGELOG, COMMIT / TAG / PUSH, PRE-FLIGHT checklist, NOTES.
- `/update-docs` → v1.2.0: supports `[Unreleased]` (default) and versioned `[X.Y.Z]` entries with promotion on release; new internal-vs-external **scope clarification** (internal = CLAUDE/AGENTS/GEMINI/specs; external = README/public docs) asked via modal.
- `/changelog` → v1.1.0: `[Unreleased]`-aware with promotion; positive-consent flow; left-border box.
- `/release` → v1.3.0: modal gates replace inline prompts; promotes `[Unreleased]` → `[X.Y.Z]`; manifest drift auto-fixes before blocking; full recap box with COMPONENTS/MANIFESTS/PRE-FLIGHT sections.

---

## [1.5.1] — 2026-05-16

### Fixed
- `.agents/plugins/marketplace.json` — plugin `source` changed from `local`/`./` to `url` pointing at the GitHub remote. The local source was not resolvable from Codex's remote marketplace, which blocked plugin installation.

### Changed
- `.codex-plugin/plugin.json` — Codex category from `Coding` to `Productivity`, consistent with the other plugins.
- `README.md` — corrected Codex install flow: `codex plugin marketplace add` + `codex /plugins` instead of the nonexistent `codex plugin install`; added a note that in Codex the primary surface is the skills `/git-stack:git-guard` and `/git-stack:repo-prettifier`.

---

## [1.5.0] — 2026-05-12

### Added
- `git-guard/scripts/bump-manifests.sh` — companion to `check-manifests.sh`. Writes a target version into every detected project-level manifest (plugin.json, marketplace.json, package.json, pyproject.toml, Cargo.toml, composer.json, *.gemspec, pom.xml, build.gradle, VERSION, README badge). Idempotent. Component-level frontmatter and CHANGELOG entries are not touched. Exit 0 success, 1 write failure, 2 nothing detected.
- `git-guard` SKILL.md → safety rule #15: releases must use the **bump → audit** pattern. Pre-write check is informational only; the post-write audit against the target version is the real release gate.

### Changed
- `/wrap-up` → v1.2.0: Phase 4i (manifest alignment) downgraded to "pre-state snapshot" (informational). New Phase 6c executes `bump-manifests.sh`. New Phase 6.5 re-audits against the target version and offers auto-fix on remaining drift. The post-write audit is now the real release gate.
- `/release` → v1.2.0: Step 2.5 split into 2.5a (dry-run preview), 2.5b (execute bump), 2.5c (post-write audit + auto-fix). Closing reminder about manual manifest bumps removed — the bumper handles it.
- `git-guard` SKILL.md rule #13: now scoped to `/push` only (informational warning). Release-time manifest behavior moved to new rule #15.
- `git-guard` skill → v1.4.0.

### Fixed
- `pre-commit-block-secrets.sh` and the canonical secrets-scan snippet in `core.md`, `commands/commit.md`, `commands/wrap-up.md`: now scan ADDED lines only (`grep '^+' | grep -v '^+++'`). Previous behavior matched on `-` lines too, which blocked legitimate cleanup commits that removed a previously-leaked secret. Cleanup commits no longer require `--no-verify`.

---

## [1.4.0] — 2026-05-11

### Added
- `git-guard/scripts/pre-commit-block-secrets.sh` — reusable pre-commit hook that scans staged content for known secret patterns (same set as `core.md` → "Secrets / API key scan") and blocks the commit on match. Exit 0 on clean, exit 1 on detected secret. Works as drop-in or via symlink.
- `git-guard/scripts/install-hooks.sh` — preview-only installer. Detects the target repo's `.git/hooks/` location and prints both `cp` (snapshot) and `ln -s` (auto-update) install commands. Never modifies anything itself.
- `git-guard` SKILL.md → safety rule #14: invoke the installer when the user asks to wire up secret protection in a repo.
- `core.md` → new "Installing the secret-block hook (per-repo)" section with mode comparison (copy vs symlink) and `--no-verify` caveat.

### Changed
- `git-guard` skill → v1.3.0

---

## [1.3.0] — 2026-05-11

### Added
- `git-guard/scripts/check-manifests.sh` — general-purpose manifest auditor that detects which ecosystems a repo uses (Claude plugin, Codex plugin, Node, Python, Rust, PHP, Ruby, Maven, Gradle, generic `VERSION` file) and verifies every project-level version field aligns: plugin manifests, package manifests, `CHANGELOG.md` top entry, `README.md` shields.io badge. Reports drift with severity and exit codes (0 aligned, 1 drift, 2 nothing-found). Component-level versions (per-skill/per-command frontmatter) shown informationally.
- `git-guard` SKILL.md → safety rule #13: run the manifest auditor before any release.
- `/release` → Step 2.5: manifest alignment check, BLOCKS on drift, asks fix/override/abort.
- `/wrap-up` → Phase 4i: same check, HIGH severity, blocks the release confirmation gate.
- `/push` → Step 2h: same check, WARNING severity (push isn't a release, so drift is informational).

### Changed
- `git-guard` skill → v1.2.0
- `/push` → v2.1.0, `/wrap-up` → v1.1.0, `/release` → v1.1.0

---

## [1.2.0] — 2026-05-11

### Added
- `git-guard` SKILL.md → safety rules #11 (pre-commit secrets scan) and #12 (on-request repo-wide audit of working tree + git history)
- `git-guard/references/core.md` → "Secrets / API key scan" with patterns for OpenAI (`sk-proj-`, `sk-`), Anthropic (`sk-ant-`), Jina, Tavily, Apify, GitHub PATs (`ghp_`, `gho_`, `github_pat_`), AWS (`AKIA`), Google (`AIza`), Slack (`xoxb-`), Hugging Face (`hf_`), and PEM private key blocks
- `git-guard/references/core.md` → "Repo-wide secret audit" (3-pass: tracked files, env/config files, full git history) with severity table and false-positive guidance
- `git-guard/references/decisions.md` → "I want to back up a config file that always contains secrets" branch documenting the git clean-filter pattern with full setup steps (`.gitattributes` + `scripts/redact-secrets.sh` + pre-commit safety net)

### Changed
- `/commit` and `/push` → v2.0.0: rewritten as thin orchestrators that reference `git-guard/references/core.md` for canonical scan patterns; eliminates duplication between command checks and skill knowledge
- `git-guard` skill bumped to v1.1.0 (new behavior, backwards-compatible)

---

## [1.1.0] — 2026-05-10

### Added
- `/release` command — tag a release, update CHANGELOG, and push the tag
- `hooks/hooks.json` + `hooks/hooks-codex.json` — empty hook stubs required by plugin spec

### Fixed
- Renamed `git-repo-prettifier` → `repo-prettifier` across skill folder, symlinks, AGENTS.md, README.md
- `.agents/plugins/marketplace.json` — corrected `source.path` from `../../` to `./`, added `policy` block
- `.codex-plugin/plugin.json` — added missing `hooks` field

---

## [1.0.1] — 2026-05-06

### Added
- `docs/CHANGELOG.md` — changelog for this plugin bundle
- Orphan branch technique for squashing full history in `git-guard/references/core.md`

### Changed
- Added `version: 1.0.0` frontmatter to all commands (`changelog`, `commit`, `push`, `update-docs`, `wrap-up`) and skills (`git-guard`, `git-repo-prettifier`)
