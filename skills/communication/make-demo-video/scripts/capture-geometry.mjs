// Géométrie des repères relevés par capture.mjs : quels éléments compter comme visibles, et jusqu'où les rogner.
// Module à part pour être exécutable en test (scripts/tests), sans navigateur.

// Le premier élément visible DANS la capture : une page garde souvent des doublons cachés ou plus bas (version mobile, liste).
export function isOnScreen(box, page) {
  return !!box && box.width > 0 && box.height > 0 && box.x + box.width > 0 && box.y + box.height > 0 && box.y < page.height && box.x < page.width;
}

// Repère en coordonnées de la fenêtre de la vidéo (scale = 1200 / 1440), rogné à l'écran sur l'axe horizontal seulement :
// un tableau plus large que la fenêtre (défilement horizontal) se cadre sur sa partie visible. Verticalement le cadre reste
// entier et v.frame tranche : un repère coupé par un bord est refusé (ajoute un scroll), un repère plus haut que la fenêtre
// se cadre sur sa partie visible. Les bords sont arrondis avant de calculer la taille, pour que x + width tombe sur le bord.
export function markBox(box, page, scale) {
  const x0 = Math.round(Math.max(box.x, 0) * scale), x1 = Math.round(Math.min(box.x + box.width, page.width) * scale);
  const y0 = Math.round(box.y * scale), y1 = Math.round((box.y + box.height) * scale);
  return { x: x0, y: y0, width: x1 - x0, height: y1 - y0 };
}
