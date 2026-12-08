# OpenCode server settings and PC service cleanup

## Overview
- Turn on provider-cache warming in the shared OpenCode config.
- Stop OpenCode self-updates. pacman/AUR owns the binary.
- Disable session sharing on both servers.
- Make `service.json` the only owner of bind and auth on each host.
- Add a PC helper that creates or rotates `service.json` with a unique password.
- Harden the PC user unit. The vmbox system unit is a separate repo plan.
- Remove the dead fish wrapper and `server.env` reader. Local CLI then uses service discovery.

Problem: the current setup has dead `--hostname`/`--port` flags, an absent `EnvironmentFile`, a fish wrapper that bypasses discovery, no warming, sharing enabled by default, and no managed PC credential path.

Out of scope: macOS service setup. vmbox unit code lives in `/home/sbx/projects/vmbox` and gets its own plan.

## Context (from discovery)
- `common/home/.config/opencode/opencode.json`: shared config. No `warming`, `update`, `share`, or `server` keys.
- `common/home/.config/systemd/user/opencode.service`: runs `opencode serve --service --hostname 127.0.0.1 --port 4096`. `--service` ignores the flags and reads `service.json`. It also has `EnvironmentFile=%h/.config/opencode/server.env`; that file is absent.
- vmbox `share/opencode-server.service`: runs `opencode serve --service` with `ExecCondition` on `service.json`. No `PATH` with `~/.local/bin`, no `LimitNOFILE`, `Restart=on-failure`.
- `service.json` on this VM: `0.0.0.0:4096` plus a 64-hex password. It is gitignored.
- `common/home/.config/fish/functions/opencode.fish`: forces `--server http://127.0.0.1:4096`, so the CLI cannot use the password from the service registration.
- `common/home/.config/fish/conf.d/opencode.fish`: reads the absent `server.env`.
- `scripts/stow_pc.sh`: enables `darkman.service` and `opencode.service` after stow. No `service.json` provisioning.
- Test style: standalone bash scripts under `scripts/tests/`, fake HOME in `mktemp -d`, no root, no network. `scripts/tests/test-link-opencode.sh` and `test-stow-scripts.sh` are the patterns.
- `jq` is available on the VM. The helper and config test require it.

## Development Approach
- **testing approach**: TDD for the helper. Write failing tests first, then implement.
- Static config, unit, fish, and AGENTS checks use one policy test script. Add each assertion before the related edit; run it and see it fail; then edit; run it and see it pass.
- Complete each task fully before the next.
- Keep changes small and focused.
- Every task ends with a passing test run.
- No test runner exists. Run test scripts directly.

## Testing Strategy
- `scripts/tests/test-opencode-service-init.sh` (new): helper unit and integration tests with a fake HOME.
  - New file: exact three keys, 64-hex password, mode `0600`, parent directories.
  - Rerun: same password, forced hostname and port, extra keys removed.
  - `--rotate`: new password, same bind, mode `0600`; on a missing file it creates one.
  - Missing or empty password: generate one. A non-empty malformed password is preserved.
  - Invalid JSON: non-zero exit, file unchanged.
  - Unknown argument: usage, non-zero exit.
  - No password in stdout or stderr.
  - Executable mode `0755` via a filesystem check. Do not use `git ls-files -s`; the new file is untracked at this gate.
- `scripts/tests/test-opencode-service-config.sh` (new): static policy test.
  - `opencode.json` parses; `warming` true, `update` disable, `share` disabled; no `server` block; no `automations` key.
  - PC unit has no `--hostname`, no `--port`, no `EnvironmentFile`, no `After=network.target`; has `--service`, `ExecCondition`, `PATH`, `LimitNOFILE=65536`, `Restart=always`, `RestartSec=3`, `TimeoutStopSec=15`, `StartLimitIntervalSec=0`, and `WantedBy=default.target`.
  - Fish wrapper and env reader are absent; no `--server http://127.0.0.1:4096` remains; `.gitignore` still ignores `server.env` and `service.json`.
  - AGENTS contains the package-managed and restart rules.
- `scripts/tests/test-stow-scripts.sh` (modify): append each stub name to one shared order log; assert the pc success case logs `stow` → `link-opencode` → `opencode-service-init` → `systemctl`; assert failure cases abort before `systemctl`; keep order assertions pc-only because `stow_mac.sh` does not call the service helper.
- `scripts/tests/test-link-opencode.sh` (regression): must still pass.
- No e2e tests. The repo has no e2e harness.
- Manual PC and vmbox checks are in Post-Completion.

## Progress Tracking
- Mark completed items with `[x]` immediately.
- Add newly discovered tasks with `➕`.
- Add blockers with `⚠️`.
- Update this plan when scope changes.

## Solution Overview
- Shared `opencode.json` gains `warming: true`, `update: "disable"`, `share: "disabled"`. `automations` stays at its default `true`. `experimental.location_idle_timeout` stays at its default 60 minutes. No `server` block.
- `service.json` stays the single owner of bind and auth. PC and vmbox both use `0.0.0.0:4096`. PC accepts LAN exposure; vmbox is tailnet-only through passt.
- PC gets `scripts/opencode-service-init.sh`: keep or create the password, force `0.0.0.0:4096`, atomic write, mode `0600`, `--rotate`.
- PC unit drops the dead flags, `EnvironmentFile`, and the meaningless `After=network.target`; adds `ExecCondition`; keeps the existing limits and `RestartSec=3`.
- Local CLI discovery replaces the fish wrapper. Remote clients set `OPENCODE_PASSWORD` explicitly.
- vmbox unit hardening is a separate repo plan. This plan lists the exact required directives in Post-Completion.

## Technical Details
- Final `service.json` shape:
  ```json
  {"hostname":"0.0.0.0","port":4096,"password":"<non-empty string; new values are 64 hex>"}
  ```
  The PC helper writes exactly these three keys. Extra keys in an existing file are removed to match the design.
- Password: 32 random bytes from `/dev/urandom`, hex encoded to 64 lowercase chars. No `opencode service set password`; it leaks argv.
- Helper CLI: `opencode-service-init.sh [--rotate]`. No arguments creates or repairs the file. `--rotate` replaces the password and creates the file when it is missing. Unknown arguments print usage to stderr and exit 2.
- Password handling: a missing or empty password is generated. A non-empty password is kept as-is, even when it is not 64-hex, so an existing client is not locked out. `--rotate` replaces it with a new 64-hex value.
- Helper must require `jq` and fail with a clear message when it is missing.
- Helper write path: `$HOME/.config/opencode/service.json`. Create the directory when missing. Write a temp file in the same directory with `umask 077`, `chmod 0600`, then `mv`.
- Helper must not print the secret. It prints the path and whether the password was created or rotated.
- PC unit final shape:
  ```ini
  [Unit]
  Description=OpenCode server
  Documentation=https://opencode.ai/docs/cli/web
  StartLimitIntervalSec=0

  [Service]
  Type=simple
  Environment=PATH=%h/.local/bin:/usr/local/bin:/usr/bin:/bin
  ExecCondition=/usr/bin/test -s %h/.config/opencode/service.json
  ExecStart=/usr/bin/opencode serve --service
  Restart=always
  RestartSec=3
  TimeoutStopSec=15
  LimitNOFILE=65536

  [Install]
  WantedBy=default.target
  ```
- Unit comments state: `service.json` owns bind/auth; this is the PC user unit; the vmbox system unit is separate and must not be enabled here.
- Fish cleanup: delete both files. Keep `server.env` and `service.json` in `.gitignore`. Do not create `server.env`.
- No AGENTS note: the shared global `AGENTS.md` must not carry OpenCode server operations. The config blocks self-updates, and the helper and unit comments carry restart and bind/auth details.
- Accepted risks: PC exposes full shell access to the trusted LAN behind plaintext HTTP; PC server is down while logged out; warming adds billed requests.

## What Goes Where
- **Implementation Steps**: dotfiles config, PC helper, PC unit, stow integration, fish cleanup, tests.
- **Post-Completion**: vmbox repo unit plan, manual PC verification, manual vmbox verification, warming observation, accepted risks.

## Implementation Steps

### Task 1: Add the PC service.json init/rotate helper with tests

**Files:**
- Create: `scripts/tests/test-opencode-service-init.sh`
- Create: `scripts/opencode-service-init.sh`

- [x] write `scripts/tests/test-opencode-service-init.sh` first: fake HOME under `mktemp -d`, pass/fail/skip counters, no root, no network, helper path resolved from the repo
- [x] add cases: new file has exactly `hostname`, `port`, `password`; password matches `^[0-9a-f]{64}$`; mode `0600`; parent directory created
- [x] add cases: rerun keeps the password and forces `0.0.0.0:4096`; extra keys are removed; missing or empty password generates one; a non-empty malformed password is preserved; `--rotate` changes the password; `--rotate` on a missing file creates it; invalid JSON exits non-zero and leaves the file byte-identical; unknown argument prints usage and exits 2
- [x] add cases: stdout and stderr never contain the password; run helper twice and compare the password; assert the helper is executable with `test -x` and `find "$helper" -perm 0755` (do not use `git ls-files -s`; the file is untracked at this gate)
- [x] run `bash scripts/tests/test-opencode-service-init.sh` - must fail because the helper is missing
- [x] implement `scripts/opencode-service-init.sh` with `#!/usr/bin/env bash`, `--rotate`, `jq` check, password generation, preservation of a non-empty existing password, exact three-key output, temp-file write with `umask 077`, `chmod 0600`, atomic `mv`, and no secret output
- [x] `chmod +x scripts/opencode-service-init.sh`
- [x] run `bash scripts/tests/test-opencode-service-init.sh` - all cases must pass before task 2

### Task 2: Add server config keys and the static policy test

**Files:**
- Create: `scripts/tests/test-opencode-service-config.sh`
- Modify: `common/home/.config/opencode/opencode.json`

- [x] write `scripts/tests/test-opencode-service-config.sh` first: require `jq`, assert `opencode.json` parses, `warming == true`, `update == "disable"`, `share == "disabled"`, no `server` key, no `automations` key; keep the existing `$schema`
- [x] run `bash scripts/tests/test-opencode-service-config.sh` - must fail on the missing keys
- [x] add `"warming": true`, `"update": "disable"`, `"share": "disabled"` to `common/home/.config/opencode/opencode.json`; keep existing keys and formatting style
- [x] run `bash scripts/tests/test-opencode-service-config.sh` - config checks must pass before task 3

### Task 3: Harden the PC user unit and extend the policy test

**Files:**
- Modify: `common/home/.config/systemd/user/opencode.service`
- Modify: `scripts/tests/test-opencode-service-config.sh`

- [x] extend `scripts/tests/test-opencode-service-config.sh` with unit assertions: no `--hostname`, no `--port`, no `EnvironmentFile`, no `After=network.target`; has `--service`, `ExecCondition` on `service.json`, `PATH` with `%h/.local/bin`, `LimitNOFILE=65536`, `Restart=always`, `RestartSec=3`, `TimeoutStopSec=15`, `StartLimitIntervalSec=0`, and `WantedBy=default.target`
- [x] run the test - the newly added unit assertions must fail
- [x] edit `common/home/.config/systemd/user/opencode.service`: remove `--hostname`, `--port`, `EnvironmentFile`, and `After=network.target`; add `ExecCondition`; keep `PATH`, `LimitNOFILE=65536`, `Restart=always`, `RestartSec=3`, `TimeoutStopSec=15`, `StartLimitIntervalSec=0`, and `[Install] WantedBy=default.target`
- [x] update unit comments: `service.json` owns bind/auth; this is the PC user unit; the vmbox system unit is separate and must not be enabled here
- [x] run `systemd-analyze verify common/home/.config/systemd/user/opencode.service` when available, then run the policy test - must pass before task 4

### Task 4: Wire the helper into stow_pc and extend the stow tests

**Files:**
- Modify: `scripts/stow_pc.sh`
- Modify: `scripts/tests/test-stow-scripts.sh`

- [x] extend `scripts/tests/test-stow-scripts.sh`: add a shared `ORDER_LOG`; make each stub append its name (`stow`, `link-opencode`, `opencode-service-init`, `systemctl`); add a pc success case with a passing link stub (exit 0) and a passing service stub (exit 0); assert the exact line order and that `systemctl` is reached
- [x] add failure coverage: keep the existing failing link stub case; add a failing service stub case; assert both exit non-zero and never reach `systemctl`; scope order assertions to pc because `stow_mac.sh` does not call the service helper
- [x] run `bash scripts/tests/test-stow-scripts.sh` - the new order and failure cases must fail
- [x] add `bash "$STOW_DIR/scripts/opencode-service-init.sh"; or exit 1` to `scripts/stow_pc.sh` after `link-opencode.sh` and before `systemctl --user enable`
- [x] run `fish -n scripts/stow_pc.sh`
- [x] run `bash scripts/tests/test-stow-scripts.sh` - all cases must pass before task 5

### Task 5: Remove the dead fish wrapper and env reader

**Files:**
- Delete: `common/home/.config/fish/functions/opencode.fish`
- Delete: `common/home/.config/fish/conf.d/opencode.fish`
- Modify: `scripts/tests/test-opencode-service-config.sh`

- [x] extend `scripts/tests/test-opencode-service-config.sh`: assert both fish files are absent, no `--server http://127.0.0.1:4096` remains under `common/home/.config/fish`, no `server.env` reader remains, and `.gitignore` still contains `server.env` and `service.json`
- [x] run the test - absence checks must fail
- [x] delete `common/home/.config/fish/functions/opencode.fish` and `common/home/.config/fish/conf.d/opencode.fish`
- [x] run the test - fish cleanup checks must pass before task 6

### Task 6: Document server operations in AGENTS (dropped)

The shared global `common/home/.config/AGENTS.md` is not the right place for
OpenCode server operations. `opencode.json` blocks self-updates, and the helper
and unit comments carry the restart and bind/auth details. The AGENTS block and
its policy assertions were removed after review.

- [x] dropped: no AGENTS change

### Task 7: Verify acceptance criteria

- [x] run `bash scripts/tests/test-opencode-service-init.sh`
- [x] run `bash scripts/tests/test-opencode-service-config.sh`
- [x] run `bash scripts/tests/test-stow-scripts.sh`
- [x] run `bash scripts/tests/test-link-opencode.sh`
- [x] run `bash -n scripts/opencode-service-init.sh` and `fish -n scripts/stow_pc.sh`
- [x] run `git diff --check`
- [x] run `opencode debug config` and confirm the three new keys, no `server` block, and no `automations` key
- [x] run `git check-ignore -v common/home/.config/opencode/server.env` and `git check-ignore -v common/home/.config/opencode/service.json`; confirm both legacy and live secret paths stay ignored
- [x] verify every Overview item is implemented; confirm no vmbox repo file was changed in this plan

### Task 8: Finalize documentation and close the plan

**Files:**
- Modify: `docs/plans/20261208-opencode-server-settings.md`

- [x] review helper usage text, unit comments, and AGENTS wording for stale claims
- [x] run the full test set one final time
- [x] move this plan to `docs/plans/completed/20261208-opencode-server-settings.md`
- [x] report `git status --porcelain` and any changed file outside `docs/plans/`

### ➕ Task 9: Address critical review findings

- [x] pass the password to `jq` on stdin so it never enters argv
- [x] ignore leftover `.service.json.*` temp files so `sync-git.sh` cannot commit a secret
- [x] warn that a created or rotated password needs `systemctl --user restart opencode`

## Post-Completion
*Items requiring manual intervention or external systems - no checkboxes, informational only*

**vmbox repo plan**
- Create a separate plan in `/home/sbx/projects/vmbox` for `share/opencode-server.service`.
- Add `Environment=PATH=/home/sbx/.local/bin:/usr/local/bin:/usr/bin:/bin`.
- Add `LimitNOFILE=65536`, `Restart=always`, `RestartSec=3`, `TimeoutStopSec=15`.
- Add `StartLimitIntervalSec=0` in `[Unit]`.
- Keep `ExecCondition` on `service.json` and the `User=sbx`, `Group=sbx`, `WorkingDirectory`, `HOME` directives.
- Disable the stale dotfiles user unit on the VM: `systemctl --user disable --now opencode`. Do this before or with the unit hardening, so a login cannot start a second server on port 4096.

**Manual PC verification**
- Run `bash scripts/opencode-service-init.sh`.
- Confirm `service.json` has exactly `hostname=0.0.0.0`, `port=4096`, a non-empty password (new values are 64 hex), and mode `0600`.
- Remove stale fish links or files if they remain after the repo deletion: `rm -f ~/.config/fish/functions/opencode.fish ~/.config/fish/conf.d/opencode.fish` (or re-run `scripts/stow_pc.sh`). Then open a new shell; a cached function can survive the file deletion.
- Run `systemctl --user daemon-reload`, then `systemctl --user restart opencode`.
- Confirm `ss -ltnp | grep :4096` shows `0.0.0.0:4096`.
- Confirm `/api/session` returns 401 without auth and 200 with `-u opencode:<password>`.
- Open a new fish shell and confirm `opencode api GET /api/session` works without the wrapper.
- Call the API from another tailnet device with `OPENCODE_PASSWORD` set.
- Confirm `systemctl --user is-active opencode` is active while logged in and inactive after logout.

**Manual vmbox verification**
- After the vmbox plan lands, run `sudo systemctl daemon-reload` and `sudo systemctl restart opencode-server`.
- Confirm `systemctl show -p LimitNOFILE -p Restart -p RestartSec -p Environment opencode-server` has the new values.
- Confirm `systemctl --user is-active opencode` remains inactive.
- Confirm API 401/200 and the listener on `0.0.0.0:4096`.
- Confirm no password appears in `journalctl -u opencode-server`.

**Warming observation**
- After a real session request, optionally inspect logs for warming activity. Do not run a timed cost test.

**Accepted risks**
- PC binds `0.0.0.0:4096` on a trusted LAN. The password crosses plaintext HTTP when used from another LAN device. The OpenCode config auto-accepts permissions, so the API gives full shell access as `sbx`.
- The PC server is unavailable while logged out because linger is not enabled.
- Warming adds billed provider requests. Shorter intervals or more open sessions increase volume.
- Existing VMs may keep an enabled but inactive dotfiles user unit. The vmbox plan disables it; do not re-enable it. The vmbox system unit owns the port.
