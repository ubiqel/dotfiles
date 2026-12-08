#!/usr/bin/env bash
# Tests for scripts/opencode-service-init.sh.
#
# Run directly: bash scripts/tests/test-opencode-service-init.sh
#
# No root and no network. Every case runs the helper with a fake HOME under one
# mktemp directory, so the real $HOME is never touched.

set -u

tests_dir=$(cd "$(dirname "$0")" && pwd -P) || exit 1
repo_dir=$(dirname "$(dirname "$tests_dir")")
helper=$repo_dir/scripts/opencode-service-init.sh

work=$(mktemp -d "${TMPDIR:-/tmp}/test-opencode-service-init.XXXXXX") || exit 1
trap 'rm -rf "$work"' EXIT HUP INT TERM

if ! command -v jq >/dev/null 2>&1; then
  printf 'jq is required for these tests\n' >&2
  exit 1
fi
real_jq=$(command -v jq)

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

assert_status() {
  # expected actual description
  if [ "$1" -eq "$2" ]; then
    ok "$3"
  else
    not_ok "$3 (expected exit $1, got $2)"
  fi
}

assert_file() {
  if [ -f "$1" ]; then ok "$2"; else not_ok "$2"; fi
}

assert_file_contains() {
  # path fixed-string description
  if [ -f "$1" ] && grep -Fq -- "$2" "$1"; then
    ok "$3"
  else
    not_ok "$3"
  fi
}

assert_mode() {
  # path expected description
  actual=$(stat -c %a "$1" 2>/dev/null)
  if [ "$actual" = "$2" ]; then
    ok "$3"
  else
    not_ok "$3 (mode is '$actual', expected '$2')"
  fi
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

assert_key_order() {
  # file expected description
  actual=$(jq -r 'keys_unsorted | join(",")' "$1" 2>/dev/null)
  if [ "$actual" = "$2" ]; then
    ok "$3"
  else
    not_ok "$3 (keys are '$actual', expected '$2')"
  fi
}

assert_password() {
  # file description
  actual=$(jq -r '.password' "$1" 2>/dev/null)
  if printf '%s' "$actual" | grep -Eq '^[0-9a-f]{64}$'; then
    ok "$2"
  else
    not_ok "$2 (password is not 64 lowercase hex)"
  fi
}

assert_no_secret() {
  # file_with_secret stream_file description
  secret=$(jq -r '.password' "$1" 2>/dev/null)
  if [ -n "$secret" ] && grep -Fq -- "$secret" "$2"; then
    not_ok "$3"
  else
    ok "$3"
  fi
}

setup_case() {
  case_name=$1
  case_dir=$work/$case_name
  fixture_home=$case_dir/home
  service_file=$fixture_home/.config/opencode/service.json
  case_out=$case_dir/stdout
  case_err=$case_dir/stderr

  mkdir -p "$fixture_home" || exit 1
}

run_helper() {
  helper_status=0
  HOME=$fixture_home bash "$helper" "$@" >"$case_out" 2>"$case_err" || helper_status=$?
}

helper_missing_case() {
  if [ ! -f "$helper" ]; then
    not_ok "helper is missing: $helper"
    return 1
  fi
  return 0
}

case_new_file() {
  setup_case new-file
  run_helper
  assert_status 0 "$helper_status" "new file: helper exits 0"
  assert_file "$service_file" "new file: service.json is created"
  assert_key_order "$service_file" 'hostname,port,password' "new file: exactly hostname, port, password in that order"
  assert_json_value "$service_file" '.hostname' '0.0.0.0' "new file: hostname is 0.0.0.0"
  assert_json_value "$service_file" '.port' '4096' "new file: port is 4096"
  assert_password "$service_file" "new file: password is 64 lowercase hex"
  assert_mode "$service_file" 600 "new file: mode is 0600"
  if [ -d "$fixture_home/.config/opencode" ]; then
    ok "new file: parent directory is created"
  else
    not_ok "new file: parent directory is not created"
  fi
}

case_rerun() {
  setup_case rerun
  run_helper
  assert_status 0 "$helper_status" "rerun: first run exits 0"
  first_password=$(jq -r '.password' "$service_file")
  jq '.hostname = "127.0.0.1" | .port = 1234 | .extra = "remove-me"' "$service_file" > "$case_dir/edited.json"
  mv "$case_dir/edited.json" "$service_file"
  chmod 644 "$service_file"
  run_helper
  assert_status 0 "$helper_status" "rerun: second run exits 0"
  if [ "$(jq -r '.password' "$service_file")" = "$first_password" ]; then
    ok "rerun: password is kept"
  else
    not_ok "rerun: password changed"
  fi
  assert_json_value "$service_file" '.hostname' '0.0.0.0' "rerun: hostname is forced to 0.0.0.0"
  assert_json_value "$service_file" '.port' '4096' "rerun: port is forced to 4096"
  assert_key_order "$service_file" 'hostname,port,password' "rerun: extra keys are removed"
  assert_mode "$service_file" 600 "rerun: mode is 0600"
  if grep -Fq 'restart the PC user unit' "$case_err"; then
    not_ok "rerun: no restart warning when the password is kept"
  else
    ok "rerun: no restart warning when the password is kept"
  fi
}

case_empty_password() {
  setup_case empty-password
  mkdir -p "$(dirname "$service_file")"
  printf '{"hostname":"10.0.0.1","port":9,"password":""}\n' > "$service_file"
  run_helper
  assert_status 0 "$helper_status" "empty password: helper exits 0"
  assert_password "$service_file" "empty password: a 64-hex password is generated"
  assert_json_value "$service_file" '.hostname' '0.0.0.0' "empty password: hostname is forced"
  assert_json_value "$service_file" '.port' '4096' "empty password: port is forced"
}

case_missing_password() {
  setup_case missing-password
  mkdir -p "$(dirname "$service_file")"
  printf '{"hostname":"10.0.0.1","port":9}\n' > "$service_file"
  run_helper
  assert_status 0 "$helper_status" "missing password: helper exits 0"
  assert_password "$service_file" "missing password: a 64-hex password is generated"
  assert_key_order "$service_file" 'hostname,port,password' "missing password: the password key is added"
}

case_malformed_password() {
  setup_case malformed-password
  mkdir -p "$(dirname "$service_file")"
  printf '{"hostname":"0.0.0.0","port":4096,"password":"not-64-hex"}\n' > "$service_file"
  run_helper
  assert_status 0 "$helper_status" "malformed password: helper exits 0"
  assert_json_value "$service_file" '.password' 'not-64-hex' "malformed password: a non-empty password is preserved"
}

case_rotate() {
  setup_case rotate
  run_helper
  assert_status 0 "$helper_status" "rotate: seed run exits 0"
  old_password=$(jq -r '.password' "$service_file")
  run_helper --rotate
  assert_status 0 "$helper_status" "rotate: --rotate exits 0"
  new_password=$(jq -r '.password' "$service_file")
  if [ "$new_password" != "$old_password" ]; then
    ok "rotate: password is changed"
  else
    not_ok "rotate: password did not change"
  fi
  assert_password "$service_file" "rotate: new password is 64 lowercase hex"
  assert_json_value "$service_file" '.hostname' '0.0.0.0' "rotate: hostname stays 0.0.0.0"
  assert_json_value "$service_file" '.port' '4096' "rotate: port stays 4096"
  assert_mode "$service_file" 600 "rotate: mode is 0600"
  assert_file_contains "$case_err" 'systemctl --user restart opencode' "rotate: the restart requirement is reported"
}

case_rotate_missing() {
  setup_case rotate-missing
  run_helper --rotate
  assert_status 0 "$helper_status" "rotate missing: --rotate exits 0"
  assert_file "$service_file" "rotate missing: service.json is created"
  assert_password "$service_file" "rotate missing: password is 64 lowercase hex"
  assert_json_value "$service_file" '.hostname' '0.0.0.0' "rotate missing: hostname is 0.0.0.0"
  assert_json_value "$service_file" '.port' '4096' "rotate missing: port is 4096"
  assert_mode "$service_file" 600 "rotate missing: mode is 0600"
}

case_invalid_json() {
  setup_case invalid-json
  mkdir -p "$(dirname "$service_file")"
  printf 'not json {]\n' > "$service_file"
  chmod 600 "$service_file"
  cp -p "$service_file" "$case_dir/before.json"
  run_helper
  if [ "$helper_status" -ne 0 ]; then
    ok "invalid json: helper exits non-zero"
  else
    not_ok "invalid json: helper exits 0"
  fi
  if cmp -s "$service_file" "$case_dir/before.json"; then
    ok "invalid json: the file is byte-identical"
  else
    not_ok "invalid json: the file changed"
  fi
}

case_unknown_argument() {
  setup_case unknown-argument
  run_helper --bogus
  assert_status 2 "$helper_status" "unknown argument: helper exits 2"
  if grep -qi 'usage' "$case_err"; then
    ok "unknown argument: usage is printed to stderr"
  else
    not_ok "unknown argument: usage is not printed to stderr"
  fi
  if [ ! -e "$service_file" ]; then
    ok "unknown argument: no file is created"
  else
    not_ok "unknown argument: a file was created"
  fi
}

case_no_secret_output() {
  setup_case no-secret-output
  run_helper
  assert_status 0 "$helper_status" "no secret output: helper exits 0"
  assert_no_secret "$service_file" "$case_out" "no secret output: the password is not on stdout"
  assert_no_secret "$service_file" "$case_err" "no secret output: the password is not on stderr"
}

case_executable() {
  if helper_missing_case; then
    if [ -x "$helper" ]; then
      ok "executable: helper is executable"
    else
      not_ok "executable: helper is not executable"
    fi
    if find "$helper" -perm 0755 | grep -q .; then
      ok "executable: helper mode is 0755"
    else
      not_ok "executable: helper mode is not 0755"
    fi
  fi
}

case_argv_no_secret() {
  setup_case argv-no-secret
  mkdir -p "$case_dir/bin"
  cat > "$case_dir/bin/jq" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$JQ_ARGV_LOG"
exec "$REAL_JQ" "$@"
EOF
  chmod +x "$case_dir/bin/jq"
  helper_status=0
  PATH="$case_dir/bin:$PATH" \
  HOME="$fixture_home" \
  REAL_JQ="$real_jq" \
  JQ_ARGV_LOG="$case_dir/jq-argv" \
  bash "$helper" >"$case_out" 2>"$case_err" || helper_status=$?
  assert_status 0 "$helper_status" "argv no secret: helper exits 0"
  if [ -s "$case_dir/jq-argv" ]; then
    ok "argv no secret: the jq wrapper logged calls"
  else
    not_ok "argv no secret: the jq wrapper logged no calls"
  fi
  assert_no_secret "$service_file" "$case_dir/jq-argv" "argv no secret: the password is not in jq argv"
}

case_new_file
case_rerun
case_empty_password
case_missing_password
case_malformed_password
case_rotate
case_rotate_missing
case_invalid_json
case_unknown_argument
case_no_secret_output
case_executable
case_argv_no_secret

printf '\n%d passed, %d failed, %d skipped\n' "$pass" "$fail" "$skipped"
if [ "$fail" -ne 0 ]; then
  exit 1
fi
exit 0
