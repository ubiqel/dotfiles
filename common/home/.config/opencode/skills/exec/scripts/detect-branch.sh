#!/bin/bash
# detect the default branch name of the current repository
# outputs the branch name to stdout
# avoids network calls when possible

set -e

# 1. check cached remote HEAD (local, fast)
branch=$(git symbolic-ref refs/remotes/origin/HEAD 2>/dev/null | sed 's@^refs/remotes/origin/@@')

# 2. check remote refs for common default branch names.
# remote refs come before local refs: a repo migrated to main can keep a
# stale local master, and checking local master first picks the dead branch.
if [ -z "$branch" ]; then
    for candidate in master main trunk; do
        if git show-ref --verify --quiet "refs/remotes/origin/$candidate" 2>/dev/null; then
            branch="$candidate"
            break
        fi
    done
fi

# 3. check for common default branch names locally
if [ -z "$branch" ]; then
    for candidate in master main trunk develop; do
        if git show-ref --verify --quiet "refs/heads/$candidate" 2>/dev/null; then
            branch="$candidate"
            break
        fi
    done
fi

# 4. last resort: ask remote (may block if network is unreachable)
if [ -z "$branch" ]; then
    branch=$(git remote show origin 2>/dev/null | grep 'HEAD branch' | sed 's/.*: //')
fi

# 5. fallback
if [ -z "$branch" ]; then
    branch="main"
fi

echo "$branch"
