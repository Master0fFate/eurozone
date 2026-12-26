PLASMA_FILE="$XDG_CONFIG_HOME/plasma-localerc"
PLASMA_READ="" PLASMA_WRITE=""
PLASMA_KEYS=(LC_NUMERIC LC_TIME LC_MONETARY LC_MEASUREMENT LC_PAPER LC_ADDRESS LC_NAME LC_TELEPHONE)

plasma_tools() {
  local version
  for version in "${KDE_SESSION_VERSION:-6}" 6 5; do
    case "$version" in 6|5) ;; *) continue ;; esac
    if command -v "kreadconfig$version" >/dev/null 2>&1 && command -v "kwriteconfig$version" >/dev/null 2>&1; then
      PLASMA_READ="kreadconfig$version"
      PLASMA_WRITE="kwriteconfig$version"
      return 0
    fi
  done
  err "KDE Plasma requires kreadconfig and kwriteconfig (version 5 or 6)."
  return 1
}

plasma_get() {
  "$PLASMA_READ" --file "$1" --group Formats --key "$2" --default __absent__
}

plasma_snapshot() {
  local dest="$1" key
  [ ! -L "$PLASMA_FILE" ] && { [ ! -e "$PLASMA_FILE" ] || [ -f "$PLASMA_FILE" ]; } || return 1
  mkdir "$dest/plasma" || return 1
  for key in "${PLASMA_KEYS[@]}"; do
    plasma_get "$PLASMA_FILE" "$key" > "$dest/plasma/$key" || return 1
  done
  if [ -f "$PLASMA_FILE" ]; then : > "$dest/plasma/existed"; fi
}

plasma_update() {
  local stage="$1" source="$2" key value
  if [ -f "$PLASMA_FILE" ]; then cp -p "$PLASMA_FILE" "$stage" || return 1; fi
  for key in "${PLASMA_KEYS[@]}"; do
    value="$POSIX_LOCALE"
    if [ -n "$source" ]; then
      IFS= read -r value < "$source/plasma/$key" || return 1
    fi
    if [ "$value" = __absent__ ]; then
      "$PLASMA_WRITE" --file "$stage" --group Formats --key "$key" --delete || return 1
    else
      "$PLASMA_WRITE" --file "$stage" --group Formats --key "$key" -- "$value" || return 1
    fi
    [ "$(plasma_get "$stage" "$key")" = "$value" ] || return 1
  done
  if [ -n "$source" ] && [ ! -f "$source/plasma/existed" ] && [ ! -s "$stage" ]; then
    rm -f "$PLASMA_FILE" "$stage"
  else
    mv -f "$stage" "$PLASMA_FILE"
  fi
}

plasma_apply() {
  local stage
  [ ! -L "$PLASMA_FILE" ] && [ ! -d "$PLASMA_FILE" ] || return 1
  stage="$(mktemp "$PLASMA_FILE.eurozone.XXXXXX")" || return 1
  if ! plasma_update "$stage" "${1:-}"; then
    rm -f "$stage"
    err "KDE Plasma did not accept the regional formats."
    return 1
  fi
}

plasma_verify() {
  local key
  plasma_tools || return 1
  for key in "${PLASMA_KEYS[@]}"; do
    [ "$(plasma_get "$PLASMA_FILE" "$key")" = "$POSIX_LOCALE" ] ||
      { err "Plasma format $key is different."; return 1; }
  done
}
