# Astra HUD — Design Reference

The screensaver's overlay UI ("Astra" mission-control HUD) is a native **SpriteKit** layer drawn on
top of the SceneKit + Metal scene. It was designed in Google Stitch (project *Astra Telemetry HUD
Overlay*) from base objects we uploaded, then re-implemented natively. The Stitch mockups live in
`docs/stitch-base/stitch-output/`; the prompts and base objects are in `docs/STITCH_PROMPTS.md` and
`docs/stitch-base/`.

> Stitch outputs HTML/CSS — it can't read SpriteKit. So the HUD is a *visual re-implementation* of
> the mockups, not a code import.

## Design tokens

All tokens live in `NatureVsNoise/Sources/UI/Themes/MissionControlTheme.swift`.

| Token | Value | Use |
|---|---|---|
| `primaryCyan` | `#00D4FF` | active elements, stats, ticker |
| `primarySoft` | `#A8E8FF` | titles, focus brackets, hero count |
| `natureBlue` | `#7FA8FF` | calm/ambient accent |
| `secondaryAmber` | `#FFB800` | notable satellites, dossier |
| `accentMagenta` | `#FF00AA` | ISS / crewed |
| `glassFill` | `rgba(8,16,32,0.78)` | panel fill |
| `labelScrim` | `rgba(5,10,20,0.76)` | pill backing for floating 3D scene labels |
| `glassBorder` | `rgba(255,255,255,0.14)` | hairline panel border |
| `bracketAccent` | `rgba(168,232,255,0.30)` | corner brackets |
| `hairline` | `rgba(255,255,255,0.15)` | row dividers |
| text primary / secondary / muted | white / 70% / 50% | values / readouts / labels |

Type: **JetBrains Mono** (bundled), tabular numerals. Scale — hero 28 · headline 18 · body 12 ·
label 11/10 · caps 9 · meta 8. Spacing — panel padding 12 · gap 8 · corner radius 6.

## Classification map (single source of truth)

`SatelliteClass` → HUD treatment, defined as an extension in `MissionControlTheme.swift`. Drives both
the classification legend and the dossier card accents.

| Class | Color | Legend code | Legend description (`legendDetail`) |
|---|---|---|---|
| `.iss` | gold `#FFD700` | `ISS` | the ISS; its 5 main modules are catalogued separately |
| `.starlink` | cyan `#00D4FF` | `STARLINK` | SpaceX internet satellites, ~550 km |
| `.notable` | green `#3CC878` | `NOTABLE` | GPS, Hubble, Tiangong, weather and Earth-observation satellites |
| `.activeSatellite` | white | `OTHER ACTIVE` | every other working satellite |
| `.debris` | red `#DC3C3C` | `DEBRIS` | dead satellites, rocket stages, fragments |

## Components

All in `NatureVsNoise/Sources/UI/`. The in-scene nodes (`GlassPanel`, `ContextualFocusPanel`,
`ClassificationLegend`, `BootSequenceOverlay`, `AmbientTicker`) live **inside** `HUDOverlay.swift` /
`Themes/MissionControlTheme.swift` rather than separate files — the Xcode project lists every source
file explicitly, so co-locating avoids `.pbxproj` edits.

| Component | Location | Stitch source | Notes |
|---|---|---|---|
| `GlassPanel` | `Themes/MissionControlTheme.swift` | (shared) | reusable fill + hairline + corner brackets |
| Mission cluster | `HUDOverlay.swift` | astra-hud-overlay | title + clock showing the *simulated* UTC time (`simDate`) + `100× SPEED` pill (`timeScale`) + footer: real app version and catalogue age (`provenance()`, from `SatelliteManager.catalogDate`) |
| `StatsPanel` (telemetry dashboard) | `Components/StatsPanel.swift` | orbital-census | hero total + colour-keyed ACTIVE / DEBRIS separated by a vertical hairline from EST. POSITION |
| `ContextualFocusPanel` | `HUDOverlay.swift` | astra-hud-overlay | `TRACKING · ISS` with gold ring icon matching on-screen ISS marker (STATION / ALT / VEL / INCL) |
| `ClassificationLegend` | `HUDOverlay.swift` | astra-hud-overlay | color chip + plain-English label + live count + two-line description (320 pt wide) |
| `SceneLabels` | `HUDOverlay.swift` | (new) | thread-safe (projected on render thread, applied on main) floating callouts with dark scrim pills: gold ring + "ISS · CREWED" (auto-flips left near screen edge), geostationary belt (hidden in tight telephoto planetrise shots, kept clear of all corner panels), and Moon + planets with real distance + collision avoidance. Hidden at `.minimal`. |
| Footer + bottom scrim | `HUDOverlay.swift` | (new) | dark vertical gradient scrim + two 10 pt lines: what is shown (`trackingStatement`) and what is not to scale (`scaleStatement`) |
| `FactOverlay` | `Components/FactOverlay.swift` | fact-* | 440×72 glass card, cyan category tag, multiline wrapping, repeating cadence |
| `AmbientTicker` | `HUDOverlay.swift` | ambient-ticker | dynamically centered slim rotating census stat / fact one-liner constrained between bottom panels |
| `BootSequenceOverlay` | `HUDOverlay.swift` | boot-sequence | clean 1.8 s opening title card (honest subtitle, no fake boot log) |
| Configure sheet | `SettingsController.swift` | config-sheet | AppKit, `Bundle(for:)` defaults, live-applies changes via notification; VISUALS / AUDIO / PRESETS |

### Data plumbing
`SatelliteManager.OrbitalCensus` (in `Sources/Satellites/SatelliteManager.swift`) tallies counts per
class via `SatelliteClassifier.classify`. It's cached and invalidated when `satellites` changes. The
main view (`NatureVsNoiseView.swift`) feeds it to the HUD each frame via `updateCensus` /
`updateFocus`, alongside the existing `updateCamera` / `updateStats`.

### Density levels
`InfoDensity` (`.minimal` / `.moderate` / `.educational`) gates which elements show, via
`HUDOverlay.updateVisibility()`. Minimal keeps only core panels; educational adds the fact card.

## Font bundling

`8K/JetBrainsMono-Regular.ttf` and `-Bold.ttf` are bundled as Copy-Bundle-Resources (added to
`project.pbxproj`). `MissionControlTheme.registerFonts(in:)` registers them with CoreText
(`CTFontManagerRegisterFontsForURL`, `.process` scope) at HUD init and captures their PostScript
names (`JetBrainsMono-Regular` / `-Bold`). `hudFont(...)` / `hudFontName(...)` return those, falling
back to the system monospaced font if registration fails — so a missing font degrades gracefully
rather than breaking the HUD.

## Known gaps
- **DECAY column removed.** "Decaying this week" isn't derivable from TLE data alone, so the
  telemetry dashboard is ACTIVE/DEBRIS only rather than showing a fake value.
- **No unit-test target.** Test files exist on disk but aren't wired to a runnable target; census /
  legend assertions were added to `NatureVsNoiseTests/FeatureFlagsAndTLETests.swift` ready for when a
  target is created.
- **Runtime unverified.** macOS 26.5 blocks unsigned screensavers; verification is build-only until
  the project is signed with a Developer ID cert + notarized. See `NatureVsNoise/DEPLOYMENT.md`.
