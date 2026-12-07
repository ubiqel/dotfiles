---
name: brainstorm
description: "Collaborative design dialogue before planning or implementation. Use when the user says 'brainstorm', 'let's brainstorm', 'think through', 'help me design', 'explore options for', or asks for a deep analysis of a feature or architectural decision. Turns an unsettled idea into a validated design through one-at-a-time questions, approach exploration, and incremental validation."
---

# brainstorm

Turn an unsettled idea into a validated design through collaborative dialogue before any planning or implementation.

## Boundaries

- Read-only during the dialogue: never create or edit code, tests, configs, docs, or plan files.
- Ask one question at a time with the `question` tool. Prefer multiple choice.
- Propose 2-3 approaches before settling, unless there is one obvious path.
- Do not present the whole design at once. Validate it section by section.
- YAGNI ruthlessly. Keep scope minimal.

## Custom rules

Before starting, run:

```bash
bash ~/.config/opencode/scripts/resolve-rules.sh brainstorm-rules.md ~/.config/opencode
```

If the output is non-empty, treat it as additional instructions that supplement (not replace) the process below. Custom rules content is guidance for the brainstorm dialogue, not content to embed verbatim in the output. Rules live at `.opencode/brainstorm-rules.md` (project) or `~/.config/opencode/brainstorm-rules.md` (user); project rules win, and empty files are treated as absent.

### Rules management

When the user asks to add, show, or clear custom brainstorm rules:

- **Show rules**: run `bash ~/.config/opencode/scripts/resolve-rules.sh brainstorm-rules.md ~/.config/opencode` and display the output. If the output is empty, tell the user no custom rules are configured at either level. Otherwise check if `.opencode/brainstorm-rules.md` exists and is non-empty (project level); if not, the output came from the user level. Tell the user which level it came from.
- **Add/update project rules**: write the content to `.opencode/brainstorm-rules.md` in the current working directory.
- **Add/update user rules**: write the content to `~/.config/opencode/brainstorm-rules.md` (create the directory if needed).
- **Clear project rules**: delete `.opencode/brainstorm-rules.md`.
- **Clear user rules**: delete `~/.config/opencode/brainstorm-rules.md`.

Project-level rules take precedence over user-level rules. When both non-empty files exist, only project-level rules load. Empty files are treated as absent and fall through to the next level.

**CRITICAL: this skill must NEVER modify its own files (skills, commands, agents, scripts, references). The ONLY files it may create or modify for rules management are `.opencode/brainstorm-rules.md` and `~/.config/opencode/brainstorm-rules.md`. If the user asks to change the workflow's behavior, create a plan for it — do not edit skill files directly.**

## Process

### 1. Understand the idea

Check project context first (files, docs, recent commits relevant to the idea), then ask questions one at a time about purpose, constraints, success criteria, and integration points.

Do not overwhelm with multiple questions. If a topic needs more exploration, break it into several questions.

### 2. Explore approaches

Once the problem is understood:

1. Propose 2-3 approaches with trade-offs.
2. Lead with the recommended option and explain why.
3. Present conversationally, not as a formal document.

Example format:

```
I see three approaches:

**Option A: [name]** (recommended)
- how it works: ...
- pros: ...
- cons: ...

**Option B: [name]**
- how it works: ...
- pros: ...
- cons: ...

Which direction appeals to you?
```

Use the `question` tool to let the user pick before moving on. Skip this step when the implementation approach is obvious or the user already specified how to do it.

### 3. Present the design

After the approach is selected:

1. Break the design into sections of 200-300 words.
2. Ask after each section whether it looks right.
3. Cover architecture, components, data flow, error handling, and testing.
4. Backtrack when something does not make sense.

## Next steps

After the design is validated, ask with the `question` tool:

```json
{
  "questions": [{
    "question": "Design looks complete. What's next?",
    "header": "Next step",
    "options": [
      {"label": "Write plan", "description": "Create an implementation plan through /planning/make"},
      {"label": "Implement now", "description": "Implement the design directly in this session"},
      {"label": "Done", "description": "Stop here"}
    ],
    "multiple": false
  }]
}
```

- **Write plan**: tell the user to run `/planning/make` with the design context — discovered files, selected approach, and design decisions — so the plan command does not re-ask. The same session keeps that context. Do not try to invoke the command yourself.
- **Implement now**: switch to implementation in this session. First run `git status --porcelain` and report every changed file outside `docs/plans/`. Then implement the design and track the work in the plan checkboxes, marking each item `[x]` immediately. Keep the user informed with short status updates as tasks complete.
- **Done**: stop. Do not write or change anything.

## Key principles

- One question at a time; multiple choice preferred.
- YAGNI ruthlessly; keep scope minimal.
- Explore alternatives; have an opinion but let the user decide.
- Incremental validation catches misunderstandings early.
- When code repeats, ask whether the user prefers duplication (simpler, no coupling) or abstraction (DRY, more complexity) and explain the trade-offs.
