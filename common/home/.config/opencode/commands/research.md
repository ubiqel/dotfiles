---
description: Research a topic and write a decision document in docs/
agent: build
---

# Research

task: $ARGUMENTS

Research the topic and write the result to `docs/<topic>.md`. Do not create a `docs/research/` directory.

## Scope

Ask with the `question` tool, one question at a time:

1. What question must the document answer?
2. What decision or follow-up depends on it?
3. Which constraints matter: versions, platforms, licenses, deadlines?
4. Which sources are authoritative?

Skip a question when the arguments already answer it.

## Evidence

- Use web search, fetched pages, official docs, release notes, source code, and benchmarks.
- Prefer primary sources over summaries. Record the URL and the access date for every claim.
- Keep fetched material, snippets, and notes under `/tmp/opencode/research/<slug>/`.
- Separate a measured fact from an inference, and an inference from an opinion.
- When sources disagree, state the disagreement and which side the evidence favors.

## Document

Create `docs/<topic>.md` with this structure:

```markdown
# <Title>

## Question

## Context

## Findings

## Options

## Recommendation

## Open questions

## Sources
- <title> — <url> (accessed YYYY-MM-DD)

## Date
YYYY-MM-DD
```

If `docs/<topic>.md` already exists, ask with the `question` tool whether to update it, overwrite it, or stop. Never overwrite without the answer.

## Boundaries

- Do not edit code, tests, plans, backlog items, or `AGENTS.md`. The only repository file this command writes is `docs/<topic>.md`.
- Do not commit. Stage nothing; show the new document and let the user commit.
- Do not invent a source or a benchmark result. Mark an unverified claim as unverified.

## Follow-up

End by pointing to the next workflow:

- The research calls for code changes: tell the user to run `/planning/make` with the document path.
- The research found work that is real but out of scope: offer `/backlog` to file it.

Do not try to invoke another command yourself.
