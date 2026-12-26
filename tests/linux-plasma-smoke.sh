#!/usr/bin/env bash
set -euo pipefail

[ "${EUROZONE_ALLOW_OS_TESTS:-0}" = 1 ] || { echo "Use a disposable test account." >&2; exit 1; }
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/User with spaces"
export XDG_CONFIG_HOME="$HOME/Config" XDG_DATA_HOME="$HOME/Data"
export XDG_CURRENT_DESKTOP=KDE XDG_SESSION_TYPE=wayland
unset DBUS_SESSION_BUS_ADDRESS LC_ALL
mkdir -p "$XDG_CONFIG_HOME"
file="$XDG_CONFIG_HOME/plasma-localerc"
env_file="$XDG_CONFIG_HOME/environment.d/90-eurozone-profile.conf"
run() { bash "$repo_root/eurozone" "$@"; }
get() { "kreadconfig$KDE_SESSION_VERSION" --file "$file" --group "$1" --key "$2" --default __absent__; }

count=0
for version in 5 6; do
  if ! command -v "kreadconfig$version" >/dev/null; then continue; fi
  export KDE_SESSION_VERSION="$version"
  printf '[Formats]\nLANG=en_US.UTF-8\nLC_TIME=es_ES.UTF-8\nLC_CTYPE=en_US.UTF-8\n\n[Translations]\nLANGUAGE=en_US:es\n' > "$file"
  run --preview DE | grep 'KDE Plasma country formats'
  run --setup DE
  run --verify-profile
  [ "$(get Formats LC_NUMERIC)" = de_DE.UTF-8 ]
  [ "$(get Formats LC_TIME)" = de_DE.UTF-8 ]
  [ "$(get Formats LC_MONETARY)" = de_DE.UTF-8 ]
  [ "$(get Formats LANG)" = en_US.UTF-8 ]
  [ "$(get Formats LC_CTYPE)" = en_US.UTF-8 ]
  [ "$(get Translations LANGUAGE)" = en_US:es ]
  run --profile FR
  run --verify-profile
  [ "$(get Formats LC_NUMERIC)" = fr_FR.UTF-8 ]
  "kwriteconfig$version" --file "$file" --group Formats --key LC_TIME "en_GB.UTF-8"
  if run --verify-profile; then exit 1; fi
  "kwriteconfig$version" --file "$file" --group Translations --key LANGUAGE "en_US:el"
  printf 'LC_MESSAGES=en_US.UTF-8\n' >> "$env_file"
  run --restore-profile
  [ "$(get Formats LC_TIME)" = es_ES.UTF-8 ]
  [ "$(get Formats LC_NUMERIC)" = __absent__ ]
  [ "$(get Translations LANGUAGE)" = en_US:el ]
  [ "$(cat "$env_file")" = LC_MESSAGES=en_US.UTF-8 ]
  rm -f "$file" "$env_file"
  run --setup DE
  run --restore-profile
  [ ! -e "$file" ] && [ ! -e "$env_file" ] || exit 1
  echo "KDE $version country formats, verification and scoped restore PASS"
  count=$((count+1))
done
[ "$count" -gt 0 ] || { echo 'Missing KDE configuration tools.' >&2; exit 1; }
