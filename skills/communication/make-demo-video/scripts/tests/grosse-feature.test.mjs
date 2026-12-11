// Grosse feature : décompte des PR de l'épopée, des demandes Slack distinctes, et verdict aux seuils.
import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { distinctDemandes, epicPrs, reasons, threadKey } from '../grosse-feature.mjs';

const SCRIPT = fileURLToPath(new URL('../grosse-feature.mjs', import.meta.url));
const pr = (n, state = 'MERGED', repo = '<api-repo>') => ({ url: `https://github.com/<org>/${repo}/pull/${n}`, state });
const conn = (nodes, hasNextPage = false) => ({ nodes, pageInfo: { hasNextPage } });
const issue = (prs, subs = [], { prsTronquees = false, sousIssuesTronquees = false } = {}) => ({ url: 'https://github.com/<org>/<api-repo>/issues/1', closedByPullRequestsReferences: conn(prs, prsTronquees), subIssues: conn(subs, sousIssuesTronquees) });
const gh = (epic) => ({ data: { resource: { title: 'Parrainage', ...epic } } });
const demande = (ts, thread) => ({ fil: `https://example.slack.com/archives/C0TESTCHAN/p${ts}${thread ? `?thread_ts=${thread}&cid=C0TESTCHAN` : ''}`, question: 'Où le parent trouve-t-il son code ?' });

test('les PR de l’épopée et de ses sous-issues, sur deux niveaux et tous dépôts, comptent une fois chacune', () => {
  const epic = gh(issue([pr(1)], [issue([pr(2), pr(1)], [issue([pr(3, 'MERGED', '<bo-repo>')])]), issue([pr(4, 'OPEN', '<front-repo>')])]));
  assert.deepEqual(epicPrs(epic).prs.map((p) => p.url), [pr(1), pr(2), pr(3, 'MERGED', '<bo-repo>'), pr(4, 'OPEN', '<front-repo>')].map((p) => p.url));
});

test('une PR fermée sans être fusionnée ne compte pas', () => {
  assert.deepEqual(epicPrs(gh(issue([pr(1, 'CLOSED'), pr(2)]))).prs.map((p) => p.url), [pr(2).url]);
});

test('une sortie de gh dont la ressource n’est pas une issue épopée (PR, autre URL) est refusée plutôt que comptée zéro', () => {
  assert.throws(() => epicPrs({ data: { resource: {} } }), /épopée absente/);
  assert.throws(() => epicPrs({ errors: [{ message: 'x' }] }), /réponse GitHub partielle/);
});

test('une réponse partielle de GitHub (dépôt hors d’atteinte) est refusée plutôt que sous-comptée', () => {
  const partielle = gh(issue([pr(1)]));
  partielle.data.resource.subIssues = null;
  partielle.errors = [{ message: 'Resource not accessible by personal access token' }];
  assert.throws(() => epicPrs(partielle), /Resource not accessible by personal access token/);
});

test('une liste tronquée par GitHub est refusée plutôt que sous-comptée', () => {
  assert.throws(() => epicPrs(gh(issue([pr(1)], [], { prsTronquees: true }))), /tronquée/);
  assert.throws(() => epicPrs(gh(issue([pr(1)], [], { sousIssuesTronquees: true }))), /tronquée/);
  assert.throws(() => epicPrs(gh(issue([pr(1)], [issue([pr(2)], [], { prsTronquees: true })]))), /tronquée/);
});

test('une sous-issue d’un troisième niveau, hors de portée de la requête, est refusée plutôt que sous-comptée', () => {
  const niveau2 = (totalCount) => ({ url: 'https://github.com/<org>/<api-repo>/issues/2', closedByPullRequestsReferences: conn([pr(2)]), subIssues: { totalCount } });
  assert.throws(() => epicPrs(gh(issue([pr(1)], [niveau2(1)]))), /plus profondes/);
  assert.equal(epicPrs(gh(issue([pr(1)], [niveau2(0)]))).prs.length, 2);
});

test('une réponse dans un fil compte pour le fil, pas pour elle-même', () => {
  assert.equal(threadKey(demande('1731000000123456').fil), threadKey(demande('1731000999000000', '1731000000.123456').fil));
  assert.notEqual(threadKey(demande('1731000000123456').fil), threadKey(demande('1731000999000000').fil));
});

test('trois collègues qui posent chacun leur question en réponse à une annonce font trois demandes', () => {
  const sous = (ts, question) => ({ ...demande(ts, '1731000000.123456'), question });
  const out = distinctDemandes([sous('1731000001000000', 'Où le parent trouve-t-il son code ?'), sous('1731000002000000', 'Et pour un prof ?'), sous('1731000003000000', 'La prime est-elle cumulable ?')]);
  assert.deepEqual(out.map((d) => d.question), ['Où le parent trouve-t-il son code ?', 'Et pour un prof ?', 'La prime est-elle cumulable ?']);
});

test('la même question reposée dans un fil ne compte qu’une fois, mais compte dans chaque fil où elle est posée', () => {
  const list = [demande('1731000000123456'), { ...demande('1731000999000000', '1731000000.123456'), question: 'où le parent trouve-t-il  son code ?!' }, demande('1731005555000000')];
  const out = distinctDemandes(list);
  assert.equal(out.length, 2);
  assert.deepEqual(out.map((d) => d.question), ['Où le parent trouve-t-il son code ?', 'Où le parent trouve-t-il son code ?']);
});

test('un lien qui n’est pas un message Slack, ou une demande sans question, est refusé', () => {
  assert.throws(() => distinctDemandes([{ fil: 'https://github.com/x', question: 'q' }]), /lien Slack attendu/);
  assert.throws(() => distinctDemandes([{ fil: demande('1731000000123456').fil, question: ' ' }]), /sans question/);
});

test('un permalien de message direct ou de groupe privé est refusé, jamais compté ni republié', () => {
  const dm = 'https://example.slack.com/archives/D0TESTDM0/p1731000000123456';
  const prive = 'https://example.slack.com/archives/G0TESTGRP/p1731000000123456';
  assert.throws(() => threadKey(dm), /hors canal public/);
  assert.throws(() => threadKey(prive), /hors canal public/);
  assert.throws(() => distinctDemandes([demande('1731000000123456'), { fil: dm, question: 'q' }]), /hors canal public/);
});

test('grosse feature dès 5 PR, ou 3 demandes, ou nommée ; pas en dessous', () => {
  const n = (k) => Array(k).fill({});
  assert.deepEqual(reasons({ prs: n(4), demandes: n(2), nommee: false }), []);
  assert.equal(reasons({ prs: n(5), demandes: n(0) }).length, 1);
  assert.equal(reasons({ prs: n(0), demandes: n(3) }).length, 1);
  assert.equal(reasons({ prs: n(0), demandes: n(0), nommee: true }).length, 1);
});

test('en ligne de commande : un décompte manquant arrête le script, sauf grosse feature nommée', () => {
  const dir = mkdtempSync(join(tmpdir(), 'gf-'));
  const epopee = join(dir, 'epopee.json'), demandes = join(dir, 'demandes.json');
  writeFileSync(epopee, JSON.stringify(gh(issue([1, 2, 3, 4, 5, 6].map((k) => pr(k))))));
  writeFileSync(demandes, JSON.stringify([demande('1731000000123456')]));
  const out = execFileSync('node', [SCRIPT, 'Parrainage', '--epopee', epopee, '--demandes', demandes], { encoding: 'utf8' });
  assert.match(out, /PR rattachées : 6 /);
  assert.match(out, /Grosse feature : oui \(6 PR ≥ 5\)/);
  assert.throws(() => execFileSync('node', [SCRIPT, 'Parrainage', '--epopee', epopee], { stdio: 'pipe' }), /Demande à l'utilisateur/);
  assert.match(execFileSync('node', [SCRIPT, 'Parrainage', '--nommee'], { encoding: 'utf8' }), /Grosse feature : oui \(nommée/);
});

test('lancé par le lien symbolique d’un skill installé, le script écrit bien son décompte', () => {
  const link = join(mkdtempSync(join(tmpdir(), 'gf-')), 'scripts');
  symlinkSync(dirname(SCRIPT), link);
  assert.match(execFileSync('node', [join(link, 'grosse-feature.mjs'), 'Parrainage', '--nommee'], { encoding: 'utf8' }), /Grosse feature : oui/);
});

test('le module s’importe là où Node n’a pas de script en argv', () => {
  execFileSync('node', ['--input-type=module', '-e', `await import(${JSON.stringify(pathToFileURL(SCRIPT).href)})`], { stdio: 'pipe' });
});
