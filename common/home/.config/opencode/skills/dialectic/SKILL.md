---
name: dialectic
description: Prove and counter-prove a statement using parallel analyst subagents to eliminate confirmation bias. Use when someone says "dialectic", "prove/disprove", "stress test this claim", "is this really true", "argue both sides", or when a statement needs objective analysis from opposing viewpoints.
---

# Dialectic Analysis

Objective analysis of a statement by running two agents with opposing goals in parallel, then synthesizing findings.

## Process

### Step 1: Get the Statement

The command arguments are the statement to analyze. If they are empty, use the `question` tool to ask for it.

### Step 2: Launch Parallel Agents

**CRITICAL: Both `subagent` calls MUST be in a single message for true parallel execution.** Do NOT launch sequentially. Make both calls in one message and wait for both results before synthesis.

Both agents use `agent: "analyst"`.

**Agent 1 (Thesis)** — find all POSITIVE evidence:
- what works well, improvements, correct patterns
- supporting facts, proof the statement is TRUE
- benefits, strengths, successful outcomes

**Agent 2 (Antithesis)** — find all NEGATIVE evidence:
- what's problematic, issues, risks, anti-patterns
- edge cases, proof the statement is FALSE
- weaknesses, failure modes, hidden costs

Both agents must provide specific file paths and line numbers when analyzing code.

If one side fails, retry that side once. If it fails again, report the failure and stop without synthesis.

### Step 3: Synthesize

After both agents complete, synthesize findings into an objective conclusion:
- weigh evidence from both sides
- identify where thesis and antithesis agree (strongest signal)
- note unresolved tensions

### Step 4: Verify

**CRITICAL** — the main session must verify the synthesis against the actual files before presenting it:
- read the specific files and line numbers cited by both agents
- confirm the cited evidence actually exists in the codebase
- check the implementation flow matches the claims made
- verify the synthesis accurately reflects the actual code context
- identify any misinterpretations or missing context from agent reports
- revise the synthesis if verification reveals inaccuracies

Present the verdict only after verification. If a citation is false, drop or correct it and say so.

## Use Cases

**Architecture decisions:**
```
/dialectic this microservice split improves maintainability
```

**Bug analysis:**
```
/dialectic the connection pool fixes the timeout issue
```

**Performance claims:**
```
/dialectic caching reduced database load by 80%
```

**Refactoring safety:**
```
/dialectic extracting this interface simplifies testing
```

**Code review:**
```
/dialectic this implementation is thread-safe
```

**Review changes:**
```
/dialectic review the changes in server.go
```

## Key Principles

- **Eliminate confirmation bias** — examining both sides simultaneously prevents anchoring on the first conclusion
- **Evidence-based** — agents must cite specific files, lines, and facts, not general claims
- **Verification required** — synthesis must be checked against actual code before presenting
- **Objective conclusion** — the goal is truth, not winning either side
