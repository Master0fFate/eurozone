# Eurozone 3.2 verification

The primary task is to type € after signing back in, then get the original key back with one switch. Regional formats and calculations remain usable with the shortcut off. The converter presents the entered amount above the result, keeps the rate date visible, and stops on ambiguous input. Blue identifies the calculated value and the gold arrows reverse the pair.

The [cross-OS run](https://github.com/Master0fFate/eurozone/actions/runs/51911526176) includes an upgrade from the published v3.1.0 installer. The [main branch runs](https://github.com/Master0fFate/eurozone/actions/workflows/cross-os.yml?query=branch%3Amain) check the release source. All native settings tests require a disposable account.

## Desktop checks

| Priority | Result | Expected behavior | Observed evidence |
| --- | --- | --- | --- |
| P1 | GREEN | Enabled shortcuts work after sign-in | On Windows Server 2025 the app stopped, restarted silently via the saved startup command, and typed U+20AC into a separate focused text field with Shift+4 and Ctrl+Shift+4. Off released the keys. |
| P1 | GREEN | The app installs, upgrades and uninstalls cleanly | Windows registered the Start menu and Installed Apps entries. The published v3.1.0 installer upgraded with a live shortcut and a restorable German regional backup. The locked-file test recovered the pre-upgrade files. |
| P1 | GREEN | Restore preserves unrelated preferences | The Windows native buttons applied, checked and restored a profile. Separate Windows tests retained a later unrelated registry key and value. Tests detected changed units and damaged backups. |
| P1 | GREEN | A second X11 session restores the shortcut | On Ubuntu, Xvfb reset the live map and the installed startup command reapplied it. XTest input into GTK yielded € when on and $ when off. US, German, Swedish, British and combined US/Swedish/French/British layouts returned to their original maps. French alone kept the digit. |
| P1 | GREEN | The Linux menu controls the live shortcut | GIO launched the installed desktop entry in an X11 session from a path containing spaces, an ampersand and a percent sign. Switching on and off in Zenity changed the live status. Uninstall succeeded. |
| P1 | GREEN | GNOME and Plasma keep other settings | An isolated D-Bus session verified the GNOME region, clock and AltGr options. Tests refused an existing Compose conflict. KDE 5 and 6 configuration tools preserved LANG, LC_CTYPE and subsequent edits to the translation preference. |
| P1 | GREEN | The macOS launcher, typed preferences and login payload survive updates | On macOS 26 ARM64, the app compiled and installed, the LaunchAgent passed plist validation and the enabled variable reached a test double for Karabiner. Native apply, switch, drift detection and restore passed. |
| P2 | AMBER | Input works across Linux toolkits | GTK 3 and system Tk 8.6 inserted €. A separate Tk 9 build in the test workspace reported the correct keysym and inserted no text, including with native AltGr+E. Test the target application and input method. |
| P1 | UNTESTED | A physical restart on Windows 10 and 11 | Hosted Windows tests invoke the sign-in command after stopping the process. A physical restart on each client OS still needs a device check. |
| P1 | UNTESTED | Physical Mac keyboard and native Wayland typing | The runners lacked an active Karabiner device and a Wayland compositor. Check the character in TextEdit with the chosen rule and in a GNOME Wayland application after signing in. |

[Windows app](screenshots/Eurozone-window.png) · [Regional settings](screenshots/Eurozone-region.png) · [Linux controls](screenshots/Eurozone-linux.png)

## Converter checks

An independent simulated first-use reviewer was instructed to use the rendered interface and accessibility tree only. This was an interface review with synthetic data. File access was not technically isolated. The local browser used a loopback copy of the page. CI ran the standalone HTML from disk in Chrome, Edge and WebKit.

| Priority | Result | Expected behavior | Observed evidence |
| --- | --- | --- | --- |
| P1 | GREEN | Copy the euro equivalent of a US invoice in German notation | At 1366 and 320 CSS pixels, $1,234.56 yielded 1.154,33 EUR using the ECB rate from 24 December 2026. Paste returned 1154,33. Denied clipboard access selected a manual copy field. |
| P1 | GREEN | Avoid thousandfold input errors | The initial 1,234 showed no result until Whole or Decimal was chosen. The revised controls kept the original text, allowed recovery in one tap and retained the choice across a Units round trip. |
| P1 | GREEN | Reference rates and conversions retain precision | [Numerical tests](../tests/converter.test.cjs) compare all 29 rates to the [ECB XML](../tests/fixtures/ecb-daily-2026-12-24.xml), exercise 21 fixed factors and check 2,601 ordered currency pairs before rounding. All 31 profile examples parsed. Tests cover negative halves, large numbers, zero-decimal targets, fuel reciprocity and absolute zero. |
| P1 | GREEN | Invalid imports leave the last result intact | [Browser tests](../tests/converter-browser.cjs) reject old, future, incomplete, duplicate, malformed and oversized files. A separate local check imported the ECB file and reloaded the stored rates. |
| P2 | GREEN | Phone layouts show the complete number format | A long header originally clipped the example. The shorter sample and right-aligned native menus fit at 320 pixels. The recheck found Luxembourg (German) and long currency names readable. Very long inputs also show the full parsed amount below the field. |
| P2 | GREEN | Keyboard operation and reflow | Keyboard focus reached each main control with Tab or macOS Option+Tab. Widths 320, 375, 410, 768 and 1280 at 100%, 150% and 200% root text size showed no page-wide horizontal scroll. Reduced motion was enabled. |
| P2 | GREEN | Readable controls and targets | Measured foreground ratios include white on blue at 7.05 to 1, muted text on the page at 5.87 to 1 and dark text on gold at 10.90 to 1. The smallest measured interactive height was 25.59 CSS pixels in Chromium. |
| P2 | UNTESTED | Physical mobile keyboards and screen readers | The browser tests use emulated viewports and an accessibility tree. Test actual native pickers, hardware and assistive software on a device. |

[Desktop converter](screenshots/Converter.png) · [Narrow screen with explicit amount interpretation](screenshots/Converter-narrow.png)
