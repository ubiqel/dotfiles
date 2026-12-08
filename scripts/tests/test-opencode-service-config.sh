#!/usr/bin/env bash
# Static policy tests for the OpenCode server configuration.
#
# Run directly: bash scripts/tests/test-opencode-service-config.sh
#
# No root and no network. Every assertion reads a file from this repository.

set -u

tests_dir=$(cd "$(dirname "$0")" && pwd -P) || exit 1
repo_dir=$(dirname "$(dirname "$tests_dir")")

config_file=$repo_dir/common/home/.config/opencode/opencode.json
unit_file=$repo_dir/common/home/.config/systemd/user/opencode.service
fish_dir=$repo_dir/common/home/.config/fish
gitignore_file=$repo_dir/common/home/.config/opencode/.gitignore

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

# shellcheck disable=SC2329 # kept for the shared test-script layout
skip() {
  skipped=$((skipped + 1))
  printf 'skip - %s\n' "$1"
}

assert_json_value() {
  # file jq-filter expected description
  actual=$(jq -r "$2" "$1" 2>/dev/null)
  if [ "$actual" = "$3" ]; then
    ok "$4"
  else
    not_ok "$4 (value is '$actual', expected '$3')"
  fi
}

assert_json_absent() {
  # file jq-filter description
  if jq -e "$2" "$1" >/dev/null 2>&1; then
    not_ok "$3"
  else
    ok "$3"
  fi
}

assert_file_contains() {
  # path fixed-string description
  if [ -f "$1" ] && grep -Fq -- "$2" "$1"; then
    ok "$3"
  else
    not_ok "$3"
  fi
}

assert_file_lacks() {
  # path fixed-string description
  if [ -f "$1" ] && ! grep -Fq -- "$2" "$1"; then
    ok "$3"
  else
    not_ok "$3"
  fi
}

if ! command -v jq >/dev/null 2>&1; then
  printf 'jq is required for these tests\n' >&2
  exit 1
fi

test_config() {
  if [ ! -f "$config_file" ]; then
    not_ok "config: $config_file is missing"
    return
  fi
  if jq -e 'type == "object"' "$config_file" >/dev/null 2>&1; then
    ok "config: opencode.json parses as a JSON object"
  else
    not_ok "config: opencode.json does not parse as a JSON object"
    return
  fi
  # shellcheck disable=SC2016 # $schema is a jq field name, not a shell variable
  assert_json_value "$config_file" '."$schema"' 'https://opencode.ai/config.json' "config: the existing \$schema is kept"
  assert_json_value "$config_file" '.warming' 'true' "config: warming is true"
  assert_json_value "$config_file" '.update' 'disable' "config: update is disable"
  assert_json_value "$config_file" '.share' 'disabled' "config: share is disabled"
  assert_json_absent "$config_file" 'has("server")' "config: no server key"
  assert_json_absent "$config_file" 'has("automations")' "config: no automations key"
}

test_unit() {
  if [ ! -f "$unit_file" ]; then
    not_ok "unit: $unit_file is missing"
    return
  fi
  assert_file_lacks "$unit_file" '--hostname' "unit: ExecStart has no dead --hostname flag"
  assert_file_lacks "$unit_file" '--port' "unit: ExecStart has no dead --port flag"
  assert_file_lacks "$unit_file" 'EnvironmentFile' "unit: no EnvironmentFile is read"
  assert_file_lacks "$unit_file" 'After=network.target' "unit: no meaningless After=network.target"
  assert_file_contains "$unit_file" '--service' "unit: ExecStart uses --service"
  assert_file_contains "$unit_file" 'ExecCondition=/usr/bin/test -s %h/.config/opencode/service.json' "unit: ExecCondition requires service.json"
  assert_file_contains "$unit_file" 'PATH=%h/.local/bin:/usr/local/bin:/usr/bin:/bin' "unit: PATH puts the user local bin first"
  assert_file_contains "$unit_file" 'LimitNOFILE=65536' "unit: LimitNOFILE is 65536"
  assert_file_contains "$unit_file" 'Restart=always' "unit: Restart is always"
  assert_file_contains "$unit_file" 'RestartSec=3' "unit: RestartSec is 3"
  assert_file_contains "$unit_file" 'TimeoutStopSec=15' "unit: TimeoutStopSec is 15"
  assert_file_contains "$unit_file" 'StartLimitIntervalSec=0' "unit: StartLimitIntervalSec is 0"
  assert_file_contains "$unit_file" 'WantedBy=default.target' "unit: WantedBy is default.target"
}

test_fish_cleanup() {
  if [ ! -e "$fish_dir/functions/opencode.fish" ]; then
    ok "fish: the opencode wrapper function is absent"
  else
    not_ok "fish: the opencode wrapper function still exists"
  fi
  if [ ! -e "$fish_dir/conf.d/opencode.fish" ]; then
    ok "fish: the server.env reader is absent"
  else
    not_ok "fish: the server.env reader still exists"
  fi
  if [ -d "$fish_dir" ] && grep -RFq -- '--server http://127.0.0.1:4096' "$fish_dir"; then
    not_ok "fish: a hard-coded --server URL remains"
  else
    ok "fish: no hard-coded --server URL remains"
  fi
  if [ -d "$fish_dir" ] && grep -RFq -- 'server.env' "$fish_dir"; then
    not_ok "fish: a server.env reader remains"
  else
    ok "fish: no server.env reader remains"
  fi
  assert_file_contains "$gitignore_file" 'server.env' "gitignore: server.env stays ignored"
  assert_file_contains "$gitignore_file" 'service.json' "gitignore: service.json stays ignored"
  assert_file_contains "$gitignore_file" '.service.json.*' "gitignore: leftover temp files stay ignored"
}

test_config
test_unit
test_fish_cleanup

printf '\n%d passed, %d failed, %d skipped\n' "$pass" "$fail" "$skipped"
if [ "$fail" -ne 0 ]; then
  exit 1
fi
exit 0
