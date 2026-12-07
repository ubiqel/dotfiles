---
description: Execute a plan uninterrupted in one context, with an optional one-pass review
agent: build
---

Load the `exec-fast` skill and execute the plan at $ARGUMENTS.

If no path is given, list `docs/plans/*.md` excluding `completed/` and ask which plan to run.

## Single-implementer boundary

- You are the only implementer: write the code, the tests, and the plan checkbox updates yourself.
- No task subagents. Only the read-only `reviewer` agents in the optional one-pass review.
- Validate before every commit. Never commit broken code.
- Never push or deploy.
- If a task still fails after the allowed attempts, stop the run and report the failure. Do not skip the task.
