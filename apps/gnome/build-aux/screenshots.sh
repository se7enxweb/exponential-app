#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Takes the store screenshots of the GNOME app against tests/mock_server.py (recorded answers, never a live site),
# in a headless X server with a session bus and a keyring. Run inside the Fedora build container from apps/gnome:
#   build-aux/screenshots.sh <output dir>
set -euo pipefail
if [ "${1:-}" != "--inside" ]; then
  out="$(realpath -m "${1:-../../store/linux/screenshots}")"
  mkdir -p "$out"
  if ! command -v import >/dev/null || ! command -v gnome-keyring-daemon >/dev/null; then
    dnf -y -q install --setopt=install_weak_deps=False xwd ImageMagick gnome-keyring dbus-daemon libsecret \
      adwaita-icon-theme adwaita-sans-fonts adwaita-mono-fonts xwininfo >/dev/null
  fi
  meson setup --wipe build-shots -Dapp_config="$PWD/build-aux/screenshot.config.json" -Dtests=false --prefix=/usr >/dev/null
  meson compile -C build-shots >/dev/null
  work="$(mktemp -d)"
  export HOME="$work/home" XDG_DATA_HOME="$work/data" XDG_CACHE_HOME="$work/cache" XDG_CONFIG_HOME="$work/config"
  mkdir -p "$HOME" "$XDG_DATA_HOME" "$XDG_CACHE_HOME" "$XDG_CONFIG_HOME/gtk-4.0"
  # no animations: a screenshot never catches a page half way
  printf '[Settings]\ngtk-enable-animations=0\n' > "$XDG_CONFIG_HOME/gtk-4.0/settings.ini"
  export GSETTINGS_BACKEND=memory GDK_BACKEND=x11 GSK_RENDERER=cairo LANGUAGE="${SHOT_LANGUAGE:-en}" LC_ALL=C.UTF-8 NO_AT_BRIDGE=1
  python3 tests/mock_server.py 8765 >/dev/null 2>&1 &
  mock=$!
  Xvfb :99 -screen 0 1600x1000x24 -nolisten tcp >/dev/null 2>&1 &
  xvfb=$!
  trap 'kill $mock $xvfb 2>/dev/null || true' EXIT
  export DISPLAY=:99
  sleep 2
  dbus-run-session -- "$0" --inside "$out"
  exit $?
fi

out="$2"
app=build-shots/src/exponential-app-gnome
state="$XDG_DATA_HOME/earth.exponential.AppGnome/state.json"
eval "$(printf '\n' | gnome-keyring-daemon --unlock --components=secrets)"
printf '%s' '{"accessToken":"good","refreshToken":"r1","expiresAt":4102444800,"apiKey":false}' |
  secret-tool store --label="Exponential sign-in for Exponential Demo" xdg:schema earth.exponential.AppGnome.Token site demo

shoot() {
  sleep "${2:-6}"
  local id
  id=$(xwininfo -root -tree | awk '/"Exponential/ {print $1; exit}')
  import -window "$id" "$out/gnome-$1.png"
  echo "PASS $out/gnome-$1.png"
}

$app & pid=$!
shoot home 10
$app earth.exponential.app:/location/61; shoot content
$app earth.exponential.app:/edit/161/1; shoot edit
kill $pid; sleep 1
python3 -c 'import json,sys; p=sys.argv[1]; s=json.load(open(p)); s["appearance"]="dark"; json.dump(s,open(p,"w"))' "$state"
$app earth.exponential.app:/admin/system & pid=$!
shoot system-dark 10
kill $pid
