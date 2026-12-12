# Nature's Calm vs. Humanity's Noise

**A free screensaver for Mac that shows every catalogued object orbiting Earth: all 34,408 of them.**

![Sunrise over Earth through a band of satellites and debris, with the geostationary belt and Mercury labelled](docs/screenshots/sunrise.jpg)

## Install

### [⬇ Download for Mac (NatureVsNoise.saver.zip)](https://github.com/matthewworner/Orbitor/releases/latest/download/NatureVsNoise.saver.zip)

macOS 13 Ventura or later · 30 MB · signed and notarised by Apple

1. **Unzip it.** Double-click the downloaded zip (Safari unzips it for you). You get
   `NatureVsNoise.saver`.
2. **Double-click `NatureVsNoise.saver`** and click **Install**.
3. **Pick it.** System Settings opens on Screen Saver. Scroll down to **Other**, click
   **Nature vs Noise**, then **Preview** to watch it straight away.

That's all. The first time it runs it downloads the latest orbits (a few MB); with no internet
it uses the copy of the catalogue that comes inside it.

<details>
<summary><b>Updating, removing, or it doesn't show up</b></summary>

- **Update:** download the new version and double-click it again; choose **Replace**. If the old
  version keeps playing, open Terminal and run `killall legacyScreenSaver` (or log out and back in).
- **Remove:** System Settings → Screen Saver, Control-click the Nature vs Noise thumbnail →
  **Delete "Nature vs Noise"**.
- **Not in the list?** Check it's in your Library: Finder → Go → Go to Folder… →
  `~/Library/Screen Savers`. If `NatureVsNoise.saver` is there, log out and back in.

</details>

## What you're looking at

| | |
|:---:|:---:|
| ![The Moon in its real waxing-crescent phase with Earthshine rising over Earth and the satellite swarm](docs/screenshots/moonrise.jpg) | ![Saturn and Neptune rising over the swarm, each with its real distance](docs/screenshots/saturn-neptune.jpg) |
| The Moon (real phase + Earthshine) rising over the swarm | Saturn and Neptune, in their real direction tonight |

- **Every catalogued object still in orbit.** 18,483 fly their published orbits from CelesTrak,
  refreshed every couple of hours. 15,925 more have no public orbit, so they are placed from the
  catalogue at their real altitude and tilt, with their spot along the orbit estimated. The screen
  says so.
- **Debris now outnumbers working satellites:** 17,463 dead satellites, spent rocket bodies and
  fragments against 16,945 working craft. Blue dots are Starlink, red is debris, white is
  everything else still working. Not shown: about 1.2 million fragments of 1 to 10 cm, too small
  to track (ESA estimate).
- **The real sky, in real time.** It starts at the actual date and time: Earth turned the right
  way, the Sun where it really is, day and night where they really are. Then the clock runs
  100× faster.
- **The Moon and planets where they really are,** each lit from its own side, so a crescent Moon
  or Venus is a crescent (with the Moon tidally locked to Earth) and Saturn's rings tilt as they
  really do right now.
- **A slow camera loop** of about four minutes: dusk, sunrise through the swarm, the Moon or a
  planet rising over Earth (a different one each time), over the pole, and a wide view out to the
  geostationary ring.
- **A display that explains itself:** the counts, a colour key that says what each colour is, labels
  on the ISS, the geostationary belt, the Moon and each planet (with real distances), the time shown
  and its 100× speed, and a footer saying what is not to scale.
  It runs smoothly: all 34,408 objects move on the graphics chip for about 30% of one CPU core.

<details>
<summary><b>Build it yourself from source</b></summary>

You need Xcode 16 or later and an Apple ID (a free one is enough). macOS 26.5 and later refuse to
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

</details>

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

The Foundation-only surface (orbital maths, Moon & planet ephemeris, TLE and catalogue parsing,
satellite classification, the shared download slot, FeatureFlags) is exposed as a SwiftPM library:
39 / 39 pass. SwiftPM can't compile the AppKit / ScreenSaver surface, so SceneKit and Metal paths
are checked with the preview harness above.

### Releasing

Developer ID signing, notarisation and the release zip: [DEPLOYMENT.md](NatureVsNoise/DEPLOYMENT.md).

## Project Structure

```
NatureVsNoise/
├── NatureVsNoise.xcodeproj
├── Package.swift                 # SwiftPM manifest for `swift test`
├── 8K/                           # Textures + TLE data
│   ├── earth_8k_day.jpg          # Earth, Moon and planet textures
│   ├── moon_2k.jpg
│   ├── jupiter_8k.jpg
│   ├── ... (12 bundled textures)
│   ├── tle_snapshot.json          # Full catalogue snapshot (offline floor)
│   └── active_satellites.tle      # Last-resort fallback (14 satellites)
├── NatureVsNoise/
│   ├── Info.plist                # Bundle config (NSPrincipalClass)
│   ├── Resources/
│   │   ├── Audio/                # Saturn radio audio (planet_saturn.wav, NASA/JPL Cassini)
│   │   ├── Data/                 # Educational facts, satellite database
│   │   ├── Models/               # 3D satellite models (.scn)
│   │   └── thumbnail.png / @2x   # System Settings preview tile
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
| Version | 1.3.3 (MARKETING_VERSION in `NatureVsNoise.xcodeproj`) |
| Build | ✅ SUCCEEDED (Release, universal arm64 + x86_64) |
| Tests | 39 / 39 pass (`swift test` from `NatureVsNoise/`) |
| Code Signing | Developer ID + notarised for releases; Apple Development for local builds |
| Textures | 12 bundled files (~29 MB total, unused starfield/sun textures dropped) |
| TLE Data | Full catalogue snapshot bundled (18,450+ orbits + 34,400+ catalogue rows, 2026-12-12) |
| Audio | Saturn (NASA/JPL Cassini) bundled, off by default; fades in when Saturn rises |

## License

- **Code:** MIT, see [LICENSE](LICENSE)
- **Textures:** [Solar System Scope](https://www.solarsystemscope.com/textures/) (CC BY 4.0), based on NASA imagery
- **Font:** JetBrains Mono (SIL Open Font License 1.1)
- **Orbit data:** [CelesTrak](https://celestrak.org)
- **Saturn audio:** NASA/JPL Cassini (public domain)