# Frosted Glass Effect for Windows Terminal

A frosted-glass look for Windows Terminal on Windows 11, using only built-in settings. No third-party tools are needed.

*Set up on 2026-11-22.*

## What it looks like

Windows behind Terminal are blurred into a soft dark-green tint: their colors come through, but not their text or icons. The tab row is frosted too. At 75% opacity the background stays solid enough for text to be easy to read.

## Settings

| Setting | Value | What it does |
| --- | --- | --- |
| `useAcrylic` | `true` | Blurs what's behind the window (the frosted look) |
| `opacity` | `75` | How solid the background is: 100 is solid, lower is more see-through |
| `background` | `#0F2A1C` | Dark green background color that tints the glass |
| `useAcrylicInTabRow` | `true` | Frosts the tab bar too |

The first three are under `profiles.defaults`, so they apply to every Terminal profile. `useAcrylicInTabRow` is at the top level of the file.

## How to set it up

### With the script

In this folder, run:

```powershell
.\Apply-Terminal-Glass-Effect.ps1
```

[`Apply-Terminal-Glass-Effect.ps1`](Apply-Terminal-Glass-Effect.ps1) finds Windows Terminal's `settings.json`, backs it up next to the original, and merges in the values from [`terminal-settings.json`](terminal-settings.json). Your profiles and key bindings are kept. It also turns on Windows transparency effects if they're off. Admin rights are not needed, and running it again is safe: if everything is already set, it changes nothing.

- **Preview the changes first:** add `-WhatIf`. It also works with `-Undo`.
- **Try a different look:** change the values in `terminal-settings.json` and run the script again. Use single values and `{ }` groups only. Lists in square brackets, such as `schemes`, are refused, because they would replace your own entries.
- **Remove the effect:** add `-Undo`. See [Back to Terminal's defaults](#back-to-terminals-defaults).

The script also handles these cases:

- **Wrong capitals:** Terminal only reads a setting whose name has exactly the right capitals, so it ignores `Opacity` instead of `opacity`. The script replaces such a setting with the correctly spelled one.
- **Older layout:** in older `settings.json` files, `profiles` is a plain list. The script moves that list to `profiles.list`, the layout Terminal uses now, so the defaults have somewhere to go. Terminal reads both layouts.
- **More than one Terminal:** if both Terminal and Terminal Preview are installed and one file can't be changed, the script says why and still changes the other.

Comments in `settings.json` are not kept, except in the backup. The script is tested in Windows PowerShell 5.1.

### By hand

1. In Windows, turn on **Settings > Personalization > Colors > Transparency effects**.
2. In Windows Terminal, press `Ctrl+Shift+,` to open `settings.json`. Its location is:
   `%LOCALAPPDATA%\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json`
3. Make a copy of that file as a backup.
4. Add the settings from [`terminal-settings.json`](terminal-settings.json) to it and save.

**Merge the settings into your existing file. Don't replace the file**, or you'll lose your own profiles and key bindings.

## What we tried

| Opacity | Acrylic | Result |
| --- | --- | --- |
| 10% | on | Almost white over light windows; most text was hard or impossible to read |
| 50% | on | Very glassy, but faint grey text was hard to read |
| 60% | on | Between 50% and 70% |
| 70% | on | Frosted, and text was easy to read |
| **75%** | **on** | **Current setting** |
| 50% | off | Clear glass with no blur; the most see-through of the no-blur options |
| 60% | off | Clear glass, slightly more see-through than 70% |
| 70% | off | The starting point; the page behind the window mixed with the text |
| 75% | off | Slightly more solid, but the window behind still showed through sharply |

## Good to know

- The blur strength can't be changed. Only the opacity can.
- How it looks depends on what's behind the window. Low opacity washes out over light windows.
- Programs that paint their own background color stay solid. For example, the bars behind your messages in Claude Code are not see-through. Use `/theme` in Claude Code to change them.

## How to change it or turn it off

- **Adjust it:** in Terminal, go to Settings > Defaults > Appearance, then change **Background opacity** and **Enable acrylic material**.
- **Turn it off by hand:** set `useAcrylic` to `false`, `opacity` to `100` and `useAcrylicInTabRow` to `false`. Remove `background` to go back to the color scheme's own background.

### Back to Terminal's defaults

```powershell
.\Apply-Terminal-Glass-Effect.ps1 -Undo
```

This backs up `settings.json`, then removes the four glass settings from it, so Terminal uses its own defaults again: a solid background in the color scheme's normal color. Everything else is kept:

- Your profiles, key bindings and other settings stay as they are. If a single profile has its own opacity, acrylic or background setting, the script tells you and leaves it alone.
- A glass setting with the wrong capitals, such as `Opacity`, is kept, and the script tells you. Terminal ignores it anyway.
- Windows transparency effects stay as they are, because other apps use them too. To turn them off, go to Settings > Personalization > Colors.

`-Undo` goes back to Terminal's defaults, not to values you had before. If you had your own opacity or background color, copy the `settings.json.<date>.glass-backup` file from before you applied the effect back over `settings.json`. The script prints the full path each time it makes a backup.

## Disclaimer

- This project is provided "as is", without warranty of any kind. Use it at your own risk.
- The script changes your Windows Terminal `settings.json` and can turn on the Windows transparency setting for your user account. It backs up `settings.json` before changing it, but you are responsible for checking the changes and keeping your own backups. Use `-WhatIf` to preview them.
- This is an independent project. It is not affiliated with, endorsed by or sponsored by Microsoft. Windows, Windows Terminal and PowerShell are trademarks of the Microsoft group of companies.

## License

Released under the [MIT License](LICENSE).
