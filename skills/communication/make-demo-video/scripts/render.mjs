#!/usr/bin/env node
// Pages HTML des séquences -> MP4, image par image (Playwright + ffmpeg).
// Usage : node render.mjs <dossier_seq> <scene.html>...   écrit <dossier_seq>/<id>.mp4, id = nom de la page sans .html.
// Jusqu'à `video.parallel` séquences à la fois (config.json). Avant chaque rendu supplémentaire, la mémoire libre est lue
// (memory_pressure) : sous `video.min_free_memory` %, une seule séquence à la fois. Un échec nomme la séquence fautive,
// laisse finir les rendus déjà lancés, n'en lance plus de nouveau, et ne laisse aucun MP4 tronqué (chaque rendu écrit
// <id>.mp4.part, renommé à la fin).
import { execFileSync, spawn } from 'node:child_process';
import { once } from 'node:events';
import { existsSync, mkdirSync, readFileSync, renameSync, rmSync } from 'node:fs';
import { basename, dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { chromium } from 'playwright';

const SKILL = join(dirname(fileURLToPath(import.meta.url)), '..');
const cfg = JSON.parse(readFileSync(join(SKILL, 'config.json'), 'utf8')).video;
const [seqArg, ...sceneArgs] = process.argv.slice(2);
if (!seqArg || !sceneArgs.length) { console.error('Usage : node render.mjs <dossier_seq> <scene.html>...'); process.exit(1); }
const jobs = sceneArgs.map((s) => ({ id: basename(s, '.html'), scene: resolve(s), out: resolve(seqArg, `${basename(s, '.html')}.mp4`) }));
mkdirSync(resolve(seqArg), { recursive: true });

const font = (family, file) => `@font-face { font-family: '${family}'; font-weight: 100 900; src: url(data:font/ttf;base64,${readFileSync(join(SKILL, 'assets/fonts', file)).toString('base64')}) format('truetype'); }`;

// Ouverture de la bouche image par image, d'après le volume réel de la voix (0 = silence, 1 = voix forte).
// Moyenne glissante sur ~170 ms : la bouche suit les syllabes sans battre à chaque vibration.
function mouthEnvelope(wav, fps) {
  const rate = 16000, per = rate / fps;
  const pcm = execFileSync('ffmpeg', ['-v', 'error', '-i', wav, '-f', 's16le', '-ac', '1', '-ar', String(rate), '-'], { maxBuffer: 1 << 28 });
  const s = new Int16Array(pcm.buffer, pcm.byteOffset, pcm.length >> 1);
  const rms = [];
  for (let i = 0; i * per < s.length; i++) {
    let sum = 0, n = 0;
    for (let j = Math.floor(i * per); j < Math.min(s.length, (i + 1) * per); j++, n++) sum += s[j] * s[j];
    rms.push(Math.sqrt(sum / Math.max(n, 1)));
  }
  const half = Math.round(0.085 * fps);
  const smooth = rms.map((_, i) => { const w = rms.slice(Math.max(0, i - half), i + half + 1); return w.reduce((a, b) => a + b, 0) / w.length; });
  const ref = [...smooth].sort((a, b) => a - b)[Math.floor(smooth.length * 0.95)] || 1;
  return smooth.map((x) => +Math.min(1, x / ref).toFixed(3));
}

// Mémoire libre de la machine en % (macOS). Illisible = 0 : une séquence à la fois.
function freeMemory() {
  try { return Number(/free percentage: (\d+)%/.exec(execFileSync('memory_pressure', { encoding: 'utf8' }))?.[1] ?? 0); } catch { return 0; }
}

const failures = []; // séquences en échec ; plus aucun rendu n'est lancé après le premier, ceux en vol vont au bout
const skipped = []; // séquences jamais lancées à cause d'un échec

async function render(browser, { scene, out }, started) {
  const page = await browser.newPage({ viewport: { width: cfg.width, height: cfg.height }, deviceScaleFactor: 1 });
  const part = `${out}.part`;
  let ff, done;
  try {
    const errors = [];
    page.on('pageerror', (e) => errors.push(e.message));
    await page.goto(pathToFileURL(scene).href);
    await page.addStyleTag({ content: font('Outfit', 'Outfit.ttf') + font('Inter', 'Inter.ttf') + font('JetBrains Mono', 'JetBrainsMono.ttf') });

    const S = await page.evaluate(() => ({ voice: window.SCENE?.voice }));
    if (S.voice === undefined) throw new Error(`${scene} : window.SCENE.voice manquant`);
    const avatarFile = join(SKILL, 'assets/presenter.svg');
    const voiceJson = S.voice && resolve(dirname(scene), `${S.voice}.json`);
    if (voiceJson && !existsSync(voiceJson)) throw new Error(`Transcription introuvable : ${voiceJson} (lance transcribe.py)`);
    const voice = voiceJson ? JSON.parse(readFileSync(voiceJson, 'utf8')) : { words: [], duration: 0 };
    const voiceWav = S.voice && resolve(dirname(scene), `${S.voice}.wav`);
    if (voiceWav && !existsSync(voiceWav)) throw new Error(`Voix introuvable : ${voiceWav} (lance tts.py)`);
    const mouth = voiceWav ? mouthEnvelope(voiceWav, cfg.fps) : [];

    const duration = await page.evaluate(({ svg, voice, mouth, fps, offset, tail }) => {
      document.getElementById('vds-avatar').innerHTML = svg;
      Object.assign(window.SCENE, { words: voice.words, voiceDuration: voice.duration, mouth, fps, voiceOffset: offset, tail });
      return window.setup();
    }, { svg: readFileSync(avatarFile, 'utf8'), voice, mouth, fps: cfg.fps, offset: cfg.voice_offset, tail: cfg.tail });
    await page.evaluate(() => document.fonts.ready);
    const broken = await page.evaluate(() => Promise.all([...document.images].map((i) => i.decode().then(() => null, () => i.getAttribute('src')))));
    if (broken.some(Boolean)) throw new Error(`Image introuvable : ${broken.filter(Boolean).join(', ')} (lance capture.mjs)`);
    if (errors.length) throw new Error(`Erreur JS dans la page : ${errors.join(' | ')}`);

    const frames = Math.round(duration * cfg.fps);
    ff = spawn('ffmpeg', ['-y', '-v', 'error', '-f', 'image2pipe', '-framerate', String(cfg.fps), '-c:v', 'mjpeg', '-i', '-',
      '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '18', '-pix_fmt', 'yuv420p', '-r', String(cfg.fps), '-f', 'mp4', part], { stdio: ['pipe', 'inherit', 'inherit'] });
    ff.stdin.on('error', () => {}); // ffmpeg mort en cours de route : son code de sortie, via `done`, dit pourquoi
    done = new Promise((ok, ko) => ff.on('close', (c) => (c === 0 ? ok() : ko(new Error(`ffmpeg a échoué (${c})`)))));
    done.catch(() => {}); // attendu plus bas ; évite un rejet non suivi si la page échoue avant

    for (let i = 0; i < frames; i++) {
      await page.evaluate((t) => window.render(t), i / cfg.fps);
      const jpg = await page.screenshot({ type: 'jpeg', quality: cfg.jpeg_quality });
      if (!ff.stdin.write(jpg)) await Promise.race([once(ff.stdin, 'drain'), done]);
      if (i === 0) started(); // Chromium et ffmpeg tournent : la mémoire qu'ils prennent compte dans la lecture suivante
      if (errors.length) throw new Error(`Erreur JS à t=${(i / cfg.fps).toFixed(2)} s : ${errors.join(' | ')}`);
    }
    ff.stdin.end();
    await done;
    renameSync(part, out);
    console.log(`${out}\t${frames} images\t${(frames / cfg.fps).toFixed(2)} s`);
  } catch (e) {
    if (ff) { ff.kill('SIGKILL'); await done.catch(() => {}); }
    rmSync(part, { force: true });
    throw e;
  } finally {
    await page.close();
  }
}

const browser = await chromium.launch();
try {
  const running = new Set();
  for (const [i, job] of jobs.entries()) {
    while (running.size) {
      if (running.size < cfg.parallel) {
        const free = freeMemory();
        if (free >= cfg.min_free_memory) break;
        console.error(`Mémoire libre ${free} % (seuil ${cfg.min_free_memory} %) : ${job.id} attend la fin des rendus en cours.`);
      }
      await Promise.race(running);
    }
    if (failures.length) { skipped.push(...jobs.slice(i).map((j) => j.id)); break; } // un échec : les rendus en vol vont au bout, on n'en lance plus
    let started;
    const launched = new Promise((r) => (started = r));
    const p = render(browser, job, started)
      .catch((e) => { failures.push(`Échec de la séquence ${job.id} : ${e.message}`); })
      .finally(() => running.delete(p));
    running.add(p);
    await Promise.race([launched, p]); // la mémoire se relit une fois ce rendu vraiment lancé (première image écrite)
  }
  await Promise.all(running);
} finally {
  await browser.close();
}
if (failures.length) {
  const unlaunched = skipped.length ? `\nSéquences non lancées : ${skipped.join(', ')}.` : '';
  console.error(`${failures.join('\n')}${unlaunched}\nAucune séquence inachevée n'a été écrite dans ${resolve(seqArg)}.`);
  process.exit(1);
}
