// Cadrage : exécute le gabarit livré (templates/scene.html) dans un DOM minimal et vérifie que la caméra
// place réellement toute la zone regardée dans la fenêtre 1200 × 742.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const VW = 1200, VH = 742;

// Le bloc de helpers du gabarit : celui qui expose window.VDS.
function loadTemplate() {
  const html = readFileSync(join(ROOT, 'templates', 'scene.html'), 'utf8');
  const inline = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map((m) => m[1]);
  const helpers = inline.find((s) => s.includes('window.VDS'));
  assert.ok(helpers, 'le gabarit doit définir window.VDS');
  const cameraEl = { style: {}, parentElement: { clientHeight: VH }, setAttribute() {} };
  const el = { style: {}, textContent: '', setAttribute() {}, getAttribute: () => null };
  const window = {};
  const context = vm.createContext({
    window,
    document: { getElementById: (id) => (id === 'vds-camera' ? cameraEl : el), querySelector: () => null },
    Math, Number, Object, Array, JSON, String, Infinity, console,
  });
  vm.runInContext(helpers, context, { filename: 'scene.html' });
  return { v: window.VDS, cameraEl };
}

const { v, cameraEl } = loadTemplate();

// Applique la caméra et relit la transformation réellement posée sur l'élément.
function transformAt(keys, t = 0) {
  v.camera(t, keys);
  const m = /translate\(([-\d.]+)px, ([-\d.]+)px\) scale\(([\d.]+)\)/.exec(cameraEl.style.transform);
  assert.ok(m, `transformation illisible : ${cameraEl.style.transform}`);
  return { tx: Number(m[1]), ty: Number(m[2]), s: Number(m[3]) };
}

// Coin du repère dans la fenêtre de la vidéo, une fois la caméra appliquée.
function onScreen(rect, { tx, ty, s }) {
  return { x0: tx + rect.x * s, x1: tx + (rect.x + rect.width) * s, y0: ty + rect.y * s, y1: ty + (rect.y + rect.height) * s };
}

function assertInside(rect, tr, tolerance = 1) {
  const r = onScreen(rect, tr);
  assert.ok(r.x0 >= -tolerance && r.x1 <= VW + tolerance, `hors cadre en x : ${JSON.stringify(r)}`);
  assert.ok(r.y0 >= -tolerance && r.y1 <= VH + tolerance, `hors cadre en y : ${JSON.stringify(r)}`);
}

test('sans repère, la caméra montre l’écran entier', () => {
  const tr = transformAt([[0, v.frame()]]);
  assert.ok(Math.abs(tr.s - 1) < 0.02, `zoom ${tr.s}`);
});

test('un repère isolé est cadré entier, au zoom maximal 1,7', () => {
  const rect = { x: 267, y: 192, width: 933, height: 40 };
  const tr = transformAt([[0, v.frame(rect)]]);
  assert.ok(tr.s > 1 && tr.s <= 1.7, `zoom ${tr.s}`);
  assertInside(rect, tr);
});

test('deux repères éloignés tiennent ensemble dans la fenêtre', () => {
  const titre = { x: 267, y: 7, width: 227, height: 23 };
  const ligne = { x: 267, y: 192, width: 933, height: 40 };
  const tr = transformAt([[0, v.frame(titre, ligne)]]);
  assertInside(titre, tr);
  assertInside(ligne, tr);
});

// Un repère qui occupe toute la fenêtre est déjà au zoom 1 : le léger mouvement permanent (jusqu'à 1,012) en rogne
// au plus 1,2 %, ce que les 28 px de marge de v.frame absorbent dès que le repère est plus petit que la fenêtre.
const BREATH = 0.013 * VW;

test('un tableau plus large que la fenêtre se cadre sur sa partie visible', () => {
  const rect = { x: 0, y: 190, width: 1200, height: 250 };
  const tr = transformAt([[0, v.frame(rect)]]);
  assertInside(rect, tr, BREATH);
});

test('une zone plus haute que la fenêtre ne lève pas : elle est cadrée sur sa partie visible', () => {
  const rect = { x: 0, y: 80, width: 1200, height: 1100 };
  const tr = transformAt([[0, v.frame(rect)]]);
  assert.ok(tr.s >= 1 && tr.s <= 1.7, `zoom ${tr.s}`);
  const visible = { x: 0, y: 80, width: 1200, height: VH - 80 };
  assertInside(visible, tr, BREATH);
});

test('un repère coupé par un bord alors qu’il tiendrait demande une recapture', () => {
  assert.throws(() => v.frame({ x: 40, y: 700, width: 300, height: 100 }), /coupé par un bord/);
});

test('un repère entièrement hors de l’écran est refusé', () => {
  assert.throws(() => v.frame({ x: 1300, y: 100, width: 100, height: 40 }), /entièrement hors de l'écran/);
});

test('le zoom reste dans les bornes 1 à 1,7 et cadre un petit repère', () => {
  const rect = { x: 600, y: 371, width: 40, height: 20 };
  const tr = transformAt([[0, v.frame(rect)]]);
  assert.ok(tr.s >= 1 && tr.s <= 1.7, `zoom ${tr.s}`);
  assertInside(rect, tr);
});
