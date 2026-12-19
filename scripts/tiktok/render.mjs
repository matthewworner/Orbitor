// Render an EVERYTHING IN ORBIT episode: the caption overlay (episode.html?ep=N) over screensaver
// footage frames, to a 1080x1920 60fps MP4 with synthesized foley.
// Usage: node render.mjs <ep 1-5> <footageDir with frame_00000.png…> [out.mp4]
// Footage: NVN_VIDEO_FPS=30 NVN_VIDEO_HUD=0 NVN_DIRECTOR_OFFSET=<shot> SaverPreview <saver> <dir> 28 1 540 960
// (840 frames, played at 60 fps = 14 s at double speed). Adapted from Thumb/tiktok/episodes/render.mjs.
// Needs: ffmpeg on PATH, Playwright's chromium headless shell in ~/Library/Caches/ms-playwright.
import { spawn, execFileSync } from 'node:child_process';
import { writeFileSync, mkdtempSync, readdirSync, existsSync } from 'node:fs';
import { join, resolve, basename } from 'node:path';
import { tmpdir, homedir } from 'node:os';
import { pathToFileURL } from 'node:url';

const ep = Number(process.argv[2] || 1);
const footage = resolve(process.argv[3]);
const page = resolve(import.meta.dirname, 'episode.html');
const out = resolve(process.argv[4] || `orbit-ep${String(ep).padStart(2, '0')}-1080x1920-60fps.mp4`);
const FPS = 60, SR = 48000;

function findChrome() {
  const root = join(homedir(), 'Library/Caches/ms-playwright');
  for (const d of readdirSync(root).filter(n => n.startsWith('chromium_headless_shell')).sort().reverse()) {
    for (const sub of readdirSync(join(root, d))) {
      const p = join(root, d, sub, 'chrome-headless-shell');
      if (existsSync(p)) return p;
    }
  }
  throw new Error('chrome-headless-shell not found');
}

const work = mkdtempSync(join(tmpdir(), 'thumb-render-'));
const port = 9300 + Math.floor(Math.random() * 500);
const chrome = spawn(findChrome(), ['--headless', '--disable-gpu', '--hide-scrollbars', `--remote-debugging-port=${port}`,
  `--user-data-dir=${join(work, 'profile')}`, '--window-size=1080,1920', 'about:blank'], { stdio: 'ignore' });

let target;
for (let i = 0; i < 100 && !target; i++) {
  try { target = (await (await fetch(`http://127.0.0.1:${port}/json/list`)).json()).find(t => t.type === 'page'); }
  catch { await new Promise(r => setTimeout(r, 100)); }
}
const ws = new WebSocket(target.webSocketDebuggerUrl);
await new Promise(r => ws.addEventListener('open', r, { once: true }));
let seq = 0; const pending = new Map();
ws.addEventListener('message', e => { const m = JSON.parse(e.data); if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); } });
const send = (method, params = {}) => new Promise(r => { const id = ++seq; pending.set(id, r); ws.send(JSON.stringify({ id, method, params })); });
const evaluate = async expr => {
  const m = await send('Runtime.evaluate', { expression: expr, returnByValue: true, awaitPromise: true });
  if (m.result?.exceptionDetails) throw new Error(JSON.stringify(m.result.exceptionDetails));
  return m.result.result.value;
};

await send('Page.enable');
await send('Page.navigate', { url: pathToFileURL(page).href + `?ep=${ep}&capture` });
for (let i = 0; i < 100; i++) { if (await evaluate('typeof window.renderFrame === "function"').catch(() => false)) break; await new Promise(r => setTimeout(r, 100)); }
await evaluate('document.fonts.ready.then(() => true)');
const dur = await evaluate('window.DUR');
const events = await evaluate('window.EVENTS');

// STILLS=2,6,12 node render.mjs …: write those moments as PNGs beside out (overlay on footage) and stop.
if (process.env.STILLS) {
  for (const t of process.env.STILLS.split(',').map(Number)) {
    const url = await evaluate(`renderFrame(${t}); document.getElementById('c').toDataURL('image/png')`);
    const ovl = join(work, `o${t}.png`), still = out.replace(/\.mp4$/, `-t${t}.png`);
    writeFileSync(ovl, Buffer.from(url.slice(url.indexOf(',') + 1), 'base64'));
    const bg = join(footage, `frame_${String(Math.min(839, Math.round(t * FPS))).padStart(5, '0')}.png`);
    execFileSync('ffmpeg', ['-loglevel', 'error', '-y', '-i', bg, '-i', ovl, '-filter_complex', 'overlay', still]);
    console.log(still);
  }
  ws.close(); chrome.kill(); process.exit(0);
}

// ---------- foley ----------
const N = Math.round(dur * SR), L = new Float32Array(N), R = new Float32Array(N);
let seed = 1234; const rand = () => { seed = (seed * 1664525 + 1013904223) >>> 0; return seed / 4294967296 * 2 - 1; };
const add = (i, v, pan = 0) => { if (i >= 0 && i < N) { L[i] += v * (1 - Math.max(0, pan)); R[i] += v * (1 + Math.min(0, pan)); } };
for (const ev of events) {
  const s0 = Math.round(ev.t * SR);
  if (ev.type === 'thump') {
    let ph = 0;
    for (let k = 0; k < SR * 0.4; k++) { const t = k / SR, f = 42 + 130 * Math.exp(-t * 20); ph += 2 * Math.PI * f / SR;
      add(s0 + k, Math.sin(ph) * Math.exp(-t * 8) * 0.9 + (k < 240 ? rand() * 0.35 * (1 - k / 240) : 0)); }
  }
  if (ev.type === 'swipe' || ev.type === 'whoosh') {
    const d = ev.dur || 0.4, n = Math.round(SR * d); let lp = 0, bp = 0;
    for (let k = 0; k < n; k++) { const u = k / n, fc = ev.type === 'swipe' ? 500 + 3800 * u : 300 + 2200 * Math.sin(u * Math.PI);
      const f = 2 * Math.sin(Math.PI * fc / SR); const x = rand(); lp += f * bp; const hp = x - lp - 0.5 * bp; bp += f * hp;
      add(s0 + k, bp * Math.pow(Math.sin(u * Math.PI), 1.4) * (ev.type === 'swipe' ? 0.5 : 0.4), ev.type === 'swipe' ? (u - 0.5) * 0.6 : 0); }
  }
  if (ev.type === 'tick') {
    for (let k = 0; k < SR * 0.05; k++) { const t = k / SR; add(s0 + k, Math.sin(2 * Math.PI * 2300 * t) * Math.exp(-t * 110) * 0.45 + (k < 150 ? rand() * 0.3 : 0)); }
  }
  if (ev.type === 'pop') {
    let ph = 0;
    for (let k = 0; k < SR * 0.25; k++) { const t = k / SR, f = 480 + 1100 * Math.min(1, t / 0.08); ph += 2 * Math.PI * f / SR;
      add(s0 + k, (Math.sin(ph) + 0.35 * Math.sin(2 * ph)) * Math.exp(-t * 16) * 0.55); }
  }
  if (ev.type === 'babble') {
    // Muffled voice: band-passed noise with a syllable envelope, no words. dur in seconds, pitch scales the band.
    const n = Math.round(SR * (ev.dur || 1)), pitch = ev.pitch || 1; let lp = 0, bp = 0, syl = 0, sylLen = 1, sylAmp = 0;
    for (let k = 0; k < n; k++) {
      if (--syl <= 0) { sylLen = Math.round(SR * (0.09 + Math.abs(rand()) * 0.16)); syl = sylLen; sylAmp = Math.abs(rand()) < 0.12 ? 0 : 0.5 + Math.abs(rand()) * 0.5; }
      const ph = 1 - syl / sylLen, env = Math.sin(ph * Math.PI) * sylAmp, fc = (420 + 380 * Math.sin(k / SR * 7.3)) * pitch;
      const f = 2 * Math.sin(Math.PI * fc / SR); const x = rand(); lp += f * bp; const hp = x - lp - 0.7 * bp; bp += f * hp;
      const edge = Math.min(1, k / (SR * 0.05), (n - k) / (SR * 0.05));
      add(s0 + k, bp * env * edge * 0.55);
    }
  }
  if (ev.type === 'drone') {
    // Space bed: two low sines a fifth apart, swelling slowly, over soft filtered air.
    const n = Math.round(SR * ev.dur); let lp = 0;
    for (let k = 0; k < n; k++) { const t = k / SR, env = Math.min(1, t / 1.5, (ev.dur - t) / 1.2) * (0.75 + 0.25 * Math.sin(t * 0.9));
      lp += 0.02 * (rand() - lp);
      const v = (Math.sin(2 * Math.PI * 55 * t) * 0.5 + Math.sin(2 * Math.PI * 82.4 * t + Math.sin(t * 0.7)) * 0.32 + lp * 1.6) * env * 0.16;
      add(s0 + k, v, Math.sin(t * 0.5) * 0.25); }
  }
  if (ev.type === 'beep') {
    for (let k = 0; k < SR * 0.13; k++) { const t = k / SR; add(s0 + k, Math.sin(2 * Math.PI * (ev.f || 1760) * t) * Math.min(1, t / 0.004) * Math.exp(-t * 14) * 0.5); }
  }
  if (ev.type === 'sparkle') {
    for (let j = 0; j < 7; j++) { const o = Math.round(SR * (j * 0.085)), f = 2400 + j * 310;
      for (let k = 0; k < SR * 0.18; k++) { const t = k / SR; add(s0 + o + k, Math.sin(2 * Math.PI * f * t) * Math.exp(-t * 26) * 0.22, j % 2 ? 0.4 : -0.4); } }
  }
}
let peak = 1e-6; for (let i = 0; i < N; i++) peak = Math.max(peak, Math.abs(L[i]), Math.abs(R[i]));
const gain = 0.89 / peak, wav = Buffer.alloc(44 + N * 4);
wav.write('RIFF', 0); wav.writeUInt32LE(36 + N * 4, 4); wav.write('WAVEfmt ', 8); wav.writeUInt32LE(16, 16); wav.writeUInt16LE(1, 20); wav.writeUInt16LE(2, 22);
wav.writeUInt32LE(SR, 24); wav.writeUInt32LE(SR * 4, 28); wav.writeUInt16LE(4, 32); wav.writeUInt16LE(16, 34); wav.write('data', 36); wav.writeUInt32LE(N * 4, 40);
for (let i = 0; i < N; i++) { wav.writeInt16LE(Math.round(Math.max(-1, Math.min(1, L[i] * gain)) * 32767), 44 + i * 4); wav.writeInt16LE(Math.round(Math.max(-1, Math.min(1, R[i] * gain)) * 32767), 46 + i * 4); }
const wavPath = out.replace(/\.mp4$/, '-foley.wav');
writeFileSync(wavPath, wav);

// ---------- frames -> ffmpeg ----------
const ff = spawn('ffmpeg', ['-loglevel', 'error', '-y', '-framerate', String(FPS), '-i', join(footage, 'frame_%05d.png'),
  '-f', 'image2pipe', '-framerate', String(FPS), '-c:v', 'png', '-i', '-', '-i', wavPath,
  '-filter_complex', '[0:v][1:v]overlay=format=auto,format=yuv420p[v]', '-map', '[v]', '-map', '2:a', '-c:v', 'libx264', '-preset', 'slow', '-crf', '21', '-maxrate', '24M', '-bufsize', '48M', '-pix_fmt', 'yuv420p', '-profile:v', 'high', '-c:a', 'aac', '-b:a', '192k',
  '-shortest', '-movflags', '+faststart', out], { stdio: ['pipe', 'inherit', 'inherit'] });
const frames = Math.round(dur * FPS);
for (let f = 0; f < frames; f++) {
  const url = await evaluate(`renderFrame(${f / FPS}); document.getElementById('c').toDataURL('image/png')`);
  const buf = Buffer.from(url.slice(url.indexOf(',') + 1), 'base64');
  if (!ff.stdin.write(buf)) await new Promise(r => ff.stdin.once('drain', r));
  if (f % 120 === 0) process.stdout.write(`frame ${f}/${frames}\n`);
}
ff.stdin.end();
await new Promise(r => ff.on('close', r));
ws.close(); chrome.kill();
console.log(`MP4: ${out}\nWAV: ${wavPath}`);
console.log(execFileSync('ffprobe', ['-v', 'error', '-show_entries', 'stream=codec_name,width,height,r_frame_rate:format=duration,size', '-of', 'compact', out]).toString());
