# End4Mac

A self-contained macOS desktop shell written in Swift (AppKit + SwiftUI): it replaces the system menu bar with its own transparent bar and adds StableBar-style popups, freely positionable desktop widgets and a per-app sound mixer. No third-party bar app is required.

![platform](https://img.shields.io/badge/platform-macOS%2014%2B-blue)

## Features

- **Own top bar** – battery capsule, volume, microphone, Wi‑Fi, Bluetooth, notifications, dotted leaders, Desktop/Workspace, live weather, 25-minute Focus timer (five 5-minute blocks), date, input source, settings gear and now-playing pill flush with the right edge.
- **Every bar item can be moved between fixed, numbered spots** – right-click the gear → *Arrange Bar Items…* (or Settings → Bar → *Arrange bar items*). Each item wears its spot number; drag it and it snaps to the nearest numbered spot and swaps places with the item there. Nothing floats freely — the spots are pre-determined and the right-most one keeps the media pill flush with the screen edge. The arrangement persists, and *Reset bar arrangement* restores the default numbering. While arranging, the gear becomes a ✓ button that finishes.
- **Free-form desktop widgets** – User Card, World Clock, Image Converter, Clock, Media, Weather, CPU, RAM and Battery are each their own movable card. With **Free mode** on (Settings → Bar → *Lock widget positions* off) press and hold anywhere on a card and drag it — no grip or handle to find; buttons on the card still click normally. Lock positions when you like the layout. *Reset widget positions* restores the defaults. Positions persist across launches and screen sizes.
- **Popups** – Sound, Quick toggles, Battery, Clock, Media, Weather and Notifications popups styled after StableBar's `end4mac` theme (flat `#1d1d1f` surface, hairline border, 18pt corners).
- **Sound › Apps mixer** – per-app volume for every app that plays sound: icon, name, boost badge, white slider (past the 100% detent up to 300% boost with a soft limiter), percent label, mute and an open/launch button. Use **+ Add App** in the popup (or Settings → Sound → *Add app*) to pin running apps or choose any app from Applications. Right-click a row to remove a pinned app, reset it to macOS volume or choose its output device.
- **Workspaces (macOS Spaces)** – the bar's *Desktop / Workspace N* always shows the active Space. Click it for the **Workspaces** popup: every Desktop is listed as a numbered workspace with the apps and windows open on it; click one to switch instantly (SkyLight's own Space switch, falling back to the *Switch to Desktop N* shortcut and then Mission Control). Right-click the bar item for a quick Workspace 1…N list, or use *Mission Control* in the popup to add, remove or reorder Desktops.
- **Live, adaptive data** – battery, volume/mute, microphone, Wi‑Fi, Bluetooth, Spaces/workspaces, weather (CoreLocation with an IP-based fallback, Open-Meteo, no API key), world clock, media via MediaRemote, CPU/RAM/battery stats, username/hostname/uptime, image converter (PNG by default).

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
- `Sources/End4Mac/UI/Settings/SettingsHubView.swift` – Settings (Bar, Sound, widgets, presets, colours, world clock…).

## Credits

The popup styling and the per-app audio mixer (`AudioMixer.swift`, `AudioDSP.swift`) are adapted from [StableBar](https://github.com/stablebox/StableBar) (MIT License, Copyright (c) 2026 Sebastien Graf and Steve Mendes Reis). See `LICENSE`.
