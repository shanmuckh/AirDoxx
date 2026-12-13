<p align="center"><img src="docs/assets/icon.png" width="128" alt="AirDoxx icon"></p>

# AirDoxx

AirDoxx is a native macOS app that mirrors and controls an Android phone, modelled on Apple's iPhone Mirroring. It shows the phone's screen, plays its sound, forwards its notifications and shares its clipboard. You control the phone with your Mac's keyboard and trackpad, and it works wirelessly after a one-time setup.

**Website and setup guide:** https://shanmuckh.github.io/AirDoxx/

## Download

**[⬇ Download AirDoxx 2.0 for Mac](https://shanmuckh.github.io/AirDoxx/download/AirDoxx.dmg)**. The same file is attached to the [latest release](https://github.com/shanmuckh/AirDoxx/releases/latest).

The app is universal (Apple silicon and Intel) and needs macOS 14 Sonoma or later.

1. Open `AirDoxx.dmg`. A window shows AirDoxx, an arrow and your Applications folder. Drag AirDoxx in. You can also just open AirDoxx and it offers to move itself.
2. **First launch only:** AirDoxx isn't notarized by Apple yet. If macOS says it can't verify AirDoxx, click **Done**, then **System Settings › Privacy & Security › Open Anyway**.
3. Follow the welcome screen. It asks for the Mac permissions and pairs your phone.

### What's new in 2.0
- **Rotate goes landscape in any app,** including YouTube's portrait-locked watch page. Your rotation settings are restored afterwards.
- **Smoother, calmer motion:**
  - native window open and close
  - the connecting screen dissolves into the live phone
  - gentler page, toolbar and toast animations
- **Installing:**
  - a styled installer window with drag-to-Applications
  - the app offers to move itself into Applications if you open it from somewhere else
- **Pairing problems are explained:**
  - if the phone rejects this Mac, AirDoxx opens QR pairing by itself
  - if Wireless debugging is off, it tells you to turn it back on
- **New website:** black and white, and Download now downloads the DMG straight from the site.

The previous version is kept on the [`v1` branch](https://github.com/shanmuckh/AirDoxx/tree/v1).

## Features

### Window and display
- Phone-shaped window with a hover toolbar:
  - **Disconnect** (⏻): disconnect, or disconnect permanently to make AirDoxx forget the phone
  - **Screens**: show on both screens, or on the Mac only with the phone's display off
  - **Rotate**: the phone turns 90° in place
  - **Back**, **Home**, **App Switcher**
- 60 fps hardware-decoded video, and phone audio on the Mac (Android 11+).

### Connection
- **Pair once, then wireless:**
  - Plug in once, or scan a QR code from *Wireless debugging › Pair device with QR code*.
  - After that, AirDoxx finds the phone on your Wi-Fi by itself, with no pairing again.

### Phone to Mac
- **Notifications:** phone notifications appear as Mac notifications. Click one to open that app on the phone.
- **Reply from the Mac:** messages that can be answered on the phone get a **Reply** button. The text goes through the app's own reply action, and AirDoxx never saves it.
- **Universal Clipboard:** copy on one device and paste on the other, automatically, in both directions.

### Input and Mac keys
- **Gestures:**
  - Click, double-tap, long-press and drag.
  - Two-finger swipes, with Back and Home from the edges.
  - Pinch, and the full keyboard.
- **Mac keys go to the phone:**
  - volume, brightness and media keys
  - F3 for the app switcher
  - F4 for search: the open app's search box if it has one, otherwise the phone's search
  - F5 for the voice assistant
  - ⌥⌘D for Do Not Disturb

### Trackpad edge controls for the Mac
While AirDoxx runs, the volume and brightness keys control the phone, so the trackpad edges control the Mac:
- **Right edge:** click and slide up or down to change the Mac's volume.
- **Left edge:** click and slide up or down to change the Mac's brightness.

Each step uses the native macOS indicator and gives a haptic tick, and the pointer stays put while you slide. Hold ⇧⌥ for quarter steps. Turn this on or off under View › Trackpad Edge Controls for Mac.

### Smart screen handling
- When the phone locks, its own screen turns on for the fingerprint sensor, and you can also type the PIN from the Mac.
- Protected screens (GPay, banking) show a "Continue on your phone" notice.

### Extras
- Drag a file onto the phone to save it to Downloads, or drag an APK to install it.
- ⇧⌘S saves a screenshot to the Desktop.

### Mac-style UI
- An iPhone-Mirroring-style welcome and setup flow with frosted-glass styling.
- The Mac permissions are requested from inside the app.

## Phone setup (one time)
1. Settings › About phone › tap **Build number** 7 times.
2. Settings › Developer options › turn on **USB debugging**.
   - On Xiaomi / HyperOS, also turn on **USB debugging (Security settings)**.
3. Plug the phone in and tap **Allow**, or use **Wireless debugging › Pair device with QR code** (Android 11+).

Developer options are required. AirDoxx controls the phone through Android's debugging interface (adb), and nothing is installed on the phone.

## Build from source
```bash
brew install --cask android-platform-tools
```
```bash
brew install scrcpy
```
```bash
./scripts/build_app.sh --install
```
The Reply button also needs a JDK and the Android SDK when building. Without them the app builds without it.

This builds AirDoxx and installs it in **/Applications**, so it shows up in Finder, Launchpad and Spotlight. The script copies `adb` and the scrcpy server into the app bundle.

To build the release DMG instead, run `./scripts/build_app.sh --release`. It produces a universal app, `build/AirDoxx.dmg` and a SHA-256 checksum, and copies the DMG to `docs/download/` for the website. If `dmgbuild` is installed (`pip install dmgbuild`), the DMG gets the styled drag-to-Applications window.

The app is signed with a self-signed identity kept in `.signing/`, a project-local keychain. This folder is git-ignored. Because the identity stays the same, the Mac permissions survive rebuilds.

## Website
The website lives in `docs/` and is plain HTML, CSS and JavaScript. To publish it with GitHub Pages:
1. Open **Settings › Pages** in the repository.
2. Set **Source** to *Deploy from a branch*.
3. Set **Branch** to `main` and the folder to `/docs`.

## Known limitations
- **Banking and payment apps:** their protected screens can't be mirrored, because Android blocks screen capture of them by design.
- **After a phone reboot:** turn Wireless debugging back on (or plug in once). Android switches it off when the phone restarts.

## How it works
AirDoxx copies the open-source [scrcpy](https://github.com/Genymobile/scrcpy) server (Apache-2.0) to the phone and starts it there. It then talks to the server over an `adb forward` tunnel using scrcpy's v5.0.1 wire protocol.

For replies it starts a second small helper the same way (`PhoneHelper/`). It isn't installed, and it ends and deletes itself when AirDoxx disconnects.

The protocol client, video and audio pipeline, input, notification bridge, clipboard and UI are all written in Swift.

Code layout:
- `Sources/AirDoxx/Protocol`: the wire format
- `Device`: adb, sessions, pairing, notifications, search and secure-screen detection
- `Media`: video and audio
- `Input`: Mac keys and Now Playing
- `UI`: windows and views
- `App`: app state and menus
