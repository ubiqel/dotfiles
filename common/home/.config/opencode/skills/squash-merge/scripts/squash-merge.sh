#!/bin/bash
# deterministic git steps for the squash-merge skill
#
# subcommands:
#   status   report the state of the current worktree and its branch
#   land     squash the branch into one commit, rebase it onto the default
#            branch, and fast-forward merge the default branch
#   cleanup  delete the merged branch after its worktree is removed
#
# The skill owns interaction and the commit message. This script owns every
# git mutation, so the landing steps are the same on every run.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DETECT_BRANCH="$SCRIPT_DIR/../../exec/scripts/detect-branch.sh"

# values set by read_remote_state and resolve_worktrees; gs_ prefix keeps them
# apart from the local variables in the command functions (bash locals are
# dynamically scoped, so a same-name local would shadow the helper result)
gs_remote_exists=no
gs_remote_state=local-only
gs_base_ref=""
gs_base_sha=""
gs_merge_tree=""
gs_merge_clean=n/a
gs_merge_stale=no

die() {
    echo "error: $*" >&2
    exit 1
}

usage() {
    cat >&2 <<'EOF'
usage: squash-merge.sh <subcommand> [options]

subcommands:
  status
  land --branch <name> --default <name> --message-file <path> [--include-dirty]
  cleanup --branch <name> --default <name> --merge-tree <path>
EOF
}

need_git_repo() {
    git rev-parse --git-dir >/dev/null 2>&1 || die "not a git repository"
}

# physical path, so worktree list paths and $PWD compare reliably
canon_dir() {
    (cd "$1" && pwd -P)
}

main_worktree() {
    git worktree list --porcelain | awk '
        /^worktree / { sub(/^worktree /, ""); print; exit }
    '
}

# print the path of the worktree that has <refs/heads/branch> checked out
worktree_for_branch() {
    local branch=$1
    git worktree list --porcelain | awk -v ref="refs/heads/$branch" '
        /^worktree / { path = substr($0, 10) }
        /^branch / && $2 == ref { print path; exit }
    '
}

# rebase, merge, cherry-pick, revert, or bisect in progress
conflict_state() {
    local git_dir
    git_dir=$(git rev-parse --absolute-git-dir)
    if [ -d "$git_dir/rebase-merge" ] || [ -d "$git_dir/rebase-apply" ]; then
        echo rebase
    elif [ -f "$git_dir/MERGE_HEAD" ]; then
        echo merge
    elif [ -f "$git_dir/CHERRY_PICK_HEAD" ]; then
        echo cherry-pick
    elif [ -f "$git_dir/REVERT_HEAD" ]; then
        echo revert
    elif [ -f "$git_dir/BISECT_LOG" ]; then
        echo bisect
    else
        echo none
    fi
}

# resolve the default branch, its local/remote relationship, and the base the
# branch must land on. sets gs_remote_exists, gs_remote_state, gs_base_ref,
# gs_base_sha. returns 0 even when the branches diverged; callers check state.
read_remote_state() {
    local default=$1
    local local_sha remote_sha
    gs_remote_exists=no
    gs_remote_state=local-only
    gs_base_ref=""
    gs_base_sha=""

    if git remote get-url origin >/dev/null 2>&1; then
        gs_remote_exists=yes
    fi

    git show-ref --verify --quiet "refs/heads/$default" || return 0

    gs_base_ref="refs/heads/$default"

    if [ "$gs_remote_exists" = yes ] && git show-ref --verify --quiet "refs/remotes/origin/$default"; then
        local_sha=$(git rev-parse "refs/heads/$default")
        remote_sha=$(git rev-parse "refs/remotes/origin/$default")
        if [ "$local_sha" = "$remote_sha" ]; then
            gs_remote_state=up-to-date
        elif git merge-base --is-ancestor "$local_sha" "$remote_sha"; then
            gs_remote_state=behind
            gs_base_ref="refs/remotes/origin/$default"
        elif git merge-base --is-ancestor "$remote_sha" "$local_sha"; then
            gs_remote_state=ahead
        else
            gs_remote_state=diverged
        fi
    fi

    gs_base_sha=$(git rev-parse "$gs_base_ref")
}

# find the worktree that owns the default branch and whether it is clean.
# sets gs_merge_tree, gs_merge_clean, gs_merge_stale.
resolve_worktrees() {
    local default=$1
    gs_merge_tree=""
    gs_merge_clean=n/a
    gs_merge_stale=no
    [ -n "$default" ] || return 0
    gs_merge_tree=$(worktree_for_branch "$default" || true)
    [ -n "$gs_merge_tree" ] || return 0
    # a worktree directory deleted by hand leaves an admin entry that still
    # claims the branch; block it instead of crashing in canon_dir
    if [ ! -d "$gs_merge_tree" ]; then
        gs_merge_stale=yes
        return 0
    fi
    gs_merge_tree=$(canon_dir "$gs_merge_tree")
    if [ -z "$(git -C "$gs_merge_tree" status --porcelain)" ]; then
        gs_merge_clean=yes
    else
        gs_merge_clean=no
    fi
}

# echo the commit message subject
message_subject() {
    head -n 1 "$1"
}

cmd_status() {
    need_git_repo
    cd "$(git rev-parse --show-toplevel)"

    local top main_tree branch default mode
    local dirty=no ignored=0 conflict
    local remote_branch=no upstream=""
    local base_ref="" base_kind="" base_sha="" ahead=0
    local state=ok reason=""

    block() {
        [ -n "$reason" ] || reason="$1"
    }

    top=$(pwd -P)
    main_tree=$(canon_dir "$(main_worktree)")
    branch=$(git branch --show-current)
    default=$(bash "$DETECT_BRANCH" 2>/dev/null || true)
    conflict=$(conflict_state)

    if [ -n "$(git status --porcelain)" ]; then
        dirty=yes
    fi
    ignored=$(git status --porcelain --ignored -uall | awk '/^!! / { n++ } END { print n + 0 }')

    if [ -z "$branch" ]; then
        block "detached HEAD; check out the feature branch first"
    fi
    if [ -z "$default" ]; then
        block "could not detect the default branch"
    fi
    if [ "$conflict" != none ]; then
        block "a git $conflict operation is in progress"
    fi
    if [ -n "$branch" ] && [ -n "$default" ] && [ "$branch" = "$default" ]; then
        block "already on the default branch $default"
    fi

    if [ "$top" = "$main_tree" ]; then
        mode=in-place
    else
        mode=worktree
    fi

    read_remote_state "$default"
    if [ -n "$default" ] && ! git show-ref --verify --quiet "refs/heads/$default"; then
        block "local default branch $default not found"
    fi
    if [ -n "$gs_base_ref" ]; then
        base_ref=$gs_base_ref
        base_sha=$gs_base_sha
        if [ "$gs_base_ref" = "refs/heads/$default" ]; then
            base_kind=local
        else
            base_kind=origin
        fi
    fi
    if [ "$gs_remote_state" = diverged ]; then
        block "local $default and origin/$default have diverged"
    fi

    resolve_worktrees "$default"

    if [ "$gs_merge_stale" = yes ]; then
        block "stale worktree entry for $default: $gs_merge_tree; run git worktree prune"
    elif [ "$mode" = worktree ]; then
        if [ -z "$gs_merge_tree" ]; then
            block "default branch $default is not checked out in any worktree"
        elif [ "$gs_merge_clean" = no ]; then
            block "default worktree $gs_merge_tree has uncommitted changes"
        fi
    elif [ -n "$gs_merge_tree" ]; then
        block "default branch $default is checked out in another worktree: $gs_merge_tree"
    fi

    if [ -n "$branch" ] && [ -n "$base_sha" ]; then
        ahead=$(git rev-list --count "$base_sha..HEAD")
        if [ "$ahead" -eq 0 ] && [ "$dirty" = no ]; then
            block "branch has no commits ahead of the $base_kind default branch"
        fi
    fi

    if [ -n "$branch" ]; then
        upstream=$(git for-each-ref --format='%(upstream:short)' "refs/heads/$branch")
        if [ "$gs_remote_exists" = yes ] && git show-ref --verify --quiet "refs/remotes/origin/$branch"; then
            remote_branch=yes
        fi
    fi

    if [ -n "$reason" ]; then
        state=blocked
    fi

    printf 'state=%s\n' "$state"
    printf 'blocked_reason=%s\n' "$reason"
    printf 'mode=%s\n' "$mode"
    printf 'branch=%s\n' "$branch"
    printf 'default=%s\n' "$default"
    printf 'base=%s\n' "$base_ref"
    printf 'base_kind=%s\n' "$base_kind"
    printf 'base_sha=%s\n' "$base_sha"
    printf 'ahead=%s\n' "$ahead"
    printf 'dirty=%s\n' "$dirty"
    printf 'ignored_count=%s\n' "$ignored"
    printf 'merge_tree=%s\n' "$gs_merge_tree"
    printf 'merge_tree_clean=%s\n' "$gs_merge_clean"
    printf 'merge_tree_stale=%s\n' "$gs_merge_stale"
    printf 'worktree=%s\n' "$top"
    printf 'upstream=%s\n' "$upstream"
    printf 'remote_branch=%s\n' "$remote_branch"
    printf 'remote=%s\n' "$gs_remote_exists"
    printf 'remote_state=%s\n' "$gs_remote_state"
    printf 'conflict=%s\n' "$conflict"

    if [ "$dirty" = yes ]; then
        echo '--- changes ---'
        git status --porcelain
        echo '--- end changes ---'
    fi
    if [ -n "$base_sha" ] && [ "$ahead" -gt 0 ]; then
        echo '--- commits ---'
        git log --oneline --no-decorate "$base_sha..HEAD"
        echo '--- end commits ---'
        echo '--- diffstat ---'
        git diff --stat "$base_sha...HEAD" || true
        echo '--- end diffstat ---'
    fi
}

cmd_land() {
    local branch="" default="" message_file="" include_dirty=no
    while [ $# -gt 0 ]; do
        case "$1" in
            --branch)
                [ $# -ge 2 ] || die "--branch needs a value"
                branch=$2
                shift 2
                ;;
            --default)
                [ $# -ge 2 ] || die "--default needs a value"
                default=$2
                shift 2
                ;;
            --message-file)
                [ $# -ge 2 ] || die "--message-file needs a value"
                message_file=$2
                shift 2
                ;;
            --include-dirty)
                include_dirty=yes
                shift
                ;;
            *)
                die "unknown argument: $1"
                ;;
        esac
    done

    [ -n "$branch" ] || die "--branch is required"
    [ -n "$default" ] || die "--default is required"
    [ -n "$message_file" ] || die "--message-file is required"
    [ -f "$message_file" ] || die "message file not found: $message_file"
    # resolve before cd: a relative path is relative to the caller's directory
    message_file=$(cd "$(dirname "$message_file")" && printf '%s/%s\n' "$(pwd -P)" "$(basename "$message_file")")
    grep -q '[^[:space:]]' "$message_file" || die "commit message is empty"

    need_git_repo
    cd "$(git rev-parse --show-toplevel)"

    local top main_tree mode current conflict dirty=no
    local old_head pre_squash_head branch_head commit_count=0
    local squashed=no rebased=no wip=no merge_result=already

    top=$(pwd -P)
    main_tree=$(canon_dir "$(main_worktree)")
    current=$(git branch --show-current)
    conflict=$(conflict_state)

    # the message must not be staged by --include-dirty and squashed into the commit
    case "$message_file" in
        "$top"/*) die "message file must be outside the repository: $message_file" ;;
    esac

    [ -n "$current" ] || die "detached HEAD; check out the feature branch first"
    [ "$current" = "$branch" ] || die "current branch is '$current', expected '$branch'"
    [ "$branch" != "$default" ] || die "already on the default branch $default"
    [ "$conflict" = none ] || die "a git $conflict operation is in progress"
    git show-ref --verify --quiet "refs/heads/$default" || die "local default branch $default not found"

    if [ "$top" = "$main_tree" ]; then
        mode=in-place
    else
        mode=worktree
    fi

    read_remote_state "$default"
    [ "$gs_remote_state" != diverged ] || die "local $default and origin/$default have diverged; reconcile them first"
    [ -n "$gs_base_sha" ] || die "could not resolve the base for $default"

    resolve_worktrees "$default"
    [ "$gs_merge_stale" = no ] ||
        die "stale worktree entry for $default: $gs_merge_tree; run git worktree prune"
    if [ "$mode" = worktree ]; then
        [ -n "$gs_merge_tree" ] || die "default branch $default is not checked out in any worktree"
        [ "$gs_merge_clean" = yes ] || die "default worktree $gs_merge_tree has uncommitted changes"
    elif [ -n "$gs_merge_tree" ]; then
        die "default branch $default is checked out in another worktree: $gs_merge_tree"
    fi

    if [ -n "$(git status --porcelain)" ]; then
        dirty=yes
    fi
    if [ "$dirty" = yes ] && [ "$include_dirty" = no ]; then
        die "working tree is dirty; commit or stash the changes, or pass --include-dirty"
    fi

    old_head=$(git rev-parse HEAD)

    if [ "$dirty" = yes ]; then
        git add -A
        if ! git diff --cached --quiet; then
            git commit --no-verify -q -m "wip: changes included by squash-merge"
            wip=yes
        fi
    fi

    if ! git merge-base --is-ancestor "$gs_base_sha" HEAD; then
        if ! git rebase "$gs_base_sha" >/dev/null; then
            local conflicts
            conflicts=$(git diff --name-only --diff-filter=U 2>/dev/null | tr '\n' ' ' || true)
            git rebase --abort >/dev/null 2>&1 || true
            die "rebase onto $gs_base_ref failed; rebase aborted (conflicts: ${conflicts:-unknown})"
        fi
        rebased=yes
    fi

    pre_squash_head=$(git rev-parse HEAD)
    commit_count=$(git rev-list --count "$gs_base_sha..HEAD")

    if [ "$commit_count" -gt 0 ]; then
        git reset --soft "$gs_base_sha"
        # a branch of empty commits leaves nothing staged; drop them without
        # asking git to create an empty commit
        if ! git diff --cached --quiet; then
            if ! git commit -F "$message_file" --cleanup=whitespace >/dev/null; then
                git reset --hard "$pre_squash_head" >/dev/null 2>&1 || true
                die "squash commit failed (a hook may have rejected it); branch restored to $pre_squash_head"
            fi
            squashed=yes
        fi
    fi

    branch_head=$(git rev-parse HEAD)

    if [ "$mode" = in-place ]; then
        if [ "$(git branch --show-current)" != "$default" ]; then
            git checkout -q "$default" || die "could not check out $default"
        fi
    fi

    if [ "$branch_head" != "$(git rev-parse "refs/heads/$default")" ]; then
        git merge-base --is-ancestor "refs/heads/$default" "$branch_head" ||
            die "refusing a non-fast-forward merge: $branch is not a descendant of $default"
        if [ "$mode" = in-place ]; then
            if ! git merge --ff-only -q "$branch"; then
                git checkout -q "$branch" >/dev/null 2>&1 || true
                die "fast-forward merge into $default failed"
            fi
        else
            [ -z "$(git -C "$gs_merge_tree" status --porcelain)" ] ||
                die "default worktree $gs_merge_tree is no longer clean"
            if ! git -C "$gs_merge_tree" merge --ff-only -q "$branch"; then
                die "fast-forward merge into $default failed in $gs_merge_tree"
            fi
        fi
        merge_result=merged
    fi

    printf 'ok=yes\n'
    printf 'mode=%s\n' "$mode"
    printf 'branch=%s\n' "$branch"
    printf 'default=%s\n' "$default"
    printf 'base=%s\n' "$gs_base_ref"
    printf 'base_kind=%s\n' "$( [ "$gs_base_ref" = "refs/heads/$default" ] && echo local || echo origin )"
    printf 'old_head=%s\n' "$old_head"
    printf 'new_head=%s\n' "$branch_head"
    printf 'merge_tree=%s\n' "$gs_merge_tree"
    printf 'merged=%s\n' "$merge_result"
    printf 'squashed=%s\n' "$squashed"
    printf 'rebased=%s\n' "$rebased"
    printf 'wip_commit=%s\n' "$wip"
    printf 'message_subject=%s\n' "$(message_subject "$message_file")"
}

cmd_cleanup() {
    local branch="" default="" merge_tree=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --branch)
                [ $# -ge 2 ] || die "--branch needs a value"
                branch=$2
                shift 2
                ;;
            --default)
                [ $# -ge 2 ] || die "--default needs a value"
                default=$2
                shift 2
                ;;
            --merge-tree)
                [ $# -ge 2 ] || die "--merge-tree needs a value"
                merge_tree=$2
                shift 2
                ;;
            *)
                die "unknown argument: $1"
                ;;
        esac
    done

    [ -n "$branch" ] || die "--branch is required"
    [ -n "$default" ] || die "--default is required"
    [ -n "$merge_tree" ] || die "--merge-tree is required"

    need_git_repo
    cd "$(git rev-parse --show-toplevel)"

    [ -d "$merge_tree" ] || die "merge tree not found: $merge_tree"
    merge_tree=$(canon_dir "$merge_tree")

    [ "$(git -C "$merge_tree" branch --show-current)" = "$default" ] ||
        die "merge tree $merge_tree is not on $default"
    git show-ref --verify --quiet "refs/heads/$default" || die "local default branch $default not found"

    if ! git show-ref --verify --quiet "refs/heads/$branch"; then
        printf 'deleted=already\n'
        printf 'branch=%s\n' "$branch"
        return 0
    fi

    # drop stale admin entries left by a worktree directory that is already gone,
    # so they cannot block the branch deletion below
    git -C "$merge_tree" worktree prune >/dev/null 2>&1 || true

    local checked
    checked=$(worktree_for_branch "$branch" || true)
    [ -z "$checked" ] || die "branch $branch is still checked out in worktree $checked; remove that worktree first"

    git -C "$merge_tree" merge-base --is-ancestor "refs/heads/$branch" "refs/heads/$default" ||
        die "branch $branch is not merged into $default; refusing to delete it"

    git -C "$merge_tree" branch -d "$branch" >/dev/null

    printf 'deleted=yes\n'
    printf 'branch=%s\n' "$branch"
}

case "${1:-}" in
    status)
        shift
        [ $# -eq 0 ] || die "status takes no arguments"
        cmd_status
        ;;
    land)
        shift
        cmd_land "$@"
        ;;
    cleanup)
        shift
        cmd_cleanup "$@"
        ;;
    -h | --help)
        usage
        exit 0
        ;;
    *)
        usage
        exit 2
        ;;
esac
