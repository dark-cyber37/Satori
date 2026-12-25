# Contributing to Satori

Thanks for taking an interest in improving Satori.

## Development setup

1. Clone the repository and open it on Windows 10/11 with mpv (`0.38+`) installed.
2. Edit files under `files/` (do not edit your installed mpv config directly).
3. Run the local validation check before committing:
   ```powershell
   .\scripts\build-release.ps1 -CheckOnly
   ```
   This validates PowerShell syntax, required assets/shaders/licenses, and loads all Lua scripts in headless `mpv`.
4. Test your changes in mpv by running `.\files\install.ps1` (updates your local mpv config in place).

## Guidelines

- Keep `files/config/scripts/pill-osc/` modular — put new features in focused modules rather than growing `main.lua`.
- Keep top-level `local` declarations well below LuaJIT's 200-local limit per file.
- Keep user-facing controls calm, minimal, and consistent with all four themes.
- Open an issue first for larger UX changes so we can align on the design.
