// `bun test scripts/`: the repository check's pure parts, and its run over a scratch repository.
import { afterEach, describe, expect, test as it } from "bun:test";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  bumpProblem,
  catalogProblems,
  expectedSkillPaths,
  frontmatter,
  listedSkills,
  main,
  pluginVersion,
  skillProblems,
} from "./check-skills.ts";

let dir = "";
afterEach(() => rmSync(dir, { force: true, recursive: true }));

type Layout = { skills: Record<string, string>; readme: string; version?: string; catalogPaths?: string[] };

/** A scratch repository; `skills` maps `<category>/<name>` to a SKILL.md text. */
function repo({ skills, readme, version = "1.0.0", catalogPaths }: Layout): string {
  dir = mkdtempSync(join(tmpdir(), "check-skills-"));
  const categories = new Set<string>();
  for (const [path, text] of Object.entries(skills)) {
    mkdirSync(join(dir, "skills", path), { recursive: true });
    writeFileSync(join(dir, "skills", path, "SKILL.md"), text);
    categories.add(path.split("/")[0] ?? "");
  }
  const paths = catalogPaths ?? [...categories].sort().map((c) => `./skills/${c}`);
  writeFileSync(join(dir, "README.md"), readme);
  mkdirSync(join(dir, ".omp-plugin"));
  mkdirSync(join(dir, ".claude-plugin"));
  writeFileSync(
    join(dir, ".omp-plugin/marketplace.json"),
    JSON.stringify({ plugins: [{ name: "p", skills: paths, source: "./", version }] }),
  );
  writeFileSync(
    join(dir, ".claude-plugin/marketplace.json"),
    JSON.stringify({ plugins: [{ name: "p", skills: paths, source: "./" }] }),
  );
  writeFileSync(join(dir, ".claude-plugin/plugin.json"), JSON.stringify({ name: "p", skills: paths, version }));
  return dir;
}

const good = (name: string) => `---\nname: ${name}\ndescription: Does ${name}.\n---\nbody\n`;
const readmeOf = (...names: string[]) => `| Skill | x |\n|---|---|\n${names.map((n) => `| \`${n}\` | one |\n`).join("")}`;

describe("a SKILL.md's frontmatter", () => {
  it("reads plain, quoted and folded values", () => {
    expect(frontmatter("---\nname: a\ndescription: plain one\n---\n")).toEqual({
      description: "plain one",
      name: "a",
    });
    expect(frontmatter('---\nname: a\ndescription: "quoted"\n---\n')?.description).toBe("quoted");
    expect(
      frontmatter("---\nname: a\ndescription: >-\n  first line\n  second line\ncompat: x\n---\n")?.description,
    ).toBe("first line second line");
    expect(frontmatter("no block")).toBeNull();
  });
});

describe("the skills of a repository", () => {
  it("pass when each has its name, a description and a README row", () => {
    expect(listedSkills(readmeOf("alpha", "beta"))).toEqual(["alpha", "beta"]);
    const root = repo({
      readme: readmeOf("alpha", "beta"),
      skills: { "one/alpha": good("alpha"), "two/beta": good("beta") },
    });
    expect(skillProblems(root)).toEqual([]);
    expect(catalogProblems(root)).toEqual([]);
  });

  it("name a wrong name, a missing description, no frontmatter, a duplicate and the README's gaps", () => {
    const root = repo({
      readme: "| `alpha` | one |\n| `ghost` | none |\n",
      skills: {
        "one/alpha": good("other"),
        "one/beta": "---\nname: beta\n---\n",
        "one/gamma": "plain",
        "two/gamma": good("gamma"),
      },
    });
    expect(skillProblems(root)).toEqual([
      'skills/one/alpha/SKILL.md: name is "other", the directory is "alpha"',
      "skills/one/beta/SKILL.md: no description",
      "skills/one/gamma/SKILL.md: no frontmatter block",
      "skills/two/gamma: name \"gamma\" is already used by skills/one/gamma",
      "README.md: does not list beta",
      "README.md: does not list gamma",
      "README.md: lists ghost, which has no directory under skills/<category>/",
    ]);
  });

  it("refuse a skill that sits directly under skills/", () => {
    const root = repo({ readme: readmeOf("alpha"), skills: { "one/alpha": good("alpha") } });
    writeFileSync(join(root, "skills/one/SKILL.md"), good("one"));
    expect(skillProblems(root)).toEqual([
      "skills/one/SKILL.md: a skill sits directly under skills/; put it in skills/<category>/one/",
    ]);
  });
});

describe("the catalogs", () => {
  it("list each category once, and the same version in plugin.json", () => {
    expect(
      expectedSkillPaths([
        { category: "b", name: "x" },
        { category: "a", name: "y" },
        { category: "b", name: "z" },
      ]),
    ).toEqual(["./skills/a", "./skills/b"]);
    const root = repo({
      catalogPaths: ["./skills/one"],
      readme: readmeOf("alpha", "beta"),
      skills: { "one/alpha": good("alpha"), "two/beta": good("beta") },
    });
    expect(catalogProblems(root)).toEqual([
      ".omp-plugin/marketplace.json: skills is [./skills/one], expected [./skills/one, ./skills/two]",
      ".claude-plugin/marketplace.json: skills is [./skills/one], expected [./skills/one, ./skills/two]",
      ".claude-plugin/plugin.json: skills is [./skills/one], expected [./skills/one, ./skills/two]",
    ]);
    writeFileSync(join(root, ".claude-plugin/plugin.json"), JSON.stringify({ skills: ["./skills/one", "./skills/two"], version: "9.9.9" }));
    expect(catalogProblems(root)).toContain(
      ".claude-plugin/plugin.json: version is 9.9.9, .omp-plugin/marketplace.json says 1.0.0",
    );
  });
});

describe("the plugin version", () => {
  it("must be x.y.z and must change with a skill file", () => {
    expect(pluginVersion('{"plugins":[{"source":"./","version":"1.2.3"}]}')).toBe("1.2.3");
    expect(() => pluginVersion('{"plugins":[{"source":"./"}]}')).toThrow();
    expect(() => pluginVersion('{"plugins":[{"source":"./","version":"v1"}]}')).toThrow();
    expect(bumpProblem(["skills/a/b/SKILL.md"], "1.0.0", "1.0.0")).toContain("bump it");
    expect(bumpProblem(["skills/a/b/SKILL.md"], "1.0.0", "1.0.1")).toBeNull();
    expect(bumpProblem(["README.md"], "1.0.0", "1.0.0")).toBeNull();
  });

  it("ignores linked plugins and needs exactly one local one", () => {
    const linked = { name: "l", source: { repo: "o/r", source: "github" }, version: "bad" };
    expect(pluginVersion(JSON.stringify({ plugins: [linked, { source: "./", version: "2.0.0" }] }))).toBe("2.0.0");
    expect(() => pluginVersion(JSON.stringify({ plugins: [linked] }))).toThrow("0 local plugins");
    expect(() =>
      pluginVersion(JSON.stringify({ plugins: [{ source: "./", version: "1.0.0" }, { source: "./b", version: "1.0.0" }] })),
    ).toThrow("2 local plugins");
  });

  it("main exits 1 for a bad repository and 0 for a good one", () => {
    expect(main([], repo({ readme: readmeOf("alpha"), skills: { "one/alpha": good("alpha") } }))).toBe(0);
    expect(main([], repo({ readme: readmeOf("alpha"), skills: { "one/alpha": good("beta") } }))).toBe(1);
  });
});
