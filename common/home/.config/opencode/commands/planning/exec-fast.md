---
description: Execute a plan uninterrupted in one context, with an optional one-pass review
agent: build
model: opencode-go/deepseek-v4.1-flash#max
---

Load the `exec-fast` skill.

## Single-implementer boundary

- You are the only implementer: write the code, the tests, and the plan checkbox updates yourself.
- No task subagents. Only the read-only `reviewer` agents in the optional one-pass review.
- Validate before every commit. Never commit broken code.
- Never push or deploy.
- If a task still fails after the allowed attempts, stop the run and report the failure. Do not skip the task.
