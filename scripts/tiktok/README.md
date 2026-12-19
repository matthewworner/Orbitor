# EVERYTHING IN ORBIT · TikTok series (9:16)

Five 14 s episodes, 1080×1920, 60 fps, each one fact from the screensaver. The footage is the real
saver; the captions are drawn on top. Same method as `Thumb/tiktok/episodes` (frame-exact canvas,
synthesized foley), but over footage instead of illustration.

| Ep | Tag | Shot (`shot`) | Fact |
|----|-----|---------------|------|
| 01 | THE COUNT | pole, 152 s | 34,431 objects circling Earth right now |
| 02 | THE JUNK | sunrise, 58 s | 17,454 debris vs 16,977 working satellites |
| 03 | THE BLUE BAND | dusk, 252 s | 11,158 of 16,977 working satellites are Starlink (2 in 3) |
| 04 | THE MOON | moonrise, 602 s | real direction and phase, shown closer |
| 05 | THE PLANETS | planetrise, 352 s | Saturn 1.4 bn km, Neptune 4.4 bn km, real direction |

Captions and counts live in `episodes.js`; the layout, sound cues and end card in `episode.html`.

## Make them

```zsh
SP=<scratch dir>; B=$SP/pbuild
# 1. build the saver + preview host (once)
PREVIEW_BUILD_DIR=$B scripts/preview/preview.sh $SP/x 3 1
# 2. film each shot: 840 frames, played back at 60 fps = 14 s at double speed, no HUD
NVN_VIDEO_FPS=30 NVN_VIDEO_HUD=0 NVN_DIRECTOR_OFFSET=152 $B/SaverPreview $B/Release/NatureVsNoise.saver $SP/foot/ep01 28 1 540 960
# 3. caption + foley + encode (about 3 min each)
node scripts/tiktok/render.mjs 1 $SP/foot/ep01 dist/tiktok/orbit-ep01-1080x1920-60fps.mp4
```

- Check layouts first: `STILLS=2.5,8.5,12.8 node render.mjs 1 <footage> <out.mp4>` writes PNGs.
- Preview captions live: open `episode.html?ep=2` (add `&t=6` to freeze).
- The camera loop picks a different planet each lap (lap 1 Jupiter, 2 Saturn and Neptune, 3 the
  Moon), so shot times only hold while `CameraDirector` is unchanged. Re-sweep with
  `NVN_VIDEO_FPS=0.1 … 700 1 540 960` and a contact sheet if it moves.
- Re-film before posting if the counts change: the footage, `episodes.js` and the tape must agree.

## On-screen rules

- Information stays inside x 60–940, y 150–1540 (TikTok's buttons and caption cover the rest).
- Hook first, no app name or link until the end card (per `App Store/Growth/TIKTOK_SLIDESHOW_STRATEGY.md`).
- No personal name on screen. Every number comes from the screensaver's CelesTrak data, dated.
- Anything not to scale says so ("shown closer").
