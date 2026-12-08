#!/bin/fish
# Stow the profiles for this machine (common, linux, pc).
#
# --adopt applies to every profile, not just pc: if a target file already
# exists in $HOME, stow moves it into the stow package before linking, so the
# repo silently picks up the host's version for common and linux as well.
# Check `git status`/`git diff` afterwards and revert anything unintended
# before committing.
set SCRIPT_DIR (dirname (realpath (status -f)))
set STOW_DIR (dirname $SCRIPT_DIR)

# --no-folding stays for everything else because common/linux/pc share most
# config dirs. opencode is different: it rewrites its own config files via
# write+rename, which replaces per-file symlinks with real files. So
# scripts/link-opencode.sh gives it one directory symlink instead, and
# common/home/.stow-local-ignore keeps every stow run off that path.
for profile in common linux pc
    stow -d $STOW_DIR/$profile -t $HOME -v home --adopt --no-folding; or exit 1
end

# One directory link keeps opencode's own rewrites inside the repo tree. The
# helper also repairs a host that still has stow's per-file links.
bash "$STOW_DIR/scripts/link-opencode.sh"; or exit 1

# service.json owns bind and auth. Create it, or repair the bind address and
# keep the password, before the unit starts.
bash "$STOW_DIR/scripts/opencode-service-init.sh"; or exit 1

# Stow only links unit files in ~/.config/systemd/user; enablement lives in
# *.wants/ and has to be recreated on a fresh machine.
if command -q systemctl
    echo "Enabling user units"
    systemctl --user enable darkman.service opencode.service
end
