# opencode config directory link with safe local-file migration

## Overview
- Make `~/.config/opencode` one directory symlink into `common/home/.config/opencode` on every host.
- Stop stow from replacing that link with per-file links. opencode does not always follow symlinks inside its config directory, so the per-file layout is unreliable.
- Repair a host whose target is a real directory without losing local runtime files such as `service.json` and `server.env`.
- Keep the change compatible with the old `vmbox-sync` already installed in existing VMs: the ignore rule protects the link as soon as the dotfiles checkout is pulled.

This plan covers the dotfiles repo. The vmbox integration is a separate plan: `docs/plans/20261208-vmbox-opencode-config-dir-link.md` in `/home/sbx/projects/vmbox`.

## Context (from discovery)
- `scripts/stow_pc.sh` already excludes `.config/opencode` from stow and creates one symlink, but it aborts when the target is a real directory and cannot migrate local files.
- `scripts/stow_mac.sh` has no opencode handling. It relies on stow folding, which only creates a directory link when the target does not already exist.
- `scripts/stow_pc.sh` uses `--no-folding`; `vmbox-sync` uses `stow -R --no-folding`. GNU stow 2.4.1 restow converts the relative directory symlinks stow creates into per-file links; an absolute directory symlink makes stow abort with "existing target is not owned by stow". The current VM has the relative form, so every sync breaks the layout.
- `common/home/.config/opencode/.gitignore` already ignores `server.env` and `service.json`. `opencode.json` references `AGENTS.local.md`, which is local by design and is not ignored.
- A package-local `.stow-local-ignore` replaces stow's built-in default list and also overrides `~/.stow-global-ignore`. CLI `--ignore` keeps the defaults. Verified in `/tmp`.
- stow always ignores `.stow-local-ignore` itself. The pattern is matched against a path relative to the package root with a leading `/`.
- Current VM state: `~/.config/opencode` is a real directory with per-file stow links and a local-only `service.json` (mode `0600`). Use it for the manual migration check, not for automated tests.
- The helper runs on macOS too. Use bash 3.2 syntax only: no associative arrays, `${var,,}`, `&>>`, or negative array indexing. Avoid GNU-only `realpath --relative-to`, `readlink -f`, `mapfile`, and `stat -c`.

## Development Approach
- **testing approach**: TDD. Write the failing test case before each helper behaviour, then implement it.
- Complete each task fully before moving to the next.
- Keep changes small and focused.
- Every task ends with a test run. No task is done with a failing test.
- Maintain backward compatibility with symlinks created by the current `stow_pc.sh`.
- Update this plan when scope changes during implementation.

## Testing Strategy
- `scripts/tests/test-link-opencode.sh` is the helper unit and integration test:
  - fake repo and fake HOME in `mktemp -d`, no root, no network;
  - covers missing target, correct link, folded-parent same-directory, wrong link, real-directory migration, conflict abort, idempotent rerun;
  - covers the `.stow-local-ignore` effect with a real `stow -R --no-folding` run;
  - preserves `service.json` mode `0600` with a portable `find -perm` check;
  - skips loudly, not silently, when `stow` is absent.
- `scripts/tests/test-stow-scripts.sh` is the wrapper test:
  - copies the stow scripts into a temp tree with a failing helper and fake `stow` / `systemctl`;
  - asserts both scripts exit non-zero and never reach `systemctl`.
- `fish -n` checks both stow scripts after integration.
- Manual checks on real hosts are in Post-Completion. They are not task checkboxes.
- The dotfiles repo has no test runner, so both test scripts are run directly.

## Progress Tracking
- Mark completed items with `[x]` immediately.
- Add newly discovered tasks with `➕`; blockers with `⚠️`.
- Keep the plan in sync with actual work.

## Solution Overview
- `common/home/.stow-local-ignore` makes every stow invocation skip `.config/opencode`, including the `-R` unstow phase. This protects the link before the vmbox repo changes land.
- `scripts/link-opencode.sh` owns the link shape and the migration:
  - target and source are the same directory (a folded parent symlink) → no-op;
  - target missing → create any missing parent directory, then one directory symlink;
  - target links to the source → no-op;
  - target links elsewhere or dangles → abort without changes;
  - target is a real directory → classify first, abort on any conflict, otherwise copy local-only files into the source, remove verified duplicates, `rmdir` the empty tree, create the link.
- `stow_pc.sh` and `stow_mac.sh` call the helper after their stow runs. A helper failure aborts the script.

## Technical Details
- The helper ships with `#!/usr/bin/env bash`, mode `0755`. Task 1 asserts `git ls-files -s scripts/link-opencode.sh` reports `100755`; the vmbox plan gates on the executable bit.
- Helper interface:
  - `scripts/link-opencode.sh` with no arguments uses `$HOME`.
  - `--target HOME_DIR` uses `HOME_DIR/.config/opencode`; `setup-image.sh` uses this with `/home/sbx`.
  - Source is `$repo/common/home/.config/opencode`, where `$repo` is the parent of the script's directory, resolved with `cd` and `pwd -P`.
- The helper creates an absolute symlink. This avoids GNU `realpath --relative-to` on macOS. The link target is the canonical source directory.
- Before any classification, if the target and source are the same directory, exit 0. Use `[ "$dst" -ef "$src" ]`; this is the folded-parent case where stow linked `~/.config` itself into the repo.
- When the target is missing, run `mkdir -p "$target_home/.config"` before `ln -s`.
- Real-directory classification:
  - symlink whose target resolves inside the source → remove;
  - regular file byte-identical to the source counterpart → remove;
  - regular file with no source counterpart → preserve: create missing parent directories in the source; if a parent path exists as a non-directory, conflict; copy the file to a temp name in its source directory with `cp -p`, verify with `cmp`, then `mv` it into place;
  - regular file that exists in the source and differs → conflict;
  - socket, FIFO, device, or symlink outside the source → conflict.
- On conflict, print every offending path and exit 1 before any mutation.
- Use only POSIX/BSD-compatible commands and bash 3.2 syntax: `find`, `readlink`, `cmp`, `cp -p`, `mv`, `rmdir`, `ln -s`. No `rm -rf`, `mapfile`, `readlink -f`, `stat -c`, associative arrays, `${var,,}`, `&>>`, or negative array indexing.
- Interruption is safe: the local file stays in place until the verified temp copy is renamed into the source. A rerun finds the copy identical and continues.
- `.stow-local-ignore` content is the stow 2.4.1 built-in default list, `.DS_Store`, and `^/\.config/opencode($|/)`. The exact defaults are `RCS`, `.+,v`, `CVS`, `\.\#.+`, `\.cvsignore`, `\.svn`, `_darcs`, `\.hg`, `\.git`, `\.gitignore`, `\.gitmodules`, `.+~`, `\#.*\#`, `^/README.*`, `^/LICENSE.*`, `^/COPYING`. A file comment states that this local list replaces the built-in list and overrides `~/.stow-global-ignore`.
- `AGENTS.local.md` is added to `common/home/.config/opencode/.gitignore` because migration can move it into the repo tree.
- Fish aborts on a failing helper with `bash "$STOW_DIR/scripts/link-opencode.sh"; or exit 1`. `fish -n` does not prove this; `scripts/tests/test-stow-scripts.sh` does.

## What Goes Where
- **Implementation Steps**: helper, test script, ignore file, gitignore update, stow script integration, and local verification.
- **Post-Completion**: real PC, Mac, and VM checks; pushing the dotfiles commit before the vmbox change lands.

## Implementation Steps

### Task 1: Add the link/migrate helper and its test harness

**Files:**
- Create: `scripts/link-opencode.sh`
- Create: `scripts/tests/test-link-opencode.sh`

- [x] write `scripts/tests/test-link-opencode.sh` first: temp fake repo, temp fake HOME, one case per behaviour, portable mode check with `find -perm 0600`, loud skip when `stow` is absent, clear pass/fail output, non-zero exit on failure
- [x] add cases: bare HOME with no `.config` creates the parent and one link; correct link is a no-op in both absolute and relative form; link to another path exits 1 and stays unchanged
- [x] add case: folded parent makes the target resolve to the source directory itself (`-ef`); helper exits 0 and deletes nothing
- [x] add case: real directory with source-internal symlinks, one identical duplicate, and a nested local-only file in a missing source subdirectory; helper replaces it with one link and moves the local file into the source
- [x] add case: local-only `service.json` mode `0600` is copied into the source with its mode preserved
- [x] add case: differing tracked file exits 1 with the target directory, the local file, and the source file unchanged
- [x] add case: second run after a successful repair exits 0 and does not change the link
- [x] implement `scripts/link-opencode.sh` with `#!/usr/bin/env bash`, argument parsing, source derivation, the folded-parent no-op, and missing/correct/wrong-link handling
- [x] implement the real-directory classifier and the clean migration path: create missing source parents, copy through a verified temp file, no `rm -rf`, abort on every conflict before mutation
- [x] make the helper executable with `chmod +x`, then assert `git ls-files -s scripts/link-opencode.sh` reports mode `100755`
- [x] run `scripts/tests/test-link-opencode.sh` - all cases must pass before task 2

### Task 2: Add the stow ignore rule and local instructions ignore

**Files:**
- Create: `common/home/.stow-local-ignore`
- Modify: `common/home/.config/opencode/.gitignore`
- Modify: `scripts/tests/test-link-opencode.sh`

- [x] add a failing test case first: copy the real `.stow-local-ignore` into a fake package, create a real directory with a local-only `service.json`, run `stow -R --no-folding`, and assert the directory and file are untouched
- [x] add a second failing test case: start with a directory symlink, run `stow -R --no-folding`, and assert the link survives
- [x] create `common/home/.stow-local-ignore` with the exact stow 2.4.1 default list, `\.DS_Store`, and `^/\.config/opencode($|/)`; comment that the local list replaces the built-in list and overrides `~/.stow-global-ignore`
- [x] add `AGENTS.local.md` to `common/home/.config/opencode/.gitignore`
- [x] run `scripts/tests/test-link-opencode.sh` - all cases must pass before task 3
- [x] run `git check-ignore -v common/home/.config/opencode/service.json` and confirm the existing rule still ignores it

### Task 3: Replace the pc and mac stow-specific opencode handling

**Files:**
- Create: `scripts/tests/test-stow-scripts.sh`
- Modify: `scripts/stow_pc.sh`
- Modify: `scripts/stow_mac.sh`

- [x] write `scripts/tests/test-stow-scripts.sh` first: copy both stow scripts and a fake failing `scripts/link-opencode.sh` into a temp tree, stub `stow` and `systemctl` on `PATH`, run each script with a temp `HOME`, and assert non-zero exit with no `systemctl` marker
- [x] in `scripts/stow_pc.sh`, remove the `ignore_opencode` variable, the `--ignore` flag, and the inline symlink block
- [x] call `bash "$STOW_DIR/scripts/link-opencode.sh"; or exit 1` after the profile loop, before `systemctl enable`
- [x] keep a short comment that explains why opencode is one directory link and points at the helper
- [x] in `scripts/stow_mac.sh`, call `bash "$STOW_DIR/scripts/link-opencode.sh"; or exit 1` after both stow runs
- [x] run `scripts/tests/test-stow-scripts.sh` - must pass before task 4
- [x] run `fish -n scripts/stow_pc.sh` and `fish -n scripts/stow_mac.sh` - both must pass before task 4
- [x] run `scripts/tests/test-link-opencode.sh` - all cases must pass before task 4

### Task 4: Verify acceptance criteria

**Files:**
- Modify: `scripts/tests/test-link-opencode.sh` or `scripts/tests/test-stow-scripts.sh` only if a gap is found

- [x] verify every Overview requirement is implemented
- [x] verify the helper handles a missing target, a correct link, a folded-parent same-directory, a wrong link, a real directory, a conflict, and a rerun
- [x] verify a local-only file in a missing source subdirectory is preserved, not only `service.json` at the top level
- [x] verify the helper and both test scripts use bash 3.2 syntax and no GNU-only tools; inspect for `readlink -f`, `realpath --relative-to`, `mapfile`, `stat -c`, associative arrays, `${var,,}`, `&>>`, and negative array indexing
- [x] run `scripts/tests/test-link-opencode.sh`
- [x] run `scripts/tests/test-stow-scripts.sh`
- [x] run `fish -n scripts/stow_pc.sh` and `fish -n scripts/stow_mac.sh`
- [x] run `git diff --check`

### Task 5: Finalize comments and close the plan

**Files:**
- Modify: `scripts/link-opencode.sh` comments
- Modify: `scripts/stow_pc.sh` comments
- Modify: `scripts/stow_mac.sh` comments
- Move: `docs/plans/20261208-opencode-config-dir-link.md`

- [x] confirm the helper usage text states the `--target` contract and the exit behavior
- [x] confirm the stow script comments explain the ignore rule and the helper call
- [x] confirm no comment claims a relative symlink or GNU-only behavior that the code does not do
- [x] run `scripts/tests/test-link-opencode.sh` and `scripts/tests/test-stow-scripts.sh` one final time
- [x] move this plan to `docs/plans/completed/`

## Post-Completion
*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification**
- On the PC: run `scripts/stow_pc.sh`, then `readlink ~/.config/opencode`; it must name `common/home/.config/opencode`.
- On the Mac: run `scripts/stow_mac.sh`, then `readlink ~/.config/opencode`; it must name the repo path even when the target already existed.
- On the current VM: run `bash scripts/link-opencode.sh`, confirm `~/.config/opencode` is one symlink, `service.json` moved into the repo tree with mode `0600`, and `git -C /opt/dotfiles status` shows no untracked `service.json`.
- Migration preserves every local-only file, so it can move an unexpected file into the repo tree. The helper prints each copied path and warns when the repo does not ignore it. Check the content, then add it to `common/home/.config/opencode/.gitignore`; never commit an unexpected path blindly. An untracked path also blocks `git pull --ff-only` in `vmbox-sync` when a later upstream commit uses the same path.
- Push the dotfiles commit before merging the vmbox change, because the vmbox scripts call the helper. Do not build new images between the two merges: old vmbox scripts stow `common` without calling the helper, and the new ignore rule makes stow skip `.config/opencode`, so such an image has no opencode config at all. Merge both changes before the next image build; existing VMs only need the ignore rule plus one manual helper run.

**External system updates**
- The vmbox plan `docs/plans/20261208-vmbox-opencode-config-dir-link.md` in `/home/sbx/projects/vmbox` calls this helper from `setup-image.sh` and `vmbox-sync`.
- Existing VMs keep their old `vmbox-sync`. The ignore rule stops further damage after the dotfiles pull, but the one-time repair needs a manual helper run or the updated vmbox-sync.
