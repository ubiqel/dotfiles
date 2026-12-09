---
name: squash-merge
description: "Squash a feature branch into one commit, rebase it onto the default branch, fast-forward merge it, remove its worktree, and delete the branch. Use when the user says 'squash-merge', 'squash and merge', 'land the branch', 'merge and clean up', or invokes /squash-merge."
---

# squash-merge

Land one feature branch as one commit, then remove its worktree and delete the branch.

All local git mutations run through `skills/squash-merge/scripts/squash-merge.sh`. Do not hand-run
`rebase`, `reset`, `commit`, or branch deletion outside that script.

## Arguments

- The command arguments are an optional commit message. The `/squash-merge` command appends
  them to the prompt. When present, use them verbatim. When empty, compose the message
  yourself in step 3.

## Hard rules

- Never run on the default branch. Never force a push. Never delete an unmerged branch.
- Do not push or delete the remote branch until step 9 gets explicit confirmation.
- Stop on `state=blocked` or on any script failure. Do not repair git state by hand.
- The commit message is your decision. Do not ask the user to write it.
- The user confirms the operation once, with the message visible. Do not start git changes
  before that answer.

## Step 1: Fetch

From the current repository:

```bash
git fetch origin --prune
```

Skip when `git remote get-url origin` fails. A failed fetch is a warning, not a blocker:
continue with the existing refs.

## Step 2: Read the state

```bash
bash ~/.config/opencode/skills/squash-merge/scripts/squash-merge.sh status
```

The output is `key=value` lines plus `--- changes ---`, `--- commits ---`, and `--- diffstat ---`
sections.

Read these keys:

- `state`, `blocked_reason`
- `mode` (`in-place` or `worktree`)
- `branch`, `default`, `base`, `base_sha`, `base_kind`, `ahead`
- `dirty`, `ignored_count`
- `worktree`, `merge_tree`, `merge_tree_clean`, `merge_tree_stale`
- `upstream`, `remote_branch`, `remote`, `remote_state`

If `state=blocked`, report `blocked_reason` and stop. Change nothing.

`dirty=yes` is allowed: step 4 offers to include the changes.

## Step 3: Compose the commit message

When the command arguments are non-empty, use them verbatim and go to item 4.

Otherwise derive the message from the branch, not from a guess:

1. Read the branch history and change set. Replace `<base_sha>` with the value from step 2:

   ```bash
   git log --format='%h %s' '<base_sha>..HEAD'
   git diff --stat '<base_sha>...HEAD'
   ```

2. Find the plan this branch implements. The branch name normally comes from the plan file
   name, with a leading `YYYYMMDD-` or `YYYY-MM-DD-` date prefix removed.

   ```bash
   git diff --name-only '<base_sha>...HEAD' -- docs/plans
   ls docs/plans/*.md docs/plans/completed/*.md 2>/dev/null
   ```

   Prefer a plan file changed on the branch. Otherwise match the branch name against the
   plan file names after stripping the date prefix. If several remain, prefer the exact match.
   Read the chosen plan's H1, Overview, and task headings.

   When no plan exists, use the commits and the diffstat.

3. Write a Conventional Commit message:

   - Type: `feat`, `fix`, `refactor`, `perf`, `docs`, `test`, `build`, `ci`, or `chore`.
     Infer it from the plan and the commits. Default to `feat` for new behaviour.
   - Optional scope when the change is clearly limited to one area.
   - Subject: imperative, at most 72 characters, no trailing period. Use the plan title as
     the source, not a raw branch name.
   - Body: what changed and why, at the level of the whole branch. Larger branches need more
     detail; use as many short paragraphs or bullets as the change needs. Name the
     user-visible effect and any non-obvious decision. Use ASD-STE100.
   - Do not list every file. The diffstat is already in the preview.

4. Write the exact message to `/tmp/opencode/squash-merge-message-<session>.txt` with the
   `write` tool, where `<session>` is the value of `$OPENCODE_SESSION_ID` (read it with
   `printf '%s\n' "$OPENCODE_SESSION_ID"`). No code fence, no commentary, no trailing
   instructions.

## Step 4: Offer to include uncommitted changes

When `dirty=yes`, ask with the `question` tool:

- **Include** — the script stages every change and adds it to the squashed commit. Do not run
  `git add` yourself.
- **Abort** — stop; change nothing.

Mention these facts in the question:

- the dirty paths come from the `--- changes ---` section;
- `ignored_count` files are ignored by git and are not included;
- ignored files in the worktree are deleted when the worktree is removed (worktree mode only).

Set `include_dirty = true` only on Include. On Abort, stop.

## Step 5: Confirm

Show this preview in the reply, filled from the status:

```text
Branch:   <branch> -> <default>
Mode:     <mode>
Base:     <base> (<base_kind>, <ahead> commits ahead)
Dirty:    <included or no>
Merge:    fast-forward after rebase

<worktree mode only>
Worktree: <worktree> (removed after merge)
Ignored:  <ignored_count> files deleted with the worktree
</worktree mode only>

<commits section>

<diffstat section>

Commit message:
<message>
```

In `in-place` mode, state that the checkout switches to `<default>` and no worktree is removed.

Then ask with the `question` tool:

- **Squash-merge** (recommended) — run the landing steps.
- **Cancel** — stop; change nothing.

Do not proceed on Cancel. If the user chooses Squash-merge, the message is final.

If the user cancels because they dislike the message, tell them to rerun
`/squash-merge "<message>"`; do not start an editing loop.

## Step 6: Land

```bash
bash ~/.config/opencode/skills/squash-merge/scripts/squash-merge.sh land \
  --branch '<branch>' \
  --default '<default>' \
  --message-file /tmp/opencode/squash-merge-message-<session>.txt
```

Add `--include-dirty` when `include_dirty = true`.

The script:

- commits the dirty changes as a temporary WIP commit when asked; that commit skips hooks;
- rebases the branch onto `base` (`origin/<default>` when the local default is behind it);
- squashes every branch commit into one commit with the message file; the final commit runs
  the repository hooks;
- fast-forwards `<default>`, in the worktree that owns it.

If it fails, report stderr and stop. The script aborts a conflicting rebase and restores the
branch after a failed squash commit, including a hook rejection. A failed fast-forward leaves
the squashed branch unmerged. Do not remove the worktree and do not delete the branch after a
failure.

Read `mode`, `merge_tree`, `new_head`, `merged`, `rebased`, and `wip_commit` from the output.

## Step 7: Leave the feature worktree

Only when `mode=worktree`:

1. Call the native tool `session_move({ directory: "<merge_tree>" })`. Do not use `cd`.
2. The move takes effect at the next safe boundary. In a later tool call — not the same
   execute block — verify:

   ```bash
   git rev-parse --show-toplevel
   ```

   The result must equal `merge_tree`. If it does not, stop and report that the session move
   is pending. Do not remove the worktree yet.

## Step 8: Clean up

Set `<merge-tree>`:

- `worktree` mode: `merge_tree` (the session moved there in step 7);
- `in-place` mode: `worktree` (the repository root, now on `<default>`).

**Worktree mode:** remove the feature worktree first with the native tool
`worktree_remove({ directory: "<worktree>", force: <force> })`.

- `force: false` when `ignored_count=0`.
- `force: true` only when `ignored_count>0` and the step 5 preview was confirmed. The
  preview already stated that ignored files are deleted.
- If a non-forced removal fails with untracked or modified files, stop and report the
  paths. Retry with force only after a new confirmation.

Then delete the branch in both modes:

```bash
bash ~/.config/opencode/skills/squash-merge/scripts/squash-merge.sh cleanup \
  --branch '<branch>' \
  --default '<default>' \
  --merge-tree '<merge-tree>'
```

`cleanup` refuses an unmerged branch and a branch that a worktree still holds. Report the
error; do not force `git branch -D`.

## Step 9: Remote actions

Skip when `remote=no`. Run these commands from the current directory after step 7.

Ask with the `question` tool, in one call:

1. "Push `<default>` to origin?" — Yes / No.
2. When `remote_branch=yes`: "Delete `origin/<branch>`?" — Yes / No.
3. When `remote_branch=no`: do not ask about the remote branch.

Run the push first. Run the remote branch deletion only when no push was requested or the
push succeeded. If a requested push is rejected, do not delete the remote branch: report the
rejection and stop the remote actions. When the user deletes the remote branch without a
push, warn that origin will not contain the squashed work.

```bash
git push origin '<default>'
# only after the push succeeds, or when no push was requested:
git push origin --delete '<branch>'
```

If a push is rejected because origin moved, report it. Do not force.

## Step 10: Report

Report:

- the squashed subject and `new_head`;
- `<default>` now points at the squashed commit;
- whether the branch was rebased and whether dirty changes were included;
- the worktree path that was removed, or that the run was in-place;
- the branch deletion result;
- the remote actions and their results;
- how many ignored files were removed with the worktree, in worktree mode only.

Keep it short. No next-step suggestions unless something failed.
