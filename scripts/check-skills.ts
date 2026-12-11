/**
 * `bun scripts/check-skills.ts [--base <ref>]`: the repository's check.
 *
 * - Each skill is `skills/<category>/<name>/SKILL.md`, its frontmatter `name` is its directory, its `description` is
 *   not empty, and no name appears under two categories.
 * - The README table lists exactly the skills there are (first backticked word of each row).
 * - `.omp-plugin/marketplace.json` has exactly one local plugin (string `source`; the others link to a repository)
 *   with an x.y.z `version`; that plugin, the `.claude-plugin/marketplace.json` local plugin and
 *   `.claude-plugin/plugin.json` all list `./skills/<category>` for exactly the categories there are, and
 *   `plugin.json` carries the same version.
 * - With `--base <ref>`, a change to any file under `skills/` since that ref comes with a different `version` (omp
 *   caches a plugin by it: without a bump `omp plugin upgrade` finds nothing new).
 *
 * Exits 1 naming each problem.
 */
import { execFileSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import process from "node:process";

const OMP_MARKETPLACE = ".omp-plugin/marketplace.json";
const CLAUDE_MARKETPLACE = ".claude-plugin/marketplace.json";
const CLAUDE_PLUGIN = ".claude-plugin/plugin.json";

export type SkillRef = { readonly category: string; readonly name: string };

/** The `name` and `description` of a SKILL.md's frontmatter; null for a file with no frontmatter block. */
export function frontmatter(text: string): { name: string; description: string } | null {
  const block = /^---\r?\n([\s\S]*?)\r?\n---/u.exec(text)?.[1];
  if (block === undefined) {
    return null;
  }
  const lines = block.split(/\r?\n/u);
  const field = (key: string): string => {
    const at = lines.findIndex((l) => l.startsWith(`${key}:`));
    if (at < 0) {
      return "";
    }
    const value = (lines[at] ?? "").slice(key.length + 1).trim();
    if (!/^[>|][+-]?$/u.test(value)) {
      return value.replace(/^(["'])([\s\S]*)\1$/u, "$2").trim();
    }
    const folded: string[] = [];
    for (const l of lines.slice(at + 1)) {
      if (l.trim() !== "" && !/^\s/u.test(l)) {
        break;
      }
      folded.push(l.trim());
    }
    return folded.join(" ").trim();
  };
  return { description: field("description"), name: field("name") };
}

/** The skill names the README's table lists: the first backticked word of each row. */
export function listedSkills(readme: string): string[] {
  return [...readme.matchAll(/^\|\s*`([a-z0-9-]+)`\s*\|/gmu)].map((m) => m[1] ?? "");
}

function subdirectories(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true })
    .filter((e) => e.isDirectory())
    .map((e) => e.name)
    .sort();
}

/** Every `skills/<category>/<name>` directory, sorted by category then name. */
export function skillRefs(root: string): SkillRef[] {
  const skillsDir = join(root, "skills");
  return subdirectories(skillsDir).flatMap((category) =>
    subdirectories(join(skillsDir, category)).map((name) => ({ category, name })),
  );
}

/** What is wrong with the skills under `root`, one line each. */
export function skillProblems(root: string): string[] {
  const problems: string[] = [];
  const skillsDir = join(root, "skills");
  for (const category of subdirectories(skillsDir)) {
    if (existsSync(join(skillsDir, category, "SKILL.md"))) {
      problems.push(`skills/${category}/SKILL.md: a skill sits directly under skills/; put it in skills/<category>/${category}/`);
    }
  }
  const refs = skillRefs(root);
  const seen = new Map<string, string>();
  for (const { category, name } of refs) {
    const path = `skills/${category}/${name}`;
    const first = seen.get(name);
    if (first !== undefined) {
      problems.push(`${path}: name "${name}" is already used by ${first}`);
    }
    seen.set(name, path);
    const file = join(root, path, "SKILL.md");
    if (!existsSync(file)) {
      problems.push(`${path}: no SKILL.md`);
      continue;
    }
    const front = frontmatter(readFileSync(file, "utf8"));
    if (front === null) {
      problems.push(`${path}/SKILL.md: no frontmatter block`);
      continue;
    }
    if (front.name !== name) {
      problems.push(`${path}/SKILL.md: name is "${front.name}", the directory is "${name}"`);
    }
    if (front.description === "") {
      problems.push(`${path}/SKILL.md: no description`);
    }
  }
  const names = [...new Set(refs.map((r) => r.name))];
  const listed = listedSkills(readFileSync(join(root, "README.md"), "utf8"));
  for (const name of names.filter((n) => !listed.includes(n))) {
    problems.push(`README.md: does not list ${name}`);
  }
  for (const name of listed.filter((n) => !names.includes(n))) {
    problems.push(`README.md: lists ${name}, which has no directory under skills/<category>/`);
  }
  return problems;
}

function localPlugin(json: string, file: string): { version?: unknown; skills?: unknown } {
  const plugins: unknown = (JSON.parse(json) as { plugins?: unknown }).plugins;
  const local = (Array.isArray(plugins) ? plugins : []).filter(
    (p: unknown) => typeof (p as { source?: unknown } | null)?.source === "string",
  ) as { version?: unknown; skills?: unknown }[];
  const only = local[0];
  if (local.length !== 1 || only === undefined) {
    throw new Error(`${file}: ${local.length} local plugins (string source), expected exactly 1`);
  }
  return only;
}

/** The version of the one local plugin of an omp marketplace.json text; throws when there is not exactly one or it has no x.y.z version. */
export function pluginVersion(json: string): string {
  const version = localPlugin(json, OMP_MARKETPLACE).version;
  if (typeof version !== "string" || !/^\d+\.\d+\.\d+$/u.test(version)) {
    throw new Error(`${OMP_MARKETPLACE}: its local plugin has no x.y.z version`);
  }
  return version;
}

/** The `skills` paths of the one local plugin of a marketplace.json text; an empty list when it declares none. */
export function marketplaceSkillPaths(json: string, file: string): string[] {
  const skills = localPlugin(json, file).skills;
  return Array.isArray(skills) ? skills.filter((s): s is string => typeof s === "string") : [];
}

/** The `./skills/<category>` paths a catalog must list for these skills. */
export function expectedSkillPaths(refs: readonly SkillRef[]): string[] {
  return [...new Set(refs.map((r) => `./skills/${r.category}`))].sort();
}

function sameList(a: readonly string[], b: readonly string[]): boolean {
  return a.length === b.length && a.every((x, i) => x === b[i]);
}

/** What is wrong with the three catalog files under `root`, one line each. */
export function catalogProblems(root: string): string[] {
  const expected = expectedSkillPaths(skillRefs(root));
  const problems: string[] = [];
  const lists: [string, () => string[]][] = [
    [OMP_MARKETPLACE, () => marketplaceSkillPaths(readFileSync(join(root, OMP_MARKETPLACE), "utf8"), OMP_MARKETPLACE)],
    [
      CLAUDE_MARKETPLACE,
      () => marketplaceSkillPaths(readFileSync(join(root, CLAUDE_MARKETPLACE), "utf8"), CLAUDE_MARKETPLACE),
    ],
    [
      CLAUDE_PLUGIN,
      () => {
        const skills: unknown = (JSON.parse(readFileSync(join(root, CLAUDE_PLUGIN), "utf8")) as { skills?: unknown }).skills;
        return Array.isArray(skills) ? skills.filter((s): s is string => typeof s === "string") : [];
      },
    ],
  ];
  for (const [file, read] of lists) {
    try {
      const got = [...read()].sort();
      if (!sameList(got, expected)) {
        problems.push(`${file}: skills is [${got.join(", ")}], expected [${expected.join(", ")}]`);
      }
    } catch (e) {
      problems.push(String(e instanceof Error ? e.message : e));
    }
  }
  try {
    const claudeVersion: unknown = (JSON.parse(readFileSync(join(root, CLAUDE_PLUGIN), "utf8")) as { version?: unknown })
      .version;
    const ompVersion = pluginVersion(readFileSync(join(root, OMP_MARKETPLACE), "utf8"));
    if (claudeVersion !== ompVersion) {
      problems.push(`${CLAUDE_PLUGIN}: version is ${String(claudeVersion)}, ${OMP_MARKETPLACE} says ${ompVersion}`);
    }
  } catch (e) {
    problems.push(String(e instanceof Error ? e.message : e));
  }
  return problems;
}

/** Why the version must change, or null: skill files changed since the base and the version is the base's. */
export function bumpProblem(changed: readonly string[], base: string, head: string): string | null {
  const skills = changed.filter((f) => f.startsWith("skills/"));
  return skills.length > 0 && base === head
    ? `${OMP_MARKETPLACE}: version ${head} is the base's, but ${skills.length} file(s) under skills/ changed (${skills.slice(0, 3).join(", ")}${skills.length > 3 ? ", …" : ""}): bump it (here and in ${CLAUDE_PLUGIN})`
    : null;
}

function git(root: string, ...args: string[]): string {
  return execFileSync("git", args, { cwd: root, encoding: "utf8" });
}

export function main(argv: readonly string[], root = "."): number {
  const problems = [...skillProblems(root), ...catalogProblems(root)];
  const at = argv.indexOf("--base");
  const base = at >= 0 ? argv[at + 1] : undefined;
  if (base !== undefined) {
    try {
      const head = pluginVersion(readFileSync(join(root, OMP_MARKETPLACE), "utf8"));
      const changed = git(root, "diff", "--name-only", `${base}...HEAD`).split("\n").filter(Boolean);
      const before = pluginVersion(git(root, "show", `${base}:${OMP_MARKETPLACE}`));
      const bump = bumpProblem(changed, before, head);
      if (bump !== null) {
        problems.push(bump);
      }
    } catch (e) {
      problems.push(String(e instanceof Error ? e.message : e));
    }
  }
  for (const p of problems) {
    process.stderr.write(`${p}\n`);
  }
  return problems.length === 0 ? 0 : 1;
}

if (import.meta.main) {
  process.exit(main(process.argv.slice(2)));
}
