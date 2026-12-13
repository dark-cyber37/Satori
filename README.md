<p align="center">
  <img src="docs/satori-hero.svg" width="100%" alt="Satori: a night scene sharpening from pixels into a clear moon over hills">
</p>

<p align="center">
  A calm, sharp mpv for Windows. Floating controls, neural upscaling,<br>
  and the comforts of a streaming app, in one double-click.
</p>

<p align="center">
  <a href="#install"><img src="https://img.shields.io/badge/install-one%20click-F4B860?style=flat-square&labelColor=1B1D3A" alt="Install: one click"></a>
  <img src="https://img.shields.io/badge/Windows-10%20%7C%2011-AEB6E0?style=flat-square&labelColor=1B1D3A" alt="Windows 10 and 11">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-AEB6E0?style=flat-square&labelColor=1B1D3A" alt="MIT license"></a>
</p>

> *satori* (悟り): in Zen, the moment you suddenly see clearly.
> Satori tries to give your videos that moment.

<p align="center">
  <img src="docs/satori-controls.svg" width="100%" alt="Illustration of the Satori controls over a video: a slim top bar, a floating control pill with seek bar, thumbnail preview, volume and playback buttons">
  <br><sub>The controls, drawn in the Amber theme. They fade away when the mouse rests.</sub>
</p>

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
