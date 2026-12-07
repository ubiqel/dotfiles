# Port remaining cc-thingz pieces to OpenCode

## Overview

Port the remaining useful cc-thingz plugins to the global OpenCode config: `release-tools`, `thinking-tools` (dialectic, root-cause), and `workflow` (clarify, wrong). Add one read-only `analyst` subagent, six thin slash commands, and two bash test suites.

The goal is workflow parity where it earns its place, not full parity. Deliberately excluded: `skill-eval` (OpenCode advertises skills each step; no observed misses), PR review (`gh` workflow the user does not need), `ask-codex` (codex not installed), `writing-style` (overlaps global `AGENTS.md`), `git-review` (native Review view replaces it), and copy helpers (`wl-copy` is a one-liner).

## Context (from discovery)

- Dotfiles stow repo. Runtime config lives at `common/home/.config/opencode/`, linked to `~/.config/opencode`.
- Existing port pattern: skill holds the workflow, a thin command supplies `/name` and `$ARGUMENTS`, commands set `agent: build`, agents pin models, scripts use absolute `~/.config/opencode/...` paths.
- Existing agents: `implementer`, `reviewer`, `plan-review`, `learning`. No test directory exists yet.
- Upstream reference: `/tmp/opencode/cc-thingz` at `4dda38e`.
  - `plugins/release-tools/skills/new/` — 262-line SKILL.md and `detect-platform.sh`, `calc-version.sh`, `get-notes.sh`.
  - `plugins/thinking-tools/skills/dialectic/` — 84 lines, no scripts.
  - `plugins/thinking-tools/skills/root-cause-investigator/` — 117 lines plus `references/patterns.md`, `references/techniques.md`.
  - `plugins/workflow/skills/clarify/` — 214 lines; `wrong/` — 54 lines.
  - `tests/test-release-tools.sh` — 670 lines, stubs `gh`/`glab`/`tea`, no network.
  - `tests/test-planning-resolve-rules.sh` — 184 lines.
- Environment: `gh` authenticated and `jq` installed; `glab` and `tea` absent. The release test stubs all three, so the untested branches still run.
- Design decisions from the design dialogue: six commands; `analyst` at `opencode-go/deepseek-v4.1-flash#max`, read-only; release keeps all three forge branches; target commit added to the preview; no branch/upstream policy; tests under the config directory.

## Development Approach

- **testing approach**: Regular. Port each skill or script, then adapt and run its checks in the same task.
- Complete each task fully before moving to the next.
- Keep upstream wording where possible. Adapt only Claude Code primitives, paths, and names. Do not add behavior beyond the target commit preview and scoped trigger descriptions.
- Drop Claude Code-only skill frontmatter (`allowed-tools`, `argument-hint`). OpenCode skills keep `name` and `description` only.
- Every task ends with static checks or the relevant bash suite; a failing check blocks the next task.
- Markdown-only skills have no unit-test framework. Their tests are the static checks listed in each task: frontmatter, required workflow lines, no stale Claude references, command wiring.
- Update this plan when scope changes.

## Testing Strategy

- **Bash suites**: `tests/test-release-tools.sh` covers the three release scripts and the release skill text; `tests/test-resolve-rules.sh` covers the two-layer rules resolution. Both run from the repo and from the stow link because they resolve paths from their own directory.
- **Working directory**: run skill and command checks from `common/home/.config/opencode/`; run the test suites from the repo root with full paths (`bash common/home/.config/opencode/tests/...`).
- **Static checks** per skill/command: `rg` for required lines and for stale `CLAUDE_PLUGIN_ROOT`, `CLAUDE_PLUGIN_DATA`, `AskUserQuestion`, `EnterPlanMode`, `.claude/`, `plugins/release-tools`, and `skills/new` references; `bash -n` and `shellcheck` on scripts and test suites. ShellCheck 0.12.0 is installed; the upstream release scripts and both test suites already pass at the default severity.
- **Agent load check**: copy the config to a temp `XDG_CONFIG_HOME` and run `opencode debug agents --standalone`.
- No e2e tests. Release publish is a manual smoke test in a scratch repo with a stub forge CLI.

## Progress Tracking

- Mark completed items with `[x]` immediately when done.
- Add newly discovered tasks with ➕ prefix.
- Document blockers with ⚠️ prefix.
- Update the plan if implementation deviates from the original scope.

## Solution Overview

- Copy the three release scripts unchanged. Adapt the release skill to OpenCode: `question` instead of `AskUserQuestion`, absolute script paths, target commit in the preview, same tag/push/forge order.
- Port `last-tag` as a read-only skill: tags, commits since the last tag, table, optional drill-down.
- Add `analyst`, a neutral read-only subagent. `dialectic` runs two of them in parallel, waits for both, then verifies their citations in the main session.
- Port `root-cause` with its two reference files. Scope the description so it does not fire on every simple error.
- Port `clarify` and `wrong`, replacing plan mode with a handoff to `/planning/make` or `/brainstorm`. Neither skill edits code.
- Add one thin command per skill. `dialectic` is the only one that consumes `$ARGUMENTS`.
- Port the two test suites under `common/home/.config/opencode/tests/`.

## Technical Details

Release order, kept from upstream: clean-tree check → `git fetch origin --tags` → last tag and version bump → tag-exists check → notes → CHANGELOG commit → preview and confirmation → annotated tag → tag push → forge release → URL report.

- The preview adds one line: `Target commit: <short hash> <subject>`.
- A missing forge CLI aborts before the tag is created. A forge failure after the tag push is reported; only the forge call is retried, never the tag.
- `get-notes.sh` gets PRs and commits since the last tag, categorizes by conventional prefix, and dedupes. The skill dedupes PR entries against their commits.
- `dialectic`: two `analyst` subagents in one message; thesis and antithesis must cite `file:line`. If one fails, retry it once; if it fails again, report and stop without synthesis.
- `root-cause`: 5-Why chain with evidence at each level; no evidence means no chain. Proposes the root fix and prevention; separates immediate cause from root cause.
- `clarify`: expected vs actual, evidence, then one of misunderstanding / docs gap / real defect. Real defect hands off to `/planning/make`.
- `wrong`: restate the problem, find missing context, propose 2-3 fresh approaches with trade-offs, hand off.
- Test path resolution:

  ```bash
  SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
  OPENCODE_DIR="$(dirname "$SCRIPT_DIR")"
  ```

## What Goes Where

- **Implementation Steps** (`[ ]`): skill, command, agent, script, and test changes inside this repo.
- **Post-Completion** (no checkboxes): manual command smoke tests, stow verification, real release publish, and the decision to revisit `skill-eval` only if skill misses appear.

## Implementation Steps

### Task 1: Port the release workflow, scripts, command, and test

**Files:**
- Create: `common/home/.config/opencode/skills/release/scripts/detect-platform.sh`
- Create: `common/home/.config/opencode/skills/release/scripts/calc-version.sh`
- Create: `common/home/.config/opencode/skills/release/scripts/get-notes.sh`
- Create: `common/home/.config/opencode/skills/release/SKILL.md`
- Create: `common/home/.config/opencode/commands/release.md`
- Create: `common/home/.config/opencode/tests/test-release-tools.sh`

- [x] copy the three scripts from `/tmp/opencode/cc-thingz/plugins/release-tools/skills/new/scripts`; keep `set -e`, stderr diagnostics, and the GitHub/GitLab/Gitea branches; `chmod +x`
- [x] create `SKILL.md` from upstream with `name: release`, a trigger-rich description, and the ten-step workflow; replace `${CLAUDE_PLUGIN_ROOT}` with `~/.config/opencode/skills/release`; convert `AskUserQuestion` payloads to the `question` tool (`questions`, `multiple`)
- [x] add `Target commit: <short hash> <subject>` to the release preview
- [x] keep the annotated tag, tag push, and forge call in that order; keep the abort and retry-only-the-forge rules
- [x] create `commands/release.md` with `agent: build`, a description, and a body that loads the `release` skill with `$ARGUMENTS`
- [x] port `tests/test-release-tools.sh`; edit only the three path constants (`RELEASE_SCRIPTS_DIR`, `RELEASE_SKILL`, and the `REPO_ROOT` base); keep every stub and assertion
- [x] static checks: `bash -n` and `shellcheck` on the three scripts; `rg 'CLAUDE_PLUGIN_ROOT|CLAUDE_PLUGIN_DATA|AskUserQuestion|allowed-tools|argument-hint' skills/release commands/release.md` returns nothing; the skill contains the annotated tag, tag push, and forge release lines at line start
- [x] run `bash common/home/.config/opencode/tests/test-release-tools.sh`; all tests pass
- [x] run checks - must pass before Task 2

### Task 2: Add the last-tag skill and command

**Files:**
- Create: `common/home/.config/opencode/skills/last-tag/SKILL.md`
- Create: `common/home/.config/opencode/commands/last-tag.md`

- [x] create `SKILL.md` from upstream; keep `git fetch origin --tags`, `git describe --tags --abbrev=0`, the table format, single vs multiple author handling, and drill-down; convert `AskUserQuestion` to `question`
- [x] keep the skill read-only: no tag, commit, or file changes
- [x] create `commands/last-tag.md` with `agent: build`, a description, and a body that loads the `last-tag` skill
- [x] static checks: `rg 'AskUserQuestion|CLAUDE_|allowed-tools|argument-hint' skills/last-tag commands/last-tag.md` returns nothing; the skill contains `git fetch origin --tags` and `git describe`; the command loads the skill
- [x] run checks - must pass before Task 3

### Task 3: Add the analyst agent and dialectic workflow

**Files:**
- Create: `common/home/.config/opencode/agents/analyst.md`
- Create: `common/home/.config/opencode/skills/dialectic/SKILL.md`
- Create: `common/home/.config/opencode/commands/dialectic.md`

- [x] create `analyst.md`: `mode: subagent`, `model: opencode-go/deepseek-v4.1-flash#max`, edit denied, shell `ask` except read-only Git commands plus `rg`, `ls`, `find`; neutral prompt that cites `file:line`, separates fact from inference, and reports both supporting and contradicting evidence
- [x] create `SKILL.md` from upstream: `$ARGUMENTS` is the statement; ask with `question` if empty; spawn two `analyst` subagents in parallel (thesis and antithesis) in one message; wait for both before synthesis
- [x] add the failure rule: retry a failed side once, then report and stop without synthesis
- [x] require the main session to verify the cited evidence against the real files before presenting the verdict
- [x] create `commands/dialectic.md` with `agent: build` and a body that loads the skill with `$ARGUMENTS`
- [x] static checks: `rg 'mode: subagent|deepseek-v4.1-flash#max|effect: deny' agents/analyst.md`; `rg 'file:line|parallel|thesis|antithesis' skills/dialectic/SKILL.md`; `rg 'AskUserQuestion|CLAUDE_|allowed-tools|argument-hint' agents/analyst.md skills/dialectic commands/dialectic.md` returns nothing; the command loads the skill
- [x] run checks - must pass before Task 4

### Task 4: Add the root-cause skill and references

**Files:**
- Create: `common/home/.config/opencode/skills/root-cause/SKILL.md`
- Create: `common/home/.config/opencode/skills/root-cause/references/patterns.md`
- Create: `common/home/.config/opencode/skills/root-cause/references/techniques.md`
- Create: `common/home/.config/opencode/commands/root-cause.md`

- [x] copy both reference files unchanged from `plugins/thinking-tools/skills/root-cause-investigator/references/`
- [x] create `SKILL.md` with `name: root-cause` and a scoped description: explicit "root cause" / "5 why", or after two failed fix attempts; not every error
- [x] keep the 5-Why chain, evidence requirement, immediate-cause vs root-cause split, root fix plus prevention, and the no-evidence rule
- [x] create `commands/root-cause.md` with `agent: build` and a body that loads the skill
- [x] static checks: `rg 'Why #5|root cause|references/patterns.md|references/techniques.md' skills/root-cause/SKILL.md`; `rg 'AskUserQuestion|CLAUDE_|allowed-tools|argument-hint' skills/root-cause commands/root-cause.md` returns nothing; the command loads the skill
- [x] run checks - must pass before Task 5

### Task 5: Add the clarify skill and command

**Files:**
- Create: `common/home/.config/opencode/skills/clarify/SKILL.md`
- Create: `common/home/.config/opencode/commands/clarify.md`

- [x] create `SKILL.md` from upstream; convert `AskUserQuestion` to `question`, `EnterPlanMode` to a handoff to `/planning/make`, and `CLAUDE.md` to `AGENTS.md`
- [x] keep the core flow: expected vs actual, investigate with evidence, classify as misunderstanding / docs gap / real defect; a real defect is not fixed inside the skill
- [x] keep the trigger description focused on confusion phrases
- [x] create `commands/clarify.md` with `agent: build` and a body that loads the skill
- [x] static checks: `rg 'AskUserQuestion|EnterPlanMode|CLAUDE.md|CLAUDE_|allowed-tools|argument-hint' skills/clarify commands/clarify.md` returns nothing; `rg '/planning/make' skills/clarify/SKILL.md` matches; the command loads the skill
- [x] run checks - must pass before Task 6

### Task 6: Add the wrong skill and command

**Files:**
- Create: `common/home/.config/opencode/skills/wrong/SKILL.md`
- Create: `common/home/.config/opencode/commands/wrong.md`

- [x] create `SKILL.md` from upstream; convert `AskUserQuestion` to `question` and plan mode to a handoff to `/brainstorm` or `/planning/make`
- [x] keep the flow: restate the problem, identify missing context, propose 2-3 fresh approaches with trade-offs and a recommendation
- [x] create `commands/wrong.md` with `agent: build` and a body that loads the skill
- [x] static checks: `rg 'AskUserQuestion|EnterPlanMode|CLAUDE_|allowed-tools|argument-hint' skills/wrong commands/wrong.md` returns nothing; `rg '/brainstorm|/planning/make' skills/wrong/SKILL.md` matches; the command loads the skill
- [x] run checks - must pass before Task 7

### Task 7: Port the resolve-rules test suite

**Files:**
- Create: `common/home/.config/opencode/tests/test-resolve-rules.sh`

- [x] adapt `tests/test-planning-resolve-rules.sh`: path to `scripts/resolve-rules.sh`; `.claude` → `.opencode`; drop the `CLAUDE_PLUGIN_DATA` env-fallback cases; keep temp-dir safety, assertions, and exit-code checks
- [x] cover: no files, project only, user only, both present (project wins), empty project file falls through to user, empty user file (new case, no upstream equivalent), missing filename, and exit code 0 in every case
- [x] static checks: `bash -n` and `shellcheck` on `tests/test-resolve-rules.sh`; `rg 'CLAUDE|\.claude' tests/test-resolve-rules.sh` returns nothing
- [x] run `bash common/home/.config/opencode/tests/test-resolve-rules.sh`; all tests pass
- [x] run checks - must pass before Task 8

### Task 8: Verify acceptance criteria

- [x] run `bash common/home/.config/opencode/tests/test-release-tools.sh` and `bash common/home/.config/opencode/tests/test-resolve-rules.sh`; both pass
- [x] run `bash -n` and `shellcheck` on every shell script under `common/home/.config/opencode/`; expect zero findings
- [x] copy the config to a temp `XDG_CONFIG_HOME` and run `XDG_CONFIG_HOME="$tmp" opencode debug agents --standalone`; `analyst` is present with `deepseek-v4.1-flash#max`; existing agents are unchanged
- [x] confirm the six commands and six skills exist: `release`, `last-tag`, `dialectic`, `root-cause`, `clarify`, `wrong`
- [x] run `rg 'CLAUDE_PLUGIN_ROOT|CLAUDE_PLUGIN_DATA|AskUserQuestion|EnterPlanMode|allowed-tools|argument-hint|\.claude/|plugins/release-tools|skills/new' common/home/.config/opencode/`; expect no matches
- [x] confirm no excluded pieces were added: no `plugins/skill-eval.ts`, no `review` skill, no `ask-codex`, no `writing-style`, no `git-review`, no copy skills
- [x] dry-read every changed skill and command; check step order, boundaries, unresolved placeholders, and OpenCode tool names
- [x] run `git status --porcelain`; confirm only intended files changed
- [x] remove the temporary config copy
- [x] run checks - must pass before Task 9

### Task 9: Update documentation and move the plan

**Files:**
- Modify: `common/home/.config/AGENTS.md`

- [x] add the new commands to the OpenCode workflow line: `/release`, `/last-tag`, `/dialectic`, `/root-cause`, `/clarify`, `/wrong`
- [x] confirm no README update is needed in this dotfiles repo
- [x] move this plan to `docs/plans/completed/`
- [x] run the final static checks after the move

## Post-Completion

*Manual actions. No checkboxes.*

**Manual smoke tests**:
- Start a new build session. Confirm the six commands appear in the command list.
- In a scratch git repo with a tagged history, run `/last-tag`: table, author handling, drill-down.
- In a scratch repo with a stub `gh` on `PATH`, run `/release hotfix` through the preview and confirmation. Do not publish to a real forge during the port.
- Run `/dialectic <claim>` in this repo; confirm both analyst subagents run, both cite `file:line`, and the verification step catches a false citation.
- Seed a small bug and run `/root-cause`; confirm it asks for evidence instead of inventing a chain.
- Trigger `/clarify` with a confused statement and `/wrong` with "this isn't working"; confirm both hand off instead of editing code.

**External/system updates**:
- Stow the updated config into `~` and confirm `~/.config/opencode` links the new directories.
- Observe skill activation for a few sessions. Revisit `skill-eval` only if the build agent misses relevant skills.
- Publish a real release only from a real project, never from this dotfiles repo.
