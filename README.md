<p align="center"><img src="docs/images/icon.png" alt="Offhours icon" width="128"></p>

<h1 align="center">Offhours</h1>

<p align="center">A Mac menu-bar app that makes you say what you opened the laptop for after work, and holds you to it.</p>

---

You open the laptop at 10 PM to reply to one email, and suddenly it's midnight. Offhours steps in whenever you're home. It asks **what you're here to do and for how long**, keeps a countdown in the menu bar, and when time's up it nudges you to close the lid. Asking for more is allowed, but each extra stretch is shorter and the screen goes black and white.

## What you get

Open the laptop after hours and this is the first thing you see:

<p align="center"><img src="docs/images/gate.png" alt="The prompt: What are you here to do? For how long?" width="640"></p>

When the time runs out, a check-in asks whether you're done. The big button sleeps the laptop:

<p align="center"><img src="docs/images/checkin.png" alt="Time's up check-in: Done, sleep the laptop, or I need more time" width="640"></p>

A few other things it does:

- A small banner in the corner warns you two minutes before time's up.
- Extensions get shorter each time in the same sitting, and from the second one on you have to wait before you can type. Closing the lid for 10 minutes resets it all.
- If a coding agent is doing the work, **Hand off to my agent** stops your timer and turns the screen off until the agent is done. Only your own minutes count. Agent status comes from [Harbor](https://github.com/Syzygianinfern0/harbor-app).
- *This week…* in the menu shows how much after-hours time you spent and how much of it came from extensions.
- Quitting doesn't get you out: it comes back within seconds. There's an *Urgent* button for real emergencies.

On workday mornings, sessions are capped at 5 minutes until you've left home, so the laptop can't eat the time you need to get out the door. On a day you work from home, or have one meeting before you leave, *Staying home today…* lets you through, after a wait and a paragraph you have to type out.

Want the same thing on your phone? [Brain Rot Auto](https://github.com/Syzygianinfern0/brainrot-auto) turns an Android phone gray after it's been asleep for a while.

## Quick start

You'll need macOS 14 or later, on Apple Silicon or Intel. Paste this into Terminal to install the latest release:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Syzygianinfern0/offhours/main/scripts/get.sh)
```

It starts at login and asks you to confirm your home network the first time. Prefer to download it yourself? Grab `Offhours.zip` from the [latest release](https://github.com/Syzygianinfern0/offhours/releases/latest), unzip it, and run `./install.sh` inside the folder.

Want to try it before it starts guarding your evenings? Build it from source (you'll need the Xcode command line tools, `xcode-select --install`) and run the sped-up simulation, where a minute takes 6 seconds and it pretends you're home after hours:

```bash
git clone https://github.com/Syzygianinfern0/offhours.git
cd offhours
./scripts/simulate.sh     # try it
./scripts/install.sh      # or build and install it for real
```

If it ever gets in your way, use *Urgent* on the prompt, or run `launchctl bootout gui/$(id -u)/local.offhours` from a terminal. To remove it, run `uninstall.sh` (in the release folder or `scripts/`), which makes you wait 3 minutes first.

## Learn more

- [How it works](docs/how-it-works.md): the full rules, every way out and what it costs, handoff, grayscale, and the files it keeps
- [Development](docs/development.md): building, rendering every screen to PNG, and testing without locking yourself out

## License

MIT, see [LICENSE](LICENSE).
