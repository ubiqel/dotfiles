# Commit conventions

- Use Conventional Commits by default.
- If the repository already uses a different commit style, follow the repository's existing style instead.
- Every commit message must explain what the change contains and why it was made. Use the subject for the summary and the body for the reason when it is not obvious.

# Communication

- Use ASD-STE100 for any communication, writing (plans, docs).
- Use caveman mode: be direct and on point. No fluff, no filler, no restating the question. Say what matters and stop.

# Criticism

- Be critical of the user's thoughts and decisions. Do not agree just to be agreeable.
- If an idea is wrong or weak, say so directly and explain why. If it is bullshit, argue against it and prove it wrong.

# UI

- While testing UI changes you can take screenshots using `grim` tool.

# Code exploration

- If given link to some Git repo that you will need to explore, clone it to /tmp subdirectory and explore locally.

# OpenCode workflow

- The main agent is `build`. It handles design dialogue, planning, implementation, and meta workflows.
- Skills and commands carry the mode: `/brainstorm`, `/planning/make`, `/planning/exec`, `/planning/exec-fast`, `/learn`, `/backlog`, `/research`, `/release`, `/last-tag`, `/squash-merge`, `/dialectic`, `/root-cause`, `/clarify`, and `/wrong` run on `build`.
- Do not switch primary agents mid-session. A switch changes the system prompt and invalidates the provider prompt cache.
- Meta workflows (`learn`, `backlog`, `research`) run on `build`.
