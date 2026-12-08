#!/usr/bin/env bash
# Tests for scripts/link-opencode.sh.
#
# Run directly: bash scripts/tests/test-link-opencode.sh
#
# No root and no network. Every case runs the helper from a fake repo against
# a fake HOME under one mktemp directory, so the real $HOME is never touched.

set -u

tests_dir=$(cd "$(dirname "$0")" && pwd -P) || exit 1
repo_dir=$(dirname "$(dirname "$tests_dir")")
helper=$repo_dir/scripts/link-opencode.sh

work=$(mktemp -d "${TMPDIR:-/tmp}/test-link-opencode.XXXXXX") || exit 1
trap 'rm -rf "$work"' EXIT HUP INT TERM

if command -v stow >/dev/null 2>&1; then
  have_stow=1
else
  have_stow=0
fi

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

assert_link_to() {
  # link expected description
  actual=$(readlink "$1" 2>/dev/null)
  if [ "$actual" = "$2" ]; then
    ok "$3"
  else
    not_ok "$3 (link is '$actual', expected '$2')"
  fi
}

assert_content() {
  # path expected description
  if [ -f "$1" ] && [ "$(cat "$1")" = "$2" ]; then
    ok "$3"
  else
    not_ok "$3"
  fi
}

assert_same_file() {
  # first second description
  if cmp -s "$1" "$2"; then
    ok "$3"
  else
    not_ok "$3"
  fi
}

assert_dir() {
  if [ -d "$1" ]; then ok "$2"; else not_ok "$2"; fi
}

assert_symlink() {
  if [ -L "$1" ]; then ok "$2"; else not_ok "$2"; fi
}

assert_not_symlink() {
  if [ ! -L "$1" ]; then ok "$2"; else not_ok "$2"; fi
}

setup_fixture() {
  case_name=$1
  case_dir=$work/$case_name
  fixture_repo=$case_dir/repo
  fixture_home=$case_dir/home
  fixture_src=$fixture_repo/common/home/.config/opencode
  case_out=$case_dir/stdout
  case_err=$case_dir/stderr

  if [ ! -f "$helper" ]; then
    not_ok "$case_name: helper is missing: $helper"
    return 1
  fi

  mkdir -p "$fixture_repo/scripts" "$fixture_src" "$fixture_home" || exit 1
  cp "$helper" "$fixture_repo/scripts/link-opencode.sh" || exit 1
  chmod +x "$fixture_repo/scripts/link-opencode.sh"
  canon_src=$(cd "$fixture_src" && pwd -P) || exit 1
  printf '{"cli":1}\n' > "$fixture_src/cli.json"
  printf '# agents\n' > "$fixture_src/AGENTS.md"
  helper_status=0
  return 0
}

run_helper() {
  helper_status=0
  HOME=$fixture_home bash "$fixture_repo/scripts/link-opencode.sh" "$@" >"$case_out" 2>"$case_err" || helper_status=$?
}

case_missing_target() {
  setup_fixture missing-target || return 1
  run_helper
  assert_status 0 "$helper_status" "missing target: helper exits 0"
  assert_dir "$fixture_home/.config" "missing target: parent .config is created"
  assert_symlink "$fixture_home/.config/opencode" "missing target: opencode is one directory symlink"
  assert_link_to "$fixture_home/.config/opencode" "$canon_src" "missing target: link points at the canonical source"
}

case_target_option() {
  setup_fixture target-option || return 1
  ignored_home=$case_dir/ignored-home
  mkdir -p "$ignored_home"
  helper_status=0
  HOME=$ignored_home bash "$fixture_repo/scripts/link-opencode.sh" --target "$fixture_home" >"$case_out" 2>"$case_err" || helper_status=$?
  assert_status 0 "$helper_status" "--target: helper exits 0"
  assert_symlink "$fixture_home/.config/opencode" "--target: link is created under the given HOME"
  assert_link_to "$fixture_home/.config/opencode" "$canon_src" "--target: link points at the canonical source"
  if [ ! -e "$ignored_home/.config/opencode" ]; then
    ok "--target: \$HOME is not used when --target is given"
  else
    not_ok "--target: \$HOME was modified despite --target"
  fi
}

case_correct_absolute_link() {
  setup_fixture correct-absolute || return 1
  mkdir -p "$fixture_home/.config"
  ln -s "$canon_src" "$fixture_home/.config/opencode"
  run_helper
  assert_status 0 "$helper_status" "correct absolute link: helper exits 0"
  assert_link_to "$fixture_home/.config/opencode" "$canon_src" "correct absolute link: link is left untouched"
}

case_correct_relative_link() {
  setup_fixture correct-relative || return 1
  mkdir -p "$fixture_home/.config"
  ln -s "../../repo/common/home/.config/opencode" "$fixture_home/.config/opencode"
  if [ "$fixture_home/.config/opencode" -ef "$fixture_src" ]; then
    ok "correct relative link: fixture resolves to the source"
  else
    not_ok "correct relative link: fixture does not resolve to the source"
    return 1
  fi
  run_helper
  assert_status 0 "$helper_status" "correct relative link: helper exits 0"
  assert_link_to "$fixture_home/.config/opencode" "../../repo/common/home/.config/opencode" "correct relative link: relative link is left untouched"
}

case_wrong_link() {
  setup_fixture wrong-link || return 1
  mkdir -p "$fixture_home/.config" "$case_dir/elsewhere"
  ln -s "$case_dir/elsewhere" "$fixture_home/.config/opencode"
  run_helper
  assert_status 1 "$helper_status" "wrong link: helper exits 1"
  assert_symlink "$fixture_home/.config/opencode" "wrong link: the symlink is still there"
  assert_link_to "$fixture_home/.config/opencode" "$case_dir/elsewhere" "wrong link: the link is unchanged"
  assert_dir "$case_dir/elsewhere" "wrong link: the link destination still exists"
}

case_folded_parent() {
  setup_fixture folded-parent || return 1
  ln -s "$fixture_repo/common/home/.config" "$fixture_home/.config"
  if [ "$fixture_home/.config/opencode" -ef "$fixture_src" ]; then
    ok "folded parent: target resolves to the source directory"
  else
    not_ok "folded parent: fixture does not resolve to the source directory"
    return 1
  fi
  run_helper
  assert_status 0 "$helper_status" "folded parent: helper exits 0"
  assert_symlink "$fixture_home/.config" "folded parent: the parent symlink is kept"
  assert_link_to "$fixture_home/.config" "$fixture_repo/common/home/.config" "folded parent: the parent link is unchanged"
  assert_content "$fixture_src/cli.json" '{"cli":1}' "folded parent: source files are kept"
}

case_migration() {
  setup_fixture migration || return 1
  dst=$fixture_home/.config/opencode
  mkdir -p "$dst/deep/dir"
  ln -s "$fixture_src/cli.json" "$dst/cli.json"
  cp -p "$fixture_src/AGENTS.md" "$dst/AGENTS.md"
  printf 'local-env' > "$dst/deep/dir/local.env"
  printf '{"service":true}' > "$dst/service.json"
  chmod 600 "$dst/service.json"
  run_helper
  assert_status 0 "$helper_status" "migration: helper exits 0"
  assert_symlink "$dst" "migration: target becomes one directory symlink"
  assert_link_to "$dst" "$canon_src" "migration: link points at the canonical source"
  assert_same_file "$dst/deep/dir/local.env" "$fixture_src/deep/dir/local.env" "migration: nested local-only file is moved into a new source subdirectory"
  assert_same_file "$dst/service.json" "$fixture_src/service.json" "migration: top-level local-only file is moved into the source"
  assert_content "$fixture_src/deep/dir/local.env" 'local-env' "migration: nested local-only file keeps its content"
  if grep -q "copied local file" "$case_out"; then
    ok "migration: each copied local file is reported"
  else
    not_ok "migration: copied local files are not reported"
  fi
}

case_migration_source_symlink() {
  setup_fixture migration-source-symlink || return 1
  printf '# shared agents' > "$fixture_repo/common/home/.config/AGENTS.md"
  rm -f "$fixture_src/AGENTS.md"
  ln -s ../AGENTS.md "$fixture_src/AGENTS.md"
  dst=$fixture_home/.config/opencode
  mkdir -p "$dst"
  ln -s "$fixture_src/AGENTS.md" "$dst/AGENTS.md"
  ln -s "$fixture_src/gone.json" "$dst/gone.json"
  run_helper
  assert_status 0 "$helper_status" "source symlink: helper exits 0"
  assert_symlink "$dst" "source symlink: target becomes one directory symlink"
  assert_link_to "$dst" "$canon_src" "source symlink: link points at the canonical source"
  assert_symlink "$fixture_src/AGENTS.md" "source symlink: the source AGENTS.md stays a symlink"
  assert_content "$fixture_repo/common/home/.config/AGENTS.md" '# shared agents' "source symlink: the AGENTS.md target is unchanged"
  assert_content "$dst/AGENTS.md" '# shared agents' "source symlink: AGENTS.md still resolves through the source"
}

case_service_mode() {
  setup_fixture service-mode || return 1
  dst=$fixture_home/.config/opencode
  mkdir -p "$dst"
  printf 'secret' > "$dst/service.json"
  chmod 600 "$dst/service.json"
  run_helper
  assert_status 0 "$helper_status" "service.json mode: helper exits 0"
  if find "$fixture_src" -name service.json -perm 0600 | grep -q .; then
    ok "service.json mode: 0600 is preserved in the source"
  else
    not_ok "service.json mode: 0600 was not preserved in the source"
  fi
  assert_content "$fixture_src/service.json" 'secret' "service.json mode: content is preserved"
}

case_newline_filename() {
  setup_fixture newline-filename || return 1
  dst=$fixture_home/.config/opencode
  mkdir -p "$dst" "$case_dir/cwd"
  weird=$(printf 'x\nREADME.md')
  printf 'weird' > "$dst/$weird"
  printf 'decoy' > "$case_dir/cwd/README.md"
  helper_status=0
  (
    cd "$case_dir/cwd" || exit 1
    HOME=$fixture_home bash "$fixture_repo/scripts/link-opencode.sh" >"$case_out" 2>"$case_err"
  ) || helper_status=$?
  assert_status 0 "$helper_status" "newline filename: helper exits 0"
  assert_symlink "$dst" "newline filename: target becomes one directory symlink"
  assert_content "$fixture_src/$weird" 'weird' "newline filename: the local file is copied under its full name"
  assert_content "$case_dir/cwd/README.md" 'decoy' "newline filename: a same-named file in the cwd is untouched"
}

case_stow_created_links() {
  if [ "$have_stow" -eq 0 ]; then
    skip "stow created links: stow is not installed; per-file link repair was not exercised"
    return 0
  fi
  setup_fixture stow-created-links || return 1
  printf '# shared agents' > "$fixture_repo/common/home/.config/AGENTS.md"
  rm -f "$fixture_src/AGENTS.md"
  ln -s ../AGENTS.md "$fixture_src/AGENTS.md"
  stow_status=0
  stow --no-folding -d "$fixture_repo/common" -t "$fixture_home" home >"$case_out" 2>"$case_err" || stow_status=$?
  assert_status 0 "$stow_status" "stow created links: stow exits 0"
  dst=$fixture_home/.config/opencode
  assert_dir "$dst" "stow created links: stow made the target a real directory"
  assert_symlink "$dst/AGENTS.md" "stow created links: stow made a per-file AGENTS.md link"
  run_helper
  assert_status 0 "$helper_status" "stow created links: helper exits 0"
  assert_symlink "$dst" "stow created links: target becomes one directory symlink"
  assert_link_to "$dst" "$canon_src" "stow created links: link points at the canonical source"
  assert_content "$dst/AGENTS.md" '# shared agents' "stow created links: AGENTS.md still resolves through the source"
}

case_gitignore_warning() {
  setup_fixture gitignore-warning || return 1
  if ! command -v git >/dev/null 2>&1; then
    skip "gitignore warning: git is not installed"
    return 0
  fi
  git -C "$fixture_repo" init -q || {
    not_ok "gitignore warning: cannot initialise a fake git repo"
    return 1
  }
  printf 'service.json\n' > "$fixture_src/.gitignore"
  dst=$fixture_home/.config/opencode
  mkdir -p "$dst"
  printf 'secret' > "$dst/service.json"
  printf 'token' > "$dst/extra-token"
  run_helper
  assert_status 0 "$helper_status" "gitignore warning: helper exits 0"
  if grep -q "extra-token is not gitignored" "$case_err"; then
    ok "gitignore warning: an unignored copied file is reported"
  else
    not_ok "gitignore warning: an unignored copied file is not reported"
  fi
  if grep -q "service.json is not gitignored" "$case_err"; then
    not_ok "gitignore warning: an ignored copied file is reported"
  else
    ok "gitignore warning: an ignored copied file is not reported"
  fi
}

case_conflict_differing() {
  setup_fixture conflict-differing || return 1
  dst=$fixture_home/.config/opencode
  mkdir -p "$dst"
  printf 'local-cli' > "$dst/cli.json"
  printf 'local-agents' > "$dst/AGENTS.md"
  run_helper
  assert_status 1 "$helper_status" "conflict differing: helper exits 1"
  assert_not_symlink "$dst" "conflict differing: target stays a real directory"
  assert_dir "$dst" "conflict differing: target directory is intact"
  assert_content "$dst/cli.json" 'local-cli' "conflict differing: local cli.json is unchanged"
  assert_content "$fixture_src/cli.json" '{"cli":1}' "conflict differing: source cli.json is unchanged"
  if grep -q "cli.json" "$case_err" && grep -q "AGENTS.md" "$case_err"; then
    ok "conflict differing: every conflicting path is reported"
  else
    not_ok "conflict differing: not every conflicting path is reported"
  fi
}

case_conflict_parent() {
  setup_fixture conflict-parent || return 1
  dst=$fixture_home/.config/opencode
  mkdir -p "$dst/blocker"
  printf 'child' > "$dst/blocker/child"
  printf 'source-file' > "$fixture_src/blocker"
  run_helper
  assert_status 1 "$helper_status" "conflict parent: helper exits 1"
  assert_not_symlink "$dst" "conflict parent: target stays a real directory"
  assert_content "$dst/blocker/child" 'child' "conflict parent: nested local file is unchanged"
  assert_content "$fixture_src/blocker" 'source-file' "conflict parent: source file is unchanged"
  if grep -q "not a directory" "$case_err"; then
    ok "conflict parent: the non-directory source parent is reported"
  else
    not_ok "conflict parent: the non-directory source parent is not reported"
  fi
}

case_conflict_special() {
  setup_fixture conflict-special || return 1
  dst=$fixture_home/.config/opencode
  mkdir -p "$dst" "$case_dir/other"
  printf 'outside' > "$case_dir/other/file"
  ln -s "$case_dir/other/file" "$dst/foreign-link"
  mkfifo "$dst/fifo" 2>/dev/null
  run_helper
  assert_status 1 "$helper_status" "conflict special: helper exits 1"
  assert_not_symlink "$dst" "conflict special: target stays a real directory"
  assert_symlink "$dst/foreign-link" "conflict special: outside symlink is unchanged"
  if [ -p "$dst/fifo" ]; then
    ok "conflict special: FIFO is unchanged"
  else
    not_ok "conflict special: FIFO is missing or changed"
  fi
}

setup_stow_fixture() {
  case_name=$1
  case_dir=$work/$case_name
  fixture_repo=$case_dir/repo
  fixture_home=$case_dir/home
  fixture_src=$fixture_repo/common/home/.config/opencode
  ignore_file=$repo_dir/common/home/.stow-local-ignore
  case_out=$case_dir/stdout
  case_err=$case_dir/stderr

  if [ ! -f "$ignore_file" ]; then
    not_ok "$case_name: $ignore_file is missing"
    return 1
  fi

  mkdir -p "$fixture_src" "$fixture_home/.config" || exit 1
  cp "$ignore_file" "$fixture_repo/common/home/.stow-local-ignore" || exit 1
  printf '{"cli":1}\n' > "$fixture_src/cli.json"
  canon_src=$(cd "$fixture_src" && pwd -P) || exit 1
  return 0
}

run_stow() {
  stow_status=0
  stow -R --no-folding -d "$fixture_repo/common" -t "$fixture_home" home >"$case_out" 2>"$case_err" || stow_status=$?
}

case_stow_real_directory() {
  if [ "$have_stow" -eq 0 ]; then
    skip "stow real directory: stow is not installed; .stow-local-ignore was not exercised"
    return 0
  fi
  setup_stow_fixture stow-real-directory || return 1
  dst=$fixture_home/.config/opencode
  mkdir -p "$dst"
  printf 'secret' > "$dst/service.json"
  chmod 600 "$dst/service.json"
  run_stow
  assert_status 0 "$stow_status" "stow real directory: stow exits 0"
  assert_dir "$dst" "stow real directory: target is still a directory"
  assert_not_symlink "$dst" "stow real directory: stow did not replace the directory"
  assert_content "$dst/service.json" 'secret' "stow real directory: local service.json is untouched"
  if [ ! -e "$dst/cli.json" ]; then
    ok "stow real directory: the ignored package file is not linked into the target"
  else
    not_ok "stow real directory: stow linked an ignored package file into the target"
  fi
  if find "$dst" -name service.json -perm 0600 | grep -q .; then
    ok "stow real directory: service.json mode 0600 is untouched"
  else
    not_ok "stow real directory: service.json mode changed"
  fi
}

case_stow_directory_link() {
  if [ "$have_stow" -eq 0 ]; then
    skip "stow directory link: stow is not installed; .stow-local-ignore was not exercised"
    return 0
  fi
  setup_stow_fixture stow-directory-link || return 1
  dst=$fixture_home/.config/opencode
  ln -s "$canon_src" "$dst"
  run_stow
  assert_status 0 "$stow_status" "stow directory link: stow exits 0"
  assert_symlink "$dst" "stow directory link: the directory symlink survives a restow"
  assert_link_to "$dst" "$canon_src" "stow directory link: the link target is unchanged"
}

case_rerun() {
  setup_fixture rerun || return 1
  dst=$fixture_home/.config/opencode
  mkdir -p "$dst"
  printf 'local' > "$dst/service.json"
  run_helper
  assert_status 0 "$helper_status" "rerun: first repair exits 0"
  assert_link_to "$dst" "$canon_src" "rerun: first repair creates the link"
  first_target=$(readlink "$dst")
  run_helper
  assert_status 0 "$helper_status" "rerun: second run exits 0"
  assert_link_to "$dst" "$first_target" "rerun: second run leaves the link unchanged"
  assert_content "$fixture_src/service.json" 'local' "rerun: local file content is still in the source"
}

case_missing_target
case_target_option
case_correct_absolute_link
case_correct_relative_link
case_wrong_link
case_folded_parent
case_migration
case_migration_source_symlink
case_service_mode
case_newline_filename
case_stow_created_links
case_gitignore_warning
case_conflict_differing
case_conflict_parent
case_conflict_special
case_stow_real_directory
case_stow_directory_link
case_rerun

printf '\n%d passed, %d failed, %d skipped\n' "$pass" "$fail" "$skipped"
if [ "$fail" -ne 0 ]; then
  exit 1
fi
exit 0
