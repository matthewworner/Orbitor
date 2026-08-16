# Visual overhaul — failed, reverted

**2026-08-16.** Working tree restored to `5eaabc9` (the 2026-08-08 satellite-rendering pass). Do not re-apply the uncommitted Atmosphere / SwarmCloud / HUDAct / camera-hold work.

## What was attempted

A four-frame cinematic pass (limb, glittering swarm shell, ground look-up, ISS lock), specified in an earlier version of this file and handed to Claude Code, then patched further in Cursor when that result did not impress.

## What actually shipped in preview

- Earth went **purple** (SceneKit shader modifiers written as GLSL; this SDK compiles them as Metal — the GPU error shader is magenta).
- Camera distance changes **did not apply** until `pointOfView` was forced; SceneKit was auto-fitting Earth, so the globe stayed huge across several “pull the camera back” installs.
- Once the camera finally bound, framing **overshot** (~60% smaller, not the requested 30%).
- Motion was **jittery**: HDR exposure hunting, quantized satellite updates, a yawing pivot, Earth spinning a full turn every 60s.
- The swarm-as-weather shell and directed 90s loop were never visually confirmed as the spec stills.

The user was unimpressed. The code was reverted rather than iterated further.

## Do not

- Re-implement from the old slice plan without a working preview loop (screenshot or sitting with the user).
- Report a visual fix as done from a green `xcodebuild` alone.
- Write GLSL SceneKit modifiers on this OS.
- Assume `SCNView.pointOfView` set in `init` sticks after the view gets a window.

The shipping screensaver is again the 2026-08-08 SceneKit swarm + Astra HUD on `astra-hud-redesign`.
