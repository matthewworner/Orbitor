# Screensaver - Status

## Stage
**2026-12-13:** 1.3.3 is the public, notarised release (GitHub `releases/latest`, 30 MB universal).
Adds the Moon at its real bearing, phase (+ Earthshine), and tidally-locked near side; fixes
thread-safe `SceneLabels` with full HUD-panel exclusion & contrast pills, bottom gradient scrim,
centered ticker, clarified `StatsPanel` & legend labels, honest opening title card, live-applying
`SettingsController` (`Bundle(for:)` + `ScreenSaverDefaults`), working `FactOverlay` + refreshed
facts, working Saturn radio audio, and real Retina System Settings thumbnail while dropping 8.1 MB
of unused textures. 39/39 tests; checked across 1280×800, 1440×900, and 1920×1080 frames. See
CHANGELOG 2026-12-13.

**2026-12-12:** 1.3.2 is the public, notarised release (GitHub `releases/latest`). It makes the
screen explain itself (legend descriptions, simulated-time clock + 100× tag,
ISS / geostationary-belt / planet labels, real version + catalogue age, EST. POSITION, scale footer).
37/37 tests; checked on full camera-loop frames. See CHANGELOG 2026-12-12.

**Active** (2026-12-05) — render path rebuilt on branch `visual-overhaul` (uncommitted): the whole
deduped catalog (~18.5k objects) drawn as one GPU-propagated point cloud, a real-time sunlit Earth,
and a procedural camera loop. Verified frame-by-frame with the new preview harness
(`scripts/preview/`), 5-minute run memory-flat, 28/28 tests. **Installed and running** on this Mac
(Apple Development-signed, selected as the screen saver; `legacyScreenSaver` loads it, no
launch-constraint rejection). Not notarized, so not distributable yet.

## 2026-12-05 — render rebuild: whole catalog on the GPU, real Sun, cinematic camera

**What the 2026-08 build actually showed** (first time anyone captured frames programmatically):
the swarm was effectively invisible (500 sprites too small to see; HUD said 29,066); Earth was a
dark ball with city lights everywhere (a transparent cloud shell greyed the globe, the Sun was a
600-lumen omni light 141 units away); a quarter-screen orange Sun; planets of arbitrary size parked
beside Earth; frames of empty black from the SCNAction camera path; an empty "SATELLITE" HUD card
and a reticle over nothing. The "HDRI" `starfield_8k.jpg` is an ESA Gaia artist illustration with the
spacecraft in it.

**Data bugs fixed** (measured on the live CelesTrak cache): Starlink fetched twice (in "active" and
"starlink") → census said 29,066, unique is 18,483; `isDebris` matched "debris"/"cap"/"lens" but
CelesTrak names fragments `… DEB` → 9 debris instead of 2,684 (and CAPELLA radar sats were "debris");
`isISS` substring-matched SWISSCUBE/AISSAT/OUTPOST MISSION; TLE epoch Julian date used Double
division in the leap-year terms (~1.5 h off); each satellite was propagated from its own epoch
instead of a shared "now".

**What replaced it**
- `SatelliteRenderer` — one `SCNGeometry`, one vertex per object, elements per class (own point
  size/colour/HDR boost). A Metal geometry shader modifier solves Kepler per vertex; CPU work per
  frame is two uniforms. Shadowed satellites (Earth's shadow cylinder) dim to 22%. ISS orbit drawn
  as a faint gold ring (settings: "ISS Orbit Path"). Rebuilt only on catalog change or after 2
  simulated days (float-precision guard), under `SCNTransaction.lock()`.
- `Astro` + `KeplerOrbit` (in `SatelliteManager.swift`) — JD, GMST, almanac Sun direction, mean
  elements + J2 secular drift → perifocal vectors. Tested.
- Earth — blinn, 8K day/night, surface modifier masks city lights to the night side and specular to
  water; clouds screen-blended; atmosphere shell whose fragment modifier integrates a thin
  exponential haze along the view ray (limb-hugging, orange at the terminator, flares when backlit).
- Sun — directional light from the real direction + a small HDR disc and glare sprite at 900 units.
- `CameraDirector` — four shots (dusk terminator, sunrise over the limb, over the pole, pull-back to
  the GEO ring), 50 s each, 14 s smootherstep blends on a sphere. Pure function of time — no
  actions, no cuts. Replaces the SCNAction fly-through, the 30 s hard cut to a ground camera, and
  the inert DOF settings (`wantsDepthOfField` was never on).
- Removed: planets (PlanetFactory is now just the filtering helper), hero GLB models, trails,
  quality tiers/hardware detection, focus reticle. Settings sheet trimmed to controls the saver
  actually reads; HUD Density now actually applies.

**Verification:** `scripts/preview/preview.sh` hosts the built saver in an invisible window and
writes frames; every visual change in this pass was looked at, including two full camera loops.
Day/night checked against reality (23:51 UTC 5 Dec → eastern US dark, terminator over the west;
sunrise shot shows the Nile/Red Sea at ~03:00 local). 5-minute run: RSS 1.0–1.2 GB, flat (two 8K
textures + mips); CPU ~21–28% of one core including 4K PNG snapshotting. `swift test`: 28/28 (the
suite had not compiled since af0a8b7 — a stale `enableSwarm` assertion; removed).

**Installed (2026-12-05 11:16):** Release build signed `Apple Development: Matthew Worner (TR6PAEE7JW)`,
team PMJJD98L5C, hardened runtime + timestamp; copied to `~/Library/Screen Savers/` and selected as
the idle screen saver (was Drift). Both `legacyScreenSaver` preview hosts mapped the binary and
fonts; the live one rendered at ~42% CPU / 1 GB and fetched the catalog. This Mac has no Developer ID
Application cert, so distribution (notarization) is still blocked. See `NatureVsNoise/DEPLOYMENT.md`.

**2026-12-05 pm — planets back, satellites visible on 5K.** Owner saw "nothing for 30 s": at 5K the
dots were 1–2 px (SceneKit point radius is in pixels). Now scaled by backing factor + a 50 s fading
streak per object. Planets restored at true bearings (JPL elements + precession; tested against
2025–26 oppositions), own-Sun phases, IAU poles, 2K textures; new planetrise shot (loop = 5 shots,
~4 min, opens on the wide view). Fixed the render delegate being attached before the scene existed.
Full cold-start loop captured at 5K: RSS 1.3–1.5 GB flat, CPU ~25–35% incl. PNG capture. Reinstalled
(Apple Development-signed). 31/31 tests.

**2026-12-05 late — swarm stuck at ~2,695 on the owner's Mac.** Cause: fetches replaced the catalog
with only the groups that succeeded, and CelesTrak 403s repeat downloads within 2 h (the saver fetched
41 min after a preview run). Now: merge-on-fetch, one download per 2 h across processes, bundled
18,483-object snapshot as the floor. Reinstalled; the live saver's refresh got 5×200 + Starlink 403
and kept Starlink from the snapshot. 33/33 tests.

**2026-12-05 evening — full catalog.** 34,408 objects: 18,483 on published orbits + 15,925 placed
from SATCAT (real altitude/tilt, estimated position). HUD footer states the split and what's not
shown; APPROX column in the stats panel. Fixed a launch hang (bridged-NSString Substring parsing).
~30% CPU, 1.3 GB flat. Reinstalled (Apple Development-signed). 35/35 tests.

**Not done:** sun/starfield textures are still bundled but unused.

## 2026-08-16 — phased visual overhaul (bloom, HDRI, atmosphere, satellites, starfield, DOF)

After the cinematic-pass failure documented below, re-approached as six independent,
build-verified, git-committed phases on a new `visual-overhaul` branch instead of one big rewrite —
explicitly to avoid repeating that failure's mistakes (no SCNShaderModifier/GLSL, no new first-use
Metal integration points, minimal camera changes done last and most scrutinized).

1. **Real bloom + exposure lock** (49dfb28) — `bloomIntensity`/`bloomThreshold`/`bloomBlurRadius`
   replace the disabled `bloomIntensity = 0`; `wantsExposureAdaptation = false` on both cameras
   removes the exposure-hunting jitter `wantsHDR` causes by default (the direct fix for the earlier
   failure's jitter symptom).
2. **Real HDRI lighting environment** (1a45bc6) — `lightingEnvironment.contents` now loads the
   already-bundled `starfield_8k.jpg` (was sitting unused in the Xcode project) instead of a flat
   grey color, so PBR planet/satellite materials get real specular reflections. Grey fallback kept
   for the load-failure case.
3. **Earth atmosphere/limb glow** (ea4ce75) — two-shell additive blue halo around Earth, reusing
   the Sun-corona glow-shell idiom already in this file. No shader modifiers.
4. **Satellite glow-sprite billboards + dead Metal renderer deleted** (af0a8b7, bug fix 9e0447b) —
   generic satellites are now a billboarded (`SCNBillboardConstraint`), additively-blended glow
   sprite instead of blocky box/wing/dish geometry — picks up bloom automatically. Deleted
   `MetalSatelliteRenderer.swift` + `Shaders.metal` outright: their integration point
   (`SCNSceneRenderer.currentRenderCommandEncoder`) is deprecated and returns `nil` on this SDK, so
   the path was already 100% dead code (`effectiveUseMetal` hardcoded `false`), not a fixable bug.
   Removed every dead call site and the "Satellite Swarm (Metal)" settings toggle, which flipped a
   flag nothing read. Also deleted `debrisTemplate`/`starlinkTemplate` — generated but never
   actually applied by the render loop; only `activeSatelliteTemplate` was ever cloned.
   **Bug found live:** the first version colored sprites via `material.multiply`, which doesn't
   actually tint a constant-lit + additively-blended sprite — every satellite rendered as a plain
   white blob regardless of classification. Fixed by switching to the emission-carries-color
   pattern already proven by the Sun corona / Earth atmosphere shells (9e0447b).
5. **Starfield → `SCNParticleSystem`** (83d46ec) — replaced ~5000 individual `SCNSphere` mesh nodes
   with one particle system: same random sphere-surface distribution, one-time birth burst, native
   per-particle twinkle via `propertyControllers[.opacity]`.
6. **Depth of field** (74ee7e2) — `fStop`/`apertureBladeCount` on the main camera;
   `focusDistance` driven every frame from the same distance-to-Earth scalar the HUD altitude
   readout already computes, so focus tracks the camera's z:3-25 flight path instead of statically
   going soft mid-shot.

All six phases build clean (`xcodebuild ... Release`) and were reinstalled to
`~/Library/Screen Savers/NatureVsNoise.saver` after each change. Verification was a spot-check
against the running screensaver rather than a scripted screenshot loop — this environment has no
reliable way to drive System Settings without taking over the user's own desktop, so live-preview
checks are the user's own eyes. The white-blob bug above was caught and fixed this way, same
session.

**Not yet done:** a sustained multi-minute run with Activity Monitor open (the bar Phase 5's own
plan set, given this project's prior 23GB memory-leak history — see 2026-06-16 below) and a
full-loop watch of the depth-of-field phase specifically, the change closest in spirit to the
camera/exposure jitter that caused the earlier failure. Plan file (local, not in repo):
`/Users/pro/.claude/plans/i-saw-you-have-distributed-lemon.md`.

## 2026-08-16 — cinematic visual overhaul failed; code reverted

An agent-written four-frame cinematic pass (atmosphere limb, 5k point-cloud swarm, HUD that
recedes, ShotDirector) was implemented on this branch, then patched for purple Earth, camera
scale, and jitter. Preview never matched the spec. The user rejected the result. All of that
work has been discarded; `Atmosphere.swift` / `SwarmCloud.swift` / HUDAct / camera-hold are
gone. Failure record: [`docs/VISUAL_OVERHAUL.md`](docs/VISUAL_OVERHAUL.md).

## 2026-08-08 — Satellite swarm was never rendering; full render pipeline pass

**Root cause (the actual one):** the Metal satellite swarm hooked into SceneKit via
`SCNSceneRenderer.currentRenderCommandEncoder`, called from `willRenderScene`. That API is
deprecated on every OS version (iOS 8–26, macOS 10.8–26 per Apple's docs) and returns `nil` on
this SDK (macOS 27), so `MetalSatelliteRenderer.render(into:)`'s guard failed silently every
frame — the swarm could never draw, regardless of shader correctness. An earlier fix in this
same session (indexing `satelliteVertex`/`trailVertex` by `instance_id` instead of `vertex_id`,
which *was* a real bug — the swarm collapsed onto satellite #0) was correct but could never be
observed because of this deeper issue.

**Fix:** disabled the Metal swarm path (`effectiveUseMetal = false` in `setupRenderers()`,
NatureVsNoiseView.swift) and made the native SceneKit satellite renderer
(`SatelliteRenderer.swift`) the primary path instead of a 50-object "hero satellites only"
fallback. Re-enable Metal only if Apple ships a supported custom-Metal-into-SceneKit hook.

**Follow-on fixes found while getting the SceneKit path production-quality:**
- `logToFile` wrote to `NSHomeDirectory()/Library/Logs/`, which doesn't exist in the app
  sandbox container — every write silently failed via `try?`. Now creates the dir first.
  (This is *why* runtime logs were empty all through the 2026-07-21 park — worth knowing if
  `~/Library/Logs/NatureVsNoise.log` looks stale again.)
- `applyThermalGlow` overwrote every satellite's emission color with a red-dominant tint
  whenever emission intensity > 0.3 (true for almost all of them) — deleted, it was fighting
  the classification coloring with no one asking for it.
- Satellite color now comes from `SatelliteClass.hudColor` (MissionControlTheme.swift) — the
  same source of truth the HUD's classification legend already used, so swarm colors finally
  match the on-screen key (gold=ISS, cyan=Starlink, green=notable, white=active, red=debris).
- `heroModels` (ISS/Hubble/TESS/TDRS GLB/procedural models) was populated but never read —
  every satellite rendered as the generic gold template regardless of class. Wired in via
  exact TLE-name lookup in `updateSatellites`, marker-guarded so pooled nodes only swap
  geometry when their hero identity actually changes.
- `satellites.prefix(50)` landed entirely inside one contiguous Starlink block in the TLE
  source data (CelesTrak lists Starlink as one large run) — every visible satellite was
  Starlink. Swapped for a stride sample across the whole catalog.
- `SatelliteRenderer.maxSatellites` was hardcoded to 50 (a leftover from "Metal owns the
  swarm, SceneKit only does hero satellites") — now 500, matching `QualityLevel`'s own
  documented "SceneKit acceptable" tier. Template scales for active/debris/starlink halved
  twice over the session (0.15/0.1/0.08 → 0.035/0.025/0.02) per user feedback on size.
- Sun was blowing out the whole scene: `bloomIntensity` turned off entirely (was 0.3, tuned
  down twice before that was recognized as the wrong lever), `sunLight.intensity` 5000→600,
  sun material `emission.intensity` 2.0→0.3, fake-bloom glow/corona shell opacities cut
  repeatedly, `exposureOffset` -0.3→-0.6.
- `cameraPivot` existed specifically for orbital rotation (per its own code comment) but
  nothing ever rotated it — the cinematic fly-through only translated the camera near Earth
  and never swept round to reveal the Sun/planets. Added a continuous 90s pivot rotation plus
  widened the fly-through's farthest point (z:15→25) per user request for "more movement and
  sweeping."

Rebuilt, Developer ID-signed (`Developer ID Application: M P Worner (PMJJD98L5C)`), reinstalled
to `~/Library/Screen Savers/NatureVsNoise.saver` after every change above. 18/18 tests pass
throughout (none of this touched code the test suite covers — it's all rendering/lighting).

**Known follow-ups, not yet requested:**
- No guarantee the stride sample includes at least one of every `SatelliteClass` — fine in
  practice at 500/catalog-size, but not proven.
- `.medium`/`.high`/`.ultra` `QualityLevel.maxSatellites` (500/1000/5000) assume Metal; only
  `SatelliteRenderer`'s internal 500 cap protects against a hardware tier requesting more.
- Metal swarm code (`MetalSatelliteRenderer.swift`, `Shaders.metal`) is now fully dead code —
  not deleted, in case Apple ships a working custom-Metal hook later.

## Previous stage
**Parked** (2026-07-21) — source-level stability work is done; runtime / visual verification deferred.

## Last Updated
2026-07-21

## Health
🟢 Source / 🟡 Runtime (untested) — Release build SUCCEEDED, Developer ID-signed + installed to
`~/Library/Screen Savers/NatureVsNoise.saver`. Tests 18 / 18 pass via SwiftPM. Runtime behavior
under wallpaper has NOT been measured — the 30-min Instruments verification, audio playback
confirmation, and any visual regressions are still pending a manual session.

## What was done in this push

- **8 audit fixes from the Fable 5 stability sweep** (`docs/qa/2026-07-05-fable5-stability-audit.md`)
  — lifecycle mirror, SceneKit fallback trail churn throttled to 2 Hz, hourly TLE refresh race
  resolved, settings crash fixed, fetch timer paused on stop, GPU catalog re-upload on change,
  log rotation, SGP4 propagator cached per satellite.
- **Tier 1 cleanup:** SettingsController reads the real bundle ID so configure sheet settings
  reach the saver; MARKETING_VERSION bumped to 1.2.0; dead code removed (CameraController,
  Achievements, displayLink, DiscoveryBanner, orphaned achievement colors).
- **SGP4 velocity units fixed** — was 13x too high (missing `/ tumin` factor); tests now assert
  km/s. Thermal glow on satellites reflects actual orbital speed.
- **Audio bundling fixed** — ambient + Saturn audio files were not in the build phase at all,
  filenames didn't match layer names. Now bundled; "Ambient Audio" toggle actually plays.
- **Tests wired via SwiftPM** (`NatureVsNoise/Package.swift`) — 18 / 18 pass. SGP4 velocity
  regression test now has a name + comment that grep the bug class.
- **Rebuild + Developer ID sign + reinstall** to `~/Library/Screen Savers/`. Bundle signed
  `Developer ID Application: M P Worner (PMJJD98L5C)` + hardened runtime + timestamp.

## What is still open (deferred until you come back)

1. **30-min wallpaper + Instruments verification.** This is the single biggest gap. Source-level
   correctness is verified; runtime correctness is not. The 23 GB leak that started this whole
   audit was a runtime discovery — exactly the class of bug tests + build don't catch.
2. **Audio playback confirmation.** `~/Library/Logs/NatureVsNoise.log` should show
   `🔊 Audio enabled and initialized` after a 5-min run. If it doesn't, the audio init path
   is broken despite the bundle fix.
3. **Visual regressions.** Did the throttled trail rebuild (2 Hz) look noticeably choppier?
   Did the configure-sheet settings actually persist on the running saver? Did SGP4 thermal
   glow look noticeably different after the velocity fix?
4. **Notarize** (only needed if distributing to other Macs).

## What was tried and not adopted

- **Xcode test target** (PBXNativeTarget in project.pbxproj) was attempted three different
  ways and reverted. The .saver bundle isn't a framework, so `BUNDLE_LOADER` + `TEST_HOST`
  doesn't reliably resolve symbols at link time, and compiling source files into the test
  target hit path-resolution problems because the PBXGroup structure doesn't model the
  nested source dirs. **SwiftPM remains the working test path.** A real Xcode test target
  would require refactoring the screensaver into a framework + thin `.saver` shell —
  ~half a day's work, deferred.
- **Runtime verification via screensaver launch from chat.** Blocked by macOS: the
  screensaver only activates on idle display, and headless `open -ga ScreenSaverEngine`
  exits before instantiating the view. `NSClassFromString` from a separate test harness
  also can't load the screensaver bundle's classes — known screensavers behavior.

## Resuming the project (when you're back)

The branch is in a self-consistent state. To resume:

```bash
cd /Users/pro/Projects/Screensaver
git checkout astra-hud-redesign
git pull  # in case anything moved upstream

# verify source-level health
cd NatureVsNoise
swift test                                  # 18/18 should pass
xcodebuild -project NatureVsNoise.xcodeproj -target NatureVsNoise -configuration Release build

# runtime verification (the actual unknown)
# 1. open System Settings -> Screen Saver -> Nature vs Noise
# 2. enable Ambient Audio in the configure sheet
# 3. set as active screensaver; let it run 30 min
# 4. open Activity Monitor; screensaver process RSS should stay flat
# 5. tail -f ~/Library/Logs/NatureVsNoise.log
#    expect: === SCREENSAVER INIT START ===, 🔊 Audio enabled and initialized
# 6. optional: launch Instruments -> Attach to Process -> ScreenSaverEngine
#    watch Allocations + Leaks for 30 min
```

If the runtime verification fails (memory growth, audio silence, or visual issues), the fixes
to revisit first are: the SGP4 velocity calculation (commit d8d53b7), the SceneKit fallback
trail rebuild throttle (commit fc23a85), and the AudioController init path (commit a13b053).

## Summary

macOS screensaver contrasting cosmic serenity with the chaotic swarm of satellites orbiting Earth.
Earth-centered SceneKit scene + Metal-rendered swarm driven by real CelesTrak TLE data + SGP4
propagation, with a SpriteKit "Astra" mission-control HUD.

- **Repo:** github.com/matthewworner/Orbitor
- **Branch:** astra-hud-redesign (28 commits ahead of origin at park time)
- **Min OS:** macOS 13.0 · **Stack:** Swift 5.9, ScreenSaver.framework, SceneKit, Metal, SpriteKit, AppKit
- **Version:** 1.2.0 (commit 013fba4 was the last "1.0" baseline; fe79142 bumped for this pass)

## Recent fixes (post-1.0 baseline)

- **2026-07-20/21 — Fable 5 stability sweep + Tier 1 cleanup + bug fixes + tests + rebuild.**
  See CHANGELOG.md for the per-commit detail. Net: ~3,000 lines deleted (dead code), 8 stability
  audit findings fixed, SGP4 velocity units corrected, audio bundling fixed, tests runnable,
  configure-sheet settings now persist, version bumped to 1.2.0, fixed build signed + installed.
- **2026-06-16 — Render + memory bug-fix pass.** 23 GB memory leak fixed (commit 5d502fa:
  stop per-frame SceneKit geometry churn in Metal mode). Planet quality bumped (mipmaps +
  anisotropic, tessellation, gentle bloom). SceneKit fallback was still leaking at this point —
  addressed in the 2026-07-20 pass (throttled to 2 Hz in commit fc23a85).
- **2026-06-06 — Astra HUD Redesign.** Ported the Google Stitch mission-control HUD into native
  SpriteKit. See `docs/ASTRA_HUD.md`. Configurable sheet has since been reworked to fix
  overlapping layout.
- **2026-05-17 — Apple-Tier Audit.** 5 critical bugs fixed (Earth position offset, QualityLevel
  off-by-one, Bundle.main fallback, SGP4 edge cases for circular/parabolic orbits).

## Astra HUD Redesign (2026-06-06)
- ✅ Design system + reusable `GlassPanel` + bundled JetBrains Mono (CoreText, SF Mono fallback)
- ✅ `OrbitalCensus` counts (ISS/Starlink/notable/active/debris), cached + fed to the HUD
- ✅ Full HUD: UTC clock, TRACKING pill, telemetry dashboard, contextual focus (incl. inclination),
  classification legend, focus reticle, scanline, ambient ticker, boot sequence
- ✅ Restyled dossier card + fact overlay
- ✅ Reworked configure sheet (fixed overlapping layout); DECAY column removed (TLE-derived, not
  derivable)
- ✅ Release build green; fonts confirmed in the built bundle
- 🗑️ Removed 2026-07-20: DiscoveryBanner (orphaned after Achievements deletion); the HUD now uses
  FactOverlay for "DID YOU KNOW?" facts and InfoCardView for satellite dossiers.

## Build status (as of park)
- **Build:** ✅ SUCCEEDED (Release, arm64)
- **Bundle Size:** ~1.3 MB binary + ~69 MB textures + 1.4 MB audio (ambient + Saturn)
- **Tests:** 18 / 18 pass via `swift test` from `NatureVsNoise/`
- **Installed:** `~/Library/Screen Savers/NatureVsNoise.saver` (signed, registered with system)
- **Runtime:** ⏸️ Blocked on a manual wallpaper run; no code-side blockers

## macOS 26.5 Code Signing

Required to install locally. Developer ID signing alone is sufficient; notarization is only
needed for distribution to other Macs. Steps in `NatureVsNoise/DEPLOYMENT.md`.

## Open tasks / next steps
See `TASKS.md` for the full punch list. The single critical-path item when you come back is
the **30-min wallpaper + Instruments verification** — until that's done, nothing about runtime
is actually proven. Everything else (notarization, the Xcode test target refactor, Tier 4
polish) is non-blocking.
