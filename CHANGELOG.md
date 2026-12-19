# Changelog

All notable changes to Satori. Versions follow the GitHub release tags.

## v1.0 (2026-12-19)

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
- Playlist drawer (`l`): folder or dropped queue, season folders grouped, watched
  marks, lengths and time left, hover previews, drag to reorder, play next,
  remove, shuffle and loop
- Next / previous and Up next continue into the adjacent season folder
- Installer: updates in place on reinstall, asks to close mpv first, finds the real
  mpv.exe behind Scoop / Chocolatey / WinGet links, warns about mpv older than 0.38,
  and keeps its window open on errors
