# Satori

> *satori* (悟り) — the Zen moment of seeing clearly.

A ready-made setup for the [mpv](https://mpv.io) video player on Windows 10/11:
a calm floating control pill, neural upscaling for live action and anime, and
the small comforts of a streaming app, without leaving mpv.

<!-- Screenshots: add images to docs/screenshots/ and uncomment
![Controls](docs/screenshots/controls.png)
![Tools](docs/screenshots/tools.png)
![Start screen](docs/screenshots/start.png)
-->

## Features

**Picture**
- Neural upscaling: FSRCNNX for live action, ArtCNN for anime (picked automatically
  for folders named *Anime*, *Animation* or *Cartoon*), KrigBilateral for chroma
- Quality switch: *Max* or *Balanced* (lighter shaders for laptops and weaker GPUs)
- Deband, light denoise, HDR tone mapping, before/after compare (hold `Tab`)

**Controls**
- Floating pill with seek bar, thumbnails (thumbfast), chapters, bookmarks and A-B loop markers
- Slim top bar: title, always on top, minimize, maximize, fullscreen, close
- Right-click menu, start screen with *Continue watching*, resume prompt
- Tools panel in sections, with breadcrumbs, back navigation and smooth transitions
- Rebindable shortcuts (keyboard and extra mouse buttons) with conflict swap
- Themes: Neutral, Amber, Anime, Blue

**Watching series**
- Up next card with countdown, auto-next, *Skip Opening* (chapter based)
- Sleep timer, per-series audio/subtitle memory, second subtitle on top
- Subtitle style, sync delays, night mode audio, picture adjustments

## Install

1. Download this repository (Code > Download ZIP) and unzip it.
2. Double-click **`Install.bat`**.

If mpv is missing, the installer gets it through winget. An existing mpv config is
moved to `mpv-backup-<date>` first, so nothing is lost. Start mpv from the new
*mpv* shortcut on the Desktop or in the Start menu.

Windows SmartScreen may warn about the `.bat` file: choose *More info > Run anyway*.

## Use

| Action | How |
| --- | --- |
| Show controls | Move the mouse |
| Menu | Right-click |
| Tools | `...` button in the pill |
| All shortcuts | Press `?` |
| Change a shortcut | Tools > Shortcuts, click an action, press a key |
| Compare with original | Hold `Tab` (double-tap to stay) |

## Uninstall

Double-click **`Uninstall.bat`**. It removes Satori's files, restores your previous
config and removes the shortcuts. mpv itself stays (`winget uninstall shinchiro.mpv`).

## Layout

```
Install.bat / Uninstall.bat   one-click install and removal
files/install.ps1             installer (mpv via winget, backup, copy, shortcuts)
files/uninstall.ps1           uninstaller
files/config/                 everything that lands in the mpv config folder
  mpv.conf, input.conf
  scripts/pill-osc.lua        the interface
  scripts/enhance-toggles.lua picture toggles (F1-F6)
  scripts/thumbfast.lua       seek-bar thumbnails
  shaders/                    upscaling shaders
files/licenses/               third-party licenses
```

## Credits

| Part | Source | License |
| --- | --- | --- |
| mpv | https://mpv.io | GPL-2.0+ / LGPL-2.1+ |
| thumbfast | https://github.com/po5/thumbfast | MPL-2.0 |
| FSRCNNX shaders | https://github.com/igv/FSRCNN-TensorFlow | LGPL-3.0 |
| ArtCNN shaders | https://github.com/Artoriuz/ArtCNN | MIT |
| KrigBilateral | by Shiandow | LGPL-3.0 |

Everything else: MIT, see [LICENSE](LICENSE).
