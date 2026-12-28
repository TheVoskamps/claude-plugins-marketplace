import { expect, mock, test } from "claude-code/testing";

import { BLOCK, TENETS_FILE } from "../hooks/base-tenets.ts";
import { TENETS_KEY } from "../hooks/config-tiers.ts";

const HOME = "/home/u";
const ROOT = "/work";
const GLOBAL_TIER = `${HOME}/.config/sdlc/user-config.yml`;
const REPO_TIER = `${ROOT}/.sdlc/repo-config.yml`;
const USER_TIER = `${ROOT}/.sdlc/user-config.yml`;
const KEY = TENETS_KEY.name;
const TENETS = "# Base tenets\n\n1. **The first.** Its text.";
const OFF = tier(`${KEY}: off`);
const CLAUDE_MD = { name: "claudeMd", text: "the instruction files" };

/** A config tier's text, holding `lines` under a valid `schema-version`. */
function tier(...lines: string[]): string {
  return ["schema-version: 1", ...lines, ""].join("\n");
}

/** What the hooks did: the text of each `$.ui.log` call, and each brief an agent started with. */
type Seen = { logs: string[]; briefs: string[] };

/** How a `$.fs` call on a path that does not exist is refused, worded as the engine words it. */
function missing(path: string): { deny: string } {
  return { deny: `$.fs call on ${path} failed: ENOENT` };
}

/**
 * Stubs everything the hooks reach. `files` holds the config tiers and `.git` entries by path, with
 * `{ deny }` for one whose read and `$.fs.stat` are refused, which `$.fs.exists` reports as not
 * existing, and `hasTenets` is false when the tenets' file cannot be read. The session starts in
 * `start`.
 */
function host(
  on,
  files: Record<string, string | { deny: string }> = {},
  hasTenets = true,
  start = ROOT,
): Seen {
  const seen: Seen = { logs: [], briefs: [] };
  mock.env(on, { HOME });
  mock.clock(on);
  on("ui.log", ($, e) => {
    seen.logs.push(e.text);
    return { value: undefined };
  });
  on("ui.status", () => ({ value: undefined }));
  on("agent.list", () => ({ value: [] }));
  on("session.root", () => ({ value: start }));
  on("fs.exists", ($, e) => ({ value: typeof files[e.path] === "string" }));
  on("fs.stat", ($, e) => {
    const file = files[e.path] ?? missing(e.path);
    return typeof file === "string" ? { value: { kind: "file" } } : file;
  });
  on("fs.read", ($, e) => {
    if (hasTenets && e.path.endsWith(`/sdlc${TENETS_FILE}`)) return { value: `${TENETS}\n` };
    const file = files[e.path] ?? missing(e.path);
    return typeof file === "string" ? { value: file } : file;
  });
  on("prompt.context", ($, e) => ({ blocks: e.blocks }));
  on("agent.spawn", ($, e) => {
    seen.briefs.push(e.prompt);
    return { model: "claude-test", agentId: "a1" };
  });
  on("skill.prompt", ($, e) => ({ text: e.text }));
  return seen;
}

/** The blocks a conversation's context ends up with, `CLAUDE.md`'s being the one it starts from. */
async function context($): Promise<object[]> {
  return (await $.prompt.context({ blocks: [CLAUDE_MD] })).blocks;
}

function spawn($, subagentType: string, extra = {}) {
  return $.agent.spawn({
    tool_use_id: "toolu_1",
    prompt: "the brief",
    description: "a task",
    subagentType,
    parentModel: "claude-test",
    background: false,
    fork: false,
    ...extra,
  });
}

/** The text Claude reads for a skill whose file declares `frontmatter`, from the source `from`. */
async function skill($, frontmatter = {}, from: object = { source: "plugin", pluginName: "sdlc" }) {
  return (await $.skill.prompt({ skill: "a-skill", text: "the skill", frontmatter, ...from })).text;
}

for (const [name, files] of [
  ["unset with no tier", {}],
  ["unset in a tier", { [REPO_TIER]: tier("seed-review: ask") }],
  ["on", { [REPO_TIER]: tier(`${KEY}: on`) }],
  [
    "on at a tier above one that sets it off",
    { [GLOBAL_TIER]: OFF, [USER_TIER]: tier(`${KEY}: on`) },
  ],
] as const) {
  test(`with the key ${name}, a conversation has the tenets beside CLAUDE.md, and no brief has them`, async ($, on) => {
    const seen = host(on, files);
    const expected = [CLAUDE_MD, { name: BLOCK, text: TENETS }];
    expect(await context($)).toEqual(expected);
    // Claude Code asks for the context again after a compaction, from its own blocks.
    expect(await context($)).toEqual(expected);
    await spawn($, "sdlc:issue-fixer");
    expect(seen.briefs).toEqual(["the brief"]);
    expect(seen.logs).toEqual([]);
  });
}

for (const [name, files] of [
  ["off", { [REPO_TIER]: OFF }],
  [
    "off at a tier above one that sets it on",
    { [REPO_TIER]: tier(`${KEY}: on`), [USER_TIER]: OFF },
  ],
] as const) {
  test(`with the key ${name}, only the brief of sdlc's own agents has the tenets`, async ($, on) => {
    const seen = host(on, files);
    expect(await context($)).toEqual([CLAUDE_MD]);
    for (const type of ["sdlc:issue-fixer", "general-purpose", "other:issue-fixer", "fork"]) {
      await spawn($, type);
    }
    expect(seen.briefs).toEqual([`${TENETS}\n\nthe brief`, "the brief", "the brief", "the brief"]);
    expect(seen.logs).toEqual([]);
  });
}

test("with the key off, a resumed run's message is left as it is", async ($, on) => {
  // The engine drops a prompt changed on a resume, so a read of the tenets, which this host refuses
  // and the hook then logs, is what shows the hook tried to change it.
  const seen = host(on, { [REPO_TIER]: OFF }, false);
  await spawn($, "sdlc:issue-fixer", { resume: { agentId: "a1" } });
  expect(seen.briefs).toEqual(["the brief"]);
  expect(seen.logs).toEqual([]);
});

for (const [name, files] of [
  ["on", {}],
  ["off", { [REPO_TIER]: OFF }],
] as const) {
  test(`with the key ${name}, only an sdlc skill a human can type has the tenets at its head`, async ($, on) => {
    host(on, files);
    const headed = `${TENETS}\n\nthe skill`;
    expect(await skill($)).toBe(headed);
    expect(await skill($, { "user-invocable": true })).toBe(headed);
    expect(await skill($, { "user-invocable": false })).toBe("the skill");
    expect(await skill($, {}, { source: "plugin", pluginName: "other" })).toBe("the skill");
    expect(await skill($, {}, { source: "projectSettings" })).toBe("the skill");
  });
}

for (const [name, file, error] of [
  ["cannot be read", { deny: "EACCES: permission denied" }, "EACCES: permission denied"],
  ["has no schema-version", `${KEY}: on\n`, "`schema-version` is absent"],
  ["has a schema-version below the pin", `schema-version: 0\n`, "lower than the pin 1"],
  ["has a schema-version that is no integer", `schema-version: one\n`, "not an integer"],
  [
    "gives the key another value",
    tier(`${KEY}: yes`),
    `\`${KEY}: yes\` is not a \`${KEY}: on|off\``,
  ],
  ["quotes the key's value", tier(`${KEY}: "on"`), `is not a \`${KEY}: on|off\` line`],
  ["names the key in a comment", tier(`# ${KEY}`), `is not a \`${KEY}: on|off\` line`],
  ["sets the key twice", tier(`${KEY}: on`, `${KEY}: on`), `\`${KEY}\` is set more than once`],
] as const) {
  test(`with a tier that ${name}, the key counts as off and the human sees the error`, async ($, on) => {
    // A higher tier that sets the key does not hide the error.
    const seen = host(on, { [REPO_TIER]: file, [USER_TIER]: tier(`${KEY}: on`) });
    expect(await context($)).toEqual([CLAUDE_MD]);
    expect(seen.logs).toHaveLength(1);
    expect(seen.logs[0]).toContain(`${REPO_TIER}: `);
    expect(seen.logs[0]).toContain(error);
    await spawn($, "sdlc:issue-fixer");
    await spawn($, "general-purpose");
    expect(seen.briefs).toEqual([`${TENETS}\n\nthe brief`, "the brief"]);
    expect(await skill($)).toBe(`${TENETS}\n\nthe skill`);
  });
}

for (const path of [GLOBAL_TIER, REPO_TIER, USER_TIER]) {
  for (const code of ["EACCES", "ELOOP"]) {
    test(`with ${path} reported as not existing and failing its read with ${code}, the key counts as off and the human sees the error`, async ($, on) => {
      const seen = host(on, { [path]: { deny: `failed: ${code}` } });
      expect(await context($)).toEqual([CLAUDE_MD]);
      expect(seen.logs).toHaveLength(1);
      expect(seen.logs[0]).toContain(`${path}: `);
      expect(seen.logs[0]).toContain(`failed: ${code}`);
    });
  }
}

const SUBDIR = `${ROOT}/packages/a`;

test("in a session started below the repo root, the repo's tier sets the key off", async ($, on) => {
  const seen = host(on, { [`${ROOT}/.git`]: "", [REPO_TIER]: OFF }, true, SUBDIR);
  expect(await context($)).toEqual([CLAUDE_MD]);
  await spawn($, "sdlc:issue-fixer");
  expect(seen.briefs).toEqual([`${TENETS}\n\nthe brief`]);
  expect(seen.logs).toEqual([]);
});

test("in a session started below the repo root, a broken repo tier counts as off and the human sees the error", async ($, on) => {
  const seen = host(on, { [`${ROOT}/.git`]: "", [REPO_TIER]: `${KEY}: on\n` }, true, SUBDIR);
  expect(await context($)).toEqual([CLAUDE_MD]);
  expect(seen.logs).toHaveLength(1);
  expect(seen.logs[0]).toContain(`${REPO_TIER}: \`schema-version\` is absent`);
});

test("in a session started in a worktree inside another checkout, the worktree's own tier is read", async ($, on) => {
  const worktree = `${ROOT}/.claude/worktrees/w`;
  const files = {
    [`${ROOT}/.git`]: "",
    [REPO_TIER]: OFF,
    [`${worktree}/.git`]: "",
    [`${worktree}/.sdlc/repo-config.yml`]: tier(`${KEY}: on`),
  };
  const seen = host(on, files, true, `${worktree}/packages/a`);
  expect(await context($)).toEqual([CLAUDE_MD, { name: BLOCK, text: TENETS }]);
  expect(seen.logs).toEqual([]);
});

test("a search for the repo root that fails counts as off, and the human sees the error", async ($, on) => {
  const seen = host(on, { [`${ROOT}/.git`]: { deny: "EACCES: permission denied" } });
  expect(await context($)).toEqual([CLAUDE_MD]);
  expect(seen.logs).toHaveLength(1);
  expect(seen.logs[0]).toContain(`${ROOT}: no repo root found: `);
  expect(seen.logs[0]).toContain("EACCES: permission denied");
});

test("an error in a key the hook does not use is not checked", async ($, on) => {
  const seen = host(on, { [REPO_TIER]: tier("reload-after-compact-token-budget: 5") });
  expect(await context($)).toEqual([CLAUDE_MD, { name: BLOCK, text: TENETS }]);
  expect(seen.logs).toEqual([]);
});

test("tenets that cannot be read are added nowhere, and the human sees the file and the error", async ($, on) => {
  const seen = host(on, {}, false);
  expect(await context($)).toEqual([CLAUDE_MD]);
  expect(await skill($)).toBe("the skill");
  expect(seen.logs).toHaveLength(2);
  for (const log of seen.logs) expect(log).toContain(`${TENETS_FILE}: `);
});
