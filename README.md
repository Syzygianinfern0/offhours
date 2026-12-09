# Offhours

A macOS menu-bar app that makes after-hours laptop use deliberate.

Outside work hours (weekdays 8:30 AM – 4:30 PM; weekends are all off-hours) and only when you're on your home network:

1. **Gate.** Opening or unlocking the laptop puts up a full-screen prompt: *What are you here to do?* and *For how long?* The Start button waits 15 seconds.
2. **Session.** A countdown sits in the menu bar. Two minutes before the end, a small banner appears in the corner. Drag it by the ✥ handle anywhere. Dropped near a screen edge it sticks to that edge; further in, it stays where you drop it. Each new banner starts in the top-right again.
3. **Check-in.** When time runs out, a full-screen check-in offers **Done, sleep the laptop** (the main button) or **I need more time**. *I need more time* first asks *Sure you need more?*, with how many times you've already extended this sitting and what you said you needed the time for each of those times.
4. **Escalation.** Each extension in the same sitting costs more:

   | Segment in this sitting | Pause before the form | Longest you can pick |
   |---|---|---|
   | 1st (opening the laptop) | none | 3 hr |
   | 2nd (1st extension) | none | 30 min |
   | 3rd | 2 min | 15 min |
   | 4th | 3 min | 10 min |
   | 5th and later | 5 min | 10 min |

   Closing the lid, locking, or sleeping for 10+ minutes ends the sitting and resets this. That break is never shorter than 3× the pause you'd owe, so sleeping the screen through a pause never beats waiting it out. A short absence still makes the Start button wait again.
5. **Hand off to an agent.** During a session, *Hand off to my agent* (menu bar or the Offhours window) stops your timer and turns the screen off while a coding agent works. The Mac stays awake while any Harbor chat is working (up to 6 hours, `handoffMaxHours`; closing the lid still sleeps it). When you open the laptop, a full-screen card says whether your agent is done, needs you, or is still working. *Pick up where I left off* continues the same session with the time you had left, so only your own minutes count: 5 min writing a prompt, 20 min of agent work, 5 min reviewing uses 10 min. If it's still working, *Close it again* is free. Agent status is read from Harbor's `sessions.json` (read-only); `Offhours --harbor-status` shows what Offhours sees.
6. **Black and white.** The moment you press *I need more time*, the whole screen turns black and white (macOS's Grayscale filter) for the rest of that sitting. Color comes back when the sitting ends (10+ min away, or work hours start) or when you press **Bring back color** in the menu-bar menu or the Offhours window. That press is logged. Offhours never turns off a grayscale filter you switched on yourself.
7. **Look back.** *This week…* in the menu shows after-hours time, how much of it came from extensions, and every urgent session, pause, rule change and force quit.

If you're home at 4:30 PM, you get a heads-up at 4:28 and the gate at 4:30.

## Friction (on purpose)

- While a prompt is up, the Dock, menu bar, and Cmd-Tab are disabled, and the prompt covers every display.
- **Force quit does nothing useful.** launchd restarts the app within seconds, and the gate's timers are restored from disk. Each restart is logged.
- **Wrap up** (on every full-screen prompt): *Give me 30 s to wrap up* hides the prompt for 30 seconds so you can pause a video or save something, then it comes back on its own (and the Start button waits again). A pause (*Take a breath*) is frozen while you wrap up, so it doesn't get shorter. Twice per prompt; the count resets when you start a session. Logged.
- **Urgent** (on the gate and on the pause screen): skips the pause. You type *this is genuinely urgent* plus a reason. It gives you 20 min, is limited to 2 per day, and is logged.
- **Pause** (30 min / 1 hr / 2 hr): a 2-minute wait, a typed sentence, and a reason. Logged.
- **Settings:** a 60-second wait, a typed sentence, and a reason. Logged.
- **Uninstall:** a 3-minute wait, a typed sentence, and a reason. Logged.

## Install

```bash
./scripts/install.sh      # builds, copies to ~/Applications, starts at login (launchd KeepAlive)
```

On first launch it asks you to confirm your home network. It recognizes your router (no permission needed) and, if you allow Location, your Wi-Fi name too.

## Try it first (safe simulation)

```bash
./scripts/simulate.sh
```

Time runs 10× faster (1 "minute" = 6 s), it pretends you're home after hours, and it uses a separate data folder. The menu bar icon has toggles (*At home*, *Outside work hours*, *Pretend laptop was closed*) and **Quit simulation**. In simulation, "Sleep the laptop" doesn't actually sleep it.

## Uninstall

```bash
./scripts/uninstall.sh
```

## Files

`~/Library/Application Support/Offhours/`
- `config.json`: rules. The escalation tables (`cooldownSeconds`, `maxMinutes`) and the wrap-up length and count (`graceSeconds`, `gracePerBlock`) are only editable here.
- `state.json`: current session and timers (this is why force quit doesn't reset anything).
- `log.jsonl`: one line per session and event.

## Known limits

- Home is detected by router MAC or Wi-Fi name. A full-tunnel VPN can hide the router, which makes it look like you're away from home.
- If the network can't be read for a moment (Wi-Fi reconnecting after wake), the last known answer is kept.

## If something goes wrong

The **Urgent** button is always on the gate. If the app itself misbehaves, open a terminal over SSH or from a work-hours session and run `launchctl bootout gui/$(id -u)/local.offhours`. As a last resort, hold the power button to restart; a gate will then appear as usual after login.

## Dev

`swift build`, then `.build/debug/Offhours --render <dir>` renders every screen to PNG without taking over the display.
