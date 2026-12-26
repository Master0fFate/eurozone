DESKTOP_FILE="$XDG_DATA_HOME/applications/eurozone.desktop"
MAC_APP="$HOME/Applications/Eurozone.app"
if [ "$EZ_OS" = macos ]; then STARTUP_FILE="$MAC_LAUNCH_AGENT"; else STARTUP_FILE="$AUTOSTART_FILE"; fi
BUNDLE_FILES=(eurozone eurozone-profiles.tsv unix/desktop.sh unix/keyboard.sh unix/plasma.sh unix/xkb.awk
  unix/dialogs.sh hooks/karabiner-complex.json windows/Eurozone.svg Eurozone-Converter.html)

with_config_lock() (
  local lock="$CONF_DIR/.settings-lock" owner
  mkdir -p "$CONF_DIR" || return 1
  if [ "$EZ_OS" = linux ] && command -v flock >/dev/null 2>&1; then
    exec 9< "$CONF_DIR" || return 1
    flock -w 15 9 || { err "Eurozone is busy. Try again shortly."; return 1; }
  else
    if ! mkdir "$lock" 2>/dev/null; then
      owner="$(cat "$lock/pid" 2>/dev/null)"
      if [[ "$owner" =~ ^[0-9]+$ ]] && ! kill -0 "$owner" 2>/dev/null && [ ! -L "$lock" ]; then
        rm -f "$lock/pid" && rmdir "$lock" || return 1
      else
        err "Eurozone is busy. Try again shortly."
        return 1
      fi
      mkdir "$lock" 2>/dev/null || return 1
    fi
    trap 'rm -f "$lock/pid"; rmdir "$lock" 2>/dev/null || true' EXIT
    printf '%s\n' "$$" > "$lock/pid" || return 1
  fi
  "$@"
)

startup_is_ours() {
  [ ! -L "$STARTUP_FILE" ] && [ ! -d "$STARTUP_FILE" ] || return 1
  [ -f "$STARTUP_FILE" ] || return 0
  grep -q -- '--startup' "$STARTUP_FILE" && grep -q -- '--config-dir' "$STARTUP_FILE" &&
    grep -q 'eurozone' "$STARTUP_FILE"
}

mac_signature() {
  [ -f "$1/Contents/Resources/Scripts/main.scpt" ] && cksum < "$1/Contents/Resources/Scripts/main.scpt"
}

mac_is_ours() {
  local sig
  [ -f "$INSTALL_DIR/.mac-launcher" ] && [ ! -L "$MAC_APP" ] || return 1
  sig="$(mac_signature "$MAC_APP")" && [ "$sig" = "$(head -n 1 "$INSTALL_DIR/.mac-launcher")" ]
}

copy_managed_file() {
  local from="$1" to="$2" temp
  [ -f "$from" ] || { err "Missing bundle file $from. Extract the entire archive."; return 1; }
  [ ! -L "$to" ] && [ ! -d "$to" ] || { err "Cannot replace $to"; return 1; }
  if [ "$from" -ef "$to" ] || cmp -s "$from" "$to"; then return 0; fi
  mkdir -p "${to%/*}" || return 1
  temp="$(mktemp "$to.tmp.XXXXXX")" || return 1
  if ! cat "$from" > "$temp" || ! mv -f "$temp" "$to"; then
    rm -f "$temp"
    return 1
  fi
}

publish_file() {
  local target="$1" temp
  [ ! -d "$target" ] && [ ! -L "$target" ] || return 1
  mkdir -p "${target%/*}" || return 1
  temp="$(mktemp "$target.tmp.XXXXXX")" || return 1
  if ! cat > "$temp" || ! mv -f "$temp" "$target"; then
    rm -f "$temp"
    return 1
  fi
}

desktop_quote() {
  local value="$1"
  value=${value//\\/\\\\}
  value=${value//\"/\\\"}
  value=${value//\$/\\\$}
  value=${value//\`/\\\`}
  value=${value//%/%%}
  value=${value//\\/\\\\}
  printf '"%s"' "$value"
}

desktop_exec() {
  printf '/usr/bin/env %s %s /bin/bash %s --config-dir %s' \
    "$(desktop_quote "XDG_DATA_HOME=$XDG_DATA_HOME")" "$(desktop_quote "XDG_CONFIG_HOME=$XDG_CONFIG_HOME")" \
    "$(desktop_quote "$INSTALLED_SCRIPT")" "$(desktop_quote "$CONF_DIR")"
}

plist_escape() {
  printf '%s' "$1" | sed -e 's/\&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'
}

update_startup() {
  local mode="$1"
  startup_is_ours || { err "Unrecognized login item $STARTUP_FILE"; return 1; }
  if [ "$mode" != euro ]; then
    if [ -f "$STARTUP_FILE" ]; then
      rm -f "$STARTUP_FILE" || return 1
    fi
    return 0
  fi
  if [ "$EZ_OS" = linux ]; then
    publish_file "$STARTUP_FILE" <<EOF
[Desktop Entry]
Type=Application
Name=Eurozone keyboard shortcut
Exec=$(desktop_exec) --startup
Terminal=false
X-GNOME-Autostart-enabled=true
EOF
  else
    publish_file "$STARTUP_FILE" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>com.eurozone.startup</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$(plist_escape "$INSTALLED_SCRIPT")</string>
    <string>--config-dir</string>
    <string>$(plist_escape "$CONF_DIR")</string>
    <string>--startup</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
EOF
  fi
}

install_linux_launcher() {
  local command entry="--menu" terminal=true
  command="$(desktop_exec)" || return 1
  if command -v zenity >/dev/null 2>&1; then entry="--app"; terminal=false; fi
  publish_file "$DESKTOP_FILE" <<EOF
[Desktop Entry]
Type=Application
X-Eurozone-Managed=true
Name=Eurozone
GenericName=European formats and shortcuts
Exec=$command $entry
Icon=$INSTALL_DIR/windows/Eurozone.svg
Terminal=$terminal
Categories=Utility;
Keywords=currency;Euro;regional;conversion;
Actions=Convert;Off;

[Desktop Action Convert]
Name=Currency and unit converter
Exec=$command --convert

[Desktop Action Off]
Name=Turn off keyboard shortcut
Exec=$command --off
EOF
}

install_mac_launcher() {
  local stage command signature
  if { [ -e "$MAC_APP" ] || [ -L "$MAC_APP" ]; } && ! mac_is_ours; then
    err "An unrelated $MAC_APP already exists."
    return 1
  fi
  mkdir -p "$HOME/Applications" || return 1
  printf -v command '/usr/bin/env %q %q /bin/bash %q --config-dir %q --app' \
    "XDG_DATA_HOME=$XDG_DATA_HOME" "XDG_CONFIG_HOME=$XDG_CONFIG_HOME" "$INSTALLED_SCRIPT" "$CONF_DIR"
  command=${command//\\/\\\\}
  command=${command//\"/\\\"}
  if [ -d "$MAC_APP" ] && [ "$(tail -n 1 "$INSTALL_DIR/.mac-launcher")" = "$command" ]; then return 0; fi
  stage="$(mktemp -d "$HOME/Applications/.eurozone.XXXXXX")" || return 1
  if ! osacompile -o "$stage/Eurozone.app" -e "do shell script \"$command\""; then
    rm -rf "$stage"; return 1
  fi
  signature="$(mac_signature "$stage/Eurozone.app")" || { rm -rf "$stage"; return 1; }
  if [ -e "$MAC_APP" ]; then mv "$MAC_APP" "$stage/previous.app" || return 1; fi
  if ! mv "$stage/Eurozone.app" "$MAC_APP"; then
    if [ -d "$stage/previous.app" ]; then mv "$stage/previous.app" "$MAC_APP"; fi
    return 1
  fi
  rm -rf "$stage"
  printf '%s\n%s\n' "$signature" "$command" | publish_file "$INSTALL_DIR/.mac-launcher"
}

install_desktop() {
  local file path
  case "$EZ_OS" in linux|macos) ;; *) err "Use the Windows installer on Windows."; return 1 ;; esac
  if [ "$EZ_OS" = linux ] && [ -f "$DESKTOP_FILE" ] && ! grep -Fxq 'X-Eurozone-Managed=true' "$DESKTOP_FILE"; then
    err "An unrelated launcher exists at $DESKTOP_FILE."
    return 1
  fi
  startup_is_ours || { err "Unrecognized login item $STARTUP_FILE"; return 1; }
  for path in "$INSTALL_DIR" "$CONF_DIR" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"; do
    case "$path" in
      *$'\n'*|*$'\r'*|*$'\t'*) err "Unsupported control character in path."; return 1 ;;
      /*) ;;
      *) err "Desktop installation requires absolute paths."; return 1 ;;
    esac
  done
  if [ -L "$INSTALL_DIR" ] || [ -d "$INSTALL_DIR/.git" ] ||
     { [ "$SCRIPT_DIR" -ef "$INSTALL_DIR" ] && [ ! -f "$INSTALL_DIR/.installed" ]; }; then
    err "Move the extracted source bundle outside $INSTALL_DIR before installing."
    return 1
  fi
  for file in "${BUNDLE_FILES[@]}"; do
    [ -f "$SCRIPT_DIR/$file" ] || { err "Missing $file. Extract the entire archive."; return 1; }
  done
  for file in "${BUNDLE_FILES[@]}"; do
    copy_managed_file "$SCRIPT_DIR/$file" "$INSTALL_DIR/$file" || return 1
  done
  chmod 700 "$INSTALLED_SCRIPT" || return 1
  if [ "$EZ_OS" = macos ]; then install_mac_launcher || return 1; else install_linux_launcher || return 1; fi
  printf '%s\n' "$VERSION" | publish_file "$INSTALL_DIR/.installed"
}

install_app() { with_config_lock install_locked; }

install_locked() {
  install_desktop || return 1
  if [ "$(read_mode)" = euro ]; then
    if [ "$EZ_OS" = macos ]; then
      copy_managed_file "$SCRIPT_DIR/hooks/karabiner-complex.json" "$KARABINER_RULES_DIR/eurozone.json" || return 1
    fi
    update_startup euro || return 1
  else
    update_startup dollar || return 1
  fi
  if [ "$EZ_OS" = macos ]; then ok "Installed $MAC_APP"; else ok "Open Eurozone from your applications menu."; fi
}

uninstall_app() { with_config_lock uninstall_locked; }

uninstall_locked() {
  local file
  [ -f "$INSTALL_DIR/.installed" ] && [ ! -d "$INSTALL_DIR/.git" ] && [ ! -L "$INSTALL_DIR" ] ||
    { err "No managed Eurozone installation found."; return 1; }
  keyboard_locked dollar || return 1
  if [ "$EZ_OS" = macos ]; then
    if mac_is_ours; then
      rm -rf "$MAC_APP" || return 1
    elif [ -e "$MAC_APP" ]; then
      err "Left a modified launcher at $MAC_APP."
    fi
    if cmp -s "$INSTALL_DIR/hooks/karabiner-complex.json" "$KARABINER_RULES_DIR/eurozone.json"; then
      rm -f "$KARABINER_RULES_DIR/eurozone.json" || return 1
    fi
    ok "Remove any enabled Eurozone rule in Karabiner-Elements."
  elif [ -f "$DESKTOP_FILE" ] && grep -qx 'X-Eurozone-Managed=true' "$DESKTOP_FILE" ; then
    rm -f "$DESKTOP_FILE" || return 1
  fi
  for file in "${BUNDLE_FILES[@]}" .installed .mac-launcher; do
    rm -f "$INSTALL_DIR/$file" || return 1
  done
  rm -f "$MODE_FILE" || return 1
  rmdir "$INSTALL_DIR/hooks" "$INSTALL_DIR/windows" "$INSTALL_DIR/unix" "$INSTALL_DIR" 2>/dev/null || true
  ok "Uninstalled. Regional settings and their undo backup are unchanged."
}

open_converter() {
  local page="$SCRIPT_DIR/Eurozone-Converter.html"
  [ -f "$page" ] || { err "Missing $page"; return 1; }
  case "$EZ_OS" in
    macos) open "$page" ;;
    linux) xdg-open "$page" ;;
    *) err "Open $page in a modern browser."; return 1 ;;
  esac
}
