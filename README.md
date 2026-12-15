# Forest

Mechanical keyboard and typewriter sounds for any Mac keyboard, from the menu bar. Open source, so you can check
that it is not a keylogger.

<p>
  <a href="docs/demo.mp4"><img src="docs/images/demo.png" width="330" alt="A keyboard typing in time with Forest's sounds"></a>
  <img src="docs/images/menu.png" width="265" alt="Forest's menu: volume, eight keyboard sounds, and mouse clicks">
</p>

[Hear it in 20 seconds](docs/demo.mp4): four of the sounds, with your volume up.

## What it can and cannot do

Forest needs **Input Monitoring**, the same permission a keylogger would ask for, because it has to know when a
key goes down. That is why it is open source and built so that it could not leak anything even if it wanted to:

- **No network access.** Forest runs in the App Sandbox without the `network.client` entitlement, so macOS
  itself blocks every connection. Check it on any build:

  ```sh
  codesign -d --entitlements - Forest.app
  ```

  You should see `com.apple.security.app-sandbox` and no `com.apple.security.network.*` key.
- **Keycodes only.** The event tap ([InputMonitor.swift](Forest/Input/InputMonitor.swift)) is listen-only: it can't
  change or block input, and it reads which physical key moved, never the character typed. Nothing is stored.
- **Silent in password fields.** While an app holds macOS Secure Input, key events reach no other app.
- **The microphone is never opened.** Auto-mute asks Core Audio whether another process is recording.

## Features

- 8 keyboard sounds and 4 mouse sounds cut from real recordings, several takes each
- Softer release sounds; heavier Space, Return and Delete
- Stereo: left-hand keys on the left, right-hand keys on the right
- Volume, on/off switch and a global shortcut (⌃⌥E by default)
- Auto-mute during calls and recordings, and in apps you choose
- Your own [Mechvibes](https://github.com/hainguyents13/mechvibes) sound packs
- Launch at login

<img src="docs/images/settings.png" width="560" alt="Forest's settings: typing sounds, keyboard shortcut, open at login, and the Input Monitoring permission">

## Build

Requires macOS 15 or later, Xcode 16 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
cp Config/Local.xcconfig.example Config/Local.xcconfig   # then set your team ID
xcodegen generate
open Forest.xcodeproj
```

Without `Local.xcconfig`, builds are signed ad hoc. That works, but macOS treats every rebuild as a new app and
asks for Input Monitoring again.

Run the tests with:

```sh
xcodebuild test -project Forest.xcodeproj -scheme ForestTests -destination 'platform=macOS'
```

## Sound packs

Forest reads the [Mechvibes](https://github.com/hainguyents13/mechvibes) pack format, versions 1 and 2. In Settings,
click **Show Folder** next to "Your own sound packs", put each pack's folder (with its `config.json`) there, and
click **Reload**. Packs that fail to load are listed with the reason.

The built-in packs in `Packs/` are Mechvibes v2 packs too. `tools/build_packs.py` downloads the source recordings
from freesound.org, finds clean keystrokes, cuts the takes and writes the packs and [CREDITS.md](CREDITS.md):

```sh
python3 tools/build_packs.py            # all packs (needs ffmpeg and numpy)
python3 tools/build_packs.py mx-brown   # one pack
```

Each pack has a `Tuning` with calibration knobs, because every recording's room, microphone and typist differ.

## Credits

The sounds come from freesound.org under CC0 and CC BY licences; see [CREDITS.md](CREDITS.md). Forest's code is
under the MIT licence.
