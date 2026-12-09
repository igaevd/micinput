<p align="center">
  <img src="docs/icon.png" width="112" alt="">
</p>

<h1 align="center">micinput</h1>

<p align="center">
  <b>Your headphones keep hijacking your Mac's microphone.<br>micinput takes it back.</b>
</p>

<p align="center">
  <img src="docs/hero.png" width="650" alt="The micinput window, with a microphone chosen for each output device, and the pop-up it shows when it switches the microphone">
</p>

## The problem

Put on AirPods or any Bluetooth headset and macOS quietly makes *them* your microphone. You sound worse on calls and your music drops to call quality, while a far better mic sits on your desk.

## The fix

Tell micinput once which microphone goes with which device. Whenever macOS switches it, micinput switches it back and tells you with a small pop-up.

- **One rule per device.** AirPods → desk mic. Laptop speakers → built-in mic. Devices are remembered while they're away.
- **Made for docks.** Desk mic unplugged? micinput uses the fallback you chose, or leaves things alone.
- **Safe by default.** It only ever picks a microphone you chose yourself. No rule, no change.
- **Out of the way.** No Dock icon, no menu bar icon. A tiny helper with no UI frameworks keeps the rules: it starts at login and idles at about 3.5 MB of memory and 0% CPU. The settings app only runs while its window or pop-up is on screen.
- **Knows when to stop.** If another app keeps switching the microphone back, micinput pauses, says so in the pop-up, and tries again a few seconds later.
- **Private.** No permissions, no network, no analytics.

## Install

Requires macOS 26 or later.

**Download.** Get the `.dmg` from the [latest release](https://github.com/igaevd/micinput/releases/latest), open it and drag micinput to Applications.

macOS blocks the first launch because the app isn't notarized by Apple. Try to open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**. You only do this once.

**Or build it yourself.** This needs Xcode and skips the approval step:

```bash
git clone https://github.com/igaevd/micinput.git
cd micinput
./build.sh install
```

Then pick a microphone for each device and turn on **Override microphone**. That starts the background helper and adds it to Login Items (macOS may ask you to allow it). Close the window; the helper keeps working. Turning the switch off stops the helper and removes it from Login Items.

## License

[MIT](LICENSE)
