#!/usr/bin/env bash
# Tests for the opencode integration in scripts/stow_pc.sh and
# scripts/stow_mac.sh.
#
# Run directly: bash scripts/tests/test-stow-scripts.sh
#
# Each case copies one real stow script into a temp tree next to a fake
# scripts/link-opencode.sh that fails. Fake stow and systemctl binaries are
# placed first on PATH. The script must abort on the helper failure and must
# never reach systemctl.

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

assert_status_nonzero() {
  # actual description
  if [ "$1" -ne 0 ]; then
    ok "$2"
  else
    not_ok "$2 (exit status was 0)"
  fi
}

write_stub() {
  # path content
  printf '%s\n' "$2" > "$1"
  chmod +x "$1"
}

run_stow_script() {
  # script-name label [stow-exit-status]
  script_name=$1
  label=$2
  stow_exit=${3:-0}
  case_dir=$work/$label
  fixture_repo=$case_dir/repo
  fixture_home=$case_dir/home
  bin_dir=$case_dir/bin

  mkdir -p "$fixture_repo/scripts" "$fixture_home" "$bin_dir" "$case_dir/cwd" || exit 1
  cp "$repo_dir/scripts/$script_name" "$fixture_repo/scripts/$script_name" || exit 1

  write_stub "$fixture_repo/scripts/link-opencode.sh" '#!/usr/bin/env bash
: > "$HELPER_MARKER"
exit 1'

  write_stub "$bin_dir/stow" '#!/usr/bin/env bash
: > "$STOW_MARKER"
exit '"$stow_exit"

  write_stub "$bin_dir/systemctl" '#!/usr/bin/env bash
: > "$SYSTEMCTL_MARKER"
exit 0'

  run_status=0
  (
    cd "$case_dir/cwd" || exit 1
    PATH="$bin_dir:$PATH" \
    HOME="$fixture_home" \
    HELPER_MARKER="$case_dir/helper-called" \
    STOW_MARKER="$case_dir/stow-called" \
    SYSTEMCTL_MARKER="$case_dir/systemctl-called" \
    fish "$fixture_repo/scripts/$script_name" >"$case_dir/stdout" 2>"$case_dir/stderr"
  ) || run_status=$?

  if [ "$stow_exit" -ne 0 ]; then
    assert_status_nonzero "$run_status" "$script_name: exits non-zero when stow fails"
    if [ -f "$case_dir/helper-called" ]; then
      not_ok "$script_name: helper ran after a stow failure"
    else
      ok "$script_name: helper is not called after a stow failure"
    fi
    if [ ! -f "$case_dir/systemctl-called" ]; then
      ok "$script_name: systemctl is not reached after a stow failure"
    else
      not_ok "$script_name: systemctl ran despite a stow failure"
    fi
    return 0
  fi

  assert_status_nonzero "$run_status" "$script_name: exits non-zero when the helper fails"
  if [ -f "$case_dir/stow-called" ]; then
    ok "$script_name: stow ran before the helper"
  else
    not_ok "$script_name: stow did not run"
  fi
  if [ -f "$case_dir/helper-called" ]; then
    ok "$script_name: the helper was invoked"
  else
    not_ok "$script_name: the helper was not invoked"
  fi
  if [ ! -f "$case_dir/systemctl-called" ]; then
    ok "$script_name: systemctl is not reached after a helper failure"
  else
    not_ok "$script_name: systemctl ran despite a helper failure"
  fi
}

if ! command -v fish >/dev/null 2>&1; then
  skip "fish is not installed; the fish stow scripts were not exercised"
  printf '\n%d passed, %d failed, %d skipped\n' "$pass" "$fail" "$skipped"
  exit 0
fi

run_stow_script stow_pc.sh pc
run_stow_script stow_mac.sh mac
run_stow_script stow_pc.sh pc-stow-failure 1
run_stow_script stow_mac.sh mac-stow-failure 1

printf '\n%d passed, %d failed, %d skipped\n' "$pass" "$fail" "$skipped"
if [ "$fail" -ne 0 ]; then
  exit 1
fi
exit 0
