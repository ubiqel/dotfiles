#!/usr/bin/env bash
# Create or repair the PC OpenCode server registration.
#
# service.json is the only owner of the listen address and the password for the
# PC user unit. The file lives at ~/.config/opencode/service.json and always
# has exactly three keys: hostname, port, and password.
#
# Usage: opencode-service-init.sh [--rotate]
#
# Without --rotate an existing non-empty password is kept, even when it is not
# 64 hex, so an existing client is not locked out. A missing or empty password
# gets a new 64-hex value. --rotate always replaces the password. The bind
# address is forced to 0.0.0.0:4096 on every run.
#
# Exit status: 0 success, 1 read/write error, 2 usage.

set -u

usage() {
  cat <<'EOF'
Usage: opencode-service-init.sh [--rotate]

Create or repair ~/.config/opencode/service.json. The file has exactly
hostname, port, and password. hostname is 0.0.0.0 and port is 4096.

Without --rotate an existing non-empty password is kept. A missing or empty
password gets a new 64-hex value. --rotate always replaces the password. After
a create or rotate, restart the user unit to apply it:
systemctl --user restart opencode.

Exit status: 0 success, 1 read/write error, 2 usage.
EOF
}

generate_password() {
  local value
  value=$(od -v -An -N32 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n') || return 1
  case "$value" in
    *[!0-9a-f]*|'') return 1 ;;
  esac
  if [ "${#value}" -ne 64 ]; then
    return 1
  fi
  printf '%s\n' "$value"
}

rotate=0
while [ $# -gt 0 ]; do
  case "$1" in
    --rotate)
      rotate=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf 'opencode-service-init: unknown argument: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if ! command -v jq >/dev/null 2>&1; then
  echo "opencode-service-init: jq is required" >&2
  exit 1
fi

if [ -z "${HOME:-}" ]; then
  echo "opencode-service-init: HOME is not set" >&2
  exit 1
fi

config_dir=$HOME/.config/opencode
service_file=$config_dir/service.json

existing_password=
if [ -f "$service_file" ]; then
  if ! jq -e 'type == "object"' "$service_file" >/dev/null 2>&1; then
    printf 'opencode-service-init: %s is not a valid JSON object; no changes made\n' "$service_file" >&2
    exit 1
  fi
  existing_password=$(jq -r 'if (.password | type) == "string" then .password else "" end' "$service_file") || {
    printf 'opencode-service-init: cannot read %s\n' "$service_file" >&2
    exit 1
  }
fi

if [ "$rotate" -eq 1 ]; then
  password=$(generate_password) || {
    echo "opencode-service-init: cannot generate a password from /dev/urandom" >&2
    exit 1
  }
  action=rotated
elif [ -n "$existing_password" ]; then
  password=$existing_password
  action=kept
else
  password=$(generate_password) || {
    echo "opencode-service-init: cannot generate a password from /dev/urandom" >&2
    exit 1
  }
  action=created
fi

if ! mkdir -p "$config_dir"; then
  printf 'opencode-service-init: cannot create %s\n' "$config_dir" >&2
  exit 1
fi

umask 077
tmp=$(mktemp "$config_dir/.service.json.XXXXXX") || {
  printf 'opencode-service-init: cannot create a temporary file in %s\n' "$config_dir" >&2
  exit 1
}
trap 'rm -f "$tmp"' EXIT HUP INT TERM

if ! printf '%s' "$password" | jq -R -s \
  '{hostname: "0.0.0.0", port: 4096, password: .}' > "$tmp"; then
  printf 'opencode-service-init: cannot write %s\n' "$tmp" >&2
  exit 1
fi

if ! chmod 0600 "$tmp"; then
  printf 'opencode-service-init: cannot set mode 0600 on %s\n' "$tmp" >&2
  exit 1
fi

if ! mv "$tmp" "$service_file"; then
  printf 'opencode-service-init: cannot move the new file to %s\n' "$service_file" >&2
  exit 1
fi

trap - EXIT HUP INT TERM
printf 'opencode-service-init: wrote %s (password %s)\n' "$service_file" "$action"
if [ "$action" != "kept" ]; then
  echo "opencode-service-init: restart the PC user unit to apply the new password: systemctl --user restart opencode" >&2
fi
