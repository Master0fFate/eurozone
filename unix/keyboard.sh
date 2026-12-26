read_mode() {
  local mode=""
  if [ -f "$MODE_FILE" ]; then IFS= read -r mode < "$MODE_FILE" || true; fi
  case "$mode" in
    euro|altgr) printf '%s\n' "$mode" ;;
    *) printf '%s\n' dollar ;;
  esac
}

is_wayland() {
  [ "${XDG_SESSION_TYPE:-}" = wayland ] || [ -n "${WAYLAND_DISPLAY:-}" ]
}

xkb_session() {
  if is_wayland; then
    err "Shift+4 needs X11. On GNOME Wayland, use --altgr for AltGr+E."
    return 1
  fi
  [ -n "${DISPLAY:-}" ] || { err "No X11 display. Run this from your desktop session."; return 1; }
  command -v xkbcomp >/dev/null 2>&1 || { err "Install xkbcomp to use Shift+4 on X11."; return 1; }
}

xkb_active() {
  local state="$1"
  xkb_session && [ -f "$state" ] &&
    xkbcomp -w0 -xkb "$DISPLAY" - 2>/dev/null |
      LC_ALL=C awk -v state="$state" -v action=status -f "$SCRIPT_DIR/unix/xkb.awk"
}

prepare_xkb() {
  local action="$1" previous=/dev/null code=0
  xkb_session || return 1
  if [ -f "$MODE_FILE" ]; then previous="$MODE_FILE"; fi
  xkbcomp -w0 -xkb "$DISPLAY" "$work/before.xkb" || { err "Cannot read X11 keyboard map."; return 1; }
  LC_ALL=C awk -v action="$action" -v state="$previous" -v output="$work/mode" \
    -f "$SCRIPT_DIR/unix/xkb.awk" "$work/before.xkb" > "$work/after.xkb" || code=$?
  case "$code" in
    0) backend=xkb ;;
    3) backend=unchanged ;;
    *) return 1 ;;
  esac
}

gnome_options() {
  local raw
  raw="$(gsettings get org.gnome.desktop.input-sources xkb-options 2>/dev/null)" || return 1
  printf '%s\n' "$raw" | LC_ALL=C awk '
    NR != 1 { exit 1 }
    /^(@as )?\[\]$/ { next }
    /^\[.*\]$/ {
      sub(/^\[/, ""); sub(/\]$/, "")
      count=split($0, values, /, */)
      for (i=1; i<=count; i++) {
        if (values[i] !~ /^\047[-a-zA-Z0-9_:]+\047$/) exit 1
        print substr(values[i],2,length(values[i])-2)
      }
      next
    }
    { exit 1 }
  '
}

gnome_active() {
  local options
  options="$(gnome_options)" || return 1
  grep -qx 'eurosign:e' <<< "$options" && grep -qx 'lv3:ralt_switch' <<< "$options"
}

prepare_gnome() {
  local action="$1" option before owned=""
  if [ "$action" = enable ]; then
    case ":${XDG_CURRENT_DESKTOP:-}:" in
      *:GNOME:*|*:GNOME-Classic:*) ;;
      *) err "AltGr+E requires a GNOME desktop session."; return 1 ;;
    esac
  fi
  gsettings_writable org.gnome.desktop.input-sources xkb-options ||
    { err "GNOME keyboard options are unavailable or read-only."; return 1; }
  before="$(gnome_options)" || { err "Cannot safely parse the current XKB options."; return 1; }
  if [ -f "$MODE_FILE" ]; then
    owned="$(awk -F '\t' '$1=="gnome" && ($2=="lv3:ralt_switch" || $2=="eurosign:e") {print $2}' "$MODE_FILE")"
  fi
  old_options="["
  new_options="["
  while IFS= read -r option; do
    [ -n "$option" ] || continue
    old_options="$old_options'$option', "
    if [ "$action" = enable ]; then
      case "$option" in
        lv3:ralt_switch|eurosign:e) ;;
        lv3:*|*:ralt*|*ralt*|eurosign:*|*:alt_switch|*:alt_toggle|altwin:*) err "Conflicting keyboard option $option. No change made."; return 1 ;;
      esac
    elif grep -qxF "$option" <<< "$owned"; then
      continue
    fi
    new_options="$new_options'$option', "
  done <<< "$before"
  if [ "$action" = enable ]; then
    for option in lv3:ralt_switch eurosign:e; do
      if ! grep -qxF "$option" <<< "$before"; then
        new_options="$new_options'$option', "
      elif ! grep -qxF "$option" <<< "$owned"; then
        continue
      fi
      printf 'gnome\t%s\n' "$option" >> "$work/mode" || return 1
    done
  fi
  old_options="${old_options%, }]"
  new_options="${new_options%, }]"
  if [ "$new_options" = "$old_options" ]; then backend=unchanged; else backend=gnome; fi
}

set_gnome_options() {
  local value="$1" actual
  gsettings set org.gnome.desktop.input-sources xkb-options "$value" || return 1
  actual="$(gsettings get org.gnome.desktop.input-sources xkb-options)" || return 1
  [ "${actual#@as }" = "$value" ]
}

karabiner_cli() {
  local cli
  cli="$(type -P karabiner_cli || true)"
  if [ -n "$cli" ]; then
    printf '%s\n' "$cli"
  elif [ -x "/Library/Application Support/org.pqrs/Karabiner-Elements/bin/karabiner_cli" ]; then
    printf '%s\n' "/Library/Application Support/org.pqrs/Karabiner-Elements/bin/karabiner_cli"
  fi
}

set_karabiner() {
  local value="$1" attempt=1 limit=1
  if [ "$startup" = yes ]; then limit=10; fi
  while ! "$cli" --set-variables "{\"eurozone_enabled\":$value}" >/dev/null 2>&1; do
    if [ "$attempt" -ge "$limit" ]; then err "Karabiner did not accept the requested mode."; return 1; fi
    sleep 1
    attempt=$((attempt + 1))
  done
}

prepare_keyboard() {
  local mode="$1" action=enable
  if [ "$mode" = dollar ]; then action=disable; fi
  case "$EZ_OS" in
    macos)
      [ "$mode" != altgr ] || { err "Use --on on macOS."; return 1; }
      cli="$(karabiner_cli)"
      if [ -z "$cli" ]; then
        if [ "$mode" = dollar ]; then backend=unchanged; return 0; fi
        err "Install Karabiner-Elements to enable the macOS shortcut."
        return 1
      fi
      backend=karabiner ;;
    linux)
      if [ "$mode" = altgr ] || [ "$previous_mode" = altgr ]; then
        prepare_gnome "$action"
      elif [ "$mode" = dollar ] && { is_wayland || [ -z "${DISPLAY:-}" ]; }; then
        err "Startup will be removed. Any other active X11 session keeps its mapping until sign-out."
        backend=unchanged
      else
        prepare_xkb "$action"
      fi ;;
    *) err "Use Eurozone on Windows, Linux or macOS."; return 1 ;;
  esac
}

apply_keyboard() {
  case "$backend" in
    xkb)
      xkbcomp -w0 "$work/after.xkb" "$DISPLAY" || return 1
      if [ "$mode" = euro ]; then
        xkb_active "$work/mode" || { err "X11 did not keep the new mapping."; return 1; }
      fi ;;
    gnome) set_gnome_options "$new_options" ;;
    karabiner)
      if [ "$mode" = euro ]; then set_karabiner 1; else set_karabiner 0; fi ;;
  esac
}

undo_keyboard() {
  case "$backend" in
    xkb) xkbcomp -w0 "$work/before.xkb" "$DISPLAY" ;;
    gnome) set_gnome_options "$old_options" ;;
    karabiner)
      if [ "$previous_mode" = euro ]; then set_karabiner 1; else set_karabiner 0; fi ;;
  esac
}

keyboard_transaction() {
  local mode="$1" previous_mode="$2" startup="$3" work="$4" backend="" old_options="" new_options="" cli=""
  printf '%s\n' "$mode" > "$work/mode" || return 1
  prepare_keyboard "$mode" || return 1
  if [ "$startup" = no ]; then
    if [ "$mode" != dollar ]; then install_desktop || return 1; fi
    if [ "$mode" = euro ] && [ "$EZ_OS" = macos ]; then
      copy_managed_file "$SCRIPT_DIR/hooks/karabiner-complex.json" "$KARABINER_RULES_DIR/eurozone.json" || return 1
    fi
    if [ -f "$STARTUP_FILE" ]; then cp -p "$STARTUP_FILE" "$work/old-startup" || return 1; fi
  fi
  if apply_keyboard && { [ "$startup" = yes ] || update_startup "$mode"; } &&
      { cmp -s "$work/mode" "$MODE_FILE" || mv -f "$work/mode" "$MODE_FILE"; }; then
    return 0
  fi
  err "Shortcut update failed. Restoring the previous settings."
  undo_keyboard || err "Could not restore the shortcut. Sign out and check the keyboard settings."
  if [ "$startup" = no ]; then
    if [ -e "$work/old-startup" ]; then
      copy_managed_file "$work/old-startup" "$STARTUP_FILE" || err "Could not restore startup."
    else
      rm -f "$STARTUP_FILE" || err "Could not remove startup."
    fi
  fi
  return 1
}

keyboard_action() {
  if [ "${2:-no}" = yes ] && [ ! -f "$MODE_FILE" ]; then return 0; fi
  with_config_lock keyboard_locked "$@"
}

keyboard_locked() {
  local mode="$1" startup="${2:-no}" previous_mode work result=0
  previous_mode="$(read_mode)"
  startup_is_ours || { err "Unrecognized login item $STARTUP_FILE"; return 1; }
  if [ "$startup" = yes ]; then
    [ "$previous_mode" = euro ] || return 0
    mode=euro
  fi
  if [ "$mode" != dollar ] && [ "$previous_mode" != dollar ] && [ "$mode" != "$previous_mode" ]; then
    err "Turn off the previous shortcut before switching keyboard modes."
    return 1
  fi
  if [ "$mode" = dollar ] && [ "$previous_mode" = dollar ]; then
    update_startup dollar || return 1
    ok "Shortcut off. Using your keyboard default."
    return 0
  fi
  [ ! -d "$MODE_FILE" ] && [ ! -L "$MODE_FILE" ] || { err "Invalid keyboard mode file."; return 1; }
  mkdir -p "$CONF_DIR" || return 1
  work="$(mktemp -d "$CONF_DIR/.keyboard.XXXXXX")" || return 1
  keyboard_transaction "$mode" "$previous_mode" "$startup" "$work" || result=1
  rm -rf "$work"
  [ "$result" = 0 ] || return 1
  case "$mode:$EZ_OS" in
    euro:linux) ok "Shift+4 types € on compatible layouts. Sign-in startup enabled." ;;
    euro:macos) ok "Karabiner enabled. Add one matching Eurozone rule in Complex Modifications." ;;
    altgr:linux) ok "GNOME configured for AltGr+E. Sign in again if required." ;;
    dollar:*) ok "Shortcut off. Sign-in startup removed." ;;
  esac
}

keyboard_status() {
  local mode
  mode="$(read_mode)"
  case "$mode:$EZ_OS" in
    euro:linux)
      if xkb_active "$MODE_FILE"; then
        if [ -f "$STARTUP_FILE" ] && startup_is_ours; then ok "Shift+4 is on"; return 0; fi
        err "Shift+4 is active now but its login item is missing. Run --on to repair."
        return 1
      fi
      err "Shift+4 is saved but the X11 mapping is inactive. Run --on in X11 to retry." ;;
    altgr:linux)
      if gnome_active; then ok "AltGr+E is configured in GNOME"; return 0; fi
      err "Saved AltGr+E options are missing from GNOME." ;;
    euro:macos)
      if [ -n "$(karabiner_cli)" ] && [ -f "$STARTUP_FILE" ] && [ -f "$KARABINER_RULES_DIR/eurozone.json" ]; then
        ok "Shift+4 is configured. Check the active Karabiner rule in Complex Modifications."; return 0
      fi
      err "Saved shortcut is missing Karabiner, its rule file or its launch agent." ;;
    *) ok "Shortcut off" ;;
  esac
  return 1
}
