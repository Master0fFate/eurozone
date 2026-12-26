#!/usr/bin/env bash
set -euo pipefail
if [ "${EUROZONE_ALLOW_OS_TESTS:-0}" != 1 ]; then
  echo 'Native test requires EUROZONE_ALLOW_OS_TESTS=1 in a disposable account.' >&2
  exit 1
fi
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
tmp="$(mktemp -d)"
defaults export -g "$tmp/original-globals.plist"
cleanup() {
  defaults import -g "$tmp/original-globals.plist" || {
    echo "Cannot recover test account. Keep $tmp/original-globals.plist" >&2
    return 1
  }
  rm -rf "$tmp"
}
trap cleanup EXIT
export HOME="$tmp/User with spaces"
export XDG_CONFIG_HOME="$tmp/config & settings"
export XDG_CACHE_HOME="$tmp/cache"
export XDG_DATA_HOME="$tmp/data"
export KARA_LOG="$tmp/karabiner.log"
mkdir -p "$HOME" "$tmp/bin"
cat > "$tmp/bin/karabiner_cli" <<'EOF'
#!/bin/sh
[ "${KARA_FAIL:-0}" = 0 ] || exit 1
printf '%s\n' "$*" >> "$KARA_LOG"
EOF
chmod +x "$tmp/bin/karabiner_cli"
export PATH="$tmp/bin:$PATH"

keys=(AppleLocale AppleMetricUnits AppleMeasurementUnits AppleTemperatureUnit AppleICUForce24HourTime AppleICUForce12HourTime AppleFirstWeekday AppleMinDaysInFirstWeek AppleICUDateFormatStrings AppleICUTimeFormatStrings AppleICUNumberFormatStrings AppleICUNumberSymbols)
state() {
  local key
  for key in "${keys[@]}"; do
    printf '%s\n' "$key"
    defaults read-type -g "$key" 2>/dev/null || printf '__MISSING_TYPE__\n'
    defaults read -g "$key" 2>/dev/null || printf '__MISSING_VALUE__\n'
  done
}
defaults write -g AppleMetricUnits -bool false
defaults write -g AppleMeasurementUnits -string Inches
defaults write -g AppleTemperatureUnit -string Fahrenheit
defaults delete -g AppleICUForce24HourTime >/dev/null 2>&1 || true
defaults write -g AppleICUForce12HourTime -bool true
defaults write -g AppleFirstWeekday -dict gregorian 1 buddhist 3
defaults write -g AppleMinDaysInFirstWeek -dict gregorian 1 buddhist 2
defaults write -g AppleICUDateFormatStrings -dict 1 'MM/dd/yyyy'
defaults write -g AppleICUTimeFormatStrings -dict 1 'h:mm a'
defaults write -g AppleICUNumberSymbols -dict 0 '.' 1 ','
state > "$tmp/before"

"$BASH" "$repo_root/eurozone" --preview DE > "$tmp/preview"
grep -q '1.234.567,89' "$tmp/preview"
[ ! -e "$XDG_CONFIG_HOME" ]
"$BASH" "$repo_root/eurozone" --setup
"$BASH" "$repo_root/eurozone" --verify-profile
defaults write -g AppleTemperatureUnit -string Fahrenheit
if "$BASH" "$repo_root/eurozone" --verify-profile; then exit 1; fi
defaults write -g AppleTemperatureUnit -string Celsius
actual="$(defaults read -g AppleLocale)"
[[ "$actual" == en_IE@*calendar=gregorian*currency=EUR* ]]
[ "$(defaults read -g AppleMetricUnits)" = 1 ]
[ "$(defaults read -g AppleMeasurementUnits)" = Centimeters ]
[ "$(defaults read -g AppleTemperatureUnit)" = Celsius ]
[ "$(defaults read -g AppleICUForce24HourTime)" = 1 ]
[ "$(defaults read -g AppleICUForce12HourTime)" = 0 ]
defaults export -g "$tmp/applied.plist"
[ "$(plutil -extract AppleFirstWeekday.gregorian raw -o - "$tmp/applied.plist")" = 2 ]
[ "$(plutil -extract AppleMinDaysInFirstWeek.gregorian raw -o - "$tmp/applied.plist")" = 4 ]
[ "$(plutil -extract AppleFirstWeekday.buddhist raw -o - "$tmp/applied.plist")" = 3 ]
for key in AppleICUDateFormatStrings AppleICUTimeFormatStrings AppleICUNumberFormatStrings AppleICUNumberSymbols; do
  if defaults read -g "$key" >/dev/null 2>&1; then echo "Custom format still overrides profile: $key" >&2; exit 1; fi
done
[ -f "$XDG_CONFIG_HOME/eurozone/profile.active" ]
[ ! -e "$HOME/Library/LaunchAgents/com.eurozone.startup.plist" ]

"$BASH" "$repo_root/eurozone" --profile FR
[[ "$(defaults read -g AppleLocale)" == fr_FR@*currency=EUR* ]]
"$BASH" "$repo_root/eurozone" --restore-profile
state > "$tmp/after"
cmp "$tmp/before" "$tmp/after"
[ ! -e "$XDG_CONFIG_HOME/eurozone/profile.active" ]

legacy="$XDG_CONFIG_HOME/eurozone/profile-backup"
mkdir -p "$legacy"
printf 'present\n' > "$legacy/apple-locale-status"
printf 'en_US\n' > "$legacy/apple-locale"
: > "$legacy/ready"
if "$BASH" "$repo_root/eurozone" --setup DE; then echo 'Applied v3 over a v2 backup' >&2; exit 1; fi
"$BASH" "$repo_root/eurozone" --restore-profile
[ "$(defaults read -g AppleLocale)" = en_US ]
[ ! -e "$legacy" ]

app="$HOME/Applications/Eurozone.app"
installed="$XDG_DATA_HOME/eurozone/eurozone"
rule="$HOME/.config/karabiner/assets/complex_modifications/eurozone.json"
launch_agent="$HOME/Library/LaunchAgents/com.eurozone.startup.plist"
"$BASH" "$repo_root/eurozone" --install
[ -x "$app/Contents/MacOS/applet" ]
[ -x "$installed" ]
osadecompile "$app" | grep -q -- '--app'
cmp "$XDG_DATA_HOME/eurozone/Eurozone-Converter.html" "$repo_root/Eurozone-Converter.html"
[ ! -e "$launch_agent" ]
if KARA_FAIL=1 "$BASH" "$installed" --on; then exit 1; fi
[ ! -e "$launch_agent" ]
[ ! -e "$XDG_CONFIG_HOME/eurozone/mode" ]
"$BASH" "$repo_root/eurozone" euro
"$BASH" "$installed" --status
[ -f "$rule" ]
[ -f "$launch_agent" ]
grep -q 'eurozone_enabled' "$rule"
grep -q 'UK layout' "$rule"
grep -q -- '--config-dir' "$launch_agent"
plutil -lint "$launch_agent"
[ "$(plutil -extract ProgramArguments.1 raw -o - "$launch_agent")" = "$installed" ]
grep -q -- '--set-variables {"eurozone_enabled":1}' "$KARA_LOG"
: > "$KARA_LOG"
"$BASH" "$installed" --startup
grep -q -- '--set-variables {"eurozone_enabled":1}' "$KARA_LOG"
"$BASH" "$installed" dollar
[ ! -e "$launch_agent" ]
grep -q -- '--set-variables {"eurozone_enabled":0}' "$KARA_LOG"
: > "$KARA_LOG"
"$BASH" "$installed" --startup
[ ! -s "$KARA_LOG" ]
"$BASH" "$installed" --uninstall
[ ! -e "$app" ]
[ ! -e "$rule" ]
[ ! -e "$installed" ]
echo 'macOS native app install, regional setup/switch/typed restore and stubbed Karabiner sign-in PASS'
