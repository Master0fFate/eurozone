#!/bin/bash
set -eu

base="$(cd "$(dirname "$0")" && pwd -P)"
if osascript -e 'display dialog "Install or update Eurozone in your Applications folder? Your keyboard and regional formats will stay as they are." with title "Install Eurozone" buttons {"Cancel", "Install"} default button "Install" cancel button "Cancel"' >/dev/null 2>&1; then
  /bin/bash "$base/eurozone" --install
  open "$HOME/Applications/Eurozone.app"
fi
