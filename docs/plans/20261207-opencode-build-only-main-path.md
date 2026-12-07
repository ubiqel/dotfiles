# Simplify OpenCode main path to build-only and add learn/backlog/research

## Overview

- The current main path uses four primary agents: `brainstorm`, `planner`, `executor`, `builder`. Each switch changes the system prompt and invalidates the provider prompt cache. Brainstorm → planner already causes one expensive miss; exec adds another.
- Replace all four with one `build` session. Commands and skills carry the mode instructions. Move the unique agent rules into the skills and commands.
- Use the same shape as cc-thingz where it fits:
  - `brainstorm`, `exec`, `learn`, and `backlog` are skills plus thin commands.
  - `make` is a command only.
  - `exec-fast` stays a local skill plus a thin command.
  - `research` is a new command only.
- Restore cc-thingz behavior lost in the agent adaptation: brainstorm next-step menu, full custom-rules management, interactive plan review through OpenCode's review comments, and same-session interactive implementation.
- Add three workflows: `/learn`, `/backlog`, `/research`.
- Keep the `learning` teaching agent and all subagents: `implementer`, `reviewer`, `plan-review`.
- No new primary agents. Static checks only, per user decision.

## Context (from discovery)

- Config root: `common/home/.config/opencode/`, stowed to `~/.config/opencode/`.
- Current primary agents: `agents/brainstorm.md`, `agents/planner.md`, `agents/executor.md`, `agents/builder.md`, `agents/learning.md`.
- Current subagents: `agents/implementer.md`, `agents/reviewer.md`, `agents/plan-review.md`.
- Current commands: `commands/brainstorm.md`, `commands/planning/make.md`, `commands/planning/exec.md`, `commands/planning/exec-fast.md`.
- Current skills: `skills/exec/SKILL.md`, `skills/exec-fast/SKILL.md`.
- Global config: `common/home/.config/opencode/opencode.json`.
- Global instructions: `common/home/.config/AGENTS.md`; `common/home/.config/opencode/AGENTS.md` is a symlink to it.
- Upstream reference: `/tmp/opencode/cc-thingz` at `4dda38e` (2026-11-18). Relevant files: `plugins/brainstorm/skills/brainstorm/SKILL.md`, `plugins/planning/commands/make.md`, `plugins/planning/skills/exec/SKILL.md`, `plugins/planning/agents/plan-review.md`, `plugins/workflow/skills/learn/SKILL.md`, `plugins/workflow/skills/backlog/SKILL.md`.
- Current model split: build `deepseek-v4.1-flash#max`; implementer `deepseek-v4.1-flash#high`; reviewer `deepseek-v4.1-flash#max`; plan-review `glm-5.3#high`; general `deepseek-v4.1-flash#high`. Keep this split.
- Current `detect-branch.sh` checks the local branch list before the remote branch list. It can pick a stale local `master` over a remote `main`. Backlog needs the upstream remote-first order.
- OpenCode has a Review view with line comments in the GUI review plugin; the TUI diff viewer documents a reviewed state and `/diff`. Use the native review comments where available, with an editor-diff fallback.
- `revdiff` and `codex` are not installed.
- No unit-test framework in this dotfiles repo. The user selected static checks only. No new test script.

## Development Approach

- **testing approach**: Static checks only. The user selected this. No new test script and no unit tests.
- Every task ends with static checks: grep, `python3 -m json.tool`, `bash -n`, and a dry-read of the changed skill, command, or config. The aggregate `opencode debug` checks run in Task 9 against a temporary copied config; the live config is not stowed during implementation.
- Complete each task fully before moving to the next.
- Make small, focused changes.
- Update this plan file when scope changes. Mark checkboxes immediately.
- OpenCode reloads config, commands, and skills automatically. Do not restart the service.
- New skill and command files need a stow run after merge. Verify the `~/.config/opencode/skills/` and `~/.config/opencode/commands/` symlinks.

## Testing Strategy

- **No unit tests**: this repo has no test framework and the user selected static checks only.
- **Static checks**:
  - `opencode debug agents --standalone` — primary and subagent listing, models. Task 9 runs this against a temporary copied config via `XDG_CONFIG_HOME`, before stow.
  - `opencode debug config --standalone` — `default_agent`, `instructions`, agent model. Same temporary-config method.
  - `python3 -m json.tool common/home/.config/opencode/opencode.json` — JSON validity.
  - `bash -n` on changed shell scripts.
  - `rg` for deleted agent names, stale references, and required workflow strings.
  - Dry-read every changed skill, command, and config file for step order, boundaries, and unresolved placeholders.
  - `git status --porcelain` — only intended files changed.
- **Manual smoke tests** live in Post-Completion: brainstorm, make, exec, exec-fast, learn, backlog, research, native review comments, cache check, stow check.
- **Prompt-level boundaries** cannot be verified statically. The read-only planning boundary and the orchestrator boundary are checked by the Post-Completion smoke runs.
- **Cache check**: start a build session, run `/brainstorm` then `/planning/make`, confirm the session agent and model do not change.

## Progress Tracking

- Mark completed items with `[x]` immediately when done.
- Add newly discovered tasks with `➕`.
- Document blockers with `⚠️`.
- Update the plan if implementation deviates from scope.
- Keep the plan in sync with actual work.

## Solution Overview

- One main agent: `build`. All main-path and meta-work commands set `agent: build` and no command-level model. The build model is pinned once in `opencode.json`.
- Delete the four main-path primary agents. Move their unique rules:
  - brainstorm process and rules management → `skills/brainstorm/SKILL.md`; thin `commands/brainstorm.md`
  - planner lifecycle and approval gate → `commands/planning/make.md`
  - executor orchestration boundary → `commands/planning/exec.md` and `skills/exec/SKILL.md`
  - builder single-implementer boundary → `commands/planning/exec-fast.md` and `skills/exec-fast/SKILL.md`
- Add workflows in the same shape as cc-thingz:
  - `skills/learn/SKILL.md` + thin `commands/learn.md`
  - `skills/backlog/SKILL.md` + thin `commands/backlog.md`
  - `commands/research.md` only
- Keep the existing `exec` and `exec-fast` skills. Their commands stay thin.
- Restore the lost main-path behavior:
  - Brainstorm next-step menu: Write plan / Implement now / Done.
  - Interactive plan review: OpenCode Review view comments, with an editor-diff fallback.
  - Interactive implementation in the same build session.
- Keep the model split and all subagents. Keep `learning` as a separate teaching mode.
- Harden `detect-branch.sh` to remote-first order and reuse it in backlog.

## Technical Details

### Skills vs commands

- Upstream skill workflows: `brainstorm`, `exec`, `learn`, `backlog`. Port them as skills plus thin commands.
- Upstream command: `make`. Keep it as a command; the method stays in `commands/planning/make.md`.
- `exec-fast` is a local skill; keep the skill plus thin command.
- `research` is new and explicit; keep it as a command only. No auto-activation.
- Why skills: they match cc-thingz, their descriptions let the model activate the workflow from trigger phrases, and one skill body serves the command and any direct activation. The earlier reason to fold the brainstorm skill into its agent was to prevent other agents from bypassing the read-only brainstorm agent. Build-only removes that agent, so the reason is gone.
- All skills run on the current agent. The commands set `agent: build`. Skills cannot change permissions; the boundaries are prompt-level and checked by the smoke tests.

### Command frontmatter

- `commands/brainstorm.md`, `commands/planning/make.md`, `commands/planning/exec.md`, `commands/planning/exec-fast.md`, `commands/learn.md`, `commands/backlog.md`, `commands/research.md` use:
  ```yaml
  description: ...
  agent: build
  ```
- No command sets `model`. The session uses the build model pin.
- Thin commands load their skill:
  - `commands/brainstorm.md`: "Load the `brainstorm` skill and start the design dialogue for $ARGUMENTS."
  - `commands/learn.md`: "Load the `learn` skill and capture durable project knowledge from this session."
  - `commands/backlog.md`: "Load the `backlog` skill. Arguments: $ARGUMENTS."
- `commands/planning/exec.md` and `commands/planning/exec-fast.md` keep their existing "Load the `exec` / `exec-fast` skill" bodies.
- `commands/planning/make.md` and `commands/research.md` hold their full workflows.

### Config

`common/home/.config/opencode/opencode.json`:

```json
{
  "default_agent": "build",
  "instructions": ["AGENTS.local.md"],
  "agents": {
    "build": {
      "model": "opencode-go/deepseek-v4.1-flash#max"
    },
    "general": {
      "model": "opencode-go/deepseek-v4.1-flash#high"
    }
  }
}
```

- Keep all existing unrelated settings: `session`, `compaction`, `worktree`, `watcher`, `permissions`, `mcp`.
- `AGENTS.local.md` is a relative instruction path. OpenCode resolves it per project and skips it when missing. A project opts in by creating the file and gitignoring it.

### Interactive plan review

`commands/planning/make.md` adds an `Interactive review` option:

1. Stage the new plan so it appears in OpenCode's Review view: `git add docs/plans/<file>`. Use the All or Uncommitted scope.
2. Tell the user to open the Review view, add line comments to the plan, and send the comments.
3. Wait for the user's message. Treat each line comment as a requested change.
4. Revise the plan file. Re-stage it.
5. Ask for another review. Repeat until the user says the plan is clean or sends no comments.
6. Do not commit during the review loop. The Implement option commits the plan.
7. Fallback when the current client has no line-comment Review view: copy the plan to `/tmp/opencode/plan-review-<name>.md`; ask the user to edit the real plan in `$EDITOR`; wait; run `diff -u`; revise; repeat from the copy step.
8. No overlay script, no `revdiff`, no `plan-annotate.py`.

### Backlog

- Git only. Outside a Git repository, say so and stop. Do not improvise another VCS.
- Store: `docs/backlog/<slug>.md`, one file per item.
- Frontmatter: `worth: yes | later | no`, optional `where: path:line`, `added: YYYY-MM-DD`.
- H1 title; free body. A `later` item names the unknown; a `no` item records the rejection reason.
- Lifecycle: `git rm` in the commit that lands the fix. No checkbox. No status.
- Modes: no argument lists; `<slug>` handles one item; `--all` walks every item.
- Branch guard: `bash ~/.config/opencode/skills/exec/scripts/detect-branch.sh`.
- Never auto-commit. Stage exact paths. Check `git diff --cached --name-only` before offering a commit.
- Fix inline: tests, formatters, linters, `git rm` in the same commit.

### Learn

- Default destination: project `AGENTS.md`.
- `AGENTS.local.md` only when it already exists and `git check-ignore -q AGENTS.local.md` passes.
- If the local file is not ignored, do not write it. Report and offer project `AGENTS.md`.
- Never write the global `~/.config/opencode/AGENTS.md`.
- Never edit code, tests, plans, or backlog.
- Granular selection: All / individual items / None. More than three discoveries get several questions.
- No auto-commit.

### Research

- Output: `docs/<topic>.md`. No `docs/research/` directory.
- Scratch: `/tmp/opencode/research/<slug>/`.
- Existing doc: ask before overwrite or update.
- Format: title, question, context, findings/options, recommendation, open questions, sources, date.
- No repo code, test, plan, backlog, or `AGENTS.md` edits.
- No auto-commit.
- Follow-up work points to `/planning/make` or `/backlog`.

### detect-branch.sh

Order:

1. `git symbolic-ref refs/remotes/origin/HEAD`.
2. Remote refs: `master`, `main`, `trunk`.
3. Local refs: `master`, `main`, `trunk`, `develop`.
4. `git remote show origin`.
5. Fallback `main`.

This fixes the stale-local-`master` case and benefits exec.

## What Goes Where

- **Implementation Steps** (`[ ]`): code, skill, command, config, and validation changes inside this repo.
- **Post-Completion** (no checkboxes): manual smoke runs, cache check, stow in the main tree, and backlog filing for optional cc-thingz features.

## Implementation Steps

### Task 1: Replace the brainstorm agent with a skill and thin command

**Files:**
- Delete: `common/home/.config/opencode/agents/brainstorm.md`
- Create: `common/home/.config/opencode/skills/brainstorm/SKILL.md`
- Modify: `common/home/.config/opencode/commands/brainstorm.md`
- Modify: `common/home/.config/opencode/opencode.json`

- [ ] create `skills/brainstorm/SKILL.md` with `name: brainstorm`, a trigger-rich description, and the full process moved from `agents/brainstorm.md`
- [ ] add the read-only boundary: no code or plan edits during the dialogue; one question at a time; YAGNI; validate the design section by section
- [ ] add the full custom-rules loading and management block for `.opencode/brainstorm-rules.md` and `~/.config/opencode/brainstorm-rules.md`
- [ ] add the next-step menu: Write plan / Implement now / Done. Write plan tells the user to run `/planning/make` with context; Implement now continues in this session; Done stops
- [ ] add the `git status --porcelain` check before implementation and report files outside `docs/plans/`
- [ ] replace `commands/brainstorm.md` with a thin `agent: build` command that loads the skill and passes `$ARGUMENTS`
- [ ] add `agents.build.model` = `opencode-go/deepseek-v4.1-flash#max` to `opencode.json`; keep the other settings
- [ ] delete `agents/brainstorm.md`
- [ ] static checks: `rg 'agent: brainstorm' common/home/.config/opencode/` returns nothing; the skill file exists with `name: brainstorm`; the command contains `agent: build` and `Load the \`brainstorm\` skill`; `python3 -m json.tool common/home/.config/opencode/opencode.json` passes; `rg 'deepseek-v4.1-flash#max' common/home/.config/opencode/opencode.json` matches; dry-read both
- [ ] run checks - must pass before Task 2

### Task 2: Convert make to build-only and use native review comments

**Files:**
- Delete: `common/home/.config/opencode/agents/planner.md`
- Modify: `common/home/.config/opencode/commands/planning/make.md`

- [ ] change the command frontmatter from `agent: planner` to `agent: build`
- [ ] add the planning boundary and plan lifecycle: edit only `docs/plans/**`; never implement code while planning; live plans at the root; completed plans move during exec; checkboxes are the only state; no index or status field
- [ ] add the `Interactive review` option with the native Review-view comment loop from Technical Details
- [ ] keep the editor-diff fallback for clients without line comments
- [ ] keep `Auto review`; update the `Implement` menu so Interactive continues in this session, and Autonomous/Fast tell the user to run the matching command
- [ ] remove the switch-to-build instruction (the old line has backticks around `build`) and `The planner cannot edit code`
- [ ] add the `git status --porcelain` check after plan creation and report files outside `docs/plans/`
- [ ] delete `agents/planner.md`
- [ ] static checks: `rg 'agent: planner' common/home/.config/opencode/` returns nothing; `rg 'OpenCode Review|Review view' common/home/.config/opencode/commands/planning/make.md` finds the native loop; `rg 'switch to the' common/home/.config/opencode/commands/planning/make.md` returns nothing; `rg 'planner cannot edit code' common/home/.config/opencode/commands/planning/make.md` returns nothing; dry-read the command
- [ ] run checks - must pass before Task 3

### Task 3: Convert exec and exec-fast to build-only

**Files:**
- Delete: `common/home/.config/opencode/agents/executor.md`
- Delete: `common/home/.config/opencode/agents/builder.md`
- Modify: `common/home/.config/opencode/commands/planning/exec.md`
- Modify: `common/home/.config/opencode/commands/planning/exec-fast.md`
- Modify: `common/home/.config/opencode/skills/exec/SKILL.md`
- Modify: `common/home/.config/opencode/skills/exec-fast/SKILL.md`

- [ ] `commands/planning/exec.md`: `agent: build`; add the orchestrator boundary: never edit code; one `implementer` per task; `reviewer` for reviews; verify by plan checkboxes and lint/test runs; never read code to debug; report decisions and deviations
- [ ] `commands/planning/exec-fast.md`: `agent: build`; add the single-implementer boundary: write code, tests, and plan checkboxes yourself; no task subagents; only `reviewer` in the optional review; validate before every commit; no push or deploy; stop on repeated task failure
- [ ] `skills/exec/SKILL.md`: confirm or add the same orchestrator rules in Key rules; remove stale agent references
- [ ] `skills/exec-fast/SKILL.md`: confirm or add the same single-implementer rules in Key rules; remove stale agent references
- [ ] delete `agents/executor.md` and `agents/builder.md`
- [ ] static checks: `rg 'agent: executor|agent: builder' common/home/.config/opencode/` returns nothing; dry-read both commands and skills. The aggregate debug check is Task 9.
- [ ] run checks - must pass before Task 4

### Task 4: Update OpenCode default agent and global workflow note

**Files:**
- Modify: `common/home/.config/opencode/opencode.json`
- Modify: `common/home/.config/AGENTS.md`

- [ ] add `default_agent: build`
- [ ] add `instructions: ["AGENTS.local.md"]`; keep `agents.build.model` and `agents.general.model`
- [ ] add a short OpenCode workflow section to `common/home/.config/AGENTS.md`: main agent is build; skills and commands carry the mode; do not switch primary agents mid-session; meta workflows run on build
- [ ] validate JSON with `python3 -m json.tool`; dry-read the changed files. The aggregate debug check is Task 9.
- [ ] run checks - must pass before Task 5

### Task 5: Harden detect-branch.sh

**Files:**
- Modify: `common/home/.config/opencode/skills/exec/scripts/detect-branch.sh`

- [ ] implement the remote-first order from Technical Details
- [ ] keep `develop` as a local fallback after `master`, `main`, and `trunk`
- [ ] keep the final `main` fallback
- [ ] static checks: `bash -n`; manual temp-repo checks for origin/HEAD, stale local master vs remote main, local main only, and no-git fallback
- [ ] run checks - must pass before Task 6

### Task 6: Add the learn skill and command

**Files:**
- Create: `common/home/.config/opencode/skills/learn/SKILL.md`
- Create: `common/home/.config/opencode/commands/learn.md`

- [ ] create `skills/learn/SKILL.md` with `name: learn`, a description limited to explicit triggers (`learn`, `save knowledge`, `capture learnings`; no automatic end-of-session trigger), and the analysis rules: include reusable project knowledge; exclude the specific fix, temporary workarounds, TODOs, and one-off changes
- [ ] add the destination rules: read project `AGENTS.md`, `AGENTS.local.md` if present, and global `~/.config/opencode/AGENTS.md`; defer to documented memory-placement guidance
- [ ] implement the two-tier destination: project `AGENTS.md` by default; `AGENTS.local.md` only when it exists and `git check-ignore -q AGENTS.local.md` passes; refuse otherwise
- [ ] implement early exit, granular selection (All / items / None), no auto-commit, and no code, plan, or backlog edits
- [ ] create `commands/learn.md` with `agent: build` and a body that loads the `learn` skill
- [ ] static checks: `rg 'git check-ignore -q AGENTS.local.md'`, `rg 'Default destination: project'`, and `rg 'No auto-commit'` in `skills/learn/SKILL.md`; `rg 'Load the \`learn\` skill'` in `commands/learn.md`; dry-read both
- [ ] run checks - must pass before Task 7

### Task 7: Add the backlog skill and command

**Files:**
- Create: `common/home/.config/opencode/skills/backlog/SKILL.md`
- Create: `common/home/.config/opencode/commands/backlog.md`

- [ ] create `skills/backlog/SKILL.md` with `name: backlog`, a trigger-rich description, the store path, item format, and `git rm` lifecycle
- [ ] implement the list, slug, and `--all` flows with briefing, `where` verification, ordering, and stale-item reporting
- [ ] implement the append flow: offer, branch guard through `detect-branch.sh`, dedupe, create the directory only after the branch check, staged-index check, exact-path staging, commit-and-push offer, and no auto-commit
- [ ] implement the inline fix flow: tests, formatters, linters, `git rm` in the same commit, and commit only with user authorization
- [ ] add the Git-only refusal: outside a Git repository, say so and stop; do not improvise another VCS
- [ ] add the hard rules: no PR or issue posting, no auto-commit, no unrelated commit, no fix without asking, prefer delete to demote
- [ ] create `commands/backlog.md` with `agent: build` and a body that loads the `backlog` skill with `$ARGUMENTS`
- [ ] static checks: `rg 'Git only'`, `rg 'git diff --cached --name-only'`, `rg 'detect-branch.sh'`, and `rg -- '--all'` in `skills/backlog/SKILL.md`; `rg 'Load the \`backlog\` skill'` in `commands/backlog.md`; dry-read both
- [ ] run checks - must pass before Task 8

### Task 8: Add the research command

**Files:**
- Create: `common/home/.config/opencode/commands/research.md`

- [ ] create the command with `agent: build`, a description, and output `docs/<topic>.md`; no `docs/research/` directory
- [ ] add scope questions, evidence gathering, `/tmp/opencode/research/<slug>/` scratch, citations, and the document format from Technical Details
- [ ] enforce no repo code, test, plan, backlog, or `AGENTS.md` edits; ask before overwriting an existing doc; no auto-commit
- [ ] add the follow-up handoff to `/planning/make` or `/backlog`
- [ ] static checks: `rg 'docs/<topic>.md'`, `rg '/tmp/opencode/research/'`, and `rg 'Do not edit code'` in `commands/research.md`; confirm `skills/research` does not exist; dry-read the command
- [ ] run checks - must pass before Task 9

### Task 9: Verify acceptance criteria

- [ ] confirm the skills exist with valid frontmatter: `skills/brainstorm/SKILL.md`, `skills/learn/SKILL.md`, `skills/backlog/SKILL.md`, `skills/exec/SKILL.md`, `skills/exec-fast/SKILL.md`; `skills/research` does not exist
- [ ] confirm the thin commands load their skills: `commands/brainstorm.md` → `brainstorm`, `commands/learn.md` → `learn`, `commands/backlog.md` → `backlog`, `commands/planning/exec.md` → `exec`, `commands/planning/exec-fast.md` → `exec-fast`
- [ ] build a temporary config copy: `tmp=$(mktemp -d); cp -a common/home/.config/opencode "$tmp/opencode"; cp common/home/.config/AGENTS.md "$tmp/AGENTS.md"`
- [ ] run `XDG_CONFIG_HOME="$tmp" opencode debug agents --standalone`; `brainstorm`, `planner`, `executor`, and `builder` are absent; non-hidden primaries are `build`, `plan`, and `learning`; hidden maintenance primaries may exist; `implementer`, `reviewer`, and `plan-review` are present with the agreed models
- [ ] run `XDG_CONFIG_HOME="$tmp" opencode debug config --standalone`; `default_agent` is `build`, `instructions` contains `AGENTS.local.md`, and `agents.build.model` is `opencode-go/deepseek-v4.1-flash#max`
- [ ] run `rg 'agent: brainstorm|agent: planner|agent: executor|agent: builder'` under `common/home/.config/opencode/`; expect no matches
- [ ] run `rg 'agents/(brainstorm|planner|executor|builder)'` under `common/home/.config/opencode/`; expect no matches
- [ ] run `bash -n` on every changed shell script and `python3 -m json.tool` on `opencode.json`
- [ ] dry-read every changed skill and command; check step order, boundaries, no unresolved placeholders, and no `switch to build` text
- [ ] run `git status --porcelain`; confirm only intended files changed
- [ ] remove the temporary config copy
- [ ] run checks - must pass before Task 10

### Task 10: Update documentation and move the plan

- [ ] verify the global `AGENTS.md` workflow section is accurate
- [ ] confirm no README update is needed in this dotfiles repo
- [ ] move this plan to `docs/plans/completed/`
- [ ] run the final static checks after the move

## Post-Completion

*Manual smoke tests and external actions. No checkboxes.*

**Manual smoke tests** (run after merge, in a temp repo where noted):

- Start a new build session. Run `/brainstorm` → `/planning/make`. Confirm:
  - the session stays on `build` and the model does not change;
  - the brainstorm skill loads and makes no code edits;
  - the planning command makes no code edits;
  - the native Review-view comment loop works; if not, the editor-diff fallback works;
  - Interactive implementation continues in the same session.
- Confirm the `brainstorm`, `learn`, and `backlog` skills auto-activate from their explicit trigger phrases in a build session. `learn` must not fire on its own at session end.
- Run `/planning/exec` on a tiny temp plan. Confirm the orchestrator spawns one `implementer` per task, never edits code, runs the review phases, finalizes, prints stats, and moves the plan.
- Run `/planning/exec-fast` on a tiny temp plan. Confirm one implementer, no task subagents, and the optional reviewer pass.
- Run `/learn` in a temp repo with `AGENTS.md` and a gitignored `AGENTS.local.md`. Confirm selected writes land in the right file. Repeat with a non-ignored `AGENTS.local.md`; confirm the command refuses the local write.
- Run `/backlog` in a temp repo: add an item, list it, open it by slug, run `--all`. Confirm frontmatter, `where` verification, dedupe, branch guard, staged-index check, and `git rm` lifecycle.
- Run `/research` in a temp repo. Confirm the doc lands at `docs/<topic>.md`, scratch files land in `/tmp/opencode/research/<slug>/`, and no code is edited.
- Cache check: compare the session agent and model before and after `/brainstorm` → `/planning/make`. They must stay on `build` and the same model.

**Stow:** run the dotfiles stow flow in the main tree after merge. Confirm the new skill and command symlinks exist. Then run `opencode debug agents --standalone` and `opencode debug config --standalone` against the live config; the values must match the Task 9 temporary-config checks. The running server auto-reloads config, but `--standalone` makes this check independent of that behavior.

**Backlog filing:** after merge, from the default branch, file the optional cc-thingz features as backlog items: `clarify`, `wrong`, clipboard helpers, thinking tools, PR/review/release skills, overlay-based interactive review, external GLM review, and config knobs.

**Deferred:** keep the `learning` agent for now. Folding it into a `/teach` command is a separate simplification.
