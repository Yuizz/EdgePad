# EdgePad

Menu bar app for macOS that assigns actions to the edges and corners of the trackpad.

| Zone | Gestures |
|---|---|
| Edges | slide, tap, double tap, long press |
| Corners | tap, double tap, long press |

Everything is configured from the menu bar panel or the settings window, and stored in
`~/Library/Application Support/EdgePad/config.json`.

## Build

```sh
./scripts/test.sh        # test suite
./scripts/build-app.sh   # build/EdgePad.app
```

Without a certificate the build is signed ad hoc, and macOS asks for the permissions again after each
one. To avoid it, create a self-signed code signing certificate named `Local Code Signing` in Keychain
Access (Certificate Assistant); the build script finds it. `SIGN_IDENTITY` selects a different one.

## Permissions

Accessibility is needed for media keys, keystrokes, and keeping the pointer still. Volume and
brightness work without it.

Screen Recording is optional: the app switcher uses it to show a still image of each window while it
is open. No image is stored. Without it, the switcher shows large icons.

Each app has a lasting place in the switcher, with the most used ones near the middle. Places only change
after four hours without switching apps, and only for apps used clearly more than before. The counts live
in `usage.json`, next to the configuration, and never leave the Mac.

Once a day the app asks GitHub for the latest release and, if it is newer, shows a notice in the menu bar.
Nothing is downloaded or installed, and nothing about the user is sent. It can be turned off in the settings.

Gestures can change per app: a profile stores only what differs from the general configuration, and the
app in front when a gesture starts decides which one is used.

## Design

- `EdgePadCore`: zones, gesture recognition, configuration and dispatch. No hardware access, fully tested.
- `EdgePad`: hardware and interface.

Touches, brightness and haptics use private Apple frameworks (MultitouchSupport, DisplayServices,
CoreBrightness), looked up at run time. The app cannot ship on the Mac App Store, and a macOS update
can break it. Diagnose with:

```sh
build/EdgePad.app/Contents/MacOS/EdgePad --check-hardware
build/EdgePad.app/Contents/MacOS/EdgePad --check-update 0.1.0   # as if this were 0.1.0
build/EdgePad.app/Contents/MacOS/EdgePad --listen 10
build/EdgePad.app/Contents/MacOS/EdgePad --bench   # draws on screen for a few seconds and prints timings
```
