ui_message() {
  if [ "$EZ_OS" = macos ]; then
    osascript - "$1" <<'OSA' >/dev/null
on run argv
    display dialog (item 1 of argv) with title "Eurozone" buttons {"OK"} default button 1
end run
OSA
  else
    zenity --info --title=Eurozone --no-markup --width=470 --text="$1"
  fi
}

ui_choose() {
  local prompt="$1"
  shift
  if [ "$EZ_OS" = macos ]; then
    osascript - "$prompt" "$@" <<'OSA'
on run argv
    set choice to choose from list (rest of argv) with title "Eurozone" with prompt (item 1 of argv) OK button name "Select"
    if choice is false then return ""
    return item 1 of choice
end run
OSA
  else
    zenity --list --title=Eurozone --no-markup --text="$prompt" --width=480 --height=480 --hide-header --column=Action "$@"
  fi
}

ui_confirm() {
  if [ "$EZ_OS" = macos ]; then
    osascript - "$1" <<'OSA' >/dev/null 2>&1
on run argv
    display dialog (item 1 of argv) with title "Eurozone" buttons {"Cancel", "Continue"} cancel button 1 default button 2
end run
OSA
  else
    zenity --question --title=Eurozone --no-markup --width=500 --ok-label=Continue --text="$1"
  fi
}

ui_profile() {
  local id name culture choice summary=""
  local entries=()
  while IFS='|' read -r id name culture; do
    if [ "$id" != id ]; then entries+=("$id   $name ($culture)"); fi
  done < "$PROFILE_CATALOG"
  choice="$(ui_choose "Choose the country whose formats you want." "${entries[@]}")" || return 0
  [ -n "$choice" ] || return 0
  id="${choice%% *}"
  if ! load_profile "$id" || ! summary="$(region_preflight 2>&1)"; then
    ui_message "Unable to apply this profile. $summary"
    return 0
  fi
  summary="$(region_samples)"
  ui_confirm "Apply $PROFILE_NAME ($PROFILE_CULTURE) to this account?

$summary

Dates, numbers, currency and supported regional preferences will change. Language, keyboard and time zone stay the same. You can restore the original settings later." || return 0
  ui_run apply_region_profile "$id"
}

ui_run() {
  local message
  if message="$("$@" 2>&1)"; then
    ui_message "$message"
  else
    ui_message "Eurozone could not complete that action.

$message"
  fi
}

show_app() {
  local choice status profile mode active
  local entries=()
  if [ "$EZ_OS" = linux ] && ! command -v zenity >/dev/null 2>&1; then
    if [ -t 0 ]; then show_menu; return; fi
    err "Install Zenity or run bash eurozone --menu from a terminal."
    return 1
  fi
  while true; do
    active=no
    if status="$(keyboard_status 2>&1)"; then active=yes; fi
    status="${status#  \* }"
    mode="$(read_mode)"
    profile="No Eurozone profile"
    if [ -f "$PROFILE_ACTIVE_FILE" ]; then profile="$(cut -d'|' -f2 < "$PROFILE_ACTIVE_FILE")"; fi
    entries=()
    if [ "$mode" != dollar ]; then entries+=("Turn off the shortcut"); fi
    if [ "$active" = no ]; then
      if [ "$mode" != altgr ] && { [ "$EZ_OS" = macos ] || ! is_wayland; }; then entries+=("Turn on Shift+4"); fi
      if [ "$mode" != euro ] && [ "$EZ_OS" = linux ]; then
        case ":${XDG_CURRENT_DESKTOP:-}:" in *:GNOME:*|*:GNOME-Classic:*) entries+=("Turn on AltGr+E") ;; esac
      fi
    fi
    entries+=("Convert currency and units" "Set country formats")
    if [ -f "$PROFILE_BACKUP_DIR/ready" ]; then entries+=("Restore original formats"); fi
    entries+=("Check settings" "Quit")
    choice="$(ui_choose "$status
Formats   $profile" "${entries[@]}")" || return 0
    case "$choice" in
      "Convert currency and units") open_converter || ui_message "Open Eurozone-Converter.html in a modern browser." ;;
      "Set country formats") ui_profile ;;
      "Restore original formats") ui_confirm "Restore the regional settings saved before your first setup?" && ui_run restore_region_profile ;;
      "Turn on Shift+4") ui_run keyboard_action euro ;;
      "Turn on AltGr+E") ui_confirm "Use Right Alt as the third-level key and assign € to AltGr+E in GNOME?" && ui_run keyboard_action altgr ;;
      "Turn off the shortcut") ui_run keyboard_action dollar ;;
      "Check settings") ui_run show_doctor ;;
      *) return 0 ;;
    esac
  done
}
