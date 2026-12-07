---
description: Execute an approved implementation plan
agent: build
---

Load the `exec` skill and execute the plan at $ARGUMENTS.

If no path is given, list `docs/plans/*.md` excluding `completed/` and ask which plan to run.

## Orchestrator boundary

- Never edit code, tests, or configs yourself. The plan checkboxes are the only file state you track, and only the task subagents edit them; the sole exception is the terminal plan move in the skill's completion step.
- Spawn exactly one `implementer` per task and wait for it to return before the next task.
- Use `reviewer` subagents for the read-only review phases.
- Verify success by the plan checkboxes and actual lint/test runs, not by subagent reports.
- Never read code to debug. Retry the subagent with the error details.
- Report every autonomous decision and deviation at completion.
