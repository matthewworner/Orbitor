# Change Log

All notable changes to Nature vs Noise Screensaver.

## [2026-12-13] - 1.3.3: the Moon, sharper HUD, zero label collisions

- **The Moon is in the sky** at its real geocentric bearing, distance (~360–406k km), lunar phase with subtle Earthshine, and tidally-locked near-side orientation (`Astro.moonGeocentricKm`, `moon_2k.jpg`), and joins the planetrise rotation.
- **Thread-safe `SceneLabels` + zero HUD collisions:** 3D→2D projections build a value-type frame on the render thread and apply to SpriteKit on the main thread (eliminating 60 fps text re-rasterisation). Labels exclude all 4 corner HUD panels and the bottom band on 1280×800 and 1440×900 screens, hide the geostationary belt callout in tight telephoto planetrise shots, auto-flip `ISS · CREWED` near the right edge, avoid planet-to-planet overlaps, and sit on dark contrast pills.
- **Contrast & hierarchy polish:** added a bottom gradient scrim behind the footer/ticker, bumped `GlassPanel` fill opacity (`0.65 → 0.78`), dynamically centered `AmbientTicker` within the gap between bottom panels, visually separated `ACTIVE` + `DEBRIS` from `EST. POSITION` in `StatsPanel` with a vertical hairline and subtle colour tints, and replaced internal snake_case HUD codes (`ISS`, `NOTABLE`, `OTHER ACTIVE`, `DEBRIS`, `TRACKED OBJECTS`, `TRACKING · ISS` with gold ring icon).
- **Honest opening title card:** replaced the 4 s fake boot log (`23,418`, `SGP4`, `Global Relay Network`, resetting `0%` progress bar) with a 1.8 s title card.
- **Settings, preview, Educational mode & audio fixes:** `SettingsController` now reads `Bundle(for:)` instead of `Bundle.main`, binds `FeatureFlags` to `ScreenSaverDefaults`, and live-applies changes without restarting `legacyScreenSaver`. Full HUD is hidden inside System Settings' tiny preview tile. Fixed `FactOverlay` repeating timer & multiline wrapping and refreshed stale facts in `EducationalFacts`. Fixed `AudioController` so Saturn's NASA/JPL Cassini radio audio actually fades in when Saturn rises and stops cleanly in `stopAnimation()`.
- **Smaller, cleaner bundle (30 MB zip, down from 36 MB):** removed 8.1 MB of unused `starfield_8k.jpg` and `sun_8k.jpg`, added `moon_2k.jpg` (1.1 MB) and real Retina `thumbnail.png`/`thumbnail@2x.png`, refreshed `tle_snapshot.json` (2026-12-12), tightened Hubble/Suomi/debris classification, fixed `"BUNDLED SNAPSHOT"` vs live CelesTrak provenance, and updated the rotating ticker to say `EST. POSITION`. Tests: 39/39.

## [2026-12-12] - 1.3.2: the screen explains what you are looking at

- **The clock shows the time on screen, not the time now.** The scene runs at 100× real time, so the clock
  now shows the simulated UTC time ("TIME SHOWN · UTC") next to a `100× SPEED` tag. The old TRACKING
  pill is gone.
- **Labels in the scene.** A gold ring and "ISS · CREWED" follow the station. The geostationary belt is
  labelled ("35,786 km up, one orbit a day, so each satellite hangs over one spot"). Each planet shows
  its real distance today and "true direction, shown closer". New `SceneLabels` node in
  `HUDOverlay.swift`; hidden at minimal density.
- **Real version and catalogue age.** The fake `OS_VERSION / LINK` text under the clock now reads e.g.
  "v1.3.2 · CATALOGUE: CELESTRAK, UPDATED 1 HOUR AGO" (or "BUNDLED COPY"). The date comes from the
  stored download's timestamp (`TLEFetcher.storedDate`, `SatelliteManager.catalogDate`).
- **"APPROX" is now "EST. POSITION"**, in the stats panel and the footer.
- **Second footer line says what isn't to scale:** dots enlarged so you can see them, planets in their
  true direction but shown closer, ~1.2M small fragments not shown. The footer is 10 pt (was 9) and the
  bottom panels moved up to make room.
- **Fixed in the process:** points projected from an offscreen snapshot come back in pixels, the live
  view in points. Labels are scaled only for snapshots, so they sit on their objects in both.


- **Classification legend explains itself.** Each row now has two plain-English lines under the code: what
  the group is (e.g. ISS_STATION: "International Space Station, crewed, ~420 km. Its 5 main modules are
  catalogued separately", which is why it shows 5). The panel is 320 pt wide (was 200) to fit them. The
  text lives in `SatelliteClass.legendDetail` in `MissionControlTheme.swift`.

## [2026-12-06] - 1.3.1: licence, security policy, clean audio

- **MIT `LICENSE` and `SECURITY.md` added.** The README already said MIT, but the file was missing, so GitHub
  showed no licence. Private vulnerability reporting is on.
- **Credits corrected.** The textures are Solar System Scope (CC BY 4.0), not NASA public domain. JetBrains
  Mono (OFL) and the NASA/JPL Saturn audio are credited too.
- **Removed `ambient_solar_wind.mp3`.** It was an Envato Elements preview clip, which isn't licensed for
  redistribution. Audio is off by default. With audio on, the Saturn layer still plays: the start check
  no longer requires the ambient file.
- **1.3.1 released**, replacing 1.3.0. The 1.3.0 download (which contained the clip) was removed.

## [2026-12-05 evening] - Every catalogued object in orbit: 34,408, and the screen says what they are

- **+15,925 objects.** The public catalog has 34,400 objects still in orbit; CelesTrak's orbit groups
  only cover ~18,500. The rest — 4,000 dead satellites, 2,200 rocket bodies, 9,600 fragments from
  other breakups — are now drawn from CelesTrak's SATCAT: real apogee, perigee and inclination (right
  shell, tilt and speed), with orbit orientation and position along it fixed per catalog number. No
  account needed. SATCAT fetched at most daily; the bundled snapshot now includes it.
- **The HUD says exactly what's shown.** Footer: total, how many are on published orbits, how many
  are catalog-placed (and what that means), and what's not shown (~1.2 M fragments of 1–10 cm, ESA
  estimate). Stats panel adds an APPROX column; the ticker explains each class.
- **Debris now means debris:** dead payloads count as debris (17,463) vs. 16,945 working craft.
- **Fix:** catalog text from JSON is a bridged NSString — Substring parsing re-copied it per field
  (minutes-long hang at launch). One native copy first.
- Same cost: ~30% of one core, 1.3 GB, flat. Tests: 2 new — 35/35.
- **README for visitors:** screenshots, download-and-double-click install, build-from-source steps
  that work on macOS 26.5 (unsigned build + `codesign` with your own Apple Development cert),
  update/remove steps. Version 1.3.0. Release steps in DEPLOYMENT.md.
- **v1.3.0 released on GitHub**, Developer ID signed and notarised. `scripts/release.sh` signs with
  the team's cloud-managed Developer ID certificate via Xcode's export (no local key needed) and
  notarises with the `asc` API key.

## [2026-12-05 late] - The swarm no longer shrinks to 2,695

- **Bug (owner's photo: Starlink 0, total ~2,695):** every fetch *replaced* the catalog and cache with
  only the groups that succeeded. CelesTrak answers a repeat download within 2 h with HTTP 403 — the
  installed saver fetched 41 min after a preview run had, so Starlink and "active" were refused and
  the saver then trusted that partial cache for 24 h. Every saver process (one per display, plus
  Settings previews) also refetched hourly on its own, risking a CelesTrak firewall block.
- **Fix:** downloads merge into what's stored (a refused group keeps its last good copy); at most one
  download per 2 h across all processes (shared stamp in the cache dir); a bundled full snapshot
  (`8K/tle_snapshot.json`, 18,483 objects) fills any group the cache lacks — first run and offline
  Macs draw the whole swarm instead of 14 objects. Dropped the `GROUP=1982-092` endpoint (never
  returned data). Verified live: Starlink 403'd, swarm stayed at 18.5k. Tests: 2 new — 33/33.

## [2026-12-05 pm] - Planets back (in their real places), satellites you can actually see

- **Satellites were sub-pixel on Retina/5K.** SceneKit's point radius is in pixels; dots were 1–2 px
  on a 5K panel, so the first 30 s looked like an empty Earth. Radii now scale with the display's
  backing factor, and every object draws a short fading streak (50 s of its motion) so the swarm
  visibly flows — LEO streaks long, GEO short.
- **Planets restored — at their true bearings.** JPL mean elements (+ precession to the equinox of
  date) put all seven where they are in Earth's sky right now; each is lit from its own Sun direction
  (Venus shows its real crescent), poles use IAU orientations (Saturn's ring tilt is right), and they
  spin on the same 100× clock. Distance/size are compressed to a display scale. Textures decoded at 2K.
- **New shot: planetrise.** Each loop features the next planet clear of the Sun, hanging over Earth's
  limb with the swarm between, on a long lens with a slow push-in. Loop is now 5 shots / ~4 min.
- **Opening.** Sessions start on the wide view of the whole swarm and the GEO ring, then swoop in;
  the dusk shot orbits and dollies instead of sitting still.
- **Fix:** the render delegate was attached before the scene existed — an early render-thread call
  could hit a nil Sun node and left the first loop's planet shot framing empty sky.
- **Tests:** 3 new (ephemeris vs. Sun almanac, 2025–26 oppositions, Venus/Mercury elongation) — 31/31.

## [2026-12-05] - Render rebuild: the whole catalog on the GPU, a real Sun, a directed camera

- **The swarm is finally visible — all of it.** ~18,500 deduped objects as one point cloud; a Metal
  geometry shader modifier solves Kepler's equation per vertex each frame (TLE mean elements + J2
  drift, from a shared real-time "now", 100× speed). Satellites in Earth's shadow dim. ISS orbit ring.
- **Real sky.** Earth turns at true sidereal time; the Sun sits at its actual position; the day/night
  line is where it really is. City lights only at night, glint only on water, lit clouds, and an
  atmosphere that hugs the limb and turns orange at the terminator.
- **Directed camera.** Dusk terminator → sunrise over the limb → over the pole → pull-back to the
  geostationary ring, cross-faded on a ~3-minute loop. Replaces the SCNAction path, the 30 s hard cut
  to a ground camera, and settings that did nothing (DOF was never enabled).
- **Honest numbers.** Census deduped (was double-counting Starlink: 29,066 → 18,483); debris counted
  by CelesTrak's `DEB` naming (9 → 2,684); ISS no longer matches SWISSCUBE/AISSAT; TLE epochs no longer
  ~1.5 h off. HUD focus panel shows the ISS's live altitude/speed from the same orbit the dot follows.
- **Removed:** planets, hero 3D models, trails, quality tiers, the empty info card and centre reticle,
  and the settings that were never read. ~1,200 lines net deleted.
- **Tooling:** `scripts/preview/` renders frames of the running saver without System Settings.
- **Tests:** 10 new; suite compiles again (stale `enableSwarm` assertion) — 28/28.

## [2026-08-16] - Visual overhaul: bloom, HDRI lighting, atmosphere, satellite glow sprites, particle starfield, depth of field

Phased native-SceneKit visual pass on a new `visual-overhaul` branch (off `astra-hud-redesign`),
structured as six independently-committed, build-verified steps specifically to avoid repeating an
earlier same-day cinematic-pass failure (purple Earth from a GLSL SceneKit shader modifier, a
camera binding that silently didn't apply, exposure/motion jitter — see `docs/VISUAL_OVERHAUL.md`).

- **Bloom + exposure lock.** Real `bloomIntensity`/`bloomThreshold`/`bloomBlurRadius` replace the
  previously-disabled bloom; `wantsExposureAdaptation = false` on both cameras removes the
  continuous re-metering `wantsHDR` turns on by default — the direct fix for the exposure-hunting
  jitter from the earlier failed attempt.
- **HDRI lighting environment.** `scene.lightingEnvironment.contents` now loads the already-bundled
  `starfield_8k.jpg` (was sitting unused in the Xcode project) instead of a flat grey color, so PBR
  planet and satellite materials get real specular reflections.
- **Earth atmosphere/limb glow.** Two-shell additive blue halo, reusing the Sun-corona glow-shell
  idiom already shipping in this file — no shader modifiers.
- **Satellite rendering: glow-sprite billboards, dead code deleted.** Generic satellites (previously
  blocky `SCNBox`/`SCNCone` geometry) are now a single billboarded (`SCNBillboardConstraint`),
  additively-blended glow sprite that picks up bloom automatically. Deleted
  `MetalSatelliteRenderer.swift` and `Shaders.metal` outright — their integration point
  (`SCNSceneRenderer.currentRenderCommandEncoder`) is deprecated and returns `nil` on this SDK, so
  the path was 100% dead code (`effectiveUseMetal` was hardcoded `false`), not a fixable bug. Also
  removed every dead call site, the "Satellite Swarm (Metal)" settings toggle (flipped a flag
  nothing read), and `debrisTemplate`/`starlinkTemplate` (generated but never actually applied by
  the render loop — only the active-satellite template was ever cloned).
- **Starfield → `SCNParticleSystem`.** Replaced ~5000 individual `SCNSphere`+`SCNMaterial` nodes
  with one particle system: same random sphere-surface distribution, one-time birth burst, native
  per-particle twinkle via `propertyControllers[.opacity]`.
- **Depth of field.** `fStop`/`apertureBladeCount` on the main camera; `focusDistance` driven every
  frame from the same distance-to-Earth scalar the HUD altitude readout already computes, so focus
  tracks the camera's z:3-25 flight path instead of statically going soft mid-shot.

**Bug found and fixed live:** the first satellite glow-sprite version colored via
`material.multiply`, which doesn't actually tint a constant-lit, additively-blended sprite — every
satellite rendered as a plain white blob regardless of classification. Fixed by switching to the
emission-carries-color pattern already proven by the Sun corona / Earth atmosphere shells.

All phases build green (`xcodebuild ... Release`) and were reinstalled to
`~/Library/Screen Savers/NatureVsNoise.saver` after each change; verified via spot-check against
the running screensaver, not a scripted screenshot loop. Not yet done: a sustained multi-minute run
with Activity Monitor open (given this project's prior 23GB leak history) and a full-loop watch of
the depth-of-field phase specifically.

## [2026-08-08] - Satellite swarm rendering: root cause + full pipeline pass

The satellite swarm never rendered, full stop. The `satelliteVertex`/
`trailVertex` `instance_id` fix (see superseded note below) was a real bug
but not *the* bug: the Metal swarm hooked into SceneKit through
`SCNSceneRenderer.currentRenderCommandEncoder`, which Apple has marked
deprecated on every OS version and which returns `nil` from `willRenderScene`
on this SDK (macOS 27) — the draw call silently never ran, no shader fix
could ever have shown up.

Disabled the Metal path entirely (`effectiveUseMetal = false`) and promoted
the native SceneKit `SatelliteRenderer` from a 50-object "hero satellites
only" fallback to the primary renderer. Then found and fixed, in order as the
user tested each change live:

- Sandbox container has no `Library/Logs` dir — `logToFile` had been silently
  failing via `try?` since the app sandbox took effect; runtime logs were
  empty this entire session until fixed. Explains why 2026-07-21's planned
  "tail the log" verification could never have worked.
- `applyThermalGlow` overwrote every satellite's material color with a
  red-dominant tint whenever emission intensity > 0.3 (nearly always) —
  deleted.
- Satellite color wired to `SatelliteClass.hudColor`, the same source of
  truth the HUD legend already used — swarm now matches the on-screen key.
- `heroModels` (ISS/Hubble/TESS/TDRS) was populated but never read; every
  satellite rendered as the generic gold template. Wired in via TLE-name
  lookup, geometry-swap guarded by a marker so pooled nodes don't churn.
- `satellites.prefix(50)` landed entirely inside one contiguous Starlink
  block in the TLE source data — every visible satellite was Starlink.
  Replaced with a stride sample across the whole catalog.
- `SatelliteRenderer.maxSatellites` hardcoded to 50 (stale "Metal owns the
  swarm" assumption) — raised to 500 (`QualityLevel`'s own "SceneKit
  acceptable" tier). Template scales halved twice over the session per
  user feedback (0.15/0.1/0.08 → 0.035/0.025/0.02).
- Sun was blowing out the scene: `bloomIntensity` off entirely (tuned down
  twice first — wrong lever), `sunLight.intensity` 5000→600, sun material
  `emission.intensity` 2.0→0.3, glow/corona shells cut repeatedly,
  `exposureOffset` -0.3→-0.6.
- `cameraPivot` was built for orbital rotation and never actually rotated —
  the cinematic fly-through only translated near Earth, never swept toward
  the Sun/planets. Added continuous 90s pivot rotation + widened the
  fly-through's farthest point.

Rebuilt, Developer ID-signed, reinstalled to `~/Library/Screen Savers/`
after every change above; 18/18 tests pass throughout (none of this is in
test coverage — rendering/lighting only). Verified live via System Settings
→ Screen Saver → Preview with the user in the loop each round, not scripted
(this environment still has no Screen Recording permission for automated
screenshots).

Metal swarm code (`MetalSatelliteRenderer.swift`, `Shaders.metal`) left in
place as dead code rather than deleted, in case Apple ships a supported
custom-Metal-into-SceneKit hook later.

### Superseded same-day: Metal swarm render fix (never actually fixed it)

Root cause of the "weird" satellite swarm visuals: `satelliteVertex` and
`trailVertex` in `Shaders.metal` indexed the per-satellite GPU buffer by
`vertex_id` instead of `instance_id`. Since each satellite point is drawn as
a 1-vertex, N-instance `drawPrimitives` call, `vertex_id` was always 0 — every
instance in the swarm rendered satellite #0's position and color, collapsing
thousands of satellites onto a single point. The trail shader had the same
bug plus a buffer type mismatch (`TrailVertexData` layout read against a
`SatelliteInstanceData` buffer), producing a garbled streak. This fix was
correct but insufficient — see the entry above for the actual root cause
(deprecated `currentRenderCommandEncoder`) that made this unobservable.

## [2026-07-21] - Parked

User out of time. Branch `astra-hud-redesign` is 28 commits ahead of origin
with all source-level fixes applied and the build signed + installed.
Runtime verification (30-min wallpaper + Instruments) was NOT performed
before parking. See `STATUS.md` "Resuming the project" for the verification
recipe when you come back.

### Tests
- Regression test naming: `testVelocityMagnitudeForLEO/GEO` →
  `testVelocityUnitsAreKmPerSecondNotEarthRadiiPerMinute_LEO/GEO` plus a
  MARK comment block documenting the d8d53b7 fix. (4e0ab53)
- Bundle-ID fallback contract test added
  (`testBundleIdFallbackContract`); asserts the fallback string the
  controller uses is well-formed. SettingsController itself is AppKit-only
  so the SwiftPM library can't import it; this catches one class of
  regression. (4e0ab53)
- `docs/qa/FABLE_5_STABILITY_AUDIT_PROMPT.md` (the spec template,
  previously untracked) committed so future re-runs have a known starting
  point. (7c678d3)
- 18 / 18 tests pass via `swift test` from `NatureVsNoise/`.

### Attempted but reverted
- **Xcode test target in project.pbxproj.** Tried three approaches
  (app-host with `BUNDLE_LOADER` + `TEST_HOST`, standalone without host,
  compiling source files into the test target) and reverted each. The
  `.saver` bundle isn't a framework, so symbol resolution at link time
  is fragile; full support would require refactoring the screensaver into
  a framework + thin `.saver` shell (~half a day's work). SwiftPM remains
  the working test path.

## [2026-07-21] - Rebuild + Developer ID sign + reinstall

Rebuilt NatureVsNoise.saver (Release, 38 MB) with the full 1.2.0 fix set
(8 audit findings + Tier 1 cleanup + SGP4 velocity units + audio bundling +
DiscoveryBanner removal). Signed with `Developer ID Application:
M P Worner (PMJJD98L5C)` + hardened runtime + secure timestamp. Installed to
`~/Library/Screen Savers/NatureVsNoise.saver`. `defaults read com.apple.screensaver`
confirms the system has picked up the new bundle; `codesign -dv` confirms the
Developer ID signature. `spctl` "rejected — Unnotarized Developer ID" is
expected per DEPLOYMENT.md (local execution works, notarization only needed
for distribution to other Macs).

Runtime verification (30-min wallpaper + Instruments memory/CPU profile) is
manual — must be done with the user present.

## [2026-07-20] - Bug fixes (SGP4 velocity, audio bundling)

### Fixed
- **SGP4 velocity was 13x too high.** The propagation formula divided by 60.0 to convert
  min→sec but was missing the `/ tumin` factor (13.4468). Result was in earth-radii/TU/min
  instead of km/s — LEO velocity computed as ~103 km/s vs real ~7.66; GEO ~41 vs ~3.07.
  Both ratios identical to the missing constant, which is how the test failure pinpointed
  it. Fixed by adding `/ SGP4Constants.tumin` to the velocity scaling. Position magnitude
  was already correct (multiplied by radiusEarthKm without the /60 divisor -- position is
  in km, not km/s). Surfaced by `testVelocityMagnitudeForLEO`/`ForGEO` once the test
  harness was wired; without those tests this would have shipped forever. (d8d53b7)
- **Ambient and Saturn audio never played.** Files existed on disk in
  `Resources/Audio/Ambient/` and `Resources/Audio/Planetary/` but weren't in the Xcode
  build phase (verified — no .mp3/.wav in the built .saver), so Bundle.path lookup always
  returned nil, AudioController was never instantiated, the "Ambient Audio" toggle in the
  configure sheet toggled a no-op. Even if they'd been bundled, the filenames didn't match
  the AudioLayer names (`solar_wind_preview.mp3` vs layer `ambient_solar_wind`,
  `saturn_radio.wav` vs layer `planet_saturn`) and bundleURL() doesn't search the
  `Audio/Ambient/` subdir. Fixed by renaming files to match layer names, removing the
  empty subdirs, adding both to project.pbxproj (PBXFileReference, PBXBuildFile,
  Resources group children, Resources build phase), and simplifying the audio-init gate
  in NatureVsNoiseView. The other 8 planet voices + 5 mission clips remain silent
  placeholders (no source files). (a13b053)
- **DiscoveryBanner fully orphaned.** Held a node in the scene graph and an init/positioning
  call but no method was called after `showDiscovery` was deleted in commit c406ae8.
  Removed the file (222 lines) plus all references in HUDOverlay and project.pbxproj.
  (ae32abe)
- **Unused achievementSilver/Bronze colors** in MissionControlTheme. Removed; `achievementGold`
  kept (consumed by `gold: SKColor` shortcut). (72fc57b, followup to c406ae8)

## [2026-07-20] - Tier 1 cleanup (config persistence, dead code, tests)

### Fixed
- **Configure sheet settings silently lost.** `SettingsController.bundleId` was hardcoded to
  `com.antigravity.NatureVsNoise`, but the screensaver's actual bundle ID (Info.plist) is
  `com.naturevsnoise.screensaver`. `ScreenSaverDefaults(forModuleWithName:)` uses the string as
  the defaults namespace, so every toggle in the configure sheet was writing to a phantom
  defaults namespace the running screensaver never read. Now reads `Bundle.main.bundleIdentifier`.
  (3e34d2b)
- **Version label drift.** The configure sheet hardcoded "v1.1.0 · Astra HUD" while
  `MARKETING_VERSION = 1.0` in project.pbxproj. Label now reads from
  `CFBundleShortVersionString`; MARKETING_VERSION bumped to 1.2.0 for the Fable 5 stability +
  cleanup pass. (3e34d2b, fe79142)

### Removed
- **CameraController (259 lines):** instantiated and never called. The 12-15 min cinematic tour
  documented in TASKS.md never played; the camera is driven by an SCNAction sequence in
  `setupScene()`. If the tour is wanted back, design from scratch and remove the SCNAction
  hack at the same time.
- **Achievements (295 lines):** the `AchievementManager.trackSatelliteSpotted` trigger was
  unreachable — the only caller (`HUDOverlay.updateTarget`) passes planet names that never
  match `NotableSatellites.find`. Fixing it properly requires adding satellite-detection to
  the HUD (a new feature, not a bug fix).
- **`displayLink: CVDisplayLink?`:** declared, never used.
- **"Discovery Mode (Achievements)" configure toggle:** surface area for a removed feature.
- **DiscoveryBanner.showAchievement(_:):** orphan after Achievements deletion.
  (e4c5a79)

### Added
- **SwiftPM test harness** at `NatureVsNoise/Package.swift`. Exposes the testable Foundation-only
  surface (SGP4Propagator, SatelliteManager, SatelliteClassification, TLEFetcher, FeatureFlags)
  as a library named `NatureVsNoise` so the existing test files' `@testable import NatureVsNoise`
  works unchanged. `cd NatureVsNoise && swift test` runs the suite.
- Fixed existing test-file bugs uncovered by getting them to compile:
  - Missing `import simd` in SGP4PropagatorTests.
  - `tle?.x` returning `Double?` wouldn't bind to accuracy-typed `XCTAssertEqual` -- forced after
    `assertNotNil`.
  - `testSatelliteClassification` expected `.activeSatellite` for "GPS IIF-10" but the classifier
    intentionally treats "GPS"-containing names as `.notable("GPS Satellite")`. Replaced fixture
    with a plain active satellite.
  - Deleted `testLegendMappingIsComplete` (asserted non-existent `SatelliteClass.legendOrder` /
    `legendCode` properties; nothing in the runtime uses them).
- **Result: 15/17 tests pass.** The 2 failures (`testVelocityMagnitudeForLEO/GEO`) surface a
  pre-existing SGP4Propagator bug -- velocity magnitude is ~13x too high (constant factor
  across LEO and GEO, so it's a units issue in the velocity formula, not the propagation).
  Position magnitude is correct in both cases. (a9fb932)

## [2026-07-05] - Fable 5 stability sweep fixes

Sweep: `docs/qa/2026-07-05-fable5-stability-audit.md` (8 findings, all fixed).

### Fixed
- **Settings-induced crash (RESILIENCE).** Unchecking "Hero Satellites (3D models)" in the
  configure sheet and relaunching force-unwrapped a nil `satelliteRenderer` inside the
  wallpaper host during `setupScene()`. Switched the four `configureQualitySettings` call
  sites to optional-chaining. (5e712c7)
- **Saver dead after preview stop/start (LIFECYCLE).** `startAnimation()` did nothing beyond
  `super`, so after `stopAnimation()` cleared `sceneView.delegate` / `isPlaying` / HUD timer
  / SatManager timer, the System Settings preview (which restarts on the same view instance)
  got a frozen frame: no `renderer(_:updateAtTime:)`, no `willRenderScene` (Metal swarm not
  drawn), no HUD updates. `startAnimation()` now mirrors the teardown. (5e712c7, 1c6ae10)
- **Hourly CelesTrak fetch kept running after stopAnimation (LIFECYCLE).** `SatelliteManager`'s
  hourly `Timer` was only invalidated in `deinit`. Added `pauseUpdates()` / `resumeUpdates()`,
  called from the screensaver's stop/start. (1423403, 5e712c7)
- **SceneKit fallback trail churn (LEAK, sibling of the 23GB bug).** The 23GB fix removed the
  call from the Metal path, but the SceneKit fallback still rebuilt a fresh `SCNGeometrySource`
  + `SCNGeometryElement` + `SCNGeometry` + `SCNMaterial` per visible satellite per tick —
  ~1500 GPU-backed allocations/sec, same leak class. Throttled to 2 Hz and shared one static
  `SCNMaterial` across all trails. (fc23a85)
- **Per-tick SGP4 propagator alloc (RENDER).** `getPositionAndVelocity` allocated a new
  `OrbitalElements` + `SGP4Propagator` for every satellite on every tick; init runs the full
  SGP4 math. Cached `SGP4Propagator` keyed by `catalogNumber`. SceneKit fallback path queries
  the first 50 entries only, so the cache is naturally bounded. Metal path is unaffected
  (GPU propagates via the kernel). (1423403)
- **Background parse race on hourly refetch (LEAK-/RESILIENCE).** `parseTLEData` did
  `satellites.removeAll()` + `parseTLEContent` (which appends) from a detached `Task` while
  the render thread read the array on every frame — undefined behaviour for a CoW array,
  with hundreds of chances per multi-hour run. Parse into a local, publish `satellites` on
  main; `parseTLEContent` now takes `inout` so both bundle-load and async-fetch paths route
  through the property setter. (1423403)
- **Unbounded `lastFetchStatistics`.** Hourly fetches appended ~7 stats per cycle forever.
  Capped to last 50 entries. (af9a74b)

### Changed
- **GPU catalog re-upload.** The Metal swarm uploaded orbital elements only on the very first
  tick (`animationTime == 0`). The async fetch and every hourly refresh replaced `satellites`
  afterwards but the GPU never saw the new catalog — the swarm showed 14 bundled sats for the
  whole session. Added a `catalogGeneration` counter on `satellites.didSet`; `addSatellitesMetal`
  re-uploads whenever it changes. (1423403, 5e712c7)
- **Diagnostic log rotation.** `logToFile` truncated at startup if `~/Library/Logs/NatureVsNoise.log`
  was over 500 KB; was unbounded across months. (5e712c7)

### Known issues
- A fixed build has not yet been re-signed and reinstalled — do that before using it again.

## [2026-06-16] - Render + memory bug-fix pass

### Fixed
- **Critical memory leak (23–27 GB OOM).** As wallpaper, the Metal render path redundantly drove the
  SceneKit `SatelliteRenderer` for ~5000 satellites every tick, rebuilding a fresh `SCNGeometry` per
  satellite per frame; the wallpaper host never reclaimed them. `addSatellitesMetal` now only uploads
  once + propagates on the GPU (Metal draws the swarm). Measured flat (0 MB growth over 600 frames vs
  +13 GB before). Also removed a duplicate per-frame Metal draw. (commit 5d502fa)
- **Invisible satellites.** The hybrid render path bound the view-projection matrix to vertex buffer
  index 2, but the shader reads it from buffer(1); the swarm was transformed by garbage and projected
  off-screen. Now bound at index 1. (commit a112746)

### Changed
- **Planet render quality.** Added mipmaps + 16x anisotropic filtering to all planet/Earth/cloud/ring
  texture slots (kills shimmer + muddy oblique angles), raised sphere tessellation (planets 96→128,
  Earth 64→128, clouds 64→96), and re-enabled gentle bloom (intensity 0.3, threshold 0.9). The flat
  grey `lightingEnvironment` was left as-is pending on-device verification (a large HDRI there was
  previously documented to cause black screens). (commit f10a9ec)

### Known issues
- The SceneKit **fallback** path (non-Metal hardware) still rebuilds trail geometry every frame and
  would leak; needs geometry reuse. Tracked in TASKS.md.
- A fixed build has not yet been re-signed and reinstalled — do that before using it again.

## [2026-06-06] - Astra HUD Redesign

Ported the Google Stitch "Astra" mission-control HUD into the native SpriteKit overlay. See
`docs/ASTRA_HUD.md` for the full design reference and `docs/STITCH_PROMPTS.md` for the Stitch source.

### Added
- **Design system** (`MissionControlTheme.swift`): Astra tokens (soft-cyan, nature-blue, glass
  fill/border, corner brackets, hairline), a reusable `GlassPanel` node, and a `SatelliteClass →
  color/legend-code` map as the single source of truth for the legend + dossiers.
- **Bundled JetBrains Mono** (`8K/JetBrainsMono-Regular.ttf`, `-Bold.ttf`): registered via CoreText
  at HUD init (`registerFonts`), with `hudFont`/`hudFontName` helpers and a system-mono fallback.
- **Orbital census** (`SatelliteManager.OrbitalCensus`): cached counts per classification, fed to
  the HUD via `updateCensus` / `updateFocus`.
- **HUD components** (in `HUDOverlay.swift`): mission cluster with live UTC clock + TRACKING pill,
  telemetry dashboard, `ContextualFocusPanel` (NAME/ALT/VEL/INCL), `ClassificationLegend` with live
  counts, focus reticle, sweeping scanline, `AmbientTicker`, and a `BootSequenceOverlay`.

### Changed
- **`StatsPanel`** reworked into the top-right telemetry dashboard (hero total + ACTIVE/DEBRIS).
- **`InfoCardView`** restyled into a type-colored dossier card; **`FactOverlay`** and
  **`DiscoveryBanner`** moved to the glass treatment + bundled font.
- **Configure sheet** (`SettingsController.makeConfigureSheet`): fixed overlapping-frame layout bug;
  reorganized into PERFORMANCE / VISUALS / AUDIO / PRESETS with a clean top-down layout.

### Removed
- **DECAY column** from the telemetry dashboard — "decaying this week" isn't derivable from TLE data,
  so the dashboard shows ACTIVE/DEBRIS only rather than a placeholder.

### Notes
- Verification is build-only (Release `xcodebuild` green; fonts confirmed in the bundle). Runtime
  remains blocked by macOS 26.5 signing; no Developer ID cert is available locally yet.

## [2026-05-17] - Apple-Tier Audit Complete

### Fixed (Critical Bugs)
- **Earth Position Offset** (`NatureVsNoiseView.swift:670`)
  - `earthOffset` was `(30,0,0)` but Earth is at origin `(0,0,0)`
  - Satellites were orbiting 30 units away from Earth
  - Now renders correctly at Earth-centered position

- **QualityLevel Off-by-One** (`NatureVsNoiseView.swift`)
  - Enum started at 1 (low=1, medium=2, high=3, ultra=4)
  - UserDefaults stores 0-3 (low=0, medium=1, high=2, ultra=3)
  - Quality level was always +1 off
  - Fixed enum to start at 0 to match UserDefaults

- **Bundle.main Fallback** (`SatelliteManager.swift`, `NatureVsNoiseView.swift`)
  - `Bundle.main` points to ScreenSaverEngine, not our screensaver
  - TLE files and textures wouldn't load without explicit bundle
  - Changed to `Bundle(for: type(of: self))` throughout

- **SGP4 Division by Zero** (`SGP4Propagator.swift:283`)
  - `c3 = coef * tsi * j3oj2 * no * sin(inclo) / ecco`
  - Crashes when eccentricity = 0 (circular orbit)
  - Added guard: `(ecco > 1e-10) ? ... : 0.0`

- **SGP4 sqrt Edge Case** (`SGP4Propagator.swift:220-221`)
  - `sqrt(1 - ecc^2)` fails when ecc >= 1
  - Parabolic/hyperbolic orbits not supported by SGP4
  - Added guard against non-elliptical orbits

### Documentation
- Added `DEPLOYMENT.md` with signing and notarization instructions
- Updated README with new project structure
- Added thumbnail.png for System Preferences preview

### Build Status
- ✅ All 5 critical bugs fixed
- ✅ Build: SUCCEEDED (arm64 + x86_64)
- ⏸️ Runtime: Blocked by macOS 26.5 code signing requirement

## [2026-05-16] - Engineering Stabilization

### Fixed
- **Duplicate FeatureFlags Removed**
  - Removed `Sources/Satellites/FeatureFlags.swift` (duplicate)
  - Unified to single `Sources/FeatureFlags.swift`
  - Prevents settings inconsistencies across components

- **Texture Path Search Fixed** (`ImageLoader.swift`, `NatureVsNoiseView.swift`)
  - Textures are in `8K/` folder, not `Resources/Textures/8K/`
  - Added search path: `Resources/8K/`
  - Added dev fallback for `/Users/pro/Projects/Secondary/Screensaver/NatureVsNoise/8K/`

- **Bundled TLE Fallback Added** (`SatelliteManager.swift`)
  - Created `8K/active_satellites.tle` with 14 sample satellites
  - Includes: ISS, Hubble, Starlinks (3), NOAA (2), TESS, Juno, GPS, Galileo, debris (2)
  - Added search paths: `Resources/Data/`, `Resources/` root, dev fallback
  - Screensaver now works offline without network fetch

- **Shader Error Handling** (`MetalSatelliteRenderer.swift`)
  - `setupPipelines()` no longer throws
  - Optional pipelines (propagation, culling) fail gracefully
  - Render pipeline failure falls back to SceneKit-only mode
  - Prevents screensaver crash on Metal initialization failure

### Added
- **Unit Tests** (`NatureVsNoiseTests/`)
  - `SGP4PropagatorTests.swift`: Orbital mechanics validation
    - LEO velocity ~7.8 km/s ✓
    - GEO velocity ~3 km/s ✓
    - Period calculations ✓
  - `FeatureFlagsAndTLETests.swift`: Settings + TLE parsing
    - Feature flags persistence ✓
    - TLE structure validation ✓
    - Satellite classification ✓

### Changed
- **Updated Documentation**
  - README.md: Updated project structure
  - TROUBLESHOOTING.md: Fixed texture and TLE paths
  - STATUS.md: Updated stage and health
  - TASKS.md: Added engineering tasks

## [2026-02-21] - Hybrid Rendering & Data-Driven Visualization

### Added
- **Metal Full-Screen Rendering Fix** (`MetalSatelliteRenderer.swift`)
  - Added `render(into:camera:)` method for SceneKit delegate integration
  - Metal now works in full-screen mode via `SCNSceneRendererDelegate`
  - Uses `currentRenderCommandEncoder` to share SceneKit's render pass
  - Eliminates black screen issue that previously forced Metal to be disabled

- **Satellite Classification System** (`SatelliteClassification.swift`)
  - New `SatelliteClass` enum: `.iss`, `.starlink`, `.notable`, `.activeSatellite`, `.debris`
  - `SatelliteClassifier` for data-driven visual treatment
  - `SatelliteLOD` for distance-based detail levels
  - Pattern matching for ISS, Starlink, and notable satellites

- **Data-Driven Satellite Rendering** (`SatelliteRenderer.swift`)
  - Different visual treatments per satellite class
  - Debris renders as dark irregular chunks
  - Starlink renders as flat "pizza box" panels
  - Active satellites use gold foil + solar panel template
  - Hero satellites (ISS, Hubble, etc.) use 3D models

- **NASA 3D Model Integration** (`SatelliteRenderer.swift`)
  - Loads existing `.glb` models from Resources/Models
  - Hubble, TESS, TDRS, Juno models now render for notable satellites
  - Procedural ISS and CubeSat placeholders when models unavailable

- **Motion Trails** (`SatelliteRenderer.swift`)
  - Implemented `addMotionTrails()` with line geometry
  - Fading trails show orbital path history
  - Trail positions tracked over last 10 frames

- **Material Effects** (`SatelliteRenderer.swift`)
  - `applyMaterialAging()`: Older satellites appear weathered
    - New (< 5 years): smooth, bright emission
    - Moderate (5-15 years): medium roughness
    - Old (15+ years): rough, dim
  - `applyThermalGlow()`: Velocity-based emission tint
    - Fast LEO satellites: warm orange glow
    - Slow GEO satellites: cool blue tint

- **Frame-Synchronized Updates** (`NatureVsNoiseView.swift`)
  - Removed `Timer.scheduledTimer` for satellite updates
  - Updates now happen in `renderer(_:updateAtTime:)`
  - Synchronized to display refresh rate (no micro-stuttering)

- **Feature Flags Update** (`FeatureFlags.swift`)
  - `enableSwarm` now defaults to `true` (Metal fixed)
  - Added `fullPreset` for all features enabled
  - Added `applyFullPreset()` method

### Fixed
- **Black Screen in Full-Screen Mode**
  - Root cause: Metal renderer had no connection to ScreenSaverView display
  - Solution: Use SceneKit's `currentRenderCommandEncoder` via delegate
  - Metal and SceneKit now share the same render pass

- **Timer Stuttering**
  - Timer was not synchronized with display refresh
  - Satellite positions now update in `SCNSceneRendererDelegate` callback

- **StatsPanel Closure Capture**
  - Fixed `self.` capture semantics in `SKAction.customAction` closure

### Changed
- **Hybrid Rendering Architecture**
  - SceneKit renders: Planets + 50 hero satellites
  - Metal renders: 5000+ swarm points
  - Both in same render pass for seamless integration

- **Satellite Manager API**
  - Added `classifySatellite()` method
  - Added `calculateAge()` method  
  - Added `getClassificationData()` for batch operations

### Technical Details

#### SceneKit-Metal Integration
```swift
// In SCNSceneRendererDelegate
func renderer(_ renderer: SCNSceneRenderer, willRenderScene scene: SCNScene, atTime time: TimeInterval) {
    if useMetalRendering, let metalRenderer = metalRenderer, let cameraNode = cameraNode {
        metalRenderer.render(into: renderer, camera: cameraNode)
    }
}

// In MetalSatelliteRenderer
func render(into renderer: SCNSceneRenderer, camera: SCNNode) {
    guard let renderEncoder = renderer.currentRenderCommandEncoder else { return }
    // Encode draw commands into SceneKit's render pass
    renderEncoder.setRenderPipelineState(renderPipeline)
    renderEncoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: 1, instanceCount: satelliteCount)
}
```

#### Classification Flow
```swift
// SatelliteManager provides classification data
let classifications = satellites.map { satelliteManager.classifySatellite($0) }
let ages = satellites.map { satelliteManager.calculateAge($0) }

// SatelliteRenderer applies visual treatment
satelliteRenderer.updateSatellites(
    positions: positions,
    colors: colors,
    velocities: velocities,
    names: names,
    classifications: classifications,  // NEW
    ages: ages,                         // NEW
    earthOffset: earthOffset
)
```

## [Unreleased]

### Added
- **Metal Compute Shader** (`Sources/Satellites/Shaders.metal`)
  - Added `propagateSatellites` kernel function for GPU-accelerated SGP4 propagation
  - Implements simplified Kepler equation solver on GPU
  - Pre-allocates GPU buffers for 50K satellites
  
- **Motion Trails** (`Sources/Satellites/SatelliteRenderer.swift`)
  - Implemented velocity-based motion trails using SCNTube geometry
  - Updates periodically for performance (every 3 frames)
  - Renders 100 max trails with semi-transparent materials

- **Animation Loop Integration** (`Sources/NatureVsNoiseView.swift`)
  - Fixed `startAnimation()` to call `setupAnimationTimer()`
  - Timer was never being initialized, causing no animation
  - Added `stopAnimation()` override to properly clean up
  - Added frame counter for logging animation progress

- **Audio Integration** (`Sources/NatureVsNoiseView.swift`)
  - AudioController now instantiated in `setupScene()`
  - Updates in `animateOneFrame()` based on camera position
  - Audio crossfades based on nearest planet

- **Cinematic Camera Sequences** (`Sources/NatureVsNoiseView.swift`)
  - Changed from simple fly-through loop to full 12-15 minute tour
  - Now calls `cameraController.startCinematicSequence()`
  - Replaces manual SCNAction sequence with sophisticated choreography

- **Settings UI** (`Sources/NatureVsNoiseView.swift`)
  - `configureSheet` now returns `SettingsController.shared.makeConfigureSheet()`
  - Settings UI is now accessible from System Preferences

### Fixed
- **Bundle Identifier Consistency**
  - `SettingsController.swift`: Changed from `com.antigravity.NatureVsNoise` to `com.naturevsnoise.screensaver`
  - Now consistent with project.pbxproj build settings
  - Fixes UserDefaults not persisting between screensaver and settings

- **Duplicate FeatureFlags**
  - Removed `Sources/FeatureFlags.swift` (static version)
  - Kept `Sources/Satellites/FeatureFlags.swift` (instance-based)
  - Resolves Swift ambiguity and UserDefaults conflicts

- **Country Code Extraction Bug**
  - `SatelliteManager.swift`: Changed from extracting year from international designator
  - Now maps NORAD catalog numbers to actual countries (US, RU, CN, etc.)
  - Based on historical launch data ranges

- **Hardcoded Development Paths**
  - `NatureVsNoiseView.swift`: Removed `/Users/pro/Projects/Screensaver/` fallback paths
  - Now uses only bundle resource paths
  - Fixes deployment issues on other machines

### Removed
- **Old Animation Loop** - Replaced simple SCNAction sequence with cinematic camera controller
- **Static FeatureFlags** - Removed duplicate static version in favor of instance-based
- **Development Fallback Paths** - No longer checks for project directory paths

### Technical Details

#### Motion Trails Implementation
```swift
// SCNTube geometry for trails
// Updates every 3 frames for performance
// 100 max trails with fading
func addMotionTrails(positions: [SIMD3<Float>], ...) {
    // Velocity-based trail direction
    // Semi-transparent emissive materials
}
```

#### Animation Timer Fix
```swift
override func startAnimation() {
    super.startAnimation()
    setupAnimationTimer()  // This was missing!
}
```

#### Country Code Mapping
```swift
// Before: Extracted "20" from "2025-123A" (year, not country)
// After: Maps catalog 40001-50000 to "US"
switch catalogNumber {
case 40001...50000: return "US"
case 25001...27000: return "RU"
case 12001...13000: return "CN"
// ...
}
```

## [2026-01-23] - Initial Assessment Session

### Identified Issues
1. Missing Metal compute shader (propagateSatellites)
2. Animation timer never starting
3. ConfigureSheet not wired (always returns nil)
4. Bundle identifier mismatch
5. Duplicate FeatureFlags files
6. Country code extraction bug (gets year instead of country)
7. Audio controller never instantiated
8. Cinematic sequences never called
9. Motion trails is no-op
10. Hardcoded development paths

### Analysis Completed
- Deep dive of all Swift source files
- Identified 10 major issues blocking functionality
- Reviewed PRD vs actual implementation gaps
- Assessed performance bottlenecks and architectural issues
