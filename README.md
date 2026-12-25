<p align="center">
  <img src="docs/satori-hero.svg" width="100%" alt="Satori: a night scene sharpening from pixels into a clear moon over hills">
</p>

<p align="center">
  A calm, sharp mpv for Windows. Floating controls, neural upscaling,<br>
  and the comforts of a streaming app, in one double-click.
</p>

<p align="center">
  <a href="https://github.com/dark-cyber37/Satori/releases/latest"><img src="https://img.shields.io/github/v/release/dark-cyber37/Satori?style=flat-square&color=F4B860&labelColor=1B1D3A" alt="Latest release"></a>
  <a href="https://github.com/dark-cyber37/Satori/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/dark-cyber37/Satori/ci.yml?branch=main&style=flat-square&label=CI&labelColor=1B1D3A" alt="CI status"></a>
  <img src="https://img.shields.io/badge/Windows-10%20%7C%2011-AEB6E0?style=flat-square&labelColor=1B1D3A" alt="Windows 10 and 11">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-AEB6E0?style=flat-square&labelColor=1B1D3A" alt="MIT license"></a>
</p>

> *satori* (悟り): in Zen, the moment you suddenly see clearly.
> Satori tries to give your videos that moment.

<p align="center">
  <img src="docs/satori-controls.svg" width="100%" alt="Illustration of the Satori controls over a video: a slim top bar, a floating control pill with seek bar, thumbnail preview, volume and playback buttons">
  <br><sub>The controls, drawn in the Amber theme. They fade away when the mouse rests.</sub>
</p>

## What it does

Satori follows an evening of watching, from opening the player to the last episode.

### <img src="docs/moon-1.svg" width="22" alt=""> Before you press play

- mpv opens to a start screen with what you watched last and where you stopped.
- Videos in a folder named *Anime*, *Animation* or *Cartoon* get the anime upscaler.
  Everything else gets the live-action one. `F5` and `F6` switch by hand.
- Choose *Max* quality for a strong GPU, or *Balanced* for laptops.

### <img src="docs/moon-2.svg" width="22" alt=""> While you watch

- Neural shaders sharpen low-resolution video: FSRCNNX for live action,
  ArtCNN for anime, KrigBilateral for colour detail.
- Hold `Tab` to see the original picture, and let go to compare.
- Hover the seek bar for a thumbnail, the chapter name and the time, or right-click
  for the full **Chapters** list.
- Style subtitles (size, position, font, color, outline, background), fix their timing,
  or show a second language at the top.
- Night mode evens out loud scenes and quiet dialogue; switch **Audio output devices**
  (speakers, headphones, HDMI) without leaving mpv.
- Press `,` for the draggable **Settings window** — customize themes, video quality,
  subtitles, shortcuts (including mouse side buttons), and automatic update checks.

<p align="center">
  <img src="docs/satori-compare.png" width="100%" alt="Close-up of a small dragon from the film Sintel: on the left the original picture is soft, on the right Satori shows crisp scales and a sharp eye">
  <br><sub>Same frame, same player. Left: enhancements off (hold <code>Tab</code>). Right: Satori upscaling
  720p to 1080p. The close-up is enlarged 2&times; without smoothing.
  Frame from <a href="https://durian.blender.org">Sintel</a>, &copy; Blender Foundation, CC BY 3.0.</sub>
</p>

### <img src="docs/moon-3.svg" width="22" alt=""> When the episode ends

- *Skip Opening* jumps past the opening on episodes that mark it as a chapter.
- An *Up next* card counts down and plays the next file, on into the next season folder.
- Press `l` for the playlist: every episode in the folder, grouped by season folders,
  or the files you dropped together. It marks what you've watched, shows each length,
  the time left and a preview on hover. Drag to reorder, right-click to play next or
  remove, shuffle or loop.
- The sleep timer pauses after this episode, or after 15 to 90 minutes.
- Your audio and subtitle choice is remembered for the whole series.

## Install

1. Download the latest **`Satori-v*.zip`** from [**Releases**](https://github.com/dark-cyber37/Satori/releases/latest) and unzip it.
2. Double-click **`Install.bat`**.

If mpv is missing, the installer gets it through winget. An existing mpv config is
moved to `mpv-backup-<date>` first, so nothing is lost. Start mpv from the new
*mpv* shortcut on the Desktop or in the Start menu.

Updates can be checked and installed directly from **Settings > About** (`,`).

Windows SmartScreen may warn about the `.bat` file: choose *More info > Run anyway*.

## Use

| Action | How |
| --- | --- |
| Show controls | Move the mouse |
| Menu | Right-click |
| Tools | `...` button in the pill |
| Settings | Press `,`, or Tools > Settings |
| Playlist | Press `l`, or the list button in the pill |
| All shortcuts | Press `?` |
| Change a shortcut | Settings > Shortcuts, click an action, press a key |
| Compare with original | Hold `Tab` (double-tap to stay) |

## Something not working?

Open an [issue](../../issues/new/choose) and include the red lines from mpv's console
(press `` ` `` in mpv). Changes between versions are listed in the [CHANGELOG](CHANGELOG.md),
and planned features are tracked in the [ROADMAP](docs/ROADMAP.md).

## Uninstall

Double-click **`Uninstall.bat`**. It removes Satori's files, restores your previous
config and removes the shortcuts. mpv itself stays (`winget uninstall shinchiro.mpv`).

## Layout

```
Install.bat / Uninstall.bat   one-click install and removal
files/install.ps1             installer (mpv via winget, backup, copy, shortcuts)
files/uninstall.ps1           uninstaller
files/common.ps1              finds mpv.exe (used by both)
files/config/                 everything that lands in the mpv config folder
  mpv.conf, input.conf
  scripts/pill-osc/           the interface (modular Lua script)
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
| Playlist icons (shuffle, repeat, close) | [Material Icons](https://github.com/google/material-design-icons), Google | Apache-2.0 |
| Comparison frame | [Sintel](https://durian.blender.org), Blender Foundation | CC BY 3.0 |

Everything else: MIT, see [LICENSE](LICENSE).
