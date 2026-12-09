# Offhours

Offhours is a macOS menu-bar app for people who open the laptop at night "for one thing" and look up two hours later. Outside work hours, and only at home, it asks what you're there to do and for how long. When the time is up, it asks whether you're done.

<img src="docs/images/gate.png" width="720" alt="The gate: What are you here to do? For how long?">

## What it does

When you open or unlock the laptop after work, a full-screen prompt asks *What are you here to do?* and *For how long?*. Start stays disabled for 15 seconds. A countdown then sits in the menu bar, and two minutes before the end a small banner shows up in the corner.

When time runs out, the check-in's main button is *Done. Sleep the laptop*. You can ask for more time, but each extension in the same sitting gets shorter and starts to cost a wait before you can type. The first extension also turns the screen black and white for the rest of the sitting.

<img src="docs/images/checkin.png" width="720" alt="Time's up check-in with Done and I need more time">

If a coding agent is doing the work, *Hand off to my agent* stops your timer and turns the screen off while it runs. When you come back, Offhours shows whether the agent is done, needs you, or is still going, and only your own minutes count against the session. Agent status comes from [Harbor](https://github.com/Syzygianinfern0/harbor-app).

<img src="docs/images/handoff-ready.png" width="720" alt="Handoff return screen: Your agents are done">

*This week…* in the menu shows how much after-hours time you spent, how much of it came from extensions, and every urgent session, pause and rule change.

Work hours default to weekdays 8:30 AM to 4:30 PM, and weekends count as off-hours all day. Away from your home network it stays out of the way.

For your phone there's [Brain Rot Auto](https://github.com/Syzygianinfern0/brainrot-mode), an Android app that turns the screen gray after the phone has slept a while.

[How it works](docs/how-it-works.md) has the full rules: the escalation table, every way out and what it costs, handoff, grayscale, and the files Offhours keeps.

## Install

You need macOS 14 or later and the Xcode command line tools (`xcode-select --install`).

```bash
git clone https://github.com/Syzygianinfern0/offhours.git
cd offhours
./scripts/install.sh
```

This builds the app, copies it to `~/Applications`, and registers it with launchd so it starts at login and comes back if it's quit. On first launch it asks you to confirm your home network. It recognizes your router without any permission, and your Wi-Fi name too if you allow Location.

## Try it first

```bash
./scripts/simulate.sh
```

The simulation runs ten times faster (one minute takes 6 seconds), pretends you're home after hours, and keeps its data in a separate folder. The menu-bar icon has switches for *At home*, *Outside work hours* and *Pretend laptop was closed*, plus *Quit simulation*. "Sleep the laptop" doesn't actually sleep it here.

## Getting out

Every gate has an *Urgent* button: type a reason and you get 20 minutes, twice a day. If the app itself misbehaves, run this from a terminal (over SSH, or during work hours):

```bash
launchctl bootout gui/$(id -u)/local.offhours
```

To remove it for good, run `./scripts/uninstall.sh`. It makes you wait three minutes and type a sentence first, and it keeps your log.

## Development

```bash
swift build
.build/debug/Offhours --render /tmp/offhours-screens   # every screen as a PNG, nothing shown on the display
```

The screenshots in this README come from `--render`. See [docs/how-it-works.md](docs/how-it-works.md#development) for the other developer flags.

## License

MIT, see [LICENSE](LICENSE).
