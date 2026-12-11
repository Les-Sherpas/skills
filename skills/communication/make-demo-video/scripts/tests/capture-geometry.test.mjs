// Repères : visibilité et rognage tels que capture.mjs les applique.
import test from 'node:test';
import assert from 'node:assert/strict';
import { isOnScreen, markBox } from '../capture-geometry.mjs';

const PAGE = { width: 1440, height: 890 };
const SCALE = 1200 / 1440;

test('un élément hors de l’écran à gauche ne compte pas comme visible', () => {
  assert.equal(isOnScreen({ x: -300, y: 100, width: 300, height: 40 }, PAGE), false);
});

test('un élément à moitié sorti à gauche est visible et rogné à la fenêtre', () => {
  const box = { x: -100, y: 100, width: 400, height: 40 };
  assert.equal(isOnScreen(box, PAGE), true);
  const mark = markBox(box, PAGE, SCALE);
  // Les bords sont arrondis puis soustraits : height = arrondi(bas) - arrondi(haut), une propriété voulue.
  assert.equal(mark.x, 0);
  assert.equal(mark.width, Math.round(300 * SCALE));
  assert.equal(mark.y, Math.round(100 * SCALE));
  assert.equal(mark.y + mark.height, Math.round(140 * SCALE));
});

test('un tableau plus large que la fenêtre se cadre sur sa partie visible', () => {
  const mark = markBox({ x: 267, y: 190, width: 2808, height: 60 }, PAGE, SCALE);
  assert.equal(mark.x, Math.round(267 * SCALE));
  assert.equal(mark.x + mark.width, 1200, 'le bord droit tombe sur celui de la fenêtre');
  assert.equal(mark.height, Math.round(60 * SCALE));
});

test('la hauteur n’est pas rognée : v.frame tranche (scroll ou partie visible)', () => {
  const mark = markBox({ x: 0, y: 600, width: 1200, height: 1000 }, PAGE, SCALE);
  assert.equal(mark.y, Math.round(600 * SCALE));
  assert.equal(mark.height, Math.round(1000 * SCALE));
});

test('un élément entièrement sous l’écran est ignoré', () => {
  assert.equal(isOnScreen({ x: 100, y: 900, width: 200, height: 50 }, PAGE), false);
});

test('un élément de taille nulle est ignoré', () => {
  assert.equal(isOnScreen({ x: 100, y: 100, width: 0, height: 50 }, PAGE), false);
});

test('les bords arrondis ne laissent pas un repère dépasser la fenêtre', () => {
  const mark = markBox({ x: 10.6, y: 20.4, width: 1429.9, height: 30.2 }, PAGE, SCALE);
  assert.ok(mark.x >= 0 && mark.x + mark.width <= 1200, JSON.stringify(mark));
});
