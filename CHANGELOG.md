# Changelog

## 3.2.0

- Add a local currency and unit converter, available independently or from the installed app. Include dated ECB rates, daily XML import, 21 fixed euro adoption factors and exact fractional calculations.
- Let Windows users choose Ctrl+Shift+4 to preserve the original Shift+4. Add a native country picker, preview and verification to the installed app.
- Preserve unrelated Windows registry entries during restore. Check backups before applying changes and recover prior files on interrupted upgrades.
- Add a macOS application launcher and selectable US and British Karabiner rules. Install and remove the login item with the shortcut.
- Add Linux desktop controls, GNOME AltGr+E for Wayland and KDE Plasma regional formats. Preserve original X11 symbols and shifted digits across multiple layouts.
- Add profile verification, diagnostics and native tests for shortcut startup, previous-version upgrade, regional recovery and the standalone converter in Chrome, Edge and WebKit.

## 3.1.0

- Add a standalone Windows installer, Start menu shortcut, notification area
  control, test field and per-user Installed Apps uninstaller.
- Save Shift+4 mode after Windows grants the shortcut. Report conflicts and
  failed Unicode input. Replace the PowerShell hook and PID check with one
  Windows app per desktop and a live registration check.
- Use a short sign-in command that runs the installed app. Off releases the
  shortcut and removes startup. Migrate the v3.0.x choice on upgrade.
- Create the controls on first open, wait for Windows events, reuse input data
  across keystrokes and skip redundant startup and mode writes.
- Correct the optional AutoHotkey v2 helper to insert the euro character.
- Keep existing regional profiles and undo points independent of the shortcut.
- Test Windows install, shortcut conflicts, sign-in launch, on/off, upgrade and
  uninstall alongside the existing regional and cross-platform checks.

## 3.0.1

- Windows: tell running programs about the new formats after apply, restore
  and rollback (`WM_SETTINGCHANGE`), so Explorer's clock updates without a
  sign-out.
- Windows: accept `--version` and the legacy `5`, `6`, `7`, `profile` and
  `restore-profile` commands, same as Linux/macOS.
- Windows: show the administrator note only when the euro hook is on.
- Linux: a missing locale now prints the command that installs it.
- Linux: report Wayland before a missing `xmodmap`.
- Detect the operating system once per run.
- CI: test with Apple's `/bin/bash` 3.2 on macOS; current checkout action.

## 3.0.0

### European setup

- Quick setup from the menu or `--setup [PROFILE]`; default: Ireland (English).
- Read-only `--preview [PROFILE]` and `--help`.
- Country-specific dates, numbers and euro currency, with explicit European
  preferences where the OS exposes them.
- Windows: 24-hour time, metric units, A4, Monday-first weeks, ISO first-week
  rule, Gregorian calendar and two euro fractional digits.
- macOS: euro locale, Gregorian calendar, metric units, Celsius,
  24-hour time and Monday/ISO week preferences. Clear and back up custom ICU
  format overrides. Paper size follows country/printer defaults; verify A4
  in Print settings.
- Linux: installed UTF-8 locale preflight, GNOME regional formats and 24-hour
  clock, plus per-user systemd locale categories when supported.
- macOS double-click launcher: `eurozone.command`.

### Safety and corrections

- Correct Windows metric measurement to `iMeasure=0` (1 means US units).
- Preserve language, input layout, and time zone.
- Preserve the original undo point when switching countries. Allow v2 backups
  to be restored before applying the new Linux/macOS setup.
- Check backup and apply failures instead of claiming partial changes succeeded.
- Reject unknown profiles and malformed CLI input without opening the menu.
- Respect `XDG_CONFIG_HOME` for Linux `environment.d` settings.
- Install keyboard startup only after an explicit keyboard action.
- Keep native OS tests behind an explicit disposable-account guard.

### Compatibility

`--profile PROFILE` now applies the full supported European preset. Existing
keyboard commands and menu options 1–6 remain available; option 7 / Enter opens
setup. App-specific settings and unsupported devices are not silently altered.
Linux uses installed locale data; custom calendar, temperature and desktop
preferences can still need manual changes. Windows has no universal Celsius
preference. Mobile setup is documented, not automated.
