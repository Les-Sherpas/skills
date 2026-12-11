#!/usr/bin/env node
// Chapitres de la vidéo assemblée : « m:ss Titre », un par séquence.
// Usage : chapitres.mjs <script.json>, avec sur l'entrée standard des lignes « <durée en s>\t<id> » dans l'ordre
// de la vidéo (assemble.sh les produit avec les durées ffprobe réelles). Sortie : la liste des chapitres.
// Le titre d'une séquence est le champ « titre » de son bloc dans script.json ; s'il manque, on échoue.
import { readFileSync, realpathSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

export const horodatage = (ms) => {
  const s = Math.floor(ms / 1000);
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
};

// sequences : [{ titre, duree }] (secondes) → lignes « m:ss Titre ». La séquence i commence à la somme des durées précédentes.
export function chapitres(sequences) {
  let debut = 0;
  return sequences.map(({ titre, duree }) => {
    const ligne = `${horodatage(debut)} ${titre}`;
    debut += Math.round(duree * 1000);
    return ligne;
  });
}

// script : contenu de script.json (tableau de blocs) ; ids : [{ id, duree }] → [{ titre, duree }].
export function avecTitres(script, ids) {
  if (!Array.isArray(script)) throw new Error('script.json doit être un tableau de blocs');
  return ids.map(({ id, duree }) => {
    const titre = script.find((b) => b.id === id)?.titre;
    if (typeof titre !== 'string' || !titre.trim()) throw new Error(`Séquence ${id} : pas de « titre » dans script.json (le chapitre n'aurait pas de nom).`);
    return { titre: titre.trim(), duree };
  });
}

// realpath : le skill s'installe souvent par lien symbolique, et Node donne à import.meta.url le chemin réel.
if (process.argv[1] && import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {
  try {
    const fichier = process.argv[2];
    if (!fichier) throw new Error('Usage : chapitres.mjs <script.json> < lignes « durée<TAB>id »');
    let script;
    try { script = JSON.parse(readFileSync(fichier, 'utf8')); } catch (e) { throw new Error(`${fichier} absent ou illisible : ${e.message}`); }
    const ids = readFileSync(0, 'utf8').split('\n').filter(Boolean).map((l) => {
      const [duree, id] = l.split('\t');
      return { duree: Number(duree), id };
    });
    process.stdout.write(chapitres(avecTitres(script, ids)).join('\n') + '\n');
  } catch (e) {
    console.error(e.message);
    process.exit(1);
  }
}
