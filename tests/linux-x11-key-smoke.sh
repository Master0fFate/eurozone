#!/usr/bin/env bash
set -euo pipefail

[ "${EUROZONE_ALLOW_OS_TESTS:-0}" = 1 ] || { echo "Use a disposable X server." >&2; exit 1; }
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/User with spaces"
export XDG_CONFIG_HOME="$HOME/Config & %data"
export XDG_DATA_HOME="$HOME/Files & 100%"
export XDG_CACHE_HOME="$tmp/cache" XDG_SESSION_TYPE=x11 TERM=dumb NO_COLOR=1
unset WAYLAND_DISPLAY
mkdir -p "$HOME"
run() { bash "$repo_root/eurozone" "$@"; }
installed() { bash "$XDG_DATA_HOME/eurozone/eurozone" "$@"; }
key() { xmodmap -pke | awk '$1=="keycode" && $2==13 {print}'; }
type_check() {
  /usr/bin/python3 - "$1" "$2" <<'PY'
import subprocess
import sys
import gi

gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, Gdk, GLib

win = Gtk.Window()
box = Gtk.Entry()
win.add(box)
win.show_all()
box.grab_focus()
win.get_window().focus(Gdk.CURRENT_TIME)
box.connect("changed", lambda *_: Gtk.main_quit())

def send():
    subprocess.run(["xdotool", "key", sys.argv[1]], check=True)
    return False

GLib.timeout_add(2000, Gtk.main_quit)
GLib.idle_add(send)
Gtk.main()
actual = box.get_text()
win.destroy()
if actual != sys.argv[2]:
    raise SystemExit(f"{sys.argv[1]} typed {actual!r}, expected {sys.argv[2]!r}")
print(f"X11 typed {actual!r} with {sys.argv[1]}")
PY
}

launcher="$XDG_DATA_HOME/applications/eurozone.desktop"
startup="$XDG_CONFIG_HOME/autostart/eurozone.desktop"
run --install
desktop-file-validate "$launcher"
[ ! -e "$startup" ]
cmp "$repo_root/Eurozone-Converter.html" "$XDG_DATA_HOME/eurozone/Eurozone-Converter.html"
for layout in us us,se,fr,gb de gb se; do
  setxkbmap "$layout"
  before="$(key)"
  run --on
  installed --status
  run --on
  desktop-file-validate "$startup"
  grep -q -- '--config-dir' "$startup"
  grep -q -- '--startup' "$startup"
  enabled="$(key)"
  [[ "$enabled" == *EuroSign* ]]
  if [ "$layout" = us,se,fr,gb ]; then
    [[ "$enabled" == *apostrophe*4* || "$enabled" == *quoteright*4* ]]
    [ "$(grep -c '^xkb' "$XDG_CONFIG_HOME/eurozone/mode")" = 3 ]
  fi
  setxkbmap "$layout"
  if installed --status >/dev/null 2>&1; then echo "Missed a dropped mapping" >&2; exit 1; fi
  installed --startup
  [ "$(key)" = "$enabled" ]
  installed --status
  if [ "$layout" = us ]; then type_check shift+4 €; fi
  installed --off
  [ "$(key)" = "$before" ]
  [ ! -e "$startup" ]
  installed --startup
  [ "$(key)" = "$before" ]
  if [ "$layout" = us ]; then type_check shift+4 '$'; fi
  echo "$layout mapping and restore PASS"
done

setxkbmap fr
before="$(key)"
if run --on; then echo 'Replaced a shifted digit' >&2; exit 1; fi
[ "$(key)" = "$before" ]
[ ! -e "$startup" ]
setxkbmap us -option '' -option lv3:ralt_switch -option eurosign:e
type_check ISO_Level3_Shift+e €
run --uninstall
[ ! -e "$launcher" ]
[ ! -e "$XDG_DATA_HOME/eurozone/eurozone" ]
echo "Linux desktop install, sign-in, multi-layout restore and uninstall PASS"
