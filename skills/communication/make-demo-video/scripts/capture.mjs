#!/usr/bin/env node
// Vrais écrans du site, du BO et d'overlord -> captures PNG : écrans connectés sur une API factice (aucune vraie famille ni aucun
// compte), pages publiques de sherpas.com telles qu'en ligne.
// Usage : node capture.mjs <travail>/captures.json
// Prérequis des shots `site` et `bo` : `scripts/apps.sh start` (site sur :8080, BO sur :6006, tous deux branchés sur l'API
// factice :8788) ; des shots `overlord` : `scripts/apps.sh overlord-start` (app web sur :5174, sur le faux démon d'overlord et
// ses données fictives : les `mocks` ne s'y appliquent pas, `?scenario=<nom>` dans `path` choisit le scénario) ; un shot `prod`
// lit sherpas.com en ligne et n'a besoin de rien de local ; un shot `fichier` ouvre un HTML du dossier de travail (le vrai HTML
// d'un e-mail, ses variables remplies avec les données fictives).
//
// captures.json :
// {
//   "flags": { "ffPromoCodes": true },   drapeaux PostHog du site (l'API factice répond aussi à PostHog) ; un shot peut avoir les siens
//   "mocks": [ { "method": "GET", "path": "/auth/me/admin", "status": 200, "headers": {"X-Total-Count": "2"}, "body": {...} }, ... ],
//   "shots": [ { "id": "02-bo-liste", "app": "bo", "path": "#/student",
//                "steps": [ {"click": "text=Créer"}, {"fill": ["#name", "Martin"]}, {"scroll": "text=Total"}, {"hover": "…"}, {"waitFor": "…"}, {"wait": 300} ],
//                "marks": { "bouton": "button:has-text('Créer')" } },
//              { "id": "05-profs", "app": "prod", "path": "professeurs" },
//              { "id": "06-profs", "app": "prod", "path": "professeurs", "steps": [ {"click": "text=Voir plus"}, {"wait": 1500} ] } ]
// }
// - mocks : réponses de l'API factice (facultatif : un captures.json qui ne capture que des pages `prod` n'en a pas). `path` sans query ; `*` remplace n'importe quelle suite de caractères. Le premier qui correspond gagne.
//   `query` (facultatif) : texte qui doit figurer dans la query décodée, pour répondre autrement à une recherche ou un filtre (place-le avant le mock général).
// - shots : un état d'écran = une capture. `marks` : éléments dont on veut la position (curseur, zoom, encadré, saisie).
//   `app` : `site` et `bo` = copies locales (version en prod, apps.sh) sur l'API factice ; `overlord` = l'app web d'overlord
//   (dernière release, apps.sh) sur son faux démon ; `prod` = la page publique de sherpas.com
//   telle qu'elle est en ligne, dans un navigateur sans aucun cookie (jamais connecté : seules les pages visibles par tout visiteur) ;
//   `fichier` = `path` relatif au dossier de captures.json (`emails/parrain-bienvenue.html`), ouvert tel quel.
//   Sur une page publique, une étape qui déclenche un chargement se termine par une étape explicite `{"wait": 1500}` : le script
//   n'observe que l'API factice, il ne devine pas les requêtes du site.
// Écrit <travail>/screens/<id>.png et <travail>/screens/<id>.js (window.SHOTS[id] = {src, w, h, marks}).
// La page est ouverte en 1440 × 890 (bureau courant, aucune colonne coupée), puis montrée en 1200 × 742 dans la fenêtre de la vidéo :
// les repères sont donnés dans ces coordonnées-là, et l'image est en double densité pour rester nette quand la caméra zoome.
// Toute route appelée sans mock est listée : ajoute-la, sinon l'écran est incomplet.
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { dirname, join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { chromium } from 'playwright';
import { isOnScreen, markBox } from './capture-geometry.mjs';

const STUB_PORT = 8788;
const APPS = { site: 'http://localhost:8080', bo: 'http://localhost:6006', overlord: 'http://localhost:5174', prod: 'https://sherpas.com', fichier: null };
const VIEW = { width: 1200, height: 742 };         // taille de l'écran dans la fenêtre de la vidéo
const PAGE = { width: 1440, height: 890 };         // taille de la fenêtre du navigateur capturé
const SCALE = VIEW.width / PAGE.width;
// PostHog (drapeaux et mesures) est envoyé sur l'API factice : on répond aux drapeaux, on ignore le reste.
// Le temps réel (socket.io, messagerie) n'a rien à montrer sur une capture : ignoré aussi.
const POSTHOG = /^\/(flags|decide|e|i|s|batch|engage|capture|array|static|socket\.io)(\/|$)/;
let flags = {};

const specPath = resolve(process.argv[2] ?? '');
if (!process.argv[2]) { console.error('Usage : node capture.mjs <travail>/captures.json'); process.exit(1); }
const spec = JSON.parse(readFileSync(specPath, 'utf8'));
const outDir = join(dirname(specPath), 'screens');
mkdirSync(outDir, { recursive: true });

const rx = (p) => new RegExp('^' + p.split('*').map((s) => s.replace(/[.+?^${}()|[\]\\]/g, '\\$&')).join('.*') + '/?$');
const mocks = (spec.mocks ?? []).map((m) => ({ ...m, method: (m.method ?? 'GET').toUpperCase(), re: rx(m.path.replace(/\/$/, '')) }));
const missing = new Set();
let inFlight = 0, lastHit = 0;
// Les serveurs de dev gardent des connexions ouvertes (rechargement à chaud) : « networkidle » n'arrive jamais.
// On attend plutôt que l'API factice soit au repos depuis 800 ms.
async function apiIdle(page) {
  const end = Date.now() + 60_000;
  do await page.waitForTimeout(200); while (Date.now() < end && (inFlight > 0 || Date.now() - lastHit < 800));
}

const stub = createServer((req, res) => {
  const url = new URL(req.url, 'http://x'), path = url.pathname.replace(/\/$/, '');
  inFlight++; lastHit = Date.now();
  // `close` et non `finish` : une requête annulée par la page (double montage React en dev) ne finit jamais,
  // et apiIdle attendrait alors 60 s à chaque écran.
  res.once('close', () => { inFlight--; lastHit = Date.now(); });
  const cors = {
    'access-control-allow-origin': req.headers.origin ?? '*',
    'access-control-allow-credentials': 'true',
    'access-control-allow-methods': 'GET,POST,PUT,PATCH,DELETE,OPTIONS',
    'access-control-allow-headers': req.headers['access-control-request-headers'] ?? '*',
    'access-control-expose-headers': 'X-Total-Count, Content-Range',
  };
  if (req.method === 'OPTIONS') { res.writeHead(204, cors); return res.end(); }
  if (POSTHOG.test(path + '/')) {
    const body = path === '/flags' || path === '/decide'
      ? { featureFlags: flags, flags: Object.fromEntries(Object.entries(flags).map(([key, v]) => [key, { key, enabled: v !== false, variant: typeof v === 'string' ? v : null }])), featureFlagPayloads: {}, errorsWhileComputingFlags: false }
      : {};
    res.writeHead(200, { ...cors, 'content-type': 'application/json' });
    return res.end(JSON.stringify(body));
  }
  let search;
  try { search = decodeURIComponent(url.search); } catch { search = url.search; } // un % mal formé ne doit pas tuer l'API factice
  const m = mocks.find((x) => x.method === req.method && x.re.test(path) && (!x.query || search.includes(x.query)));
  if (!m) {
    missing.add(`${req.method} ${req.url}`);
    res.writeHead(404, { ...cors, 'content-type': 'application/json' });
    return res.end('{}');
  }
  res.writeHead(m.status ?? 200, { ...cors, 'content-type': 'application/json', ...(m.headers ?? {}) });
  res.end(JSON.stringify('body' in m ? m.body : {})); // `"body": null` répond bien null
});
await new Promise((ok, ko) => stub.once('error', ko).listen(STUB_PORT, ok));

const browser = await chromium.launch();
let failed = false;
try {
  for (const shot of spec.shots) {
    if (!Object.hasOwn(APPS, shot.app)) throw new Error(`${shot.id} : app inconnue « ${shot.app} » (site, bo, overlord, prod ou fichier)`);
    if (shot.app === 'prod' && (shot.init || shot.steps?.some((s) => s.fill))) throw new Error(`${shot.id} : sur prod, ni init ni saisie (page publique, jamais de connexion)`);
    // sherpas.com répond 403 à l'agent « HeadlessChrome » (pare-feu) : le navigateur se présente comme un Chrome de bureau.
    const ua = shot.app === 'prod' ? { userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36' } : {};
    const page = await browser.newPage({ viewport: PAGE, deviceScaleFactor: 2, locale: 'fr-FR', timezoneId: 'Europe/Paris', ...ua });
    const crashes = [], logs = [];
    page.on('pageerror', (e) => crashes.push(e.message));
    page.on('console', (m) => m.type() === 'error' && logs.push(m.text().split('\n')[0]));
    missing.clear();
    flags = { ...(spec.flags ?? {}), ...(shot.flags ?? {}) };
    // `init` : JavaScript exécuté avant les scripts de la page (sessionStorage, localStorage, faux service tiers…).
    if (shot.init) await page.addInitScript(shot.init);
    lastHit = Date.now(); // le silence de 800 ms se compte depuis l'action, pas avant que l'app ait appelé l'API
    const url = shot.app === 'fichier' ? pathToFileURL(join(dirname(specPath), shot.path)).href : APPS[shot.app] + '/' + shot.path.replace(/^\//, '');
    await page.goto(url, { waitUntil: 'load', timeout: 180_000 });
    if (shot.app === 'prod') {
      await page.waitForLoadState('networkidle', { timeout: 60_000 }).catch(() => {});
      // Bandeau cookies (Axeptio) refusé comme le ferait un visiteur, et bulle de chat masquée : ils cachent l'écran à montrer.
      await page.locator('#axeptio_overlay button:has-text("Continuer sans accepter")').first().click({ timeout: 5_000 }).catch(() => {});
      await page.addStyleTag({ content: '#axeptio_overlay, iframe[title*="chat" i], [class*="crisp"], [id*="intercom"] { display: none !important; }' });
    } else await apiIdle(page);
    for (const [i, step] of (shot.steps ?? []).entries()) {
      try {
        if (step.click) await page.locator(step.click).first().click({ timeout: 10_000 });
        else if (step.fill) await page.locator(step.fill[0]).first().fill(step.fill[1], { timeout: 10_000 });
        else if (step.hover) await page.locator(step.hover).first().hover({ timeout: 10_000 });
        else if (step.scroll) await page.locator(step.scroll).first().evaluate((el) => el.scrollIntoView({ block: 'center' }), null, { timeout: 10_000 });
        else if (step.wait) await page.waitForTimeout(step.wait);
        else if (step.waitFor) await page.locator(step.waitFor).first().waitFor({ timeout: 10_000 });
        else throw new Error(`étape inconnue ${JSON.stringify(step)}`);
      } catch (e) {
        // L'écran tel qu'il était quand l'étape a échoué : souvent un mock manquant ou un libellé différent.
        await page.screenshot({ path: join(outDir, `${shot.id}-erreur.png`) });
        throw new Error(`${shot.id}, étape ${i + 1} ${JSON.stringify(step)} : ${e.message.split('\n')[0]}. Écran : screens/${shot.id}-erreur.png ; routes sans mock : ${[...missing].join(', ') || 'aucune'}`);
      }
      if (shot.app !== 'prod') {
        lastHit = Date.now();
        await apiIdle(page);
      }
    }
    // Outils de développement qui n'existent pas en production (indicateur Next, React Query Devtools).
    await page.addStyleTag({ content: 'nextjs-portal, .tsqd-parent-container, .ReactQueryDevtools, button[aria-label*="Query Devtools" i] { display: none !important; }' });
    await page.waitForTimeout(shot.settle ?? 500); // transitions et polices
    await page.mouse.move(PAGE.width - 1, PAGE.height - 1); // pas de survol parasite sur la capture
    const marks = {};
    for (const [name, sel] of Object.entries(shot.marks ?? {})) {
      const boxes = await Promise.all((await page.locator(sel).all()).map((l) => l.boundingBox()));
      const box = boxes.find((b) => isOnScreen(b, PAGE));
      if (!box) throw new Error(`${shot.id} : repère « ${name} » (${sel}) absent de la partie visible de l'écran (ajoute une étape scroll ?)`);
      marks[name] = markBox(box, PAGE, SCALE);
    }
    await page.screenshot({ path: join(outDir, `${shot.id}.png`) });
    writeFileSync(join(outDir, `${shot.id}.js`),
      `(window.SHOTS ??= {})[${JSON.stringify(shot.id)}] = ${JSON.stringify({ src: `../screens/${shot.id}.png`, w: VIEW.width, h: VIEW.height, marks })};\n`);
    // Bloquant : une route sans mock (écran incomplet), une erreur JS locale, ou un écran presque vide (« Loading », page blanche :
    // un mock manquant ou de la mauvaise forme). Le reste de la console est indicatif.
    const words = await page.evaluate(() => document.body.innerText.trim().split(/\s+/).filter(Boolean).length);
    // Sur une page publique en ligne, les erreurs JS des scripts tiers ne se corrigent pas avec un mock et n'invalident pas la capture.
    const blocking = [...missing].map((r) => `API sans mock : ${r}`).concat(shot.app === 'prod' ? [] : crashes.map((e) => `erreur JS : ${e}`));
    if (words < 20) blocking.push(`écran presque vide (${words} mots visibles) : regarde screens/${shot.id}.png`);
    if (blocking.length) failed = true;
    console.log(`${shot.id}\t${blocking.length ? 'À CORRIGER\n  ' + blocking.join('\n  ') : 'ok'}`);
    // Bruit propre au mode développement ou à l'API factice (avertissements React, temps réel coupé, ressources tierces).
    const noise = [...new Set(logs)].filter((l) => !/Failed to load resource|PostHog|Content Security Policy|requestStorageAccess|WebSocket connection|^Warning: |net::ERR_ABORTED/.test(l)).concat(shot.app === 'prod' ? crashes.map((e) => `erreur JS (page publique, indicatif) : ${e}`) : []);
    if (noise.length) console.log('  console (à lire) :\n    ' + noise.join('\n    '));
    await page.close();
  }
} finally {
  await browser.close();
  stub.close();
}
process.exit(failed ? 2 : 0);
