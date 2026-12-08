#!/usr/bin/env bash
# Tests for the opencode integration in scripts/stow_pc.sh and
# scripts/stow_mac.sh.
#
# Run directly: bash scripts/tests/test-stow-scripts.sh
#
# Each case copies one real stow script into a temp tree next to fake
# link-opencode.sh and opencode-service-init.sh helpers. Fake stow and
# systemctl binaries are placed first on PATH. Every stub appends its name to
# one shared order log so the test can assert the call order. Failures must
# abort before systemctl.

set -u

tests_dir=$(cd "$(dirname "$0")" && pwd -P) || exit 1
repo_dir=$(dirname "$(dirname "$tests_dir")")

work=$(mktemp -d "${TMPDIR:-/tmp}/test-stow-scripts.XXXXXX") || exit 1
trap 'rm -rf "$work"' EXIT HUP INT TERM

pass=0
fail=0
skipped=0

ok() {
  pass=$((pass + 1))
  printf 'ok - %s\n' "$1"
}

not_ok() {
  fail=$((fail + 1))
  printf 'not ok - %s\n' "$1"
}

skip() {
  skipped=$((skipped + 1))
  printf 'skip - %s\n' "$1"
}

assert_status() {
  # expected actual description
  if [ "$1" -eq "$2" ]; then
    ok "$3"
  else
    not_ok "$3 (expected exit $1, got $2)"
  fi
}

assert_status_nonzero() {
  # actual description
  if [ "$1" -ne 0 ]; then
    ok "$2"
  else
    not_ok "$2 (exit status was 0)"
  fi
}

assert_marker() {
  # path expected description
  if [ "$2" -eq 1 ]; then
    if [ -f "$1" ]; then ok "$3"; else not_ok "$3"; fi
  else
    if [ ! -f "$1" ]; then ok "$3"; else not_ok "$3"; fi
  fi
}

assert_order() {
  # path expected description
  actual=$(cat "$1" 2>/dev/null)
  if [ "$actual" = "$2" ]; then
    ok "$3"
  else
    not_ok "$3 (order is '$actual', expected '$2')"
  fi
}

write_stub() {
  # path content
  printf '%s\n' "$2" > "$1"
  chmod +x "$1"
}

run_stow_script() {
  # script-name label stow-exit link-exit init-exit
  script_name=$1
  label=$2
  stow_exit=$3
  link_exit=$4
  init_exit=$5
  case_dir=$work/$label
  fixture_repo=$case_dir/repo
  fixture_home=$case_dir/home
  bin_dir=$case_dir/bin
  order_log=$case_dir/order

  mkdir -p "$fixture_repo/scripts" "$fixture_home" "$bin_dir" "$case_dir/cwd" || exit 1
  cp "$repo_dir/scripts/$script_name" "$fixture_repo/scripts/$script_name" || exit 1

  # shellcheck disable=SC2016 # $ORDER_LOG and the markers expand in the stub at run time
  write_stub "$fixture_repo/scripts/link-opencode.sh" '#!/usr/bin/env bash
printf "link-opencode\n" >> "$ORDER_LOG"
: > "$HELPER_MARKER"
exit '"$link_exit"

  # shellcheck disable=SC2016 # $ORDER_LOG and the markers expand in the stub at run time
  write_stub "$fixture_repo/scripts/opencode-service-init.sh" '#!/usr/bin/env bash
printf "opencode-service-init\n" >> "$ORDER_LOG"
: > "$INIT_MARKER"
exit '"$init_exit"

  # shellcheck disable=SC2016 # $ORDER_LOG and the markers expand in the stub at run time
  write_stub "$bin_dir/stow" '#!/usr/bin/env bash
printf "stow\n" >> "$ORDER_LOG"
: > "$STOW_MARKER"
exit '"$stow_exit"

  # shellcheck disable=SC2016 # $ORDER_LOG and the markers expand in the stub at run time
  write_stub "$bin_dir/systemctl" '#!/usr/bin/env bash
printf "systemctl\n" >> "$ORDER_LOG"
: > "$SYSTEMCTL_MARKER"
exit 0'

  run_status=0
  (
    cd "$case_dir/cwd" || exit 1
    PATH="$bin_dir:$PATH" \
    HOME="$fixture_home" \
    ORDER_LOG="$order_log" \
    HELPER_MARKER="$case_dir/helper-called" \
    INIT_MARKER="$case_dir/init-called" \
    STOW_MARKER="$case_dir/stow-called" \
    SYSTEMCTL_MARKER="$case_dir/systemctl-called" \
    fish "$fixture_repo/scripts/$script_name" >"$case_dir/stdout" 2>"$case_dir/stderr"
  ) || run_status=$?

  if [ "$stow_exit" -eq 0 ]; then
    stow_ran=1
  else
    stow_ran=0
  fi
  assert_marker "$case_dir/stow-called" 1 "$script_name: stow runs"
  assert_marker "$case_dir/helper-called" "$stow_ran" "$script_name: the link helper runs only after a successful stow"

  return 0
}

case_pc_success() {
  run_stow_script stow_pc.sh pc-success 0 0 0
  assert_status 0 "$run_status" "pc success: script exits 0"
  assert_marker "$case_dir/init-called" 1 "pc success: the service init helper was invoked"
  assert_marker "$case_dir/systemctl-called" 1 "pc success: systemctl is reached"
  assert_order "$order_log" 'stow
stow
stow
link-opencode
opencode-service-init
systemctl' "pc success: the stow calls, link-opencode, opencode-service-init, systemctl run in that order"
}

case_pc_link_failure() {
  run_stow_script stow_pc.sh pc-link-failure 0 1 0
  assert_status_nonzero "$run_status" "pc link failure: script exits non-zero"
  assert_marker "$case_dir/init-called" 0 "pc link failure: the service init helper does not run"
  assert_order "$order_log" 'stow
stow
stow
link-opencode' "pc link failure: the script stops after link-opencode"
}

case_pc_init_failure() {
  run_stow_script stow_pc.sh pc-init-failure 0 0 1
  assert_status_nonzero "$run_status" "pc init failure: script exits non-zero"
  assert_order "$order_log" 'stow
stow
stow
link-opencode
opencode-service-init' "pc init failure: the script stops after opencode-service-init"
}

case_pc_stow_failure() {
  run_stow_script stow_pc.sh pc-stow-failure 1 0 0
  assert_status_nonzero "$run_status" "pc stow failure: script exits non-zero"
  assert_order "$order_log" 'stow' "pc stow failure: no later step runs"
}

case_mac_link_failure() {
  run_stow_script stow_mac.sh mac-link-failure 0 1 0
  assert_status_nonzero "$run_status" "mac link failure: script exits non-zero"
  if [ -f "$case_dir/helper-called" ]; then
    ok "mac link failure: the link helper was invoked"
  else
    not_ok "mac link failure: the link helper was not invoked"
  fi
  if [ -f "$case_dir/systemctl-called" ]; then
    not_ok "mac link failure: systemctl ran"
  else
    ok "mac link failure: systemctl is not reached"
  fi
}

case_mac_stow_failure() {
  run_stow_script stow_mac.sh mac-stow-failure 1 0 0
  assert_status_nonzero "$run_status" "mac stow failure: script exits non-zero"
  if [ -f "$case_dir/helper-called" ]; then
    not_ok "mac stow failure: the link helper ran after a stow failure"
  else
    ok "mac stow failure: the link helper is not called after a stow failure"
  fi
}

if ! command -v fish >/dev/null 2>&1; then
  skip "fish is not installed; the fish stow scripts were not exercised"
  printf '\n%d passed, %d failed, %d skipped\n' "$pass" "$fail" "$skipped"
  exit 0
fi

case_pc_success
case_pc_link_failure
case_pc_init_failure
case_pc_stow_failure
case_mac_link_failure
case_mac_stow_failure

printf '\n%d passed, %d failed, %d skipped\n' "$pass" "$fail" "$skipped"
if [ "$fail" -ne 0 ]; then
  exit 1
fi
exit 0
