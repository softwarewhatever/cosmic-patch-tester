#!/bin/bash
# Removes everything install.sh put on the system, except build packages.
set -euo pipefail
dest=/opt/cosmic-comp-patched
session=/usr/share/wayland-sessions/cosmic-patched.desktop
work=${XDG_CACHE_HOME:-$HOME/.cache}/cosmic-patch-tester

[ "$(id -u)" != 0 ] || { echo "Run this as your normal user, it calls sudo itself." >&2; exit 1; }
packages=
[ -r $dest/added-packages ] && packages=$(sort -u $dest/added-packages | tr '\n' ' ')

sudo rm -f $session
sudo rm -rf $dest $dest.new
rm -rf "$work"

echo "Removed. The normal COSMIC session was never changed."
if pgrep -u "$(id -u)" -f "^$dest/cosmic-comp" >/dev/null; then
    echo "You are still in the patched session, log out to leave it."
fi
if [ -n "$packages" ]; then
    echo "Build packages added by install.sh were kept. To remove them too:"
    echo "  sudo apt-get remove $packages"
fi
