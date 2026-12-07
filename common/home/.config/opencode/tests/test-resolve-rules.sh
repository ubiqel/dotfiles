#!/bin/bash
# automated tests for resolve-rules.sh
# exercises the two-layer resolution chain with various scenarios

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OPENCODE_DIR="$(dirname "$SCRIPT_DIR")"
RESOLVE_SCRIPT="$OPENCODE_DIR/scripts/resolve-rules.sh"
TEST_FILENAME="test-rules.md"

passed=0
failed=0

# setup temp working directory to avoid polluting the real working directory
WORK_DIR="$(mktemp -d)"
USER_DIR="$(mktemp -d)"

# safety: verify dirs are under /tmp or $TMPDIR before allowing any rm operations
assert_temp_dir() {
    local dir="$1"
    local tmpbase="${TMPDIR:-/tmp}"
    tmpbase="${tmpbase%/}"
    case "$dir" in "$tmpbase"/*) ;; *) echo "FATAL: $dir is not under $tmpbase, refusing to proceed" >&2; exit 1;; esac
}
assert_temp_dir "$WORK_DIR"
assert_temp_dir "$USER_DIR"

cleanup() { rm -rf "$WORK_DIR" "$USER_DIR"; }
trap cleanup EXIT

# run the resolver from the temp work directory and record both output and exit code
cap_out=""
cap_rc=0
run_resolve() {
    cap_rc=0
    cap_out="$(cd "$WORK_DIR" && bash "$RESOLVE_SCRIPT" "$@" 2>/dev/null)" || cap_rc=$?
}

assert_output() {
    local test_name="$1"
    local expected="$2"
    local actual="$3"
    if [ "$expected" = "$actual" ]; then
        echo "  PASS: $test_name"
        passed=$((passed + 1))
    else
        echo "  FAIL: $test_name"
        echo "    expected: $(printf '%q' "$expected")"
        echo "    actual:   $(printf '%q' "$actual")"
        failed=$((failed + 1))
    fi
}

assert_empty() {
    local test_name="$1"
    local actual="$2"
    if [ -z "$actual" ]; then
        echo "  PASS: $test_name"
        passed=$((passed + 1))
    else
        echo "  FAIL: $test_name"
        echo "    expected empty output"
        echo "    actual: $(printf '%q' "$actual")"
        failed=$((failed + 1))
    fi
}

assert_exit_zero() {
    local test_name="$1"
    local actual_rc="$2"
    if [ "$actual_rc" -eq 0 ]; then
        echo "  PASS: $test_name"
        passed=$((passed + 1))
    else
        echo "  FAIL: $test_name"
        echo "    expected exit 0, got $actual_rc"
        failed=$((failed + 1))
    fi
}

echo "testing resolve-rules.sh"
echo "========================"

# test 1: no files present - empty output
echo ""
echo "test 1: no files present"
rm -rf "$WORK_DIR/.opencode"
rm -f "${USER_DIR:?}/$TEST_FILENAME"
run_resolve "$TEST_FILENAME" "$USER_DIR"
assert_empty "no files produces empty output" "$cap_out"
assert_exit_zero "no files exits 0" "$cap_rc"

# test 2: only project file - outputs project content
echo ""
echo "test 2: only project file"
mkdir -p "$WORK_DIR/.opencode"
echo "project rules content" > "$WORK_DIR/.opencode/$TEST_FILENAME"
rm -f "$USER_DIR/$TEST_FILENAME"
run_resolve "$TEST_FILENAME" "$USER_DIR"
assert_output "project file content returned" "project rules content" "$cap_out"
assert_exit_zero "project file exits 0" "$cap_rc"

# cleanup for next test
rm -rf "$WORK_DIR/.opencode"

# test 3: only user file - outputs user content
echo ""
echo "test 3: only user file"
rm -rf "$WORK_DIR/.opencode"
echo "user rules content" > "$USER_DIR/$TEST_FILENAME"
run_resolve "$TEST_FILENAME" "$USER_DIR"
assert_output "user file content returned" "user rules content" "$cap_out"
assert_exit_zero "user file exits 0" "$cap_rc"

# cleanup for next test
rm -f "$USER_DIR/$TEST_FILENAME"

# test 4: both files - project wins (first-found-wins)
echo ""
echo "test 4: both files present (project wins)"
mkdir -p "$WORK_DIR/.opencode"
echo "project rules content" > "$WORK_DIR/.opencode/$TEST_FILENAME"
echo "user rules content" > "$USER_DIR/$TEST_FILENAME"
run_resolve "$TEST_FILENAME" "$USER_DIR"
assert_output "project file takes precedence" "project rules content" "$cap_out"
assert_exit_zero "both files exits 0" "$cap_rc"

# cleanup for next test
rm -rf "$WORK_DIR/.opencode"
rm -f "$USER_DIR/$TEST_FILENAME"

# test 5: empty project file - empty output
echo ""
echo "test 5: empty project file"
mkdir -p "$WORK_DIR/.opencode"
touch "$WORK_DIR/.opencode/$TEST_FILENAME"
rm -f "$USER_DIR/$TEST_FILENAME"
run_resolve "$TEST_FILENAME" "$USER_DIR"
assert_empty "empty project file produces empty output" "$cap_out"
assert_exit_zero "empty project file exits 0" "$cap_rc"

# test 5b: empty project file, non-empty user file - user wins
echo ""
echo "test 5b: empty project file with user file present"
echo "user rules content" > "$USER_DIR/$TEST_FILENAME"
run_resolve "$TEST_FILENAME" "$USER_DIR"
assert_output "user file returned when project file is empty" "user rules content" "$cap_out"
assert_exit_zero "empty project file with user file exits 0" "$cap_rc"

# cleanup for next test
rm -rf "$WORK_DIR/.opencode"
rm -f "$USER_DIR/$TEST_FILENAME"

# test 5c: empty user file - empty output
echo ""
echo "test 5c: empty user file"
rm -rf "$WORK_DIR/.opencode"
touch "$USER_DIR/$TEST_FILENAME"
run_resolve "$TEST_FILENAME" "$USER_DIR"
assert_empty "empty user file produces empty output" "$cap_out"
assert_exit_zero "empty user file exits 0" "$cap_rc"

rm -f "$USER_DIR/$TEST_FILENAME"

# test 6: no filename argument - empty output
echo ""
echo "test 6: no filename argument"
rm -rf "$WORK_DIR/.opencode"
run_resolve
assert_empty "no argument produces empty output" "$cap_out"
assert_exit_zero "no argument exits 0" "$cap_rc"

# test 7: no data dir argument - project path still checked
echo ""
echo "test 7: no data dir argument"
mkdir -p "$WORK_DIR/.opencode"
echo "project only" > "$WORK_DIR/.opencode/$TEST_FILENAME"
run_resolve "$TEST_FILENAME"
assert_output "works without a data dir argument" "project only" "$cap_out"
assert_exit_zero "no data dir exits 0" "$cap_rc"

rm -rf "$WORK_DIR/.opencode"

# summary
echo ""
echo "========================"
echo "results: $passed passed, $failed failed"

if [ "$failed" -gt 0 ]; then
    exit 1
fi
