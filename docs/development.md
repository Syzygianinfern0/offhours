# Developing Offhours

- `swift build` builds a debug binary; `scripts/build.sh` builds the signed app bundle into `build/`.
- `Offhours --render <dir>` draws every screen offscreen to PNG files and exits. `--render-themes <dir>` does the same for each color theme.
- `Offhours --preview-banner [seconds]` shows the real draggable heads-up banner without touching any state.
- `Offhours --simulate` (what `scripts/simulate.sh` runs) uses fast time and a separate data folder.

Don't run the plain binary or `scripts/install.sh` while testing a change: the real app takes over the screen, and launchd keeps restarting the installed copy.

The screenshots in the README and docs come from `--render`, cropped to the card.

## Releasing

1. Bump `CFBundleShortVersionString` (and `CFBundleVersion`) in `Resources/Info.plist` and commit.
2. Run `scripts/package.sh`. It builds a universal app from the last commit (not your working tree) and writes `dist/Offhours.zip` and `dist/Offhours.zip.sha256`.
3. Tag and publish: `gh release create v<version> dist/Offhours.zip dist/Offhours.zip.sha256 --title "Offhours <version>" --notes "..."`.

Keep the asset names as they are: `scripts/get.sh` downloads `releases/latest/download/Offhours.zip` and checks it against the `.sha256` file. The app is ad-hoc signed and not notarized, so `install.sh` removes the quarantine flag from the installed copy; otherwise Gatekeeper would stop it when launchd starts it.
