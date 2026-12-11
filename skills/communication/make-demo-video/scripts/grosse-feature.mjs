#!/usr/bin/env node
// Grosse feature ou pas : décompte relisible des PR de son épopée et des demandes Slack distinctes, à partir des sorties JSON.
// Usage : node grosse-feature.mjs "<nom>" --epopee <slug>-epopee.json --demandes <slug>-demandes.json [--nommee] >> <travail>/grosses-features.md
//   --epopee   : sortie brute de `gh api graphql -f url=<issue épopée> -F query=@epopee.graphql`
//   --demandes : [{"fil": "<permalien Slack du message, copié depuis Slack>", "question": "<la demande reformulée, sans nom ni donnée de famille>"}] ;
//                une entrée par question ; la même question répétée dans un fil ne compte qu'une fois.
//   --nommee   : l'utilisateur l'a nommée grosse feature ; les deux décomptes deviennent alors facultatifs.
// Grosse feature : au moins 5 PR (ouvertes ou fusionnées ; une PR fermée sans fusion ne compte pas), ou au moins 3 demandes
// Slack distinctes (une par question d'un fil, à la casse et à la ponctuation près), ou nommée par l'utilisateur.
import { readFileSync, realpathSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { parseArgs } from 'node:util';

export const SEUIL_PR = 5;
export const SEUIL_DEMANDES = 3;

// PR distinctes qui ferment l'épopée ou une de ses sous-issues, quel que soit leur dépôt.
export function epicPrs(json) {
  const erreur = json?.errors?.[0];
  if (erreur) throw new Error(`réponse GitHub partielle (${erreur.message}) : un dépôt hors d'atteinte ne vaut pas zéro PR.`);
  const epic = json?.data?.resource;
  if (!epic?.url) throw new Error("épopée absente de la sortie de gh : l'URL donnée est-elle celle de l'issue épopée ?");
  const prs = new Map();
  const walk = (issue) => {
    for (const liste of [issue.closedByPullRequestsReferences, issue.subIssues]) {
      if (liste?.pageInfo?.hasNextPage) throw new Error(`liste tronquée par GitHub sous ${issue.url} : relève les PR à la main plutôt que de sous-compter.`);
    }
    if (issue.subIssues?.totalCount > 0) throw new Error(`sous-issues plus profondes que les deux niveaux lus sous ${issue.url} : relève les PR à la main plutôt que de sous-compter.`);
    for (const pr of issue.closedByPullRequestsReferences?.nodes ?? []) prs.set(pr.url, pr.state);
    for (const sub of issue.subIssues?.nodes ?? []) walk(sub);
  };
  walk(epic);
  return { url: epic.url, title: epic.title, prs: [...prs].filter(([, state]) => state !== 'CLOSED').map(([url, state]) => ({ url, state })) };
}

// Un fil Slack : son canal et l'horodatage du message qui l'ouvre (une réponse porte `thread_ts`, le message ouvrant non).
export function threadKey(link) {
  let url;
  try { url = new URL(link); } catch { url = null; }
  const m = url && /^\/archives\/([A-Z0-9]+)\/p(\d{16})$/.exec(url.pathname);
  if (!m) throw new Error(`lien Slack attendu (…/archives/<canal>/p<horodatage>) : ${link}`);
  if (!m[1].startsWith('C')) throw new Error(`message direct ou groupe privé (${m[1]}) : on ne lit jamais un fil hors canal public, ni pour le décompte ni pour les questions fréquentes.`);
  const thread = url.searchParams.get('thread_ts');
  return `${m[1]}/${thread ? thread.replace('.', '') : m[2]}`;
}

// Une demande = une question posée dans un fil ; la même question répétée dans ce fil n'en fait pas deux.
export function distinctDemandes(list) {
  if (!Array.isArray(list)) throw new Error('demandes : un tableau [{"fil", "question"}] attendu');
  const demandes = new Map();
  for (const d of list) {
    if (typeof d?.question !== 'string' || !d.question.trim()) throw new Error(`demande sans question : ${JSON.stringify(d)}`);
    const question = d.question.trim();
    const key = `${threadKey(d.fil)} ${question.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim()}`;
    if (!demandes.has(key)) demandes.set(key, { fil: d.fil, question });
  }
  return [...demandes.values()];
}

// Les raisons d'en faire une grosse feature ; aucune = vidéo de release seule.
export function reasons({ prs, demandes, nommee }) {
  const out = [];
  if (prs && prs.length >= SEUIL_PR) out.push(`${prs.length} PR ≥ ${SEUIL_PR}`);
  if (demandes && demandes.length >= SEUIL_DEMANDES) out.push(`${demandes.length} demandes Slack ≥ ${SEUIL_DEMANDES}`);
  if (nommee) out.push("nommée par l'utilisateur");
  return out;
}

export function report(nom, { epic, demandes, nommee }) {
  const why = reasons({ prs: epic?.prs, demandes, nommee });
  const state = { MERGED: 'fusionnée', OPEN: 'ouverte' };
  return [
    `## ${nom}`,
    epic ? `- PR rattachées : ${epic.prs.length} (seuil ${SEUIL_PR}), épopée ${epic.url} « ${epic.title} »` : '- PR rattachées : non relevées',
    ...(epic?.prs ?? []).map((p) => `  - ${p.url} (${state[p.state] ?? p.state})`),
    demandes ? `- Demandes Slack distinctes : ${demandes.length} (seuil ${SEUIL_DEMANDES})` : '- Demandes Slack : non relevées',
    ...(demandes ?? []).map((d) => `  - ${d.fil} : « ${d.question} »`),
    `- Nommée grosse feature par l'utilisateur : ${nommee ? 'oui' : 'non'}`,
    `- **Grosse feature : ${why.length ? `oui (${why.join(', ')})` : 'non'}**`,
    '',
  ].join('\n');
}

function main() {
  const { values, positionals } = parseArgs({
    allowPositionals: true,
    options: { epopee: { type: 'string' }, demandes: { type: 'string' }, nommee: { type: 'boolean', default: false } },
  });
  const [nom] = positionals;
  if (!nom) throw new Error('Usage : node grosse-feature.mjs "<nom>" --epopee <json> --demandes <json> [--nommee]');
  // Un décompte manquant ne vaut jamais zéro : sans lui, seul l'utilisateur peut trancher.
  if (!values.nommee && !(values.epopee && values.demandes)) {
    throw new Error("--epopee et --demandes sont obligatoires, sauf --nommee : un outil manque ? Demande à l'utilisateur au lieu de deviner.");
  }
  const json = (p) => JSON.parse(readFileSync(p, 'utf8'));
  const epic = values.epopee && epicPrs(json(values.epopee));
  const demandes = values.demandes && distinctDemandes(json(values.demandes));
  process.stdout.write(report(nom, { epic, demandes, nommee: values.nommee }));
}

// realpath : le skill s'installe souvent par lien symbolique, et Node donne à import.meta.url le chemin réel.
if (process.argv[1] && import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {
  try { main(); } catch (e) { console.error(e.message); process.exit(1); }
}
