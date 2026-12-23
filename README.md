# Chibby

Chibby is a personal iPhone app for one bike, a 2026 Honda CB650R. It links the bike's colour TFT
dash and handlebar switch to the phone over Bluetooth, replacing Honda RoadSync. The dash shows
Chibby's own pages, and the handlebar switch moves through them and controls Spotify, or whatever
else is playing, through system-wide media commands.

## What it does today

The dash shows a carousel of pages: weather, music, playlists and volume. On the handlebar switch,
up and down move through it and right opens a page. A long press left returns to the carousel from
anywhere, and a long press down plays or pauses on every page.

| Page | Shows | Up / down | Left | Right |
|---|---|---|---|---|
| Weather | place, temperature, sky | volume | back | refresh |
| Music | playlist, title, artist | volume | previous track | next track |
| Playlists | your Spotify playlists | move | back | play |
| Volume | phone volume | volume | back | mute |

- Connects by itself when the ignition is turned on; iOS reconnects in the background.
- Switches the dash to phone mode, so the buttons are passed to the phone.
- The home screen mirrors the dash and has the same buttons to tap. With no bike connected it
  is a preview of the same pages.
- Acts once per press; the dash's auto-repeat while a button is held is ignored.
- Records a ride whenever the bike is connected, from the phone's GPS and barometer: route,
  distance, moving time, speed, climb, stops, curves and estimated lean angle. Rides are kept on
  the phone, listed under Rides, and exported as GPX.
- With Spotify connected (menu, Connect Spotify; needs Premium) the music page shows the track and
  the playlists page lists your playlists. Without it the music page shows playing or paused.
- Weather comes from [Open-Meteo](https://open-meteo.com), asked with the phone's location
  rounded to about 1 km. No account.

## How it works

The dash has a Bluetooth Low Energy unit (it shows up as `HONDA BTU ...`). The phone talks to it
with Honda's own protocol, documented in [docs/PROTOCOL.md](docs/PROTOCOL.md).

1. Pairing: the phone sends a fresh RSA-1024 public key; the dash answers with a random 16-byte
   AES key encrypted to it. The app keeps the key in the iOS Keychain.
2. Validation: on each connection the phone proves it holds the key with one AES-encrypted message.
3. Button setup: the phone registers the button functions it wants (27 small writes).
4. Phone screen: the phone asks the dash to switch to phone mode, in which the buttons are
   passed to the phone instead of the dash's own menus.
5. Pages: the phone draws its pages on the dash as small frames (header, icons, two lines of text).
6. Presses: each press arrives as a single byte (`01` previous, `02` next, `03` back, `04` select)
   and goes to the page on top, which navigates or sends a system media command, the same kind
   Control Center sends.

## Layout

`App/` is the iOS app:

- `Sources/ChibbyApp.swift`: app entry point, menu and device list
- `Sources/HomeView.swift`: home screen with the connection status and the dash mirror
- `Sources/DashMirrorView.swift`: the mirrored dash page and its tappable buttons
- `Sources/DashModel.swift`: the dash engine and the mirror state the home screen draws
- `Sources/SABClient.swift`: CoreBluetooth, auto-connect, handshake, phone screen, buttons
- `Sources/SABProtocol.swift`: UUIDs and button codes
- `Sources/SABCrypto.swift`: RSA to AES key exchange, validation, CRC-16
- `Sources/PhoneMusic.swift`: the player the dash drives: system media commands, Spotify, volume
- `Sources/Spotify.swift`: Spotify sign-in and Web API: what is playing, playlists
- `Sources/SystemVolume.swift`: the phone's volume
- `Sources/PhoneWeather.swift`: location, network and storage for the weather
- `Sources/RideModel.swift`: ride recording from GPS, barometer and battery state
- `Sources/RidesView.swift`: the ride log, a ride's map, stats and speed chart, GPX export
- `Sources/DashSettings.swift`: feature switches and the accent colour theme
- `Tests/main.swift`: crypto self-tests
- `project.yml`, `Config/`, `install-device.sh`: XcodeGen project, signing config, device install

`Core/` is ChibbyCore, a Swift package with everything that does not need Apple frameworks:

- `Projection/`: frames (live screen, menu, pop-up, indicators), icons, the 19 colour slots, receipts
- `Assignment/`: the button and colour registrations and their results
- `Vehicle/`: vehicle information and display capabilities
- `Input/`: button and mode events
- `Session/`: `DashSession`, which keeps one command in flight, matches receipts, asks for the
  phone screen until the dash grants it, repaints on grant and keeps the status bar alive
- `Screens/`: screen presets
- `Cluster/`: `DashEngine`, the dash UI: the carousel, the music and weather pages, pop-ups, and
  the mirror the phone draws
- `Weather/`: the forecast source: Open-Meteo requests, parsing, refresh policy and cache rules
- `Ride/`: the ride recorder, metrics (distance, speed, elevation, stops, curves, lean), the
  on-disk ride store and the GPX, GeoJSON and CSV exports
- `Geo/`: great-circle geometry

It builds and tests on macOS and Linux.

## Build and install

Requires a Mac with Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
cd App
cp Config/Signing.example.xcconfig Config/Signing.xcconfig   # set your Team ID and bundle ID
xcrun devicectl list devices                                  # find the iPhone's identifier
bash install-device.sh <device-id>
```

Tests:

```bash
cd Core && swift test          # protocol, session, dash engine, weather and ride tests, macOS or Linux
cd App && xcrun swiftc -o /tmp/chibby-test Sources/SABCrypto.swift Sources/SABProtocol.swift Tests/main.swift && /tmp/chibby-test   # crypto, on a Mac
```

## Spotify

Track titles and playlists use the Spotify Web API with a Spotify developer app of your own:
create one in the [Spotify developer dashboard](https://developer.spotify.com/dashboard) with the
redirect URI `chibby://spotify-callback` and the Web API enabled, and set its client ID as
`SPOTIFY_CLIENT_ID` in `Config/Base.xcconfig` or `Config/Signing.xcconfig`. Then choose Connect
Spotify in the app's menu.

## First pairing

1. In the dash's Bluetooth menu, delete RoadSync's phone pairing (the dash keeps one phone key at a time).
2. Turn the ignition on, open Chibby, tap the wrench, then Devices, then Scan, and select
   `HONDA BTU ...`. Accept the iOS pairing prompt.
3. Allow location "Always" (Rides shows a button for it), so rides are recorded with the phone
   locked.
4. After that it connects on its own at ignition. Do not force-quit the app: iOS does not
   relaunch a force-quit app.

## Care with the dash

Registering colour slots above 18 once left a dash unable to show the phone screen until it was
re-paired (delete the pairing on the bike, forget `HONDA BTU` in iOS Bluetooth settings, pair
again). ChibbyCore only knows slots 0 to 18. Drawing and custom accent colours are switched in
`Features` (`App/Sources/DashSettings.swift`); custom colours are off. Never write to the
firmware-update (DFU) service.

## Credits and licence

Chibby is built on [ScooterLink](https://github.com/gdorgian/ScooterLink) by gdorgian (MIT, see `LICENSE`). `Core/` is derived from [OpenSAB](https://github.com/subenoeva/OpenSAB) and is licensed GPL-3.0-or-later (see `Core/LICENSE`); the app as a whole is therefore distributed under GPL-3.0-or-later. Not affiliated with or endorsed by Honda.
