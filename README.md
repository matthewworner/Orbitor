# Nature's Calm vs. Humanity's Noise

![Sunrise over Earth through a band of satellites and debris](docs/screenshots/sunrise.jpg)

A macOS screensaver that sets the calm of the solar system against the swarm we have put around
Earth. It draws **every catalogued object still in orbit, about 34,400 of them**, around a
real-time, sunlit Earth, with the Sun and the planets where they really are in the sky.

- **18,483** fly their published orbits (CelesTrak, refreshed every couple of hours).
- **15,925** more have no public orbit, so they are placed from the catalogue at their real
  altitude and tilt, with their position along the orbit estimated. The screen says so.
- **Debris now outnumbers working satellites**: 17,463 dead satellites, rocket bodies and
  fragments against 16,945 working craft.
- Not shown: the ~1.2 million fragments of 1 to 10 cm that are too small to track (ESA estimate).

| | |
|:---:|:---:|
| ![Night side of Earth inside the swarm, 34,408 objects](docs/screenshots/night-side.jpg) | ![Jupiter and Mars rising over the swarm](docs/screenshots/jupiter-mars.jpg) |

## Install

**Needs macOS 13 or later.** Apple silicon recommended; Intel Macs with Metal work too.

1. Download **`NatureVsNoise.saver.zip`** from the
   [latest release](https://github.com/matthewworner/Orbitor/releases/latest).
2. Open the zip and **double-click `NatureVsNoise.saver`**. When macOS asks, choose
   **Install for this user only**.
3. System Settings → **Screen Saver** opens. Pick **Nature vs Noise** (third-party screensavers
   are listed under *Other*, at the end of the list) and click **Preview** to watch it right away.

The release is signed with a Developer ID and notarised by Apple, so it opens without warnings.
The first time it runs it downloads the current orbits from CelesTrak, a few MB. With no internet
it uses the full catalogue snapshot bundled inside.

**Update:** install the new release the same way and choose **Replace**. If the old version
keeps showing, run `killall legacyScreenSaver` in Terminal (or log out and back in): macOS keeps
the previous copy loaded until its screensaver host restarts.

**Remove:** System Settings → Screen Saver, Control-click the Nature vs Noise thumbnail →
**Delete "Nature vs Noise"**. Or delete `~/Library/Screen Savers/NatureVsNoise.saver`.

### Build from source

You need Xcode 16 or later and an Apple ID; a free one is enough. macOS 26.5 and later refuse to
load screensavers that are not signed with a real certificate, so sign the build with your own:

1. Xcode → Settings → **Accounts** → add your Apple ID. Xcode creates an *Apple Development*
   certificate for you.
2. Build, sign, install, and restart the screensaver host:

```bash
git clone https://github.com/matthewworner/Orbitor.git
cd Orbitor/NatureVsNoise
xcodebuild -project NatureVsNoise.xcodeproj -target NatureVsNoise -configuration Release build \
  SYMROOT="$PWD/build" CODE_SIGNING_ALLOWED=NO
codesign --force --deep --options runtime --sign "Apple Development" build/Release/NatureVsNoise.saver
ditto build/Release/NatureVsNoise.saver ~/Library/Screen\ Savers/NatureVsNoise.saver
killall legacyScreenSaver 2>/dev/null; true
```

If `codesign` says the identity is ambiguous, you have more than one Apple Development
certificate: use the full name from `security find-identity -v -p codesigning`, for example
`--sign "Apple Development: Your Name (ABC123XYZ9)"`. A build signed this way runs on your own Mac.
Sharing it with other people needs a Developer ID and notarisation; see
[DEPLOYMENT.md](NatureVsNoise/DEPLOYMENT.md).

## What you are looking at

- **Real sky, real time**: the scene starts at the actual date and time. Earth is turned to true
  sidereal time, the Sun is at its real position and the day/night line is where it really is.
  Then the clock runs 100× faster
- **Every object on the GPU**: each object is one vertex. A Metal shader solves Kepler's equation
  for every vertex every frame (published mean elements plus J2 drift), with a short fading trail
  for direction and speed. All 34,400 cost about 30% of one CPU core. Objects in Earth's shadow dim
- **The planets, where they really are**: all seven, at their true bearings from JPL mean elements,
  each lit from its own Sun direction (a crescent Venus is a crescent) with its real pole, so
  Saturn's rings open and close as they really do
- **Photoreal Earth**: 8K day map, city lights only on the night side, sun glint only on water,
  sunlit clouds, and an atmosphere that turns orange along the terminator
- **Cinematic camera**: five composed shots cross-faded in a loop of about 4 minutes: dusk, sunrise
  through the swarm, a planet rising over the limb (a different one each loop), over the pole, and
  a pull-back to the geostationary ring
- **Astra mission-control HUD**: live UTC clock, total / active / debris / approximate counts,
  classification legend (ISS, Starlink, notable, working, debris), a ticker of facts, and a footer
  line that states exactly what is shown (see [docs/ASTRA_HUD.md](docs/ASTRA_HUD.md))

## For developers

> **New here?** Read [`CLAUDE.md`](CLAUDE.md) for the repo map and [`docs/README.md`](docs/README.md)
> for the full documentation index. Current state lives in [`STATUS.md`](STATUS.md); open work in
> [`TASKS.md`](TASKS.md).
>
> **This repo holds three projects.** Only **`NatureVsNoise/`** is the canonical, shipping
> screensaver. `NatureVsNoise-Cinematic/` ("Cosmic Kubrick") is a separate experiment and
> `MinimalTest/` is a debug stub. Don't build those unless asked.

**See it without System Settings:** `scripts/preview/preview.sh <outDir> [seconds] [every]` builds
a copy, runs it in an invisible window and writes PNG frames.

### Running the tests

```bash
cd NatureVsNoise
swift test
```

The Foundation-only surface (orbital maths, planet ephemeris, TLE and catalogue parsing, satellite
classification, the shared download slot, FeatureFlags) is exposed as a SwiftPM library: 35 / 35
pass. SwiftPM can't compile the AppKit / ScreenSaver surface, so SceneKit and Metal paths are checked
with the preview harness above.

### Releasing

Developer ID signing, notarisation and the release zip: [DEPLOYMENT.md](NatureVsNoise/DEPLOYMENT.md).

## Project Structure

```
NatureVsNoise/
├── NatureVsNoise.xcodeproj
├── Package.swift                 # SwiftPM manifest for `swift test`
├── 8K/                           # Textures + TLE data
│   ├── earth_8k_day.jpg          # Planet textures
│   ├── jupiter_8k.jpg
│   ├── ... (14 total textures)
│   ├── tle_snapshot.json          # Full catalogue snapshot (offline floor)
│   └── active_satellites.tle      # Last-resort fallback (14 satellites)
├── NatureVsNoise/
│   ├── Info.plist                # Bundle config (NSPrincipalClass)
│   ├── Resources/
│   │   ├── Audio/                # Ambient + Saturn audio (ambient_solar_wind.mp3, planet_saturn.wav)
│   │   ├── Data/                 # Educational facts, satellite database
│   │   ├── Models/               # 3D satellite models (.scn)
│   │   └── thumbnail.png         # Preview image
│   └── Sources/
│       ├── NatureVsNoiseView.swift    # Main ScreenSaverView
│       ├── FeatureFlags.swift         # User settings
│       ├── Planets/PlanetFactory.swift  # the planets at their real bearings + texture filtering
│       ├── Satellites/
│       │   ├── SGP4Propagator.swift   # SGP4 (tested; not in the render path)
│       │   ├── SatelliteManager.swift  # TLE data, census, Astro (sun/GMST), KeplerOrbit
│       │   ├── SatelliteRenderer.swift         # GPU swarm: one point cloud, Kepler in a shader
│       │   ├── SatelliteClassification.swift  # ISS / Starlink / notable / debris
│       │   └── TLEFetcher.swift                # CelesTrak fetch + cache
│       ├── Audio/AudioController.swift
│       └── UI/
│           ├── HUDOverlay.swift      # Mission Control overlay
│           ├── SettingsController.swift
│           ├── Components/          # StatsPanel, InfoCardView, FactOverlay
│           ├── Data/                # EducationalFacts, SatelliteDatabase
│           └── Themes/              # MissionControlTheme
├── NatureVsNoiseTests/           # XCTest files consumed by SwiftPM (not by Xcode)
│   ├── SGP4PropagatorTests.swift
│   ├── FeatureFlagsAndTLETests.swift
│   └── AstroAndCatalogTests.swift
└── DEPLOYMENT.md                 # Code signing instructions
```

## Astra HUD Redesign (2026-06-06)

The overlay UI was redesigned in Google Stitch and re-implemented natively in SpriteKit — glass
panels, bundled JetBrains Mono, telemetry dashboard, classification legend, ambient ticker, and a
boot sequence. Full design reference: [docs/ASTRA_HUD.md](docs/ASTRA_HUD.md). Stitch prompts and base
objects: [docs/STITCH_PROMPTS.md](docs/STITCH_PROMPTS.md), `docs/stitch-base/`.

## Bug Fixes (2026-05-17)

1. **Earth Position** - Satellites orbit at correct Earth-centered position
2. **QualityLevel** - Enum now 0-based (matches UserDefaults)
3. **Bundle.main** - Fixed in SatelliteManager and NatureVsNoiseView
4. **SGP4 Edge Cases** - Guards for circular and parabolic orbits

## Documentation

| File | Description |
|------|-------------|
| [docs/README.md](docs/README.md) | **Documentation index** — map of every doc, grouped |
| [ASTRA_HUD.md](docs/ASTRA_HUD.md) | HUD design reference (tokens, components, fonts) |
| [STITCH_PROMPTS.md](docs/STITCH_PROMPTS.md) | Google Stitch prompts + base objects |
| [TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | Common build/runtime/signing problems and fixes |
| [DEPLOYMENT.md](NatureVsNoise/DEPLOYMENT.md) | Code signing & notarization |
| [CHANGELOG.md](CHANGELOG.md) | Version history |
| [STATUS.md](STATUS.md) | Current project status |
| [TASKS.md](TASKS.md) | Open work |
| [prd.md](prd.md) | Product requirements (original vision) |
| [docs/qa/2026-07-05-fable5-stability-audit.md](docs/qa/2026-07-05-fable5-stability-audit.md) | Fable 5 stability sweep — 8 findings, all fixed in this branch |

## Build Status

| Metric | Status |
|--------|--------|
| Version | 1.3.0 (MARKETING_VERSION in `NatureVsNoise.xcodeproj`) |
| Build | ✅ SUCCEEDED (Release, arm64) |
| Tests | 35 / 35 pass (`swift test` from `NatureVsNoise/`) |
| Code Signing | Developer ID + notarised for releases; Apple Development for local builds |
| Textures | 14 files, 69MB |
| TLE Data | Full catalogue snapshot bundled (18,483 orbits + 34,391 catalogue rows, 2026-12-05) |
| Audio | Ambient + Saturn bundled (8 other planet voices still silent placeholders) |

## License

- **Code**: MIT
- **Textures**: NASA (Public Domain)  
- **TLE Data**: CelesTrak