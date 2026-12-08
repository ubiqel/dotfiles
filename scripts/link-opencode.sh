#!/usr/bin/env bash
# Make ~/.config/opencode exactly one directory symlink into this repo.
#
# opencode rewrites some of its config files by writing a new file and renaming
# it over the old one. That replaces per-file stow links with real files, so
# stow must not own .config/opencode; this helper owns the link instead.
#
# Usage: link-opencode.sh [--target HOME_DIR]
#
# With no arguments HOME_DIR is $HOME. The result is
#   HOME_DIR/.config/opencode -> <repo>/common/home/.config/opencode
# The link is absolute and points at the canonical source directory.
#
# Exit status:
#   0  the link is in place, or was just created or repaired
#   1  the target is a link to somewhere else, or a real directory that cannot
#      be migrated without losing data; nothing is changed in that case
#   2  bad usage
#
# A real directory is repaired only when every entry is safe to replace or
# move. Symlinks that resolve inside the source and byte-identical duplicates
# are removed. Local-only regular files are copied into the source with their
# mode preserved. Anything else aborts before any change is made.

set -u

usage() {
  cat <<'EOF'
Usage: link-opencode.sh [--target HOME_DIR]

Make HOME_DIR/.config/opencode one directory symlink to
<repo>/common/home/.config/opencode. Without --target, HOME_DIR is $HOME.

The link is absolute and names the canonical source directory. An existing
real directory is migrated: symlinks into the source and byte-identical
duplicates are removed, local-only regular files are copied into the source
with their mode preserved, and the tree is then replaced with one symlink.

Exit status: 0 success, 1 conflict or wrong link (nothing changed), 2 usage.
EOF
}

target_home=${HOME:-}

while [ $# -gt 0 ]; do
  case "$1" in
    --target)
      if [ $# -lt 2 ]; then
        echo "link-opencode: --target needs a directory" >&2
        usage >&2
        exit 2
      fi
      target_home=$2
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "link-opencode: unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [ -z "$target_home" ]; then
  echo "link-opencode: HOME is not set; pass --target HOME_DIR" >&2
  exit 2
fi

script_dir=$(cd "$(dirname "$0")" 2>/dev/null && pwd -P) || {
  echo "link-opencode: cannot resolve the script directory" >&2
  exit 1
}
repo_dir=$(dirname "$script_dir")
src=$repo_dir/common/home/.config/opencode

if [ ! -d "$src" ]; then
  echo "link-opencode: source directory is missing: $src" >&2
  exit 1
fi
src=$(cd "$src" && pwd -P) || exit 1

dst=$target_home/.config/opencode

# Folded parent: stow linked ~/.config itself into the repo, so the target
# already resolves to the source directory. Nothing to do.
if [ "$dst" -ef "$src" ]; then
  printf 'opencode: %s already resolves to %s\n' "$dst" "$src"
  exit 0
fi

# Missing target: create the parent if needed and link the whole directory.
if [ ! -e "$dst" ] && [ ! -L "$dst" ]; then
  if ! mkdir -p "$target_home/.config"; then
    echo "link-opencode: cannot create $target_home/.config" >&2
    exit 1
  fi
  if ! ln -s "$src" "$dst"; then
    echo "link-opencode: cannot create the link at $dst" >&2
    exit 1
  fi
  printf 'opencode: linked %s -> %s\n' "$dst" "$src"
  exit 0
fi

# A link to the source was handled by the -ef check. Any other link, including
# a dangling one, is not ours to replace.
if [ -L "$dst" ]; then
  printf 'opencode: %s is a symlink to %s, expected %s\n' "$dst" "$(readlink "$dst")" "$src" >&2
  echo "opencode: remove it and re-run this script" >&2
  exit 1
fi

if [ ! -d "$dst" ]; then
  echo "opencode: $dst exists and is not a directory" >&2
  exit 1
fi

# Print the immediate target of a symlink, normalized one level: the link
# text is resolved against the link's directory and that parent path is
# canonicalized, but a symlink at the target itself is not followed. A stow
# link to a source file that is itself a symlink still counts as inside the
# source, which is the layout the repo uses for AGENTS.md.
immediate_target() {
  local p link dir
  p=$1
  link=$(readlink "$p") || return 1
  case "$link" in
    /*) ;;
    *) link=$(dirname "$p")/$link ;;
  esac
  dir=$(dirname "$link")
  dir=$(cd "$dir" 2>/dev/null && pwd -P) || return 1
  printf '%s/%s\n' "$dir" "$(basename "$link")"
  return 0
}

inside_source() {
  case "$1" in
    "$src"|"$src"/*) return 0 ;;
  esac
  return 1
}

# When a local-only file needs a new parent directory in the source, report
# the first path component that already exists as a non-directory. Prints
# nothing when every component is safe to create.
parent_conflict() {
  local rest part cur
  rest=$1
  cur=$src
  while [ -n "$rest" ]; do
    part=${rest%%/*}
    case "$rest" in
      */*) rest=${rest#*/} ;;
      *) rest= ;;
    esac
    if [ -z "$part" ]; then
      continue
    fi
    cur=$cur/$part
    if [ -e "$cur" ] || [ -L "$cur" ]; then
      if [ ! -d "$cur" ]; then
        printf '%s\n' "$cur"
        return 0
      fi
    fi
  done
  return 0
}

list=$(mktemp "${TMPDIR:-/tmp}/link-opencode.XXXXXX") || exit 1
if ! find "$dst" -mindepth 1 ! -type d -print0 > "$list"; then
  rm -f "$list"
  echo "link-opencode: cannot list $dst" >&2
  exit 1
fi

conflicts=0
while IFS= read -r -d '' path; do
  case "$path" in
    "$dst"/*) ;;
    *)
      printf 'opencode: conflict: unexpected path %s\n' "$path" >&2
      conflicts=$((conflicts + 1))
      continue
      ;;
  esac
  rel=${path#"$dst"/}
  srcpath=$src/$rel
  if [ -L "$path" ]; then
    target=$(immediate_target "$path") || target=
    if [ -n "$target" ] && inside_source "$target"; then
      continue
    fi
    printf 'opencode: conflict: %s is a symlink that does not point inside %s\n' "$path" "$src" >&2
    conflicts=$((conflicts + 1))
  elif [ -f "$path" ]; then
    if [ -e "$srcpath" ] || [ -L "$srcpath" ]; then
      if [ -f "$srcpath" ] && cmp -s "$path" "$srcpath"; then
        continue
      fi
      printf 'opencode: conflict: %s differs from %s\n' "$path" "$srcpath" >&2
      conflicts=$((conflicts + 1))
    else
      parent=$(dirname "$rel")
      if [ "$parent" != "." ]; then
        offender=$(parent_conflict "$parent")
        if [ -n "$offender" ]; then
          printf 'opencode: conflict: %s cannot be copied to %s: %s is not a directory\n' "$path" "$srcpath" "$offender" >&2
          conflicts=$((conflicts + 1))
        fi
      fi
    fi
  else
    printf 'opencode: conflict: %s has an unsupported file type\n' "$path" >&2
    conflicts=$((conflicts + 1))
  fi
done < "$list"
rm -f "$list"

if [ "$conflicts" -gt 0 ]; then
  printf 'opencode: refusing to migrate %s; no changes were made\n' "$dst" >&2
  exit 1
fi

# Classification passed. Do the same walk again and mutate only what was
# classified as safe, re-checking each entry before it is touched.
list=$(mktemp "${TMPDIR:-/tmp}/link-opencode.XXXXXX") || exit 1
if ! find "$dst" -mindepth 1 ! -type d -print0 > "$list"; then
  rm -f "$list"
  echo "link-opencode: cannot list $dst" >&2
  exit 1
fi

while IFS= read -r -d '' path; do
  case "$path" in
    "$dst"/*) ;;
    *)
      rm -f "$list"
      printf 'opencode: unexpected path %s; stopping\n' "$path" >&2
      exit 1
      ;;
  esac
  rel=${path#"$dst"/}
  srcpath=$src/$rel
  if [ -L "$path" ]; then
    target=$(immediate_target "$path") || target=
    if [ -z "$target" ] || ! inside_source "$target"; then
      rm -f "$list"
      printf 'opencode: %s changed during migration; stopping\n' "$path" >&2
      exit 1
    fi
    if ! rm -f "$path"; then
      rm -f "$list"
      echo "link-opencode: cannot remove $path" >&2
      exit 1
    fi
  elif [ -f "$path" ]; then
    if [ -e "$srcpath" ] || [ -L "$srcpath" ]; then
      if [ ! -f "$srcpath" ] || ! cmp -s "$path" "$srcpath"; then
        rm -f "$list"
        printf 'opencode: %s changed during migration; stopping\n' "$path" >&2
        exit 1
      fi
      if ! rm -f "$path"; then
        rm -f "$list"
        echo "link-opencode: cannot remove $path" >&2
        exit 1
      fi
    else
      parent=$(dirname "$srcpath")
      if ! mkdir -p "$parent"; then
        rm -f "$list"
        echo "link-opencode: cannot create $parent" >&2
        exit 1
      fi
      tmp=$(mktemp "$parent/.link-opencode.XXXXXX") || {
        rm -f "$list"
        echo "link-opencode: cannot create a temporary file in $parent" >&2
        exit 1
      }
      if ! cp -p "$path" "$tmp"; then
        rm -f "$tmp" "$list"
        echo "link-opencode: cannot copy $path" >&2
        exit 1
      fi
      if ! cmp -s "$path" "$tmp"; then
        rm -f "$tmp" "$list"
        echo "link-opencode: copy of $path does not match" >&2
        exit 1
      fi
      if ! mv "$tmp" "$srcpath"; then
        rm -f "$tmp" "$list"
        echo "link-opencode: cannot move the copy into $srcpath" >&2
        exit 1
      fi
      printf 'opencode: copied local file %s to %s\n' "$path" "$srcpath"
      if command -v git >/dev/null 2>&1 && git -C "$repo_dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        if ! git -C "$repo_dir" check-ignore -q -- "$srcpath"; then
          printf 'opencode: warning: %s is not gitignored; add it to common/home/.config/opencode/.gitignore before running scripts/sync-git.sh\n' "$srcpath" >&2
        fi
      fi
      if ! rm -f "$path"; then
        rm -f "$list"
        echo "link-opencode: cannot remove $path" >&2
        exit 1
      fi
    fi
  else
    rm -f "$list"
    printf 'opencode: %s changed during migration; stopping\n' "$path" >&2
    exit 1
  fi
done < "$list"
rm -f "$list"

# Every entry is gone or moved. Remove the now-empty directories, deepest
# first; rmdir refuses to remove a directory that still has content.
find "$dst" -depth -type d -exec rmdir {} \; >/dev/null 2>&1
if [ -e "$dst" ] || [ -L "$dst" ]; then
  printf 'opencode: could not empty %s; refusing to link\n' "$dst" >&2
  exit 1
fi

if ! ln -s "$src" "$dst"; then
  echo "link-opencode: cannot create the link at $dst" >&2
  exit 1
fi
printf 'opencode: migrated local files into %s and linked %s\n' "$src" "$dst"
exit 0
