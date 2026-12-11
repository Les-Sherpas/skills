import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { chapitres, horodatage, avecTitres } from '../chapitres.mjs';

test('la première séquence commence à 0:00', () => {
  assert.deepEqual(chapitres([{ titre: 'Intro', duree: 12 }]), ['0:00 Intro']);
});

test('les départs sont les sommes cumulées des durées réelles', () => {
  const l = chapitres([
    { titre: 'A', duree: 12.4 }, { titre: 'B', duree: 20.55 }, { titre: 'C', duree: 5 },
  ]);
  assert.deepEqual(l, ['0:00 A', '0:12 B', '0:32 C']); // 12,4 puis 32,95 : secondes tronquées
});

test('passage à la minute suivante, secondes sur deux chiffres', () => {
  const l = chapitres([
    { titre: 'A', duree: 59.9 }, { titre: 'B', duree: 0.1 }, { titre: 'C', duree: 60 }, { titre: 'D', duree: 1 },
  ]);
  assert.deepEqual(l, ['0:00 A', '0:59 B', '1:00 C', '2:00 D']);
});

test('pas de dérive flottante : 600 séquences de 0,1 s = 1:00 pile', () => {
  const dix = Array.from({ length: 600 }, (_, i) => ({ titre: String(i), duree: 0.1 }));
  assert.equal(chapitres(dix.concat([{ titre: 'fin', duree: 1 }])).at(-1), '1:00 fin');
});

test('horodatage au-delà de 10 minutes', () => {
  assert.equal(horodatage(605_000), '10:05');
});

test('les titres viennent de script.json par id, dans l\'ordre des séquences', () => {
  const script = [{ id: '00-intro', titre: 'Bienvenue' }, { id: '01-a', titre: ' Dépassement de forfait ' }];
  assert.deepEqual(
    chapitres(avecTitres(script, [{ id: '01-a', duree: 3 }, { id: '00-intro', duree: 4 }])),
    ['0:00 Dépassement de forfait', '0:03 Bienvenue'],
  );
});

test('un bloc sans titre fait échouer en nommant la séquence', () => {
  assert.throws(() => avecTitres([{ id: '01-a' }], [{ id: '01-a', duree: 1 }]), /Séquence 01-a/);
  assert.throws(() => avecTitres([{ id: '01-a', titre: '  ' }], [{ id: '01-a', duree: 1 }]), /Séquence 01-a/);
  assert.throws(() => avecTitres([], [{ id: '02-b', duree: 1 }]), /Séquence 02-b/);
});

test('le script en ligne de commande échoue sur un script.json absent ou un titre manquant', () => {
  const cli = fileURLToPath(new URL('../chapitres.mjs', import.meta.url));
  const d = mkdtempSync(join(tmpdir(), 'chap-'));
  try {
    const absent = spawnSync('node', [cli, join(d, 'nope.json')], { input: '1\t00-a\n', encoding: 'utf8' });
    assert.equal(absent.status, 1);
    assert.match(absent.stderr, /absent ou illisible/);
    writeFileSync(join(d, 's.json'), '[{"id":"00-a"}]');
    const sans = spawnSync('node', [cli, join(d, 's.json')], { input: '1\t00-a\n', encoding: 'utf8' });
    assert.equal(sans.status, 1);
    assert.match(sans.stderr, /Séquence 00-a/);
    writeFileSync(join(d, 's.json'), '[{"id":"00-a","titre":"Salut"}]');
    const ok = spawnSync('node', [cli, join(d, 's.json')], { input: '1.5\t00-a\n', encoding: 'utf8' });
    assert.equal(ok.stdout, '0:00 Salut\n');
  } finally { rmSync(d, { recursive: true }); }
});

test('appelé par un lien symbolique (installation du skill), le script écrit bien les chapitres', () => {
  const cli = fileURLToPath(new URL('../chapitres.mjs', import.meta.url));
  const d = mkdtempSync(join(tmpdir(), 'chap-lien-'));
  try {
    const lien = join(d, 'chapitres.mjs');
    symlinkSync(cli, lien);
    writeFileSync(join(d, 's.json'), '[{"id":"00-a","titre":"Salut"},{"id":"01-b","titre":"Suite"}]');
    const r = spawnSync('node', [lien, join(d, 's.json')], { input: '12.4\t00-a\n20.55\t01-b\n', encoding: 'utf8' });
    assert.equal(r.status, 0);
    assert.equal(r.stdout, '0:00 Salut\n0:12 Suite\n');
  } finally { rmSync(d, { recursive: true }); }
});
