# Changelog

All notable changes to Satori. Versions follow the GitHub release tags.

## v1.2.2 (2026-12-26)

- **UI/UX bug fixes:**
  - Fixed Resume and post-update Restart cards overlapping Quick Tools and routing clicks
    to hidden tiles underneath; cards now shift cleanly to top-center when a popup is open
    and take click priority
  - Fixed Settings > Shortcuts hint text colliding with the Close (`×`) button
  - Fixed Settings > About confirm-reset `Cancel` and `Yes, reset all` button overlap
  - Fixed Settings > Subtitles `Verdana` font chip overflowing the right pane
  - Typing a non-zero volume while muted now automatically unmutes
- **UI/UX polish & affordances:**
  - Added an active accent indicator dot on `...` when Sleep timer, Night mode, or A-B loop is on
  - Made the top-left Mode badge (`ANIME | Upscale ON`) clickable to toggle Anime / Live mode
  - Styled `Settings...` in Quick Tools as a proper button and added section dividers to
    the right-click menu, Audio popup, and Bookmarks popup
  - Added a proportional scrollbar thumb and header icon tooltips to the Playlist drawer
  - Added a secondary `Settings` button and right-click hint to the Start Screen
  - Added keycap badges to `?` shortcut help, drag grip + double-click re-center on Settings,
    higher-contrast OFF toggle switches, and `text_width`-based top bar title truncation

## v1.2.1 (2026-12-26)

- **Post-update restart prompt:**
  - After installing an update in place, Satori now prompts with **`Restart now`** and
    **`Later`** (in Settings > About and as a floating prompt card if Settings was closed)
  - **`Restart now`** saves progress and window state, relaunches mpv at the same
    timestamp if a video is playing, and closes the old window
- **Repository & release automation:**
  - Release workflow now extracts release notes automatically from `CHANGELOG.md`
  - Standardized `LICENSE` for clean GitHub MIT detection, refreshed `README.md`, and
    added `CONTRIBUTING.md`, `SECURITY.md`, PR template, and `docs/ROADMAP.md`

## v1.2 (2026-12-25)

- **Settings window** (press `,`, Tools > Settings, or right-click > Settings):
  - Centered, draggable modal window with 6 sidebar tabs: Playback, Video, Subtitles,
    Appearance, Shortcuts, and About
  - Theme color-swatch cards, toggle switches, sliders, inline number typing, and
    maintenance actions (Clear watch history, Clear thumbnail cache, Reset all settings)
  - Quick Tools (`...`) slimmed down strictly to 8 in-video actions: Mode, Original,
    Night mode, Sync delays, Sleep timer, A-B loop, Screenshot, and Stats
- **Seamless auto-updater** (Settings > About):
  - Configurable auto-check cadence: Off, Daily, Weekly, Every 5 opens, or Every 10 opens
  - Manual `Check now`, non-intrusive start-screen update pill, `Release notes` link,
    and one-click `Update now` (downloads release zip and updates in place via `install.ps1 -Quiet`)
- **Audio, chapters, subtitles & start screen**:
  - Audio output device switcher (`AUDIO` popup > Output device, or right-click > Audio device)
  - Chapters popup with timestamps (right-click > Chapters)
  - Subtitle font picker in Settings > Subtitles (`Default`, `Segoe UI`, `Trebuchet`, `Arial`, `Verdana`)
  - Right-click any Continue watching card on the start screen to play from start, open
    its folder in Explorer, or remove it from history
- **Architecture & CI**:
  - Modularized `pill-osc` into a native mpv script directory (`scripts/pill-osc/`) with
    automatic cleanup of legacy `pill-osc.lua` on upgrade
  - Added `scripts/build-release.ps1` and GitHub Actions CI + automated Release workflows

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
