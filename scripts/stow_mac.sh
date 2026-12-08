#!/opt/homebrew/bin/fish

set SCRIPT_DIR (dirname (realpath (status -f)))
set STOW_DIR (dirname $SCRIPT_DIR)

echo "Stowing common configs"
stow --adopt -d $STOW_DIR/common -t $HOME -v home; or exit 1

echo "Stowing mac configs"
stow --adopt -d $STOW_DIR/macbook -t $HOME -v home; or exit 1

# opencode needs one directory link, not per-file stow links: it rewrites its
# config files via write+rename, which replaces file links with real files.
# scripts/link-opencode.sh creates and repairs that link, and
# common/home/.stow-local-ignore keeps stow off the path.
bash "$STOW_DIR/scripts/link-opencode.sh"; or exit 1
