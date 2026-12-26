# Eurozone

**Type € with one shortcut, choose European regional formats, or convert an amount.** Each feature works independently. Eurozone installs for your account and leaves your display language, input layouts and time zone alone.

[Download the Windows installer](https://github.com/Master0fFate/eurozone/releases/latest/download/Eurozone-Setup.exe) · [Download the offline converter](https://github.com/Master0fFate/eurozone/releases/latest/download/Eurozone-Converter.html) · [Linux and macOS bundles](https://github.com/Master0fFate/eurozone/releases/latest)

## Windows 10 and 11

1. Run **Eurozone-Setup.exe** and confirm the installation. Open **Eurozone** from Start whenever you want to change it.
2. Click **Turn on**. Test **Shift+4** in the text field. For French AZERTY and other layouts where you need Shift+4, select **Use Ctrl + Shift + 4** before turning it on.
3. Close the window. The shortcut keeps running in the notification area. Eurozone starts silently the next time you sign in, including after a restart. You can delete the downloaded installer.

To switch it off, open Eurozone from Start or the blue € tray icon and choose **Turn off**. This releases the shortcut and removes its sign-in entry. To change the keys, turn it off, change the checkbox and turn it back on. The alternate combination can replace a shortcut used by another app.

**Regional settings** opens a country picker. Review the date and currency examples before clicking **Apply**. **Check saved** verifies the actual settings against the last profile you applied. **Restore** returns to the original settings. **Converter** opens a local file in your browser. You can also open it from the tray.

![Eurozone on Windows with the euro shortcut enabled](docs/screenshots/Eurozone-window.png)

A fresh install starts with the shortcut off. Upgrading keeps your saved choice and replaces older PowerShell startup entries. The application lives in `%LOCALAPPDATA%\eurozone`. Preferences and the regional backup live in `%APPDATA%\eurozone`. Windows supplies the required .NET Framework and Windows PowerShell components.

Use **Settings → Apps → Installed apps** on Windows 11 or **Apps & features** on Windows 10 to uninstall. Uninstall removes startup and keeps regional changes and their backup. Restore first if you want to undo the regional changes too. You can also restore later using the source bundle.

The installer is unsigned. Compare the download's SHA-256 with the release's `SHA256SUMS`. Follow your device's security policy if the download is blocked.

### If the shortcut stops working

- Try a normal Notepad window. Windows may block input into administrator windows. Some games and text fields ignore Unicode input.
- For a shortcut conflict, turn Eurozone off, choose the other combination and try again. A failed registration leaves the previous choice intact.
- Check **Settings → Apps → Startup** if the shortcut works only until restart. Windows can delay startup, and manually disabled startup entries must be enabled there.
- Run `eurozone.cmd --doctor` from the installed directory. Check `%APPDATA%\eurozone\hook.log` for the latest error.

Eurozone registers one shortcut with Windows and sends the Unicode character with `SendInput`. It waits for Windows messages, uses no keyboard polling and never needs clipboard access to type €.

## macOS

Extract the complete release bundle. Open **Install-Eurozone.command** to install or update **~/Applications/Eurozone.app**. Open the installed app for the converter, regional settings and keyboard controls. You can also run `bash eurozone --install` from Terminal in the extracted folder. Follow macOS security prompts and your device policy.

For Shift+4, install [Karabiner-Elements](https://karabiner-elements.pqrs.org/), choose **Turn on Shift+4** in Eurozone and add **one** matching Eurozone rule in Karabiner's **Complex Modifications**. The US rule sends Option+Shift+2. The British rule sends Option+2. Other input sources may produce another character. Remove older, unconditional Eurozone rules if you manually enabled one. The new rules use the `eurozone_enabled` variable so **Turn off** works.

A per-user LaunchAgent restores the variable on sign-in. Turning the shortcut off clears the variable and removes the agent. The status check verifies the installed files and CLI. Test the actual character in TextEdit after enabling your rule. Karabiner is optional for the regional settings and converter.

## Linux

Extract the whole archive and run `bash eurozone --install` in your desktop session. Then open **Eurozone** from the applications menu. The launcher uses Zenity if available at installation, with a terminal menu as a fallback. Run the installer again after installing Zenity to update the launcher. No root privileges are needed.

| Session | Shortcut | Behavior |
| --- | --- | --- |
| X11 | `bash eurozone --on` | Uses `xkbcomp` to change the shifted position of the top-row 4 on compatible layouts. Sign-in reapplies it. |
| GNOME Wayland or GNOME X11 | `bash eurozone --altgr` | Configures **Right Alt + E** with GNOME's saved XKB options. May need a new session. |
| Other Wayland desktops | Desktop keyboard settings | The converter and supported format profiles work without a keyboard remap. |

On X11, layouts with a shifted digit such as French are skipped. Eurozone preserves other levels, including the UK euro key. **Turn off** restores the original shifted symbols for matching layout groups and removes the login item. If the desktop reloads the keyboard map mid-session, run `--status` and `--on` to reapply it. A mapping left over from an older version without an original-symbol record may require signing out to reset it.

GNOME's AltGr option uses `lv3:ralt_switch` and `eurosign:e`. It refuses detected conflicts such as Right Alt assigned to Compose. Turning it off removes only options Eurozone added. Turn off the existing shortcut before switching modes. Applications and input methods decide how to handle the resulting key.

Linux installs under `$XDG_DATA_HOME/eurozone`, normally `~/.local/share/eurozone`. Linux and macOS store preferences and regional backups in `$XDG_CONFIG_HOME/eurozone`, normally `~/.config/eurozone`. Run `bash eurozone --uninstall` from the bundle or the installed directory to remove the app and shortcut. Separately remove any enabled Karabiner rule on macOS.

## Currency and unit converter

Open **Eurozone-Converter.html** in a current browser. No installation, account or server is required. The same file ships in the desktop app and can be copied to another device. Mobile file viewers sometimes block scripts. Use a browser that can open local HTML files.

- Enter an amount, select the two currencies and choose the result format from the globe menu. Both `1,234.56` and `1.234,56` work. For `1,234`, choose **Whole** or **Decimal**. You can switch interpretations without retyping the value.
- The swap button reverses the pair while keeping the entered number. **Copy** copies the rounded number with the selected decimal separator and without grouping. When clipboard access is unavailable, the converter selects the result for manual copying.
- **Units** covers temperature, distance, mass, volume, area, speed and fuel economy. US and imperial gallons are separate. The converter rejects temperatures below absolute zero and nonpositive fuel economy.
- The converter runs locally. It only uses amounts you enter. It never rewrites prices, documents, balances or other applications.

![Offline currency converter with the dated ECB rate](docs/screenshots/Converter.png)

### Rate sources and precision

The bundled [ECB daily reference rates](https://www.ecb.europa.eu/stats/policy_and_exchange_rates/euro_reference_exchange_rates/html/index.en.html) are dated **24 December 2026**. The converter includes EUR, 29 reference currencies and 21 [former national currencies at their fixed euro conversion rates](https://www.ecb.europa.eu/euro/exchange/html/index.en.html), including the Bulgarian lev. Historical equivalents do not establish banknote redemption eligibility.

**Check the displayed date before using a result.** For newer rates open **Rate details & updates**, download the [ECB daily XML](https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml) and choose **Import daily XML**. The converter checks the date, currency set, structure and positive rates. Only use files downloaded directly from the ECB. Validation cannot authenticate a file's source. Files with missing supported rates or an older date leave the current rates intact.

The browser saves the number format and imported rates locally where permitted. Some browsers discard this data for local files or private windows. **Restore bundled rates** removes the imported rates. No amounts are sent to a service or saved by Eurozone.

The calculator divides by the source units per euro and multiplies by the target units per euro using exact integer fractions. It rounds once, halfway away from zero, at the end. JPY, KRW, ISK, ITL, LUF and ESP display whole units. Other currencies display two decimal places. Results are indicative and exclude spreads, cash rounding and fees. The ECB source data is reproduced with attribution. Calculated amounts are Eurozone's own.

## Regional profiles

Choose among **31 locales across 21 euro-area countries**, including Bulgaria. The default profile is Ireland (English). Run `--preview DE` for a read-only example. **Apply** changes per-user preferences. Existing documents and stored prices keep their original values. Use the converter for exchange-rate calculations.

| Setting | Windows | macOS | Linux |
| --- | --- | --- | --- |
| Dates and numbers | Country formats | Country formats | Installed UTF-8 locale |
| Euro | Explicit € and two decimals | Explicit EUR locale | Requires EUR locale data |
| Time | 24-hour | 24-hour | Locale and supported GNOME clock |
| Metric | Yes | Yes | Locale measurement category |
| Celsius | App-specific | Yes | App-specific |
| A4 | Explicit | Country and printer defaults | Locale paper category |
| Monday and ISO week | Explicit | Explicit | Locale and calendar dependent |

Windows also sets the home country. macOS backs up and clears custom ICU format overrides. Linux uses supported locale categories in `$XDG_CONFIG_HOME/environment.d/90-eurozone-profile.conf`, GNOME's region and clock if writable, and KDE Plasma's `plasma-localerc` format keys in KDE sessions. Plasma requires `kreadconfig` and `kwriteconfig` version 5 or 6. Other Linux desktops need a systemd user session. Applications may use their own settings. Missing or outdated locales need your distribution's locale tools. An existing `LC_ALL` override takes precedence.

Restart open applications or sign out and back in after a change. The original undo point survives switching countries. Restore undoes later manual edits to the managed preferences too. Keep the backup until you have restored the previous settings. Restore an older v2 backup before applying a newer profile on Linux or macOS.

## Commands

Use `bash eurozone` on macOS and Linux, or `.\eurozone.cmd` on Windows, followed by a command.

| Command | Action |
| --- | --- |
| `--install` or `--uninstall` | Install, update or remove the app for this account |
| `--app` or `--menu` | Open desktop controls or the terminal menu |
| `--on` or `--off` | Enable or disable the euro shortcut and startup |
| `--altgr` | Enable Right Alt + E on Linux GNOME |
| `--status` | Check the shortcut. Returns 0 when active or configured and 1 when off or unavailable |
| `--doctor` | Show diagnostics |
| `--convert` | Open the local converter |
| `--list-profiles` | List regional IDs and locale codes |
| `--preview DE` | Show sample formats without writing settings |
| `--setup` or `--profile FR` | Apply Ireland (English) or an explicit profile without prompting |
| `--verify-profile` | Check the saved profile against OS preferences |
| `--restore-profile` | Restore the original regional settings |
| `--help` or `--version` | Show usage or the installed version |

On iOS, Android and ChromeOS, use the device's own **Language & Region** or **Regional preferences** settings for system-wide changes. The desktop scripts only run on the listed desktop operating systems.

## Build and verification

From Windows PowerShell in a source checkout, run `.\windows\build.ps1 -OutputPath "$PWD\Eurozone.exe"`. The installed app embeds the scripts, catalog and converter. A source build needs the whole archive. The installer uses the Windows .NET Framework compiler.

Safe local checks can be run with Bash, Node.js and PowerShell.

```bash
bash tests/profile-catalog-smoke.sh
bash tests/unix-isolated-smoke.sh
node --test tests/converter.test.cjs
pwsh -NoProfile -File tests/windows-isolated-smoke.ps1
```

[Cross-OS checks](https://github.com/Master0fFate/eurozone/actions/workflows/cross-os.yml) exercise real operating system preferences on disposable runners. Never run the native tests in a daily-use account. They require `EUROZONE_ALLOW_OS_TESTS=1`. See [verification and limitations](docs/verification.md) for what the tests cover.

[Changes](CHANGELOG.md) · [Unlicense](LICENSE)
