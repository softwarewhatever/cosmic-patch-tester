#!/bin/bash
# Builds a patched cosmic-comp and installs it as an extra login session,
# "COSMIC (patched)". The system's own cosmic-comp is never touched.
# Run as your normal user: ./install.sh     Undo with: ./remove.sh
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
upstream=https://github.com/pop-os/cosmic-comp
dest=/opt/cosmic-comp-patched
session=/usr/share/wayland-sessions/cosmic-patched.desktop
work=${XDG_CACHE_HOME:-$HOME/.cache}/cosmic-patch-tester
log=$work/install.log

say() { printf '\n==> %s\n' "$*"; }
die() { printf '\nERROR: %s\nNothing was installed or replaced by this run.\n' "$*" >&2; exit 1; }

[ "$(id -u)" != 0 ] || die "run this as your normal user, it calls sudo itself"
command -v apt-get >/dev/null || die "this needs Pop!_OS (apt-get not found)"
version=$(dpkg-query -W -f '${Version}' cosmic-comp 2>/dev/null) || die "cosmic-comp is not installed"
[ -x /usr/bin/cosmic-session ] && [ -x /usr/bin/start-cosmic ] || die "cosmic-session is not installed"
# Pop!_OS versions end in the commit they were built from
[[ $version =~ ~([0-9a-f]{7,40})$ ]] || die "can't tell the source commit from version '$version'"
commit=${BASH_REMATCH[1]}

mkdir -p "$work"
free=$(df --output=avail -BG "$work" | tail -1 | tr -dc 0-9)
[ "$free" -ge 6 ] || die "needs 6 GB free in $work, only ${free} GB available"

say "cosmic-comp $version (commit $commit)"
sudo -v || die "sudo is required"
# the build can outlast sudo's timeout, don't ask twice
( while sleep 50 && kill -0 $$ 2>/dev/null; do sudo -n true 2>/dev/null || exit; done ) &
keepalive=$!
trap 'kill $keepalive 2>/dev/null || true' EXIT

say "Installing build packages"
deps=(build-essential cmake git pkg-config libegl1-mesa-dev libfontconfig-dev libgbm-dev
    libinput-dev libpixman-1-dev libseat-dev libsystemd-dev libudev-dev libwayland-dev
    libxcb1-dev libxkbcommon-dev libdisplay-info-dev)
command -v cargo >/dev/null || deps+=(cargo rustc)
missing=()
for p in "${deps[@]}"; do
    dpkg-query -W -f '${Status}' "$p" 2>/dev/null | grep -q 'ok installed' || missing+=("$p")
done
if [ ${#missing[@]} -gt 0 ]; then
    echo "${missing[*]}"
    sudo apt-get update -qq || die "apt-get update failed"
    # --no-remove: never let dependency resolution uninstall anything
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-remove "${missing[@]}" \
        > "$log" 2>&1 || { tail -n 20 "$log" >&2; die "could not install the build packages"; }
fi

say "Fetching the source of the installed version"
src=$work/src
rm -rf "$src"
git clone -q --filter=blob:none --no-checkout "$upstream" "$src" || die "download failed"
cd "$src"
git checkout -q --detach "$commit" || die "commit $commit not found upstream"
git -c user.name=cosmic-patch-tester -c user.email=noreply@localhost \
    am -q --3way "$here"/patches/*.patch \
    || die "the patches don't apply to this version, they need to be updated"

say "Building, this takes a few minutes (log: $log)"
export CARGO_PROFILE_RELEASE_LTO=off GIT_HASH="$commit-patched"
export CARGO_TARGET_DIR=$work/target
cargo build --release --locked > "$log" 2>&1 || { tail -n 20 "$log" >&2; die "build failed"; }
bin=$CARGO_TARGET_DIR/release/cosmic-comp
"$bin" --version || die "the new binary doesn't start"

say "Installing to $dest"
stage=$work/stage
rm -rf "$stage"; mkdir -p "$stage/shim"
cp "$bin" "$stage/cosmic-comp"
strip "$stage/cosmic-comp"
echo "$version" > "$stage/base-version"
[ -r $dest/added-packages ] && cat $dest/added-packages > "$stage/added-packages"
[ ${#missing[@]} -eq 0 ] || printf '%s\n' "${missing[@]}" >> "$stage/added-packages"

# start-cosmic always runs `cosmic-session` without arguments. Reuse it as is, but have it
# find this shim, which names the compositor to start.
cat > "$stage/start" <<'EOS'
#!/bin/sh
# start-cosmic would do this itself, but a login shell resets PATH
if [ -n "$SHELL" ] && [ "$1" != "--in-login-shell" ]; then
    exec "$SHELL" -l -c "/opt/cosmic-comp-patched/start --in-login-shell"
fi
export PATH="/opt/cosmic-comp-patched/shim:$PATH"
exec /usr/bin/start-cosmic --in-login-shell
EOS
cat > "$stage/shim/cosmic-session" <<'EOS'
#!/bin/sh
PATH="${PATH#/opt/cosmic-comp-patched/shim:}"
export PATH
# start-cosmic may have passed the changed PATH on to systemd
systemctl --user set-environment "PATH=$PATH" 2>/dev/null
exec /usr/bin/cosmic-session /opt/cosmic-comp-patched/cosmic-comp
EOS
chmod 755 "$stage/start" "$stage/shim/cosmic-session"
cat > "$stage/cosmic-patched.desktop" <<EOS
[Desktop Entry]
Name=COSMIC (patched)
Comment=COSMIC with an unofficially patched compositor
Exec=$dest/start
Type=Application
DesktopNames=COSMIC
EOS

# Copy next to the old version first, so a failed copy can't leave half an install
sudo rm -rf $dest.new
sudo cp -r "$stage" $dest.new
sudo chown -R root:root $dest.new
sudo chmod -R u=rwX,go=rX $dest.new
sudo rm -rf $dest
sudo mv $dest.new $dest
# last, so the login screen never offers a session that isn't complete
sudo install -Dm0644 $dest/cosmic-patched.desktop $session

cd "$here"; rm -rf "$src" "$stage" "$CARGO_TARGET_DIR"
say "Done. Log out, and choose \"COSMIC (patched)\" on the login screen."
echo "If anything goes wrong, log in to the normal \"COSMIC\" session. Undo with ./remove.sh"
