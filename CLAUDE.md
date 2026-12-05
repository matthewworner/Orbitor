# CLAUDE.md — AI navigation hub

This is the entry point for any AI (or human) working in this repo. It is a **map**, not a status
report. For live state, follow the pointers below — don't trust hard-coded status here.

> Mirrors the project section in [`/Users/pro/Projects/PROJECTS.html`](../PROJECTS.html). If they
> conflict, PROJECTS.html wins. Update both together.

---

## What this is

**NatureVsNoise** — a macOS screensaver contrasting cosmic serenity with the chaotic swarm of
satellites orbiting Earth. Earth-centered SceneKit scene + a Metal-rendered satellite swarm driven by
real CelesTrak TLE data and SGP4 propagation, with a SpriteKit "Astra" mission-control HUD.

- **Repo:** github.com/matthewworner/Orbitor
- **Min OS:** macOS 13.0 · **Stack:** Swift 5.9, ScreenSaver.framework, SceneKit, Metal, SpriteKit, AppKit

---

## ⚠️ The repo contains THREE projects — only one is canonical

| Directory | Role | Build it? |
|:---|:---|:---|
| **`NatureVsNoise/`** | ✅ **Canonical** macOS screensaver. All active work. | **Yes** |
| `NatureVsNoise-Cinematic/` | Separate experiment ("Cosmic Kubrick"). Own Xcode project. | No (unless asked) |
| `MinimalTest/` | Debug stub (~15-line `ScreenSaverView`) for load/signing isolation. | No |

Unless told otherwise, **"the screensaver" = `NatureVsNoise/`.**

---

## Repository layout

```
Screensaver/
├── NatureVsNoise/             ✅ canonical project (build here)
│   ├── NatureVsNoise.xcodeproj
│   ├── 8K/                    textures + tle_snapshot.json (full catalog floor) + active_satellites.tle (14, last resort)
│   ├── NatureVsNoise/Sources/ Swift source (see source map below)
│   ├── NatureVsNoiseTests/    SGP4 + flags tests (no runnable target yet)
│   ├── tvOS/                  tvOS variant
│   └── DEPLOYMENT.md          code signing + notarization
├── NatureVsNoise-Cinematic/   experiment (non-canonical)
├── MinimalTest/               debug stub (non-canonical)
├── docs/                      reference + design docs — START at docs/README.md
├── plans/                     historical planning snapshots (Feb 2026)
├── archive/                   superseded plans/checklists (kept for history)
├── scripts/                   asset download / texture processing helpers
├── Assets/Raw/                raw source assets
├── dist/                      release zips (gitignored, not in source tree)
├── README.md                  product overview + quick start
├── STATUS.md                  ← single source of truth for CURRENT STATE
├── TASKS.md                   ← single source of truth for OPEN WORK
├── CHANGELOG.md               version history
└── prd.md                     full product requirements (large)
```

## Source map — `NatureVsNoise/NatureVsNoise/Sources/`

| Path | Purpose |
|:---|:---|
| `NatureVsNoiseView.swift` | Main `ScreenSaverView` — wires scene, swarm, HUD, camera |
| `FeatureFlags.swift` | User settings / quality / counts (UserDefaults) |
| `Planets/PlanetFactory.swift` | `Planets`: the 7 planets at true bearings (`Astro.geocentric`), own-Sun lighting, IAU poles, Saturn rings; + texture-filtering helper |
| `Satellites/` | `SatelliteManager` (+ `Astro`, `KeplerOrbit`), `SatelliteRenderer` (GPU swarm), `TLEFetcher`, `SatelliteClassification`, `SGP4Propagator` (tested, not in render path) |
| `CameraDirector` (in `NatureVsNoiseView.swift`) | 5-shot loop, cross-faded: dusk → sunrise → planetrise (next planet each loop) → pole → wide; sessions open on the wide shot |
| `Audio/AudioController.swift` | Ambient audio |
| `UI/` | Astra **SpriteKit** HUD — `HUDOverlay`, `Themes/MissionControlTheme`, `Components/`, `Data/` |
| `CrossPlatform/` | `TextureManager`, `MaterialFactory`, `OrbitalModels`, `ImageLoader` |

## How the satellites work (don't misquote the numbers)

- **Live:** `TLEFetcher` pulls several CelesTrak GROUP endpoints (active / starlink / stations /
  3 debris clouds). The groups overlap, so `SatelliteManager.uniqued` merges by NORAD number —
  **~18,500 objects with published orbits** (Dec 2026).
- **Catalog-placed:** the other ~15,900 objects still in orbit (dead satellites, rocket bodies, most
  debris) have no public orbit group. CelesTrak's SATCAT (`pub/satcat.csv`, fetched daily) gives their
  real apogee/perigee/inclination; RAAN, argument of perigee and phase are drawn from the NORAD number
  (`SatelliteManager.approximateSatellites`) — right shell and tilt, estimated position. Flagged
  `isApproximate`; HUD shows the count (APPROX) and the footer states the split. **~34,400 total**:
  ~17,000 working, ~17,500 debris (dead payloads count as debris).
- **Stored:** cache (any age) over a bundled full snapshot (`8K/tle_snapshot.json`, cache format,
  18,483 objects from 2026-12-05) — a group missing from one is filled from the other, so a refused or
  partial download never shrinks the swarm. Downloads: at most one per 2 h across all saver processes
  (`TLEFetcher.claimFetchSlot`) — CelesTrak answers repeats with HTTP 403 and firewalls persistent
  clients. Refresh the snapshot before a release: copy a fresh `tle_data.json` over it.
- **Rendered:** **all of them**, as one SceneKit point geometry. Each vertex carries a two-body orbit;
  a **Metal-syntax** geometry shader modifier solves Kepler per vertex per frame. Rebuilt only when
  the catalog changes. GLSL modifiers render magenta on this SDK — write Metal.
- **Clock:** sim time starts at real "now" and runs 100×; Earth yaw = GMST + π/2 (SCNSphere puts
  longitude 0 at +Z), Sun from the almanac formula. ECI→scene axes: (x, z, −y).

---

## Build / install / run

```bash
cd NatureVsNoise
xcodebuild -project NatureVsNoise.xcodeproj -target NatureVsNoise -configuration Release build
cp -R ~/Library/Developer/Xcode/DerivedData/NatureVsNoise-*/Build/Products/Release/NatureVsNoise.saver \
  ~/Library/Screen\ Savers/
# then: System Settings → Screen Saver → "Nature vs Noise" → Preview
```

**See it without System Settings:** `scripts/preview/preview.sh <outDir> [seconds] [every]` builds an
ad-hoc copy, hosts the saver in an invisible window, and writes PNG frames (+
`scripts/preview/contact_sheet.py` to tile them). `NVN_DIRECTOR_OFFSET=<s>` jumps the camera loop
(shots are 50 s apart). **Look at frames before calling any visual change done.**

**Signing:** macOS 26.5+ rejects ad-hoc-signed screensavers (AMFI launch-constraint). Developer ID
signature required to run locally; notarization required to distribute. See `NatureVsNoise/DEPLOYMENT.md`.

---

## Where to look for what

| I want… | Go to |
|:---|:---|
| Current state / health | **`STATUS.md`** |
| Open tasks / next steps | **`TASKS.md`** |
| Full doc index | **`docs/README.md`** |
| Product overview & quick start | `README.md` |
| HUD design (tokens, fonts, panels) | `docs/ASTRA_HUD.md` |
| Build/runtime troubleshooting | `docs/TROUBLESHOOTING.md` |
| Code signing & notarization | `NatureVsNoise/DEPLOYMENT.md` |
| Full product spec | `prd.md` |
| Version history | `CHANGELOG.md` |
| Real-time git state | `git status` / `git log` (don't trust dates written in docs) |

**Doc conventions:** put *state* in `STATUS.md`, *work* in `TASKS.md`, *history* in `CHANGELOG.md`,
*reference/design* under `docs/`. Don't scatter status across multiple files.
