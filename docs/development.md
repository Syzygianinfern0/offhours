# Developing Offhours

- `swift build` builds a debug binary; `scripts/build.sh` builds the signed app bundle into `build/`.
- `Offhours --render <dir>` draws every screen offscreen to PNG files and exits. `--render-themes <dir>` does the same for each color theme.
- `Offhours --preview-banner [seconds]` shows the real draggable heads-up banner without touching any state.
- `Offhours --simulate` (what `scripts/simulate.sh` runs) uses fast time and a separate data folder.

Don't run the plain binary or `scripts/install.sh` while testing a change: the real app takes over the screen, and launchd keeps restarting the installed copy.

The screenshots in the README and docs come from `--render`, cropped to the card.
