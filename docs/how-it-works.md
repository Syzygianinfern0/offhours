# How Offhours works

Offhours only acts outside work hours and only on your home network. Work hours default to weekdays 8:30 AM to 4:30 PM; weekends are off-hours all day. If you're home at 4:30 PM, you get a heads-up at 4:28 and the gate at 4:30.

## A sitting

A sitting is one stretch at the laptop. It ends when the lid is closed, the screen is locked, or the Mac sleeps for 10 minutes or more. Everything below that counts extensions resets when a sitting ends.

1. Gate. Opening or unlocking the laptop puts up a full-screen prompt: *What are you here to do?* and *For how long?* The Start button waits 15 seconds.
2. Session. A countdown sits in the menu bar. Two minutes before the end, a small banner appears in the top-right corner. You can drag it by the ✥ handle: dropped near a screen edge it sticks to that edge, and further in it stays where you leave it. Each new banner starts in the top-right again.
3. Check-in. When time runs out, a full-screen check-in offers *Done. Sleep the laptop* or *I need more time*. *I need more time* first asks *Sure you need more?* and lists how many times you've extended this sitting and what you said each extension was for.
4. Escalation. Each extension in the same sitting costs more:

   | Segment in this sitting | Pause before the form | Longest you can pick |
   |---|---|---|
   | 1st (opening the laptop) | none | 3 hr |
   | 2nd (1st extension) | none | 30 min |
   | 3rd | 2 min | 15 min |
   | 4th | 3 min | 10 min |
   | 5th and later | 5 min | 10 min |

   The break that ends a sitting is never shorter than three times the pause you'd owe, so sleeping the screen through a pause never beats waiting it out. A short absence doesn't end the sitting, but the Start button makes you wait again.

<img src="images/headsup.png" width="380" alt="Heads-up banner: 2m left">

## Black and white

The moment you press *I need more time*, the whole screen turns black and white (the macOS Grayscale color filter) for the rest of the sitting. Color comes back when the sitting ends, when work hours start, or when you press *Bring back color* in the menu-bar menu or the Offhours window. That press is logged. If you had turned on grayscale yourself, Offhours leaves it on.

## Handing off to an agent

During a session, *Hand off to my agent* (in the menu bar or the Offhours window) stops your timer and turns the screen off while a coding agent works. The Mac stays awake while any [Harbor](https://github.com/Syzygianinfern0/harbor-app) chat is working, for up to 6 hours (`handoffMaxHours`). Closing the lid still sleeps it.

When you open the laptop, a full-screen card says whether your agent is done, needs you, or is still working. *Pick up where I left off* continues the same session with the time you had left, so only your own minutes count. Five minutes writing a prompt, 20 minutes of agent work and five minutes reviewing uses 10 minutes of your session. If the agent is still working, *Close it again* is free.

Offhours reads agent status from Harbor's `sessions.json` and never writes to it. `Offhours --harbor-status` prints what it sees.

## The ways out, and what they cost

These are deliberately slow, and each use is logged.

- While a prompt is up, the Dock, menu bar and Cmd-Tab are disabled, and the prompt covers every display.
- Force quit doesn't help. launchd restarts the app within seconds and the gate's timers are restored from disk. Each restart is logged.
- *Give me 30 s to wrap up* (on every full-screen prompt) hides the prompt for 30 seconds so you can pause a video or save something, then it comes back and the Start button waits again. A pause (*Take a breath*) stays frozen while you wrap up, so it doesn't get shorter. You get two per prompt; the count resets when you start a session.
- *Urgent* (on the gate and the pause screen) skips the pause. You type *this is genuinely urgent* and a reason. It gives you 20 minutes, twice a day.
- *Pause Offhours* (30 min, 1 hr or 2 hr) takes a 2-minute wait, a typed sentence and a reason.
- Settings take a 60-second wait, a typed sentence and a reason.
- Uninstalling takes a 3-minute wait, a typed sentence and a reason.

## Looking back

*This week…* in the menu shows after-hours time over the last seven days, how much of it came from extensions, and every urgent session, pause, color restore, rule change and force quit.

<img src="images/week.png" width="400" alt="Last 7 days summary">

## Files

Everything lives in `~/Library/Application Support/Offhours/`:

- `config.json` holds the rules. The escalation tables (`cooldownSeconds`, `maxMinutes`) and the wrap-up length and count (`graceSeconds`, `gracePerBlock`) can only be changed here. Values that would make the gate impossible to pass are clamped when the file is read.
- `state.json` holds the current session and timers, which is why force quit doesn't reset anything.
- `log.jsonl` has one line per session and event.

The simulation (`scripts/simulate.sh`) uses its own folder and never touches these.

## Home detection

Home is recognized by your router's MAC address, or by Wi-Fi name if you allow Location (macOS only reveals the Wi-Fi name to apps with Location permission). You confirm the network on first launch and can add more in Settings.

## Known limits

- A full-tunnel VPN can hide the router, which makes it look like you're away from home.
- If the network can't be read for a moment, for example while Wi-Fi reconnects after wake, Offhours keeps the last known answer.

## If something goes wrong

The *Urgent* button is always on the gate. If the app itself misbehaves, open a terminal over SSH or during work hours and run `launchctl bootout gui/$(id -u)/local.offhours`. As a last resort, hold the power button to restart; the gate will appear as usual after login.

## Development

- `swift build` builds a debug binary; `scripts/build.sh` builds the signed app bundle into `build/`.
- `Offhours --render <dir>` draws every screen offscreen to PNG files and exits. `--render-themes <dir>` does the same for each color theme.
- `Offhours --preview-banner [seconds]` shows the real draggable heads-up banner without touching any state.
- `Offhours --simulate` (what `scripts/simulate.sh` runs) uses fast time and a separate data folder.

Don't run the plain binary or `scripts/install.sh` while testing a change: the real app takes over the screen, and launchd keeps restarting the installed copy.
