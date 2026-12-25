# Satori — Roadmap

> **Guiding principle:** Keep Satori calm, sharp, and effortless — quick in-video actions stay light in the pill and Quick Tools (`...`), while deeper configuration lives cleanly inside the **Settings window (`,`)**.

## v1.2.1 — Updater Restart & Repo Polish
- **Post-update restart prompt:** **`Restart now`** / **`Later`** buttons in Settings > About and as a floating prompt card (reopens the current video at the same timestamp).
- **Automated release notes:** `release.yml` extracts release notes directly from `CHANGELOG.md`.
- **Repository polish:** Standard MIT license detection, refreshed README, community health files (`CONTRIBUTING.md`, `SECURITY.md`, PR template), and this roadmap.

## v1.3 — Smart Playback & Library Comfort
Focus: Less manual clicking when starting a new show or browsing large folders.

- **Preferred Audio & Subtitle Languages** *(Settings > Playback / Subtitles)*
  - Default language priority (e.g., `jpn, eng` audio; `eng, ind` subs) so Episode 1 selects the right tracks automatically before per-series memory takes over.
- **Playlist Search / Filter** *(Playlist Drawer)*
  - Press `/` (or click a search icon) in the Playlist drawer to filter folders with 50–200+ episodes or movies live while typing.
- **Per-Series Anime / Live Mode Memory**
  - Remember manual `F5` (Anime) / `F6` (Live) overrides per folder (just like audio and subtitle tracks), so shows outside an `Anime` folder stay in the right mode across episodes.
- **Start Screen Pinned Folders / Series**
  - Pin favorite shows or folders to the top of the idle start screen alongside *Continue watching*.
- **Subtitle Auto-Load Control** *(Settings > Subtitles)*
  - Toggle external subtitle matching (`Exact` / `Fuzzy` / `All` via `sub-auto`) with clear toast feedback when a subtitle file is dropped onto mpv.

## v1.4 — Video, Audio & Personalization
Focus: Deeper playback control without leaving fullscreen.

- **Auto-Detect GPU Quality Tier on First Run**
  - Detect GPU tier or sustained frame drops and suggest `Max` vs `Balanced` quality automatically on first launch.
- **Aspect Ratio & Black-Bar Crop Controls** *(Quick Tools / Video)*
  - One-click presets (`Auto`, `16:9`, `21:9 Fill`, `4:3`) and quick zoom/pan for ultrawide monitors or letterboxed encodes.
- **Audio Presets / Dialogue Boost** *(Quick Tools / Settings)*
  - Lightweight audio filter presets alongside Night Mode (`Off`, `Dialogue Boost`, `Warm`, `Bass`) using labeled `af` filters so they compose cleanly.
- **Custom Theme Accent Picker** *(Settings > Appearance)*
  - Custom accent color option (or a 5th saved custom theme) alongside Neutral, Amber, Anime, and Blue.
- **In-App Backup / Export Settings** *(Settings > About)*
  - Export and import `pill-osc-state.json` to move shortcuts, themes, and watch history between machines.

## v2.0 — Next-Gen Satori
Focus: Expanding beyond local files while keeping Satori's signature feel.

- **Stream & URL Support (`Ctrl+V` to play)**
  - Paste a stream URL directly onto mpv (powered by `yt-dlp`) with an in-app stream quality selector (`1080p`, `1440p`, `4K`) and chapter navigation.
- **Optional Watch-Tracker Integration**
  - Opt-in scrobbling/sync plugin for **AniList** / **MyAnimeList** / **Trakt** (modular script under `scripts/pill-osc/`, disabled by default).
- **Automated Lua Unit Test Suite in CI**
  - Lightweight mock `mp` harness in GitHub Actions to test semver comparison, playlist season grouping, drag-drop math, shortcut conflict swaps, and atomic state recovery on every PR.
- **Multi-Monitor & HiDPI Scaling Refinement**
  - Per-monitor DPI scaling awareness and optional UI scale override (`85%`–`125%`) in Settings > Appearance.
