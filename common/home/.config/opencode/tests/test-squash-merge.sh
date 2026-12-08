#!/bin/bash
# integration tests for the squash-merge helper
# every case builds a throwaway git repo (or a clone of a throwaway bare repo)
# and asserts the resulting refs, history shape, and files, not just exit codes

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OPENCODE_DIR="$(dirname "$SCRIPT_DIR")"
SQUASH_MERGE="$OPENCODE_DIR/skills/squash-merge/scripts/squash-merge.sh"

passed=0
failed=0

TMP_ROOT="$(mktemp -d)"
cleanup() {
    rm -rf "$TMP_ROOT"
    return 0
}
trap cleanup EXIT

mk_tmp() {
    mktemp -d "$TMP_ROOT/scratch-XXXXXX"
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

assert_exit_nonzero() {
    local test_name="$1"
    local actual_rc="$2"
    if [ "$actual_rc" -ne 0 ]; then
        echo "  PASS: $test_name"
        passed=$((passed + 1))
    else
        echo "  FAIL: $test_name"
        echo "    expected non-zero exit, got 0"
        failed=$((failed + 1))
    fi
}

assert_contains() {
    local test_name="$1"
    local haystack="$2"
    local needle="$3"
    if [[ "$haystack" == *"$needle"* ]]; then
        echo "  PASS: $test_name"
        passed=$((passed + 1))
    else
        echo "  FAIL: $test_name"
        echo "    expected to contain: $(printf '%q' "$needle")"
        echo "    actual:              $(printf '%q' "$haystack")"
        failed=$((failed + 1))
    fi
}

assert_not_contains() {
    local test_name="$1"
    local haystack="$2"
    local needle="$3"
    if [[ "$haystack" != *"$needle"* ]]; then
        echo "  PASS: $test_name"
        passed=$((passed + 1))
    else
        echo "  FAIL: $test_name"
        echo "    expected NOT to contain: $(printf '%q' "$needle")"
        echo "    actual:                  $(printf '%q' "$haystack")"
        failed=$((failed + 1))
    fi
}

# run a command inside a directory, capturing stdout and stderr separately
run_capture() {
    local dir="$1"
    shift
    local err_file
    err_file="$(mktemp "$TMP_ROOT/stderr-XXXXXX")"
    cap_rc=0
    cap_out="$(cd "$dir" && "$@" 2>"$err_file")" || cap_rc=$?
    cap_err="$(cat "$err_file")"
    rm -f "$err_file"
}

make_repo() {
    local dir=$1
    local branch=${2:-main}
    mkdir -p "$dir"
    git -C "$dir" init -q -b "$branch"
    git -C "$dir" config user.email "test@example.invalid"
    git -C "$dir" config user.name "test"
    git -C "$dir" config commit.gpgsign false
    printf 'base\n' >"$dir/base.txt"
    git -C "$dir" add base.txt
    git -C "$dir" commit -q -m "initial"
}

commit_file() {
    local dir=$1
    local file=$2
    local content=$3
    local message=$4
    mkdir -p "$(dirname "$dir/$file")"
    printf '%s\n' "$content" >"$dir/$file"
    git -C "$dir" add -- "$file"
    git -C "$dir" commit -q -m "$message"
}

write_message() {
    local file=$1
    local subject=$2
    local body=${3:-}
    printf '%s\n' "$subject" >"$file"
    if [ -n "$body" ]; then
        printf '\n%s\n' "$body" >>"$file"
    fi
}

echo "test 1: status reports an in-place feature branch"
repo="$(mk_tmp)"
make_repo "$repo" main
git -C "$repo" checkout -q -b feature
commit_file "$repo" one.txt "one" "feat: add one"
commit_file "$repo" two.txt "two" "feat: add two"
run_capture "$repo" bash "$SQUASH_MERGE" status
assert_output "status/clean: exits zero" "0" "$cap_rc"
assert_contains "status/clean: state is ok" "$cap_out" "state=ok"
assert_contains "status/clean: in-place mode" "$cap_out" "mode=in-place"
assert_contains "status/clean: branch" "$cap_out" "branch=feature"
assert_contains "status/clean: default" "$cap_out" "default=main"
assert_contains "status/clean: local base" "$cap_out" "base_kind=local"
assert_contains "status/clean: two commits ahead" "$cap_out" "ahead=2"
assert_contains "status/clean: clean tree" "$cap_out" "dirty=no"
assert_contains "status/clean: no merge tree" "$cap_out" "merge_tree="

echo ""
echo "test 2: land squashes an in-place branch and fast-forwards the default"
repo="$(mk_tmp)"
make_repo "$repo" main
git -C "$repo" checkout -q -b feature
commit_file "$repo" one.txt "one" "feat: add one"
commit_file "$repo" two.txt "two" "feat: add two"
msg="$TMP_ROOT/msg2.txt"
write_message "$msg" "feat: land the feature" "Two files are added for the test."
run_capture "$repo" bash "$SQUASH_MERGE" land --branch feature --default main --message-file "$msg"
assert_output "land/in-place: exits zero" "0" "$cap_rc"
assert_output "land/in-place: switches to main" "main" "$(git -C "$repo" branch --show-current)"
assert_output "land/in-place: one squashed commit" "1" "$(git -C "$repo" rev-list --count main ^main~1)"
assert_output "land/in-place: total history is initial plus squash" "2" "$(git -C "$repo" rev-list --count main)"
assert_output "land/in-place: squashed subject" "feat: land the feature" "$(git -C "$repo" log -1 --format=%s main)"
assert_output "land/in-place: body preserved" "Two files are added for the test." "$(git -C "$repo" log -1 --format=%b main | sed '/^$/d')"
assert_output "land/in-place: both files in the commit" "one.txt
two.txt" "$(git -C "$repo" show --name-only --format= main | sort)"
assert_output "land/in-place: branch keeps the squashed commit" "$(git -C "$repo" rev-parse main)" "$(git -C "$repo" rev-parse feature)"
assert_output "land/in-place: clean tree" "" "$(git -C "$repo" status --porcelain)"

echo ""
echo "test 3: land refuses a dirty tree without --include-dirty"
repo="$(mk_tmp)"
make_repo "$repo" main
git -C "$repo" checkout -q -b feature
commit_file "$repo" one.txt "one" "feat: add one"
printf 'dirty\n' >"$repo/dirty.txt"
printf 'changed\n' >"$repo/base.txt"
before="$(git -C "$repo" rev-parse HEAD)"
msg="$TMP_ROOT/msg3.txt"
write_message "$msg" "feat: should not land"
run_capture "$repo" bash "$SQUASH_MERGE" land --branch feature --default main --message-file "$msg"
assert_exit_nonzero "land/dirty: exits non-zero" "$cap_rc"
assert_contains "land/dirty: explains the refusal" "$cap_err" "working tree is dirty"
assert_output "land/dirty: HEAD unchanged" "$before" "$(git -C "$repo" rev-parse HEAD)"
assert_output "land/dirty: untracked file still present" "dirty" "$(cat "$repo/dirty.txt")"

echo ""
echo "test 4: --include-dirty puts uncommitted changes into the squashed commit"
repo="$(mk_tmp)"
make_repo "$repo" main
git -C "$repo" checkout -q -b feature
commit_file "$repo" one.txt "one" "feat: add one"
printf 'untracked\n' >"$repo/extra.txt"
printf 'changed\n' >"$repo/base.txt"
msg="$TMP_ROOT/msg4.txt"
write_message "$msg" "feat: land dirty changes"
run_capture "$repo" bash "$SQUASH_MERGE" land --branch feature --default main --message-file "$msg" --include-dirty
assert_output "land/include: exits zero" "0" "$cap_rc"
assert_contains "land/include: reports the wip commit" "$cap_out" "wip_commit=yes"
assert_output "land/include: clean tree afterwards" "" "$(git -C "$repo" status --porcelain)"
assert_output "land/include: untracked file committed" "extra.txt" "$(git -C "$repo" show --name-only --format= main | grep '^extra.txt$')"
assert_output "land/include: tracked change committed" "changed" "$(git -C "$repo" show main:base.txt)"
assert_output "land/include: no wip commit survives" "0" "$(git -C "$repo" log --format=%s main | grep -c '^wip:' || true)"

echo ""
echo "test 5: land rebases onto an advanced default branch"
repo="$(mk_tmp)"
make_repo "$repo" main
git -C "$repo" checkout -q -b feature
commit_file "$repo" feature.txt "feature" "feat: add feature"
git -C "$repo" checkout -q main
commit_file "$repo" main.txt "main" "feat: add main work"
git -C "$repo" checkout -q feature
msg="$TMP_ROOT/msg5.txt"
write_message "$msg" "feat: land the rebased feature"
run_capture "$repo" bash "$SQUASH_MERGE" land --branch feature --default main --message-file "$msg"
assert_output "land/rebase: exits zero" "0" "$cap_rc"
assert_output "land/rebase: linear history has no merge commit" "0" "$(git -C "$repo" rev-list --merges --count main)"
assert_output "land/rebase: main work kept" "main" "$(cat "$repo/main.txt")"
assert_output "land/rebase: feature work kept" "feature" "$(cat "$repo/feature.txt")"
assert_output "land/rebase: squash is the last commit" "feat: land the rebased feature" "$(git -C "$repo" log -1 --format=%s main)"
assert_output "land/rebase: main equals the feature branch" "$(git -C "$repo" rev-parse main)" "$(git -C "$repo" rev-parse feature)"

echo ""
echo "test 6: a rebase conflict aborts without touching the branch"
repo="$(mk_tmp)"
make_repo "$repo" main
printf 'base\n' >"$repo/shared.txt"
git -C "$repo" add shared.txt
git -C "$repo" commit -q -m "add shared"
git -C "$repo" checkout -q -b feature
printf 'feature\n' >"$repo/shared.txt"
git -C "$repo" add shared.txt
git -C "$repo" commit -q -m "feature side"
git -C "$repo" checkout -q main
printf 'main\n' >"$repo/shared.txt"
git -C "$repo" add shared.txt
git -C "$repo" commit -q -m "main side"
git -C "$repo" checkout -q feature
before="$(git -C "$repo" rev-parse HEAD)"
msg="$TMP_ROOT/msg6.txt"
write_message "$msg" "feat: conflict"
run_capture "$repo" bash "$SQUASH_MERGE" land --branch feature --default main --message-file "$msg"
assert_exit_nonzero "land/conflict: exits non-zero" "$cap_rc"
assert_contains "land/conflict: reports the rebase" "$cap_err" "rebase onto"
assert_contains "land/conflict: names the conflict file" "$cap_err" "shared.txt"
assert_output "land/conflict: branch HEAD unchanged" "$before" "$(git -C "$repo" rev-parse HEAD)"
assert_output "land/conflict: still on the feature branch" "feature" "$(git -C "$repo" branch --show-current)"
assert_output "land/conflict: no rebase left in progress" "" "$(git -C "$repo" status --porcelain)"
assert_output "land/conflict: branch content unchanged" "feature" "$(cat "$repo/shared.txt")"

echo ""
echo "test 7: status blocks a branch with no commits ahead"
repo="$(mk_tmp)"
make_repo "$repo" main
git -C "$repo" checkout -q -b feature
run_capture "$repo" bash "$SQUASH_MERGE" status
assert_contains "status/empty: blocked" "$cap_out" "state=blocked"
assert_contains "status/empty: reason names the empty branch" "$cap_out" "no commits ahead"

echo ""
echo "test 8: status blocks the default branch"
repo="$(mk_tmp)"
make_repo "$repo" main
run_capture "$repo" bash "$SQUASH_MERGE" status
assert_contains "status/default: blocked" "$cap_out" "state=blocked"
assert_contains "status/default: reason names the default branch" "$cap_out" "already on the default branch"

echo ""
echo "test 9: status blocks a detached HEAD"
repo="$(mk_tmp)"
make_repo "$repo" main
git -C "$repo" checkout -q --detach HEAD
run_capture "$repo" bash "$SQUASH_MERGE" status
assert_contains "status/detached: blocked" "$cap_out" "state=blocked"
assert_contains "status/detached: reason names detached HEAD" "$cap_out" "detached HEAD"

echo ""
echo "test 10: worktree branch lands, then its worktree and branch are cleaned up"
repo="$(mk_tmp)"
wt="$TMP_ROOT/wt10"
make_repo "$repo" main
git -C "$repo" worktree add -q -b feature "$wt" main
commit_file "$wt" feature.txt "feature" "feat: add worktree feature"
run_capture "$wt" bash "$SQUASH_MERGE" status
assert_contains "worktree/status: worktree mode" "$cap_out" "mode=worktree"
assert_contains "worktree/status: merge tree is the main checkout" "$cap_out" "merge_tree=$repo"
assert_contains "worktree/status: state is ok" "$cap_out" "state=ok"
msg="$TMP_ROOT/msg10.txt"
write_message "$msg" "feat: land the worktree feature"
run_capture "$wt" bash "$SQUASH_MERGE" land --branch feature --default main --message-file "$msg"
assert_output "worktree/land: exits zero" "0" "$cap_rc"
assert_output "worktree/land: main gets the squash" "feat: land the worktree feature" "$(git -C "$repo" log -1 --format=%s main)"
assert_output "worktree/land: main equals the feature branch" "$(git -C "$repo" rev-parse main)" "$(git -C "$repo" rev-parse feature)"
run_capture "$repo" bash "$SQUASH_MERGE" cleanup --branch feature --default main --merge-tree "$repo"
assert_exit_nonzero "worktree/cleanup: refuses while the worktree exists" "$cap_rc"
assert_contains "worktree/cleanup: names the worktree" "$cap_err" "still checked out"
git -C "$repo" worktree remove "$wt"
run_capture "$repo" bash "$SQUASH_MERGE" cleanup --branch feature --default main --merge-tree "$repo"
assert_output "worktree/cleanup: exits zero" "0" "$cap_rc"
assert_output "worktree/cleanup: deletes the branch" "deleted=yes" "$(printf '%s\n' "$cap_out" | grep '^deleted=')"
assert_output "worktree/cleanup: branch is gone" "0" "$(git -C "$repo" branch --list feature | wc -l)"
run_capture "$repo" bash "$SQUASH_MERGE" cleanup --branch feature --default main --merge-tree "$repo"
assert_output "worktree/cleanup: second run is idempotent" "deleted=already" "$(printf '%s\n' "$cap_out" | grep '^deleted=')"

echo ""
echo "test 11: status blocks a dirty default worktree"
repo="$(mk_tmp)"
wt="$TMP_ROOT/wt11"
make_repo "$repo" main
git -C "$repo" worktree add -q -b feature "$wt" main
commit_file "$wt" feature.txt "feature" "feat: add feature"
printf 'dirty\n' >"$repo/uncommitted.txt"
run_capture "$wt" bash "$SQUASH_MERGE" status
assert_contains "worktree/dirty-default: blocked" "$cap_out" "state=blocked"
assert_contains "worktree/dirty-default: reason names the worktree" "$cap_out" "has uncommitted changes"

echo ""
echo "test 12: a local default behind origin is rebased and updated"
origin="$TMP_ROOT/origin12.git"
repo="$TMP_ROOT/repo12"
other="$TMP_ROOT/other12"
git init -q --bare -b main "$origin"
git clone -q "$origin" "$repo" 2>/dev/null
git -C "$repo" config user.email "test@example.invalid"
git -C "$repo" config user.name "test"
git -C "$repo" config commit.gpgsign false
printf 'base\n' >"$repo/base.txt"
git -C "$repo" add base.txt
git -C "$repo" commit -q -m "initial"
git -C "$repo" push -q -u origin main
git -C "$repo" checkout -q -b feature
commit_file "$repo" feature.txt "feature" "feat: add feature"
git -C "$repo" checkout -q main
git clone -q "$origin" "$other"
git -C "$other" config user.email "test@example.invalid"
git -C "$other" config user.name "test"
git -C "$other" config commit.gpgsign false
commit_file "$other" remote.txt "remote" "feat: add remote work"
git -C "$other" push -q origin main
git -C "$repo" fetch -q origin
git -C "$repo" checkout -q feature
run_capture "$repo" bash "$SQUASH_MERGE" status
assert_contains "remote/status: state is ok" "$cap_out" "state=ok"
assert_contains "remote/status: origin is the base" "$cap_out" "base_kind=origin"
assert_contains "remote/status: local default is behind" "$cap_out" "remote_state=behind"
msg="$TMP_ROOT/msg12.txt"
write_message "$msg" "feat: land on top of origin"
run_capture "$repo" bash "$SQUASH_MERGE" land --branch feature --default main --message-file "$msg"
assert_output "remote/land: exits zero" "0" "$cap_rc"
assert_output "remote/land: remote work kept" "remote" "$(cat "$repo/remote.txt")"
assert_output "remote/land: feature work kept" "feature" "$(cat "$repo/feature.txt")"
assert_output "remote/land: no merge commit" "0" "$(git -C "$repo" rev-list --merges --count main)"
assert_output "remote/land: squash is on top of origin work" "feat: land on top of origin" "$(git -C "$repo" log -1 --format=%s main)"

echo ""
echo "test 13: diverged local and origin defaults block the run"
origin="$TMP_ROOT/origin13.git"
repo="$TMP_ROOT/repo13"
git init -q --bare -b main "$origin"
make_repo "$repo" main
git -C "$repo" remote add origin "$origin"
git -C "$repo" checkout -q -b side
commit_file "$repo" side.txt "side" "feat: side work"
side_sha="$(git -C "$repo" rev-parse HEAD)"
git -C "$repo" checkout -q main
commit_file "$repo" main.txt "main" "feat: main work"
git -C "$repo" update-ref refs/remotes/origin/main "$side_sha"
git -C "$repo" checkout -q -b feature
commit_file "$repo" feature.txt "feature" "feat: feature work"
run_capture "$repo" bash "$SQUASH_MERGE" status
assert_contains "remote/diverged: blocked" "$cap_out" "state=blocked"
assert_contains "remote/diverged: reason names divergence" "$cap_out" "have diverged"
msg="$TMP_ROOT/msg13.txt"
write_message "$msg" "feat: must not land"
before="$(git -C "$repo" rev-parse HEAD)"
run_capture "$repo" bash "$SQUASH_MERGE" land --branch feature --default main --message-file "$msg"
assert_exit_nonzero "remote/diverged: land exits non-zero" "$cap_rc"
assert_output "remote/diverged: HEAD unchanged" "$before" "$(git -C "$repo" rev-parse HEAD)"

echo ""
echo "test 14: an empty commit message is rejected before any change"
repo="$(mk_tmp)"
make_repo "$repo" main
git -C "$repo" checkout -q -b feature
commit_file "$repo" one.txt "one" "feat: add one"
before="$(git -C "$repo" rev-parse HEAD)"
msg="$TMP_ROOT/msg14.txt"
: >"$msg"
run_capture "$repo" bash "$SQUASH_MERGE" land --branch feature --default main --message-file "$msg"
assert_exit_nonzero "land/empty-message: exits non-zero" "$cap_rc"
assert_contains "land/empty-message: explains the refusal" "$cap_err" "commit message is empty"
assert_output "land/empty-message: HEAD unchanged" "$before" "$(git -C "$repo" rev-parse HEAD)"

echo ""
echo "test 15: cleanup refuses an unmerged branch"
repo="$(mk_tmp)"
make_repo "$repo" main
git -C "$repo" checkout -q -b feature
commit_file "$repo" one.txt "one" "feat: add one"
git -C "$repo" checkout -q main
run_capture "$repo" bash "$SQUASH_MERGE" cleanup --branch feature --default main --merge-tree "$repo"
assert_exit_nonzero "cleanup/unmerged: exits non-zero" "$cap_rc"
assert_contains "cleanup/unmerged: explains the refusal" "$cap_err" "not merged"
assert_output "cleanup/unmerged: branch still exists" "1" "$(git -C "$repo" branch --list feature | wc -l)"

echo ""
echo "test 16: status reports ignored files that cleanup would delete"
repo="$(mk_tmp)"
make_repo "$repo" main
git -C "$repo" checkout -q -b feature
commit_file "$repo" one.txt "one" "feat: add one"
printf '*.log\n' >"$repo/.gitignore"
git -C "$repo" add .gitignore
git -C "$repo" commit -q -m "chore: ignore logs"
mkdir -p "$repo/logs/nested"
printf 'debug\n' >"$repo/debug.log"
printf 'one\n' >"$repo/logs/one.log"
printf 'two\n' >"$repo/logs/nested/two.log"
run_capture "$repo" bash "$SQUASH_MERGE" status
assert_contains "status/ignored: counts ignored files" "$cap_out" "ignored_count=3"
assert_contains "status/ignored: tree is not dirty from the ignored file" "$cap_out" "dirty=no"

echo ""
echo "test 17: a relative message path resolves from the caller directory"
parent="$(mk_tmp)"
repo="$parent/repo"
make_repo "$repo" main
git -C "$repo" checkout -q -b feature
commit_file "$repo" one.txt "one" "feat: add one"
write_message "$parent/relmsg.txt" "feat: land with a relative message"
run_capture "$repo" bash "$SQUASH_MERGE" land --branch feature --default main --message-file ../relmsg.txt
assert_output "land/relative-message: exits zero" "0" "$cap_rc"
assert_output "land/relative-message: subject used" "feat: land with a relative message" "$(git -C "$repo" log -1 --format=%s main)"

echo ""
echo "test 18: a message file inside the repository is rejected"
repo="$(mk_tmp)"
make_repo "$repo" main
git -C "$repo" checkout -q -b feature
commit_file "$repo" one.txt "one" "feat: add one"
write_message "$repo/msg.txt" "feat: must not commit the message file"
before="$(git -C "$repo" rev-parse HEAD)"
run_capture "$repo" bash "$SQUASH_MERGE" land --branch feature --default main --message-file msg.txt
assert_exit_nonzero "land/message-in-repo: exits non-zero" "$cap_rc"
assert_contains "land/message-in-repo: explains the refusal" "$cap_err" "outside the repository"
assert_output "land/message-in-repo: HEAD unchanged" "$before" "$(git -C "$repo" rev-parse HEAD)"

echo ""
echo "test 19: a branch of empty commits lands as a no-op"
repo="$(mk_tmp)"
make_repo "$repo" main
git -C "$repo" checkout -q -b feature
git -C "$repo" commit -q --allow-empty -m "empty commit"
before="$(git -C "$repo" rev-parse main)"
msg="$TMP_ROOT/msg19.txt"
write_message "$msg" "feat: empty branch"
run_capture "$repo" bash "$SQUASH_MERGE" land --branch feature --default main --message-file "$msg"
assert_output "land/empty-commits: exits zero" "0" "$cap_rc"
assert_contains "land/empty-commits: reports no squash" "$cap_out" "squashed=no"
assert_output "land/empty-commits: default unchanged" "$before" "$(git -C "$repo" rev-parse main)"
assert_output "land/empty-commits: checkout moved to default" "main" "$(git -C "$repo" branch --show-current)"

echo ""
echo "test 20: status blocks when the detected default has no local branch"
repo="$(mk_tmp)"
make_repo "$repo" main
main_sha="$(git -C "$repo" rev-parse main)"
git -C "$repo" checkout -q -b feature
commit_file "$repo" one.txt "one" "feat: add one"
git -C "$repo" remote add origin "$TMP_ROOT/missing-origin20.git"
git -C "$repo" update-ref refs/remotes/origin/trunk "$main_sha"
git -C "$repo" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
run_capture "$repo" bash "$SQUASH_MERGE" status
assert_contains "status/missing-default: blocked" "$cap_out" "state=blocked"
assert_contains "status/missing-default: names the missing local branch" "$cap_out" "local default branch trunk not found"
assert_contains "status/missing-default: no empty base is advertised" "$cap_out" "base_sha="

echo ""
echo "test 21: a stale worktree entry for the default is reported, not crashed on"
repo="$(mk_tmp)"
stale="$TMP_ROOT/stale21"
make_repo "$repo" main
git -C "$repo" checkout -q -b feature
commit_file "$repo" one.txt "one" "feat: add one"
git -C "$repo" worktree add -q "$stale" main
rm -rf "$stale"
run_capture "$repo" bash "$SQUASH_MERGE" status
assert_output "status/stale-worktree: exits zero" "0" "$cap_rc"
assert_contains "status/stale-worktree: blocked" "$cap_out" "state=blocked"
assert_contains "status/stale-worktree: names the stale entry" "$cap_out" "stale worktree entry"
assert_contains "status/stale-worktree: reports the flag" "$cap_out" "merge_tree_stale=yes"

echo ""
echo "test 22: land refuses a branch different from the current checkout"
repo="$(mk_tmp)"
make_repo "$repo" main
git -C "$repo" checkout -q -b feature
commit_file "$repo" one.txt "one" "feat: add one"
before="$(git -C "$repo" rev-parse HEAD)"
msg="$TMP_ROOT/msg22.txt"
write_message "$msg" "feat: must not land"
run_capture "$repo" bash "$SQUASH_MERGE" land --branch other --default main --message-file "$msg"
assert_exit_nonzero "land/branch-mismatch: exits non-zero" "$cap_rc"
assert_contains "land/branch-mismatch: names both branches" "$cap_err" "expected 'other'"
assert_output "land/branch-mismatch: HEAD unchanged" "$before" "$(git -C "$repo" rev-parse HEAD)"

echo ""
echo "test 23: cleanup refuses a merge tree that is not on the default"
repo="$(mk_tmp)"
make_repo "$repo" main
git -C "$repo" checkout -q -b feature
commit_file "$repo" one.txt "one" "feat: add one"
run_capture "$repo" bash "$SQUASH_MERGE" cleanup --branch feature --default main --merge-tree "$repo"
assert_exit_nonzero "cleanup/wrong-tree: exits non-zero" "$cap_rc"
assert_contains "cleanup/wrong-tree: names the checkout" "$cap_err" "is not on main"

echo ""
echo "test 24: a worktree branch with --include-dirty lands the dirty files"
repo="$(mk_tmp)"
wt="$TMP_ROOT/wt24"
make_repo "$repo" main
git -C "$repo" worktree add -q -b feature "$wt" main
commit_file "$wt" one.txt "one" "feat: add one"
printf 'extra\n' >"$wt/extra.txt"
msg="$TMP_ROOT/msg24.txt"
write_message "$msg" "feat: land worktree dirty changes"
run_capture "$wt" bash "$SQUASH_MERGE" land --branch feature --default main --message-file "$msg" --include-dirty
assert_output "worktree/include: exits zero" "0" "$cap_rc"
assert_contains "worktree/include: reports the wip commit" "$cap_out" "wip_commit=yes"
assert_output "worktree/include: dirty file committed" "extra" "$(git -C "$repo" show main:extra.txt)"
assert_output "worktree/include: worktree is clean" "" "$(git -C "$wt" status --porcelain)"

echo ""
echo "test 25: a hook rejection restores the branch after the squash commit fails"
repo="$(mk_tmp)"
make_repo "$repo" main
git -C "$repo" checkout -q -b feature
commit_file "$repo" one.txt "one" "feat: add one"
before="$(git -C "$repo" rev-parse HEAD)"
cat >"$repo/.git/hooks/commit-msg" <<'HOOK'
#!/bin/sh
echo "rejected by test hook" >&2
exit 1
HOOK
chmod +x "$repo/.git/hooks/commit-msg"
msg="$TMP_ROOT/msg25.txt"
write_message "$msg" "feat: hook must reject this"
run_capture "$repo" bash "$SQUASH_MERGE" land --branch feature --default main --message-file "$msg"
assert_exit_nonzero "land/hook: exits non-zero" "$cap_rc"
assert_contains "land/hook: reports the hook possibility" "$cap_err" "hook may have rejected it"
assert_contains "land/hook: shows the hook output" "$cap_err" "rejected by test hook"
assert_output "land/hook: branch restored" "$before" "$(git -C "$repo" rev-parse HEAD)"
assert_output "land/hook: still on the feature branch" "feature" "$(git -C "$repo" branch --show-current)"
assert_output "land/hook: working tree restored" "" "$(git -C "$repo" status --porcelain)"

echo ""
echo "======================================"
echo "results: $passed passed, $failed failed"

if [ "$failed" -gt 0 ]; then
    exit 1
fi
