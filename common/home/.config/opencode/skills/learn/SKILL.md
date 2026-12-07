---
name: learn
description: "Capture durable project knowledge from this session into the project AGENTS.md, or AGENTS.local.md when it already exists and is gitignored. Use only on explicit triggers: 'learn', 'save knowledge', 'capture learnings', 'update AGENTS.md'. Never run automatically at the end of a session."
---

# learn

Review this session and write reusable project knowledge to the project memory file.

## Analysis

Include:

- Architecture and structure discovered while navigating the project.
- Conventions seen across more than one file or command.
- Integration, configuration, build, test, and deployment patterns.
- Operational knowledge: debug commands, log locations, environment quirks.
- Security and performance patterns.

Exclude:

- The specific fix or feature implemented in this session.
- Temporary workarounds.
- TODO items.
- One-off code changes.
- The history of the change.

Ask for each discovery: will this help understand the project in 6 months? Is it a pattern that appears more than once? Would it speed up future work or save debugging time?

## Destinations

Read the project `AGENTS.md`, `AGENTS.local.md` if present, and the global `~/.config/opencode/AGENTS.md`. Before applying the routing rules below, scan the project `AGENTS.md`, `AGENTS.local.md` when present, any project instruction files named in `opencode.json` or `.opencode/opencode.json`, and the global `~/.config/opencode/AGENTS.md` for documented memory-placement guidance: a decision tree, a triage command, or destinations beyond `AGENTS.md` and `AGENTS.local.md`. If such guidance exists, defer to it: follow the documented workflow or place each discovery according to its rules. The destination rules below apply only when no such guidance is found.

Default destination: project `AGENTS.md`. It is committed and shared with the team.

`AGENTS.local.md` is the destination only when all conditions hold:

1. `AGENTS.local.md` already exists in the project root.
2. `git check-ignore -q AGENTS.local.md` passes and exits 0.
3. The discovery itself is per-developer or per-checkout state, not a team-wide convention that merely mentions a personal path. Examples: a tool-loading workaround that depends on this developer's runtime, a personal alias, a per-checkout environment override. Counter-example: "credentials live in `~/.aws/credentials`" mentions a user-home path but describes a team-wide convention, so it belongs in project `AGENTS.md`.

If the local file exists but is not ignored, do not write it. Report the problem and offer project `AGENTS.md` instead.

Never write the global `~/.config/opencode/AGENTS.md`. Read it only to avoid duplicating cross-project knowledge.

Default for ambiguous cases: project `AGENTS.md`. Leaking personal state into a committed file is visible; hiding project knowledge in a gitignored file is a silent error.

## Workflow

### 1. Check existing memory

Read `AGENTS.md`, `AGENTS.local.md` if present, and `~/.config/opencode/AGENTS.md`. Do not duplicate what they already say.

### 2. Early exit

If the session produced no new reusable knowledge, report "no new strategic knowledge to capture" and stop. Do not ask a question.

### 3. Classify

Assign each discovery to `AGENTS.md` or `AGENTS.local.md` with the rules above and tag it with the inferred destination.

### 4. Select

Present the discoveries, each tagged with its inferred destination (`→ project AGENTS.md` or `→ AGENTS.local.md`). Then ask with the `question` tool. Offer All, each item labeled with its destination, and None. More than three discoveries get several questions. Every discovery is offered, none dropped to fit. A typed custom answer selects which discoveries to save; it does not redirect a destination. To change a routing decision, the user edits the destination file or re-invokes the skill with explicit instructions.

### 5. Write

Append the selected discoveries under a fitting heading. Match the file's existing style. Never rewrite unrelated content.

## Boundaries

- Never edit code, tests, plans, or backlog items. This skill writes only memory files. The defaults are `AGENTS.md` and a valid `AGENTS.local.md`; documented placement guidance can name other destinations.
- No auto-commit. Stage nothing and commit nothing; show the changed file and let the user commit.
- Never write the global `~/.config/opencode/AGENTS.md`.
