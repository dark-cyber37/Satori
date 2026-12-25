# Changelog

All notable changes to Satori. Versions follow the GitHub release tags.

## v1.1.1 (2026-12-25)

- Playlist reliability:
  - Duration probing and hover thumbnails now use the running mpv executable, so they
    work even when mpv is not on `PATH`
  - Hover thumbnails are stored in a bounded `satori-thumbs` cache folder (auto-pruned
    and removed on uninstall) instead of accumulating indefinitely
  - Fixed drag-and-drop placement when dragging across collapsed season headers
  - Background duration probing pauses while the playlist drawer is hidden
- Stability & performance:
  - Atomic state saving (`.tmp` + `.bak` recovery) prevents `pill-osc-state.json`
    corruption on crashes or force-close
  - Reduced background polling when controls are hidden or idle
  - Restores light-scrub shaders and clears drags if the window loses focus
  - Open-file dialog now opens in front of Always-on-top and fullscreen windows
- Controls & filters:
  - Shortcut help (`?`) is now generated dynamically, includes `l` and `<` / `>`, and
    reflects custom rebindings; `Tab` and `` ` `` are protected from accidental overwrite
  - Denoise and Night mode use labeled filters so other user video/audio filters are
    kept intact
  - Anime auto-detection now matches folder names only (so filenames or unrelated
    usernames don't trigger Anime mode)
  - Upscale status (`F4`) matches the shaders' 1.3x threshold on both dimensions
- Installer & licenses:
  - `install.ps1` checks `winget` exit codes, backs up `shaders/`, and preserves the
    invoking user's config and shortcut paths across UAC elevation
  - `uninstall.ps1` only elevates on permission errors, cleans thumbnail cache files,
    and leaves unrelated `mpv.lnk` shortcuts alone
  - Added full `LGPL-3.0.txt` and `GPL-3.0.txt` license texts for bundled shaders

## v1.1 (2026-12-19)

- Playlist drawer: press `l`, the new list button in the pill, Tools > Playlist or
  the right-click menu
  - Shows every video in the folder, or the files you dropped together
  - Season folders (Season 1, S02, Part 3...) are grouped in sections that open and close
  - Watched marks, percent watched, each file's length and the time left
  - A preview frame when you hover a row
  - Drag to reorder; right-click for play now, play next, move, remove
  - Shuffle and loop (whole list or this file)
  - Hides and returns together with the controls
- Next / previous and Up next continue into the next or previous season folder
- The mode badge moves beside the playlist instead of under it
- Plain `l` now opens the playlist instead of mpv's built-in A-B loop; Satori's A-B
  loop stays on `F9`

## v1.0 (2026-12-13)

First public release.

- One-click installer and uninstaller; mpv is installed through winget if missing,
  and an existing config is backed up first
- Floating control pill and slim top bar, four themes
- Neural upscaling: FSRCNNX for live action, ArtCNN for anime, chosen per folder;
  Max and Balanced quality
- Deband, light denoise, HDR tone mapping, hold `Tab` to compare with the original
- Seek thumbnails, chapter ticks, bookmarks, A-B loop
- Start screen with Continue watching, resume card, Up next with auto-next,
  Skip Opening, sleep timer
- Subtitle style, sync delays, second subtitle, night mode audio
- Tools panel in sections with breadcrumbs, back navigation and transitions
- Rebindable shortcuts, including mouse side buttons, with conflict swap
- Installer: updates in place on reinstall, asks to close mpv first, finds the real
  mpv.exe behind Scoop / Chocolatey / WinGet links, warns about mpv older than 0.38,
  and keeps its window open on errors
