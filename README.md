# End4Mac

A self-contained macOS desktop shell written in Swift (AppKit + SwiftUI): it replaces the system menu bar with its own transparent bar and adds StableBar-style popups, freely positionable desktop widgets and a per-app sound mixer. No third-party bar app is required.

![platform](https://img.shields.io/badge/platform-macOS%2014%2B-blue)

## Features

- **Own top bar** – battery capsule, volume, microphone, Wi‑Fi, Bluetooth, notifications, dotted leaders, Desktop/Workspace, live weather, the customizable shortcut strip (numbered Pomodoro blocks 1–5 by default), date, input source, dotted leader and now-playing pill flush with the right edge. There is no settings gear in the bar: right-click the bar for Arrange mode, widget lock, resets and End4Mac Settings. The bar and desktop widgets stay on regular Desktops and never float over full-screen apps.
- **Every bar item can be moved between fixed, numbered spots** – right-click the bar → *Arrange Bar Items…* (or Settings → Bar → *Arrange bar items*). Each item wears its spot number; drag it and it snaps to the nearest numbered spot and swaps places with the item there. Nothing floats freely — the spots are pre-determined and the right-most one keeps the media pill flush with the screen edge. The arrangement persists, and *Reset bar arrangement* restores the default numbering. While arranging, right-click the bar → *Finish Arranging* (or press *Done arranging* in Settings) ends it.
- **Free-form desktop widgets** – User Card, World Clock, Image Converter, Clock, Media, Weather, CPU, RAM and Battery are each their own movable card. With **Free mode** on (Settings → Bar → *Lock widget positions* off) press and hold anywhere on a card and drag it — no grip or handle to find; buttons on the card still click normally. Lock positions when you like the layout. *Reset widget positions* restores the defaults. Positions persist across launches and screen sizes.
- **Popups** – Sound, Quick toggles, Battery, Clock, Media, Weather and Notifications popups styled after StableBar's `end4mac` theme (flat `#1d1d1f` surface, hairline border, 18pt corners). The Media popup shows the real track title, artist, artwork, live progress and playback controls, with StableBar's bouncing equalizer bars beside the title. In the bar itself, the dotted leader right before the media pill turns its dots into bouncing volume bars while audio plays, and goes back to the reference frame's plain dots when nothing plays; the media pill keeps its reference music-note/pause circle.
- **Wallpaper & Colors (actually functional, and persisted)** – Settings → Quick. The palette swatches and scheme buttons show the real colors each scheme builds from the seed: **Auto**, **Content**, **Expressive**, **Fidelity**, **Fruit Salad**, **Monochrome**, **Neutral**, **Rainbow** and **Tonal Spot** each bend the accent hues and tint the surfaces differently, restyling the Settings window, floating Dock, widgets, menus and toasts live. **Light / Dark** switches the appearance. **Automatic** follows the macOS Light/Dark appearance and takes the accent color from the actual desktop wallpaper (re-extracted when the wallpaper changes); picking Light/Dark by hand leaves Automatic. **Transparency** toggles the glass blur behind Settings, the Dock, widgets (non-image cards), menus and toasts — off makes them solid. The eyedropper button picks a new wallpaper, sets it on the desktop and adopts its dominant color. Wallpaper, seed, scheme, appearance, transparency and Automatic all survive relaunch. (StableBar itself offers Automatic / Wallpaper / Light / Dark plus its theme gallery; the Material scheme names are End4Mac's own extension.)
- **Sound › Apps mixer** – per-app volume for every app that plays sound: icon, name, boost badge, white slider (past the 100% detent up to 300% boost with a soft limiter), percent label, mute and an open/launch button. Use **+ Add App** in the popup (or Settings → Sound → *Add app*) to pin running apps or choose any app from Applications. Right-click a row to remove a pinned app, reset it to macOS volume or choose its output device.
- **Customizable bar shortcuts (the middle strip)** – between weather and date sits a shortcut strip that defaults to the numbered **Pomodoro** blocks 1–5 (the lit block with a cut-out number, just like the reference frame; click starts/pauses, right-click resets). Put your own things there: add apps and their real icons show in the bar with a Dock-like running dot underneath while they are running. Clicking an app shortcut behaves like clicking its Dock icon — it opens the app, or brings the running app to the front with all its windows and switches to the Desktop/Space those windows live on, retrying and switching Spaces itself if the first activation is ignored. The right-click menu offers Open, Bring to Front, Quit, Remove. Built-in shortcuts: Pomodoro, Media play/pause, Lock Screen, Mission Control and End4Mac Settings. Right-click any shortcut (or the strip) in the bar to add or remove one, or use **Settings → Bar → Bar Shortcuts** to add apps, add shortcuts, reorder them with the arrows, remove them or reset to Pomodoro. Up to 10 shortcuts persist across launches, and the strip re-centres as it grows. **Desktop / Workspace N** still opens Mission Control on click.
- **Live, adaptive data** – battery, volume/mute, microphone, Wi‑Fi, Bluetooth, Spaces, weather (CoreLocation with an IP-based fallback, Open-Meteo, no API key), world clock, now playing, CPU/RAM/battery stats, username/hostname/uptime, image converter (PNG by default). Now playing is read from MediaRemote the way StableBar does it on macOS 15.4+: a small helper library (`Resources/NowPlaying/`) is loaded into `/usr/bin/perl`, one of Apple's own binaries, because MediaRemote refuses to answer other apps. A single persistent perl helper watches for changes and prints the real title, artist, album, artwork, elapsed/duration, playing state and which app is playing, so Safari, Search, Music, Spotify and every other player show their actual track in the pill, the Media popup and the Sound popup — and play/pause, previous/next and ±15 s work through the same helper. WebKit and Chromium helper processes are attributed to their owning app (Safari, Search…), like the Sound mixer's Apps card does. If MediaRemote has no title at all, the media pill falls back to CoreAudio's real "is outputting sound" state, so Safari — or any other regular app that keeps playing for more than a moment, such as Search, a game or a call — still shows in the pill instead of "No media"; short UI sounds (keyboard clicks, alerts) never show up.

## Build

Requires macOS 14+ and Xcode command line tools (Swift 6).

```bash
cd End4Mac
swift build -c release   # builds the release binary
./build_app.sh           # builds release and bundles .build/release/End4Mac.app
```

Run the app (it lives in the menu bar / desktop, no Dock icon):

```bash
open .build/release/End4Mac.app
```

Permissions: weather asks for Location once (falls back to IP); changing an app's sound asks for **System Audio Recording** (System Settings → Privacy & Security → Screen & System Audio Recording). End4Mac records nothing.

## Where things live

- `Sources/End4Mac/UI/Bar/TopBarView.swift` – the bar and its Arrange mode.
- `Sources/End4Mac/UI/Bar/BarPopoverViews.swift` – all popups, including the Sound › Apps mixer card.
- `Sources/End4Mac/UI/Widgets/DesktopWidgetsView.swift` – desktop widget cards.
- `Sources/End4Mac/Core/ShellWindowManager.swift` – one borderless panel per widget, bar panel, settings window.
- `Sources/End4Mac/Core/AudioMixer.swift`, `AudioDSP.swift` – CoreAudio process taps and per-app gain/boost DSP.
- `Sources/End4Mac/Core/NowPlayingHelper.swift`, `Resources/NowPlaying/` – the perl-loaded MediaRemote helper (`End4MacNowPlaying.m`, `now-playing.pl`) and its Swift bridge. `build_app.sh` compiles the dylib into `Contents/Frameworks` and copies the perl script into `Contents/Resources`.
- `Sources/End4Mac/UI/Settings/SettingsHubView.swift` – Settings (Bar, Sound, widgets, presets, colours, world clock…).

## Credits

The popup styling, the per-app audio mixer (`AudioMixer.swift`, `AudioDSP.swift`), the equalizer bars and the now-playing helper (`Resources/NowPlaying/End4MacNowPlaying.m`, modelled on StableBar's `NowPlayingAdapter`) are adapted from [StableBar](https://github.com/stablebox/StableBar) (MIT License, Copyright (c) 2026 Sebastien Graf and Steve Mendes Reis). See `LICENSE`.
