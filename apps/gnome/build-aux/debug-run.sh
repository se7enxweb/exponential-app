#!/usr/bin/env bash
# Debugging aid: runs the screenshot build headless against the mock server under gdb; the arguments are routes sent
# to the running instance one after the other (as a second start of the app does).
set -u
if [ "${1:-}" != "--inside" ]; then
  work="$(mktemp -d)"
  export HOME="$work/home" XDG_DATA_HOME="$work/data" XDG_CACHE_HOME="$work/cache" XDG_CONFIG_HOME="$work/config"
  mkdir -p "$HOME" "$XDG_DATA_HOME" "$XDG_CACHE_HOME" "$XDG_CONFIG_HOME/gtk-4.0"
  printf '[Settings]\ngtk-enable-animations=0\n' > "$XDG_CONFIG_HOME/gtk-4.0/settings.ini"
  export GSETTINGS_BACKEND=memory GDK_BACKEND=x11 GSK_RENDERER=cairo LANGUAGE=en LC_ALL=C.UTF-8 NO_AT_BRIDGE=1
  python3 tests/mock_server.py 8765 >/dev/null 2>&1 &
  Xvfb :98 -screen 0 1600x1000x24 -nolisten tcp >/dev/null 2>&1 &
  export DISPLAY=:98
  sleep 2
  exec dbus-run-session -- "$0" --inside "$@"
fi
shift
mkdir -p build-host
gdb -q -batch -ex run -ex bt --args build-shots/src/exponential-app-gnome > build-host/gdb.log 2>&1 &
sleep 10
for r in "$@"; do build-shots/src/exponential-app-gnome "$r"; sleep 8; done
sleep 3
grep -vE "^\[|libEGL|DRI3|New Thread|Thread .* exited|randomization|libthread_db" build-host/gdb.log | tail -40
