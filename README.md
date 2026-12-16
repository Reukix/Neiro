<div align="center">

<img src="Assets/AppIcon/neiro-icon-1024.png" width="128" height="128" alt="Neiro App Icon" />

# Neiro

**A native Swift 6 / SwiftUI YouTube Music client for iOS and macOS.**

[![Platform](https://img.shields.io/badge/Platform-iOS%2018%2B%20%7C%20macOS%2015%2B-000000?logo=apple)](https://github.com/Reukix/Neiro)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://swift.org)
[![License: AGPL v3](https://img.shields.io/badge/License-AGPL%20v3-blue.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/Reukix/Neiro?label=Release)](https://github.com/Reukix/Neiro/releases)

**English** · [简体中文](README_CN.md)

</div>

---

## Overview

Neiro is a native Apple-platform client for YouTube Music built with Swift 6 and SwiftUI, backed by a shared pure-Swift engine (**YTMKit**) for InnerTube API browsing, stream resolution, Opus playback, and synchronized lyrics.

- **`ios` branch (default)**: Full iOS / iPadOS app (`NeiroiOS/`) alongside the macOS app and `YTMKit`.
- **`main` branch**: Original macOS baseline (`Sources/Neiro/` + `Sources/YTMKit/`).

---

## Features

### iOS & iPadOS (`NeiroiOS`)

- **Audio & Playback Engine**
  - Dual-deck `AVPlayer` engine with smooth **crossfade** (0–12 s)
  - High-quality **Opus** (via local loopback remuxing server) and **AAC** streaming with 4-tier audio quality selection
  - **5-band Equalizer** with presets and custom gains, **playback speed** (0.5x–2.0x), loudness normalization, sleep timer, radio autoplay, and queue persistence
  - **Offline Downloads** manager and seamless **AirPlay** route switching
- **Interface & Adaptive Layouts**
  - Fluid **`MeshGradient`** ambient Now Playing backdrop unlocked for **120Hz ProMotion**
  - Floating **Liquid Glass** mini-player bar and Dynamic Island merge header
  - **iPhone Landscape 3D Cover Flow** mode with interactive artwork flip
  - **iPad & Foldable / Dual-Pane** adaptive layout with an optional side Live Lyrics & Queue drawer
  - 7 theme accent presets (Apple Music Red default) plus a custom color picker
  - Built-in **English** and **Simplified Chinese** (`zh-Hans`) localization
- **Lyrics, Discovery & Library**
  - Synchronized lyrics (YouTube Music, LRCLIB, Chinese lyrics & translations) with timing offset adjustment, live Dynamic Island / Now Playing lyrics, and **lyric poster sharing**
  - Home with cached mood chips, Explore with Global Charts & Moods/Genres, Search, Library (Playlists, Liked Songs, History, Offline Downloads), Playlist creation/editing, Song Comments, and multi-channel YouTube Music account switching

### macOS (`Sources/Neiro`)

- Native SwiftUI macOS 15+ app with Menu Bar Extra and standalone Mini Player
- Opus / AAC streaming, offline downloads, sleep timer, local queue & history persistence
- Synchronized lyrics, Discord Rich Presence, system notifications, and built-in GitHub Release update checker

---

## Installation

### iOS (Unsigned IPA)

1. Download `Neiro-*-unsigned.ipa` from the [Releases](https://github.com/Reukix/Neiro/releases) page.
2. The IPA is **completely unsigned** (no code signature or provisioning profile). Install and sign it using your preferred tool:
   - **TrollStore** (on supported iOS versions)
   - **SideStore**, **AltStore**, **Sideloadly**, **ESign**, **Feather**, or **LiveContainer**

> Requires **iOS 18.0+** (`arm64`, iPhone & iPad).

### macOS

1. Download from the [Releases](https://github.com/Reukix/Neiro/releases) page:
   - **Apple Silicon (`arm64`)**: `Neiro.zip`
   - **Intel (`x86_64`)**: `Neiro-intel.zip`
2. Unzip and move `Neiro.app` into `/Applications`.
3. Because the release build is ad-hoc signed (not notarized with a paid Apple Developer ID), if macOS Gatekeeper blocks the first launch, clear the quarantine attribute:

```bash
xattr -cr /Applications/Neiro.app
```

> Requires **macOS 15.0+**.

---

## Building from Source

### Requirements

- macOS 15+ with **Xcode 16.2+** (Swift 6)
- iOS 18.0+ SDK for the iOS target

### Build for iOS

Open the Xcode project directly:

```bash
open NeiroiOS/NeiroiOS.xcodeproj
```

Or build an unsigned `.app` / `.ipa` from the command line:

```bash
xcodebuild \
  -project NeiroiOS/NeiroiOS.xcodeproj \
  -scheme NeiroiOS \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build/DerivedData \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  DEVELOPMENT_TEAM="" \
  build

mkdir -p build/ipa/Payload
cp -R build/DerivedData/Build/Products/Release-iphoneos/Neiro.app build/ipa/Payload/
(cd build/ipa && zip -qr -y ../../dist/Neiro-unsigned.ipa Payload)
```

### Build for macOS

```bash
# Build and assemble dist/Neiro.app
./scripts/package.sh

# Or run directly via SwiftPM
swift run Neiro
```

### Run Tests

```bash
swift test
```

---

## Project Structure

```text
Neiro/
├── NeiroiOS/                 # iOS / iPadOS SwiftUI app (Xcode project)
│   └── NeiroiOS/
│       ├── Account/          # YouTube Music auth & Keychain storage
│       ├── App/              # App entry, navigation routes, theming
│       ├── Lyrics/           # Lyrics store, cache, timing offset
│       ├── Playback/         # Dual-deck AVPlayer, 5-band EQ, OpusServer, Downloads
│       ├── Theme/            # Adaptive & dual-pane layout helpers
│       └── Views/            # Home, Explore, Search, Library, Player, Settings
├── Sources/
│   ├── YTMKit/               # Shared Swift 6 YouTube Music API, challenge solver, remuxer & lyrics
│   └── Neiro/                # macOS SwiftUI app
├── Tests/                    # YTMKitTests & NeiroTests
├── Assets/                   # App icons (Light / Dark / Icon Composer)
├── Packaging/                # macOS Info.plist
├── scripts/                  # macOS packaging & linting scripts
└── Package.swift             # Swift Package manifest
```

---

## Third-Party Notices

- `Sources/YTMKit/Resources/ejs/` bundles challenge solver scripts from [yt-dlp/ejs](https://github.com/yt-dlp/ejs) (Unlicense), along with bundled `meriyah` (ISC) and `astring` (MIT). See [Sources/YTMKit/Resources/ejs/README.md](Sources/YTMKit/Resources/ejs/README.md) for details.

---

## Disclaimer

Neiro is an independent, unofficial client and is not affiliated with, endorsed by, or associated with YouTube, YouTube Music, or Google LLC.

---

## License

This project is licensed under the **GNU Affero General Public License v3.0 (AGPL-3.0)** — see the [LICENSE](LICENSE) file for full details.
