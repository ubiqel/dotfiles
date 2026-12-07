---
name: wrong
description: Reset and re-evaluate when the current approach isn't working. Use when the user says "wrong", "this isn't working", "wrong approach", "start over", "try again", "bad direction", or when the current solution path has hit a dead end and needs a fresh perspective.
---

# Wrong — Reset and Re-evaluate

The current approach isn't working as expected. Step back and re-examine the problem from the beginning.

This skill does not edit code. It restates the problem, proposes fresh approaches, and hands off to `/brainstorm` or `/planning/make`.

## Workflow

### Step 1: Re-analyze the Core Problem

State the problem in clear, simple terms. What exactly are we trying to solve?

### Step 2: Identify Missing Context

Determine what additional information is needed about:
- The existing codebase and its patterns
- Performance requirements or constraints
- Integration points with other systems
- Expected usage patterns or scale
- Any domain-specific requirements not yet mentioned

Use the `question` tool when the missing context must come from the user. Ask only what changes the decision.

### Step 3: Propose Fresh Approaches

Suggest 2-3 alternative solutions that:
- Follow project best practices and idioms
- Match the existing code's style and architecture patterns
- Are maintainable and testable
- Solve the exact problem without over-engineering
- Don't use shortcuts or hacks

### Step 4: Explain Trade-offs

For each proposed approach, briefly explain:
- Why this approach fits the problem
- What the main benefits and drawbacks are
- How it integrates with the existing codebase

### Step 5: Recommend the Best Path Forward

Which approach is most appropriate and why?

### Step 6: Hand Off

After the user picks an approach:
- If the design is still unsettled, hand off to `/brainstorm`
- If the approach is settled and ready to implement, hand off to `/planning/make`

Do not start implementing inside this skill.

## Requirements for the Proposed Approaches

- Production-ready, not a proof of concept
- Idiomatic and consistent with established patterns
- Testable, with edge cases the plan must cover
- Complete and runnable, with no placeholders
- Maintainable

These requirements describe the proposals, not code this skill writes. This skill does
not implement them; the handoff target does.

**Ask clarifying questions before proceeding.**
