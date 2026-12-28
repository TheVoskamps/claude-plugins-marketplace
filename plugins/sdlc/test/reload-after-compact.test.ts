import { expect, mock, test } from "claude-code/testing";

import { TENETS_KEY } from "../hooks/config-tiers.ts";
import { BUDGET_KEY, DEFAULT_BUDGET, MARKER, MIN_BUDGET } from "../hooks/reload-after-compact.ts";

const HOME = "/home/u";
const ROOT = "/work";
const SESSION = "5f0c3e1a-7b2d-4c8e-9a10-2b3c4d5e6f70";
const SUMMARY = {
  role: "user",
  text: "This session is being continued from a previous conversation.",
  toolUses: [],
};
const SKILLS = "/plugins/sdlc/0.1.0/skills";
const STATE = `${HOME}/.local/state/sdlc/reload-after-compact/${SESSION}`;

type Disk = {
  /** A file's text, `{ deny }` to refuse its read, or `undefined` when it does not exist. */
  read?: (path: string) => string | { deny: string } | undefined;
  /** Whether a file exists; by default, whether `read` returns anything for it. */
  exists?: (path: string) => boolean;
  /** A reason to refuse every write with, or `undefined` to let each land. */
  refuseWrite?: string;
  env?: Record<string, string>;
  /** What `next(e)` resolves to; the summary alone by default. */
  compacted?: object;
  /** Collects the text of every `$.ui.log` call. */
  logs?: string[];
  /** A reason to refuse every `$.session.root` call with, or `undefined` to answer `start`. */
  refuseRoot?: string;
  /** The directory the session starts in; `ROOT` by default. */
  start?: string;
};

const CONFIG_TIER = /\/\.?sdlc\/(repo|user)-config\.yml$/;

/** How a `$.fs` call on a path that does not exist is refused, worded as the engine words it. */
function missing(path: string): { deny: string } {
  return { deny: `$.fs call on ${path} failed: ENOENT` };
}

/**
 * Stubs everything the hook reaches but `$.agent.list`, with `disk` as the file system behind an
 * in-memory store of the files the hook writes, which the returned map holds by path. The hook
 * lists the agents only in an agent's loop with the tenets key off, and `tenetsHost` stubs that.
 */
function host(on, disk: Disk = {}): Record<string, string> {
  const written: Record<string, string> = {};
  const read = disk.read ?? (() => undefined);
  const exists = disk.exists ?? ((path: string) => read(path) !== undefined);
  mock.env(on, { HOME, ...disk.env });
  on("ui.log", ($, e) => {
    disk.logs?.push(e.text);
    return { value: undefined };
  });
  on("session.root", () =>
    disk.refuseRoot !== undefined ? { deny: disk.refuseRoot } : { value: disk.start ?? ROOT },
  );
  on("session.id", () => ({ value: SESSION }));
  on("fs.exists", ($, e) => ({ value: e.path in written || exists(e.path) }));
  on("fs.stat", ($, e) => {
    const text = read(e.path);
    if (typeof text === "object") return text;
    return exists(e.path) ? { value: { kind: "file" } } : missing(e.path);
  });
  on("fs.read", ($, e) => {
    if (e.path in written) return { value: written[e.path] };
    const text = read(e.path);
    if (typeof text === "object") return text;
    // A `read` that answers for every path does not make a config tier exist.
    const isMissing = text === undefined || (CONFIG_TIER.test(e.path) && !exists(e.path));
    return isMissing ? missing(e.path) : { value: text };
  });
  on("fs.write", ($, e) => {
    if (disk.refuseWrite !== undefined) return { deny: disk.refuseWrite };
    written[e.path] = e.text;
    return { value: undefined };
  });
  on("session.compact", () => disk.compacted ?? { messages: [SUMMARY] });
  return written;
}

/** `host` over `files` by absolute path, with a path in `refused` refusing its read. */
function stub(on, files: Record<string, string>, refused: Record<string, string> = {}, env = {}) {
  return host(on, {
    read: (path) => (path in refused ? { deny: refused[path] } : files[path]),
    env,
  });
}

/** `stub`, returning the text of every `$.ui.log` call the hook makes. */
function logged(on, files: Record<string, string>, refused: Record<string, string> = {}): string[] {
  const logs: string[] = [];
  host(on, { read: (path) => (path in refused ? { deny: refused[path] } : files[path]), logs });
  return logs;
}

function assistant(...toolUses) {
  return { role: "assistant", text: "", toolUses };
}

/** A `Skill` call for `name`, then the user message holding its expansion, which names `base`. */
function skill(name: string, base: string) {
  return [
    assistant({
      tool_use_id: name,
      tool: "Skill",
      input: { skill: name },
      text: `Launching skill: ${name}`,
    }),
    {
      role: "user",
      text: `Base directory for this skill: ${base}\n\nThe skill's text.`,
      toolUses: [],
    },
  ];
}

function spawn(type: string) {
  return assistant({
    tool_use_id: type,
    tool: "Agent",
    input: { subagent_type: type, prompt: "go" },
    text: "done",
  });
}

function read(path: string) {
  return assistant({
    tool_use_id: path,
    tool: "Read",
    input: { file_path: path },
    text: "contents",
  });
}

/** The text of the message the hook appended, after checking the summary still leads. */
function reload(result): string {
  expect(result.messages[0]).toEqual(SUMMARY);
  expect(result.messages).toHaveLength(2);
  expect(result.messages[1].text.startsWith(MARKER)).toBe(true);
  return result.messages[1].text;
}

function block(path: string, content: string): string {
  return `<file path="${path}">\n${content}\n</file>`;
}

test("a skill the main conversation invoked is reloaded whole", async ($, on) => {
  const path = `${SKILLS}/orchestrate/SKILL.md`;
  const content = "# orchestrate\n" + "x".repeat(60000);
  stub(on, { [path]: content });
  const result = await $.session.compact({
    trigger: "auto",
    messages: skill("sdlc:orchestrate", `${SKILLS}/orchestrate`),
  });
  const text = reload(result);
  expect(text).toContain(block(path, content));
  expect(text).toContain(`- (appended below) ${path}`);
});

test("each of several Skill calls in one message is reloaded from its own expansion", async ($, on) => {
  const [first, second] = ["orchestrate", "git-review-pr"].map((name) => `${SKILLS}/${name}`);
  stub(on, { [`${first}/SKILL.md`]: "first skill", [`${second}/SKILL.md`]: "second skill" });
  const call = (name: string) => ({ tool_use_id: name, tool: "Skill", input: { skill: name } });
  const expansion = (base: string) => ({
    role: "user",
    text: `Base directory for this skill: ${base}\n\nThe skill's text.`,
    toolUses: [],
  });
  const messages = [
    assistant(call("sdlc:orchestrate"), call("sdlc:git-review-pr")),
    expansion(first),
    expansion(second),
  ];
  const text = reload(await $.session.compact({ trigger: "auto", messages }));
  expect(text).toContain(block(`${first}/SKILL.md`, "first skill"));
  expect(text).toContain(block(`${second}/SKILL.md`, "second skill"));
});

test("a skill invoked as a slash command is reloaded", async ($, on) => {
  const path = `${SKILLS}/orchestrate/SKILL.md`;
  stub(on, { [path]: "orchestrate" });
  const messages = [
    {
      role: "user",
      text: `<command-name>/sdlc:orchestrate</command-name>\nBase directory for this skill: ${SKILLS}/orchestrate\n\nThe skill's text.`,
      toolUses: [],
    },
  ];
  const text = reload(await $.session.compact({ trigger: "manual", messages }));
  expect(text).toContain(block(path, "orchestrate"));
});

// The harness keeps a skill's expanded text, and with it the base directory, out of the messages a
// `session.compact` hook receives, so the two shapes below carry neither.

/** A slash-typed skill, as the main conversation's message for it arrives. */
function typed(name: string) {
  return {
    role: "user",
    text: `<command-message>${name}</command-message>\n<command-name>/${name}</command-name>\n<command-args>probe</command-args>`,
    toolUses: [],
    handle: "01d26a9a-a4bf-4754-a7a8-be1320593cb7",
  };
}

/** A `Skill` call and its result message, as they arrive. */
function launched(name: string) {
  const result = { success: true, commandName: name };
  const text = `Launching skill: ${name}`;
  return [
    {
      role: "assistant",
      text: "",
      toolUses: [{ tool_use_id: "toolu_1", tool: "Skill", input: { skill: name }, result, text }],
      handle: "928a1507-fc24-41a7-9c82-2871abeb5e39",
    },
    {
      role: "user",
      text: "",
      toolUses: [],
      toolResults: [{ tool_use_id: "toolu_1", text, isError: false, result }],
      handle: "e20daff1-8373-46c4-ab5d-f680f573b720",
    },
  ];
}

test("a slash-typed skill whose message names no base directory is reloaded by its name", async ($, on) => {
  const reads: string[] = [];
  host(on, {
    read: (path) => {
      reads.push(path);
      return "orchestrate skill";
    },
    exists: () => false,
  });
  const text = reload(
    await $.session.compact({ trigger: "auto", messages: [typed("sdlc:orchestrate")] }),
  );
  const path = reads.find((read) => read.endsWith("/sdlc/skills/orchestrate/SKILL.md"));
  expect(path).toBeDefined();
  expect(text).toContain(block(path!, "orchestrate skill"));
});

test("a Skill call whose result names no base directory is reloaded by its name", async ($, on) => {
  const reads: string[] = [];
  host(on, {
    read: (path) => {
      reads.push(path);
      return "cli interface";
    },
    exists: () => false,
  });
  const text = reload(
    await $.session.compact({
      trigger: "auto",
      agentId: "adbd5e68bcdff90af",
      messages: launched("sdlc:pr-read-cli-interface"),
    }),
  );
  const path = reads.find((read) => read.endsWith("/sdlc/skills/pr-read-cli-interface/SKILL.md"));
  expect(path).toBeDefined();
  expect(text).toContain(block(path!, "cli interface"));
});

test("every command tag in one message is reloaded", async ($, on) => {
  const [mine, theirs] = ["mine", "theirs"].map(
    (name) => `${ROOT}/.claude/skills/${name}/SKILL.md`,
  );
  stub(on, { [mine]: "mine", [theirs]: "theirs" });
  const message = {
    role: "user",
    text: "<command-name>/mine</command-name>\n<command-name>/theirs</command-name>",
    toolUses: [],
  };
  const text = reload(await $.session.compact({ trigger: "auto", messages: [message] }));
  expect(text).toContain(block(mine, "mine"));
  expect(text).toContain(block(theirs, "theirs"));
});

test("a command tag and its base directory in the next message are recorded once, by the file", async ($, on) => {
  const base = `${HOME}/.claude/plugins/cache/market/git-tools/0.11.0/skills/git-branch-sync`;
  stub(on, { [`${base}/SKILL.md`]: "branch sync" });
  const messages = [
    typed("git-tools:git-branch-sync"),
    {
      role: "user",
      text: `Base directory for this skill: ${base}\n\nThe skill's text.`,
      toolUses: [],
    },
  ];
  const text = reload(await $.session.compact({ trigger: "auto", messages }));
  expect(text).toContain(block(`${base}/SKILL.md`, "branch sync"));
  expect(text).not.toContain("skill git-tools:git-branch-sync");
  const entries = text.split("\n").filter((line) => line.startsWith("- ("));
  expect(entries.filter((line) => line.endsWith("git-branch-sync/SKILL.md"))).toHaveLength(1);
});

/** The file of a skill named `mine` in the `.claude/` below `dir`. */
function mine(dir: string): string {
  return `${dir}/.claude/skills/mine/SKILL.md`;
}

const PACKAGE = `${ROOT}/packages/a`;
const MANAGED = ["/Library/Application Support/ClaudeCode", "/etc/claude-code"];
/** A clone at `ROOT` whose `.git` is a directory. */
const CLONE = { [`${ROOT}/.git`]: "", [`${ROOT}/.git/HEAD`]: "ref: refs/heads/main" };
/** A linked worktree at `ROOT`, whose main checkout is `/main`. */
const WORKTREE = { [`${ROOT}/.git`]: "gitdir: /main/.git/worktrees/work\n" };

// Each case's `files` are the disk's entries other than the skill files. `dirs` lists the directories
// whose `.claude/` holds the skill, and `found` is the one of them the skill resolves in, or
// `undefined` when it resolves in none. `home` replaces `HOME` as the home directory.
for (const { name, files, home, dirs, found } of [
  ...MANAGED.map((dir) => ({
    name: `under ${dir} before the config directory and the project`,
    files: CLONE,
    dirs: [PACKAGE, ROOT, HOME, dir],
    found: dir,
  })),
  {
    name: "in the config directory before the project",
    files: CLONE,
    dirs: [PACKAGE, ROOT, HOME],
    found: HOME,
  },
  {
    name: "in the start directory before a parent",
    files: CLONE,
    dirs: [ROOT, `${ROOT}/packages`, PACKAGE],
    found: PACKAGE,
  },
  {
    name: "in the nearest parent before the repo root",
    files: CLONE,
    dirs: [ROOT, `${ROOT}/packages`],
    found: `${ROOT}/packages`,
  },
  { name: "at the repo root", files: CLONE, dirs: [ROOT], found: ROOT },
  { name: "nowhere above the repo root", files: CLONE, dirs: [""], found: undefined },
  {
    name: "in the nearest parent outside a repo",
    files: {},
    dirs: [ROOT, `${ROOT}/packages`],
    found: `${ROOT}/packages`,
  },
  { name: "in a far parent outside a repo", files: {}, dirs: [ROOT], found: ROOT },
  {
    name: "in a parent below the home directory outside a repo",
    files: {},
    home: ROOT,
    dirs: [ROOT, `${ROOT}/packages`],
    found: `${ROOT}/packages`,
  },
  {
    name: "in neither the home directory nor a parent of it outside a repo",
    files: {},
    home: `${ROOT}/packages`,
    dirs: [ROOT, `${ROOT}/packages`],
    found: undefined,
  },
  {
    name: "in neither the home directory nor a parent of it in a repo rooted above it",
    files: CLONE,
    home: `${ROOT}/packages`,
    dirs: [ROOT, `${ROOT}/packages`],
    found: undefined,
  },
  {
    name: "at a linked worktree's root before the main checkout",
    files: { ...WORKTREE, [`${ROOT}/.claude/skills`]: "" },
    dirs: ["/main", ROOT],
    found: ROOT,
  },
  {
    name: "not in the main checkout when the linked worktree has project skills at its root",
    files: { ...WORKTREE, [`${ROOT}/.claude/skills`]: "" },
    dirs: ["/main"],
    found: undefined,
  },
  {
    name: "in the main checkout when the linked worktree has no project skills at its root",
    files: WORKTREE,
    dirs: ["/main"],
    found: "/main",
  },
  {
    name: "below a linked worktree's root before the main checkout",
    files: WORKTREE,
    dirs: ["/main", PACKAGE],
    found: PACKAGE,
  },
  {
    name: "in the main checkout that a relative gitdir names",
    files: { [`${ROOT}/.git`]: "gitdir: ../main/.git/worktrees/work\n" },
    dirs: ["/main"],
    found: "/main",
  },
  {
    name: "in the main checkout above the linked worktree that a relative gitdir names",
    files: { [`${ROOT}/packages/.git`]: "gitdir: ../.git/worktrees/packages\n" },
    dirs: [ROOT],
    found: ROOT,
  },
  {
    name: "in no other checkout from a submodule",
    files: { [`${ROOT}/.git`]: "gitdir: ../.git/modules/work\n" },
    dirs: [""],
    found: undefined,
  },
] as {
  name: string;
  files: Record<string, string>;
  home?: string;
  dirs: string[];
  found?: string;
}[]) {
  test(`from below the root, a skill with no plugin prefix resolves ${name}`, async ($, on) => {
    const disk = { ...files, ...Object.fromEntries(dirs.map((dir) => [mine(dir), `from ${dir}`])) };
    // A case's `home` does not hold the config directory, so a skill in it is found only as a
    // project's.
    const env = home === undefined ? {} : { HOME: home, CLAUDE_CONFIG_DIR: "/config" };
    host(on, { read: (path) => disk[path], start: PACKAGE, env });
    const messages = [typed("mine"), typed("compact")];
    const result = await $.session.compact({ trigger: "auto", messages });
    if (found === undefined) {
      expect(result.messages).toEqual([SUMMARY]);
      return;
    }
    const text = reload(result);
    expect(text).toContain(block(mine(found), `from ${found}`));
    expect(text.split("\n").filter((line) => line.startsWith("- ("))).toHaveLength(1);
  });
}

test("a skill with no plugin prefix in neither skills directory resolves in an installed plugin", async ($, on) => {
  const cache = `${HOME}/.claude/plugins/cache/market`;
  const file = `${cache}/issues/0.14.1/skills/issue-view/SKILL.md`;
  stub(on, {
    [`${HOME}/.claude/plugins/installed_plugins.json`]: JSON.stringify({
      version: 2,
      plugins: {
        "git-tools@market": [{ scope: "user", version: "0.11.0" }],
        "issues@market": [{ scope: "user", version: "0.14.1" }],
      },
    }),
    [file]: "issue view",
  });
  const text = reload(
    await $.session.compact({
      trigger: "auto",
      messages: [typed("issue-view"), typed("compact")],
    }),
  );
  expect(text).toContain(block(file, "issue view"));
  expect(text).not.toContain("compact/SKILL.md");
  expect(text).not.toContain("could not be read");
});

test("a skill of another plugin with no install recorded is named, and named again", async ($, on) => {
  const entry = /^- \(could not be read: .+\) skill git-tools:git-branch-sync$/m;
  stub(on, {});
  const first = reload(
    await $.session.compact({ trigger: "auto", messages: launched("git-tools:git-branch-sync") }),
  );
  expect(first).toMatch(entry);
  const second = reload(await $.session.compact({ trigger: "auto", messages: [SUMMARY] }));
  expect(second).toMatch(entry);
});

test("a file opened under an agents/ directory is not reloaded", async ($, on) => {
  const reads: string[] = [];
  const rule = `${ROOT}/docs/rules/a.md`;
  const agents = [
    `${ROOT}/plugins/sdlc/agents/issue-developer.md`,
    `${HOME}/.claude/agents/helper.md`,
    `${ROOT}/plugins/sdlc/skills/lib/agents/brief.md`,
    `${ROOT}/docs/rules/agents/notes.md`,
  ];
  host(on, {
    read: (path) => {
      reads.push(path);
      return path === rule ? "text" : undefined;
    },
  });
  const messages = [
    spawn("sdlc:issue-developer"),
    spawn("helper"),
    ...agents.map(read),
    read(rule),
  ];
  const text = reload(await $.session.compact({ trigger: "auto", messages }));
  expect(text).toContain(block(rule, "text"));
  expect(reads.filter((path) => path.includes("/agents/"))).toEqual([]);
  expect(text).not.toContain("/agents/");
  expect(text).not.toContain("issue-developer");
  expect(text).not.toContain("helper");
});

test("a skill of the hook's own plugin with no base directory resolves under the plugin root", async ($, on) => {
  const paths: string[] = [];
  host(on, {
    read: (path) => {
      paths.push(path);
      return "skill";
    },
    exists: () => false,
  });
  reload(await $.session.compact({ trigger: "auto", messages: launched("sdlc:git-review-pr") }));
  expect(paths.some((path) => path.endsWith("/sdlc/skills/git-review-pr/SKILL.md"))).toBe(true);
  expect(paths.some((path) => path.includes("installed_plugins.json"))).toBe(false);
});

test("a skill of another plugin resolves to its installed version", async ($, on) => {
  // The hook's own plugin root names the marketplace, so the first compaction reads it off the
  // path the hook reads for a skill of its own plugin.
  const reads: string[] = [];
  const files: Record<string, string> = {};
  host(on, {
    read: (path) => {
      reads.push(path);
      return files[path];
    },
    exists: () => false,
  });
  reload(await $.session.compact({ trigger: "auto", messages: launched("sdlc:git-review-pr") }));
  const root = reads[0].slice(0, -"/skills/git-review-pr/SKILL.md".length);
  const marketplace = root.split("/").at(-3);
  const cache = `${HOME}/.claude/plugins/cache/${marketplace}/git-tools`;
  const install = (version: string, projectPath?: string) => ({
    scope: projectPath === undefined ? "user" : "local",
    ...(projectPath === undefined ? {} : { projectPath }),
    installPath: `${cache}/${version}`,
    version,
  });
  files[`${HOME}/.claude/plugins/installed_plugins.json`] = JSON.stringify({
    version: 2,
    plugins: {
      [`git-tools@${marketplace}`]: [install("0.11.0", "/elsewhere"), install("0.9.0")],
    },
  });
  const skillFile = (version: string) => `${cache}/${version}/skills/git-branch-sync/SKILL.md`;
  files[skillFile("0.9.0")] = "installed skill";
  files[skillFile("0.11.0")] = "newer skill";
  const text = reload(
    await $.session.compact({ trigger: "auto", messages: launched("git-tools:git-branch-sync") }),
  );
  expect(text).toContain(block(skillFile("0.9.0"), "installed skill"));
  expect(text).not.toContain("0.11.0");
});

test("a skill of another plugin with no install recorded is named with the error", async ($, on) => {
  stub(on, {});
  const text = reload(
    await $.session.compact({ trigger: "auto", messages: [typed("git-tools:git-branch-sync")] }),
  );
  expect(text).toMatch(/^- \(could not be read: .+\) skill git-tools:git-branch-sync$/m);
  expect(text).toContain("installed_plugins.json");
});

test("a rule file read is reloaded, and CLAUDE.md, the config directory's rules and other files are not", async ($, on) => {
  const rule = `${ROOT}/docs/rules/verification-playbook.md`;
  const global = `${HOME}/.claude/docs/rules/code-style.md`;
  stub(on, { [rule]: "playbook", [global]: "code style" });
  const messages = [
    read(rule),
    read(global),
    read(`${ROOT}/CLAUDE.md`),
    read(`${HOME}/.claude/CLAUDE.md`),
    read(`${HOME}/.claude/rules/core-principles.md`),
    read(`${ROOT}/README.md`),
    read(`${ROOT}/skills/lib/script.sh`),
  ];
  const text = reload(await $.session.compact({ trigger: "auto", messages }));
  expect(text).toContain(block(rule, "playbook"));
  expect(text).toContain(block(global, "code style"));
  expect(text).not.toContain("CLAUDE.md");
  expect(text).not.toContain("core-principles");
  expect(text).not.toContain("README.md");
  expect(text).not.toContain("script.sh");
});

// The config directory is `CLAUDE_CONFIG_DIR` when it is set and non-empty, and `$HOME/.claude`
// otherwise; `other` is the directory the case does not use.
for (const { name, env, config, other } of [
  { name: "set", env: { CLAUDE_CONFIG_DIR: "/cfg" }, config: "/cfg", other: `${HOME}/.claude` },
  { name: "unset", env: {}, config: `${HOME}/.claude`, other: "/cfg" },
  { name: "empty", env: { CLAUDE_CONFIG_DIR: "" }, config: `${HOME}/.claude`, other: "/cfg" },
]) {
  test(`with CLAUDE_CONFIG_DIR ${name}, rules, skills and plugins resolve under ${config}`, async ($, on) => {
    const user = `${config}/skills/theirs/SKILL.md`;
    const plugin = `${config}/plugins/cache/market/issues/0.14.1/skills/issue-view/SKILL.md`;
    const reinjected = `${config}/rules/core-principles.md`;
    const elsewhere = `${other}/rules/elsewhere.md`;
    const files = {
      [user]: "user skill",
      [`${config}/plugins/installed_plugins.json`]: JSON.stringify({
        version: 2,
        plugins: { "issues@market": [{ scope: "user", version: "0.14.1" }] },
      }),
      [plugin]: "issue view",
      [reinjected]: "core principles",
      [elsewhere]: "elsewhere",
    };
    stub(on, files, {}, env);
    const messages = [
      ...launched("theirs"),
      typed("issue-view"),
      read(reinjected),
      read(elsewhere),
    ];
    const text = reload(await $.session.compact({ trigger: "auto", messages }));
    expect(text).toContain(block(user, "user skill"));
    expect(text).toContain(block(plugin, "issue view"));
    expect(text).toContain(block(elsewhere, "elsewhere"));
    expect(text).not.toContain("core-principles");
    expect(text).not.toContain("could not be read");
  });
}

test("a subagent's compaction reloads what its own transcript loaded", async ($, on) => {
  const own = `${SKILLS}/git-review-pr/SKILL.md`;
  const rule = `${ROOT}/docs/rules/hook-event-notes.md`;
  const mainRule = `${ROOT}/docs/rules/main-only.md`;
  stub(on, { [own]: "review skill", [rule]: "notes", [mainRule]: "main" });
  on("session.messages", () => ({
    value: [...skill("sdlc:orchestrate", `${SKILLS}/orchestrate`), read(mainRule)],
  }));
  // The main conversation compacts first, so its uses are in its own state file.
  reload(await $.session.compact({ trigger: "auto", messages: [read(mainRule)] }));
  const messages = [...skill("sdlc:git-review-pr", `${SKILLS}/git-review-pr`), read(rule)];
  const text = reload(await $.session.compact({ trigger: "auto", agentId: "a1", messages }));
  expect(text).toContain(block(own, "review skill"));
  expect(text).toContain(block(rule, "notes"));
  expect(text).not.toContain("orchestrate/SKILL.md");
  expect(text).not.toContain("main-only");
});

// The opening files as the hook's own plugin root resolves them, by their path below that root.
const OPENING = ["skills/orchestrate/lib/pre-flight.md", "skills/orchestrate/lib/plan.md"];

/** The messages that read the two orchestrate opening files. */
const OPENING_MESSAGES = [
  read(`${SKILLS}/orchestrate/lib/pre-flight.md`),
  read(`${SKILLS}/orchestrate/lib/plan.md`),
];
const RULE = read(`${ROOT}/docs/rules/a.md`);

/** Stubs a disk on which every file reads as its own path and no config tier exists. */
function openingHost(on) {
  host(on, { read: (path) => path, exists: () => false });
}

/** Compacts `messages` on the `openingHost` disk and returns the reload message's text. */
async function compactOpening($, on, messages): Promise<string> {
  openingHost(on);
  return reload(await $.session.compact({ trigger: "auto", messages }));
}

test("orchestrate's opening files are dropped once an Agent call follows its invocation", async ($, on) => {
  const text = await compactOpening($, on, [
    typed("sdlc:orchestrate"),
    ...OPENING_MESSAGES,
    spawn("sdlc:issue-developer"),
    RULE,
  ]);
  for (const file of OPENING) expect(text).not.toContain(file);
  expect(text).toMatch(/^- \(appended below\) .*\/docs\/rules\/a\.md$/m);
});

test("the readiness skill is still reloaded once an Agent call follows orchestrate's invocation", async ($, on) => {
  const text = await compactOpening($, on, [
    typed("sdlc:orchestrate"),
    ...launched("sdlc:orchestrate-readiness"),
    ...OPENING_MESSAGES,
    spawn("sdlc:issue-developer"),
    RULE,
  ]);
  expect(text).toMatch(/^- \(appended below\) .*\/skills\/orchestrate-readiness\/SKILL\.md$/m);
});

test("an orchestrate invocation in a message's second command tag opens a run", async ($, on) => {
  const invocation = {
    role: "user",
    text: "<command-name>/other</command-name>\n<command-name>/sdlc:orchestrate</command-name>",
    toolUses: [],
  };
  const text = await compactOpening($, on, [
    invocation,
    ...OPENING_MESSAGES,
    spawn("sdlc:issue-developer"),
    RULE,
  ]);
  for (const file of OPENING) expect(text).not.toContain(file);
});

test("orchestrate's opening files are reloaded before an Agent call follows its invocation", async ($, on) => {
  const text = await compactOpening($, on, [
    ...skill("sdlc:orchestrate", `${SKILLS}/orchestrate`),
    ...OPENING_MESSAGES,
    RULE,
  ]);
  for (const file of OPENING)
    expect(text).toMatch(new RegExp(`^- \\(appended below\\) .*/${file}$`, "m"));
});

test("an Agent call before the orchestrate invocation leaves its opening files live", async ($, on) => {
  const text = await compactOpening($, on, [
    spawn("sdlc:pr-monitor"),
    typed("sdlc:orchestrate"),
    ...OPENING_MESSAGES,
    RULE,
  ]);
  for (const file of OPENING)
    expect(text).toMatch(new RegExp(`^- \\(appended below\\) .*/${file}$`, "m"));
});

test("a later orchestrate invocation makes its opening files live until its own Agent call", async ($, on) => {
  const live = await compactOpening($, on, [
    typed("sdlc:orchestrate"),
    ...OPENING_MESSAGES,
    spawn("sdlc:issue-developer"),
    ...launched("sdlc:orchestrate"),
    RULE,
  ]);
  for (const file of OPENING)
    expect(live).toMatch(new RegExp(`^- \\(appended below\\) .*/${file}$`, "m"));
});

test("a later orchestrate invocation's own Agent call drops its opening files again", async ($, on) => {
  const text = await compactOpening($, on, [
    typed("sdlc:orchestrate"),
    ...OPENING_MESSAGES,
    spawn("sdlc:issue-developer"),
    ...launched("sdlc:orchestrate"),
    RULE,
    spawn("sdlc:issue-fixer"),
  ]);
  for (const file of OPENING) expect(text).not.toContain(file);
});

test("a run past its opening stays past it once a compaction summarized its invocation away", async ($, on) => {
  openingHost(on);
  const first = reload(
    await $.session.compact({
      trigger: "auto",
      messages: [
        typed("sdlc:orchestrate"),
        ...OPENING_MESSAGES,
        spawn("sdlc:issue-developer"),
        RULE,
      ],
    }),
  );
  for (const file of OPENING) expect(first).not.toContain(file);
  const second = reload(await $.session.compact({ trigger: "auto", messages: [SUMMARY, RULE] }));
  for (const file of OPENING) expect(second).not.toContain(file);
  expect(second).toMatch(/^- \(appended below\) .*\/docs\/rules\/a\.md$/m);
});

test("an Agent call after an invocation an earlier compaction summarized away ends the opening", async ($, on) => {
  openingHost(on);
  const first = reload(
    await $.session.compact({
      trigger: "auto",
      messages: [typed("sdlc:orchestrate"), ...OPENING_MESSAGES, RULE],
    }),
  );
  for (const file of OPENING)
    expect(first).toMatch(new RegExp(`^- \\(appended below\\) .*/${file}$`, "m"));
  const second = reload(
    await $.session.compact({
      trigger: "auto",
      messages: [SUMMARY, spawn("sdlc:issue-developer"), RULE],
    }),
  );
  for (const file of OPENING) expect(second).not.toContain(file);
  expect(second).toMatch(/^- \(appended below\) .*\/docs\/rules\/a\.md$/m);
});

test("past the budget, the most recently used are appended and the rest listed", async ($, on) => {
  const [a, b, c] = ["a", "b", "c"].map((name) => `${ROOT}/docs/rules/${name}.md`);
  // Each file is half the budget, so the two most recent fill it exactly.
  const size = MIN_BUDGET * 2;
  stub(on, {
    [a]: "a".repeat(size),
    [b]: "b".repeat(size),
    [c]: "c".repeat(size),
    [`${ROOT}/.sdlc/repo-config.yml`]: `schema-version: 1\n${BUDGET_KEY}: ${MIN_BUDGET}\n`,
  });
  const text = reload(
    await $.session.compact({ trigger: "auto", messages: [read(a), read(b), read(c)] }),
  );
  expect(text).toContain(block(c, "c".repeat(size)));
  expect(text).toContain(block(b, "b".repeat(size)));
  expect(text).not.toContain("a".repeat(size));
  expect(text).toContain(`- (not appended: read it before acting on it) ${a}\n`);
  expect(text.indexOf(`- (appended below) ${c}\n`)).toBeLessThan(
    text.indexOf(`- (appended below) ${b}\n`),
  );
  expect(text).toContain(`budget of ${MIN_BUDGET} tokens`);
});

test("the budget is 100000 tokens when no tier exists", async ($, on) => {
  const [a, b, c] = ["a", "b", "c"].map((name) => `${ROOT}/docs/rules/${name}.md`);
  const logs = logged(on, { [a]: "a".repeat(4), [b]: "b".repeat(200000), [c]: "c".repeat(200000) });
  const text = reload(
    await $.session.compact({ trigger: "auto", messages: [read(a), read(b), read(c)] }),
  );
  expect(DEFAULT_BUDGET).toBe(100000);
  expect(text).toContain(`budget of ${DEFAULT_BUDGET} tokens`);
  expect(text).toContain(`- (appended below) ${c}\n`);
  expect(text).toContain(`- (appended below) ${b}\n`);
  expect(text).toContain(`- (not appended: read it before acting on it) ${a}\n`);
  expect(logs).toEqual([]);
});

test("a higher tier's budget wins over a lower one's", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a.md`;
  stub(on, {
    [rule]: "rule",
    [`${HOME}/.config/sdlc/user-config.yml`]: `schema-version: 1\n${BUDGET_KEY}: 90005\n`,
    [`${ROOT}/.sdlc/user-config.yml`]: `schema-version: 1\n${BUDGET_KEY}: 90007\n`,
  });
  const text = reload(await $.session.compact({ trigger: "auto", messages: [read(rule)] }));
  expect(text).toContain("budget of 90007 tokens");
});

test("XDG_CONFIG_HOME locates the global tier", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a.md`;
  stub(
    on,
    { [rule]: "rule", [`/xdg/sdlc/user-config.yml`]: `schema-version: 1\n${BUDGET_KEY}: 90009\n` },
    {},
    { XDG_CONFIG_HOME: "/xdg" },
  );
  const text = reload(await $.session.compact({ trigger: "auto", messages: [read(rule)] }));
  expect(text).toContain("budget of 90009 tokens");
});

/**
 * Compacts a loop that read one rule file, with `files` on the disk beside it, and checks that the
 * hook appended no reload message and wrote one `$.ui.log` line, which it returns.
 */
async function compactBroken($, on, files: Record<string, string>, refused = {}): Promise<string> {
  const rule = `${ROOT}/docs/rules/a.md`;
  const logs = logged(on, { [rule]: "rule", ...files }, refused);
  const result = await $.session.compact({ trigger: "auto", messages: [read(rule)] });
  expect(result.messages).toEqual([SUMMARY]);
  expect(logs).toHaveLength(1);
  return logs[0];
}

/** The error a tier's budget line `line` is logged with when it is not `<key>: <digits>`. */
function notBudgetLine(line: string): string {
  return `\`${line}\` is not a \`${BUDGET_KEY}: <digits>\` line`;
}

/** The error a tier's budget of `value` is logged with when it is below the floor. */
function belowFloor(value: number | string): string {
  return `\`${BUDGET_KEY}\` is ${value}, below the floor of ${MIN_BUDGET}`;
}

for (const [name, line, error] of [
  ["zero", `${BUDGET_KEY}: 0`, belowFloor(0)],
  ["a signed zero", `${BUDGET_KEY}: +0`, notBudgetLine(`${BUDGET_KEY}: +0`)],
  [
    "an integer just below the floor",
    `${BUDGET_KEY}: ${MIN_BUDGET - 1}`,
    belowFloor(MIN_BUDGET - 1),
  ],
  ["a small integer", `${BUDGET_KEY}: 50000`, belowFloor(50000)],
  ["a signed integer", `${BUDGET_KEY}: +90000`, notBudgetLine(`${BUDGET_KEY}: +90000`)],
  ["a hex integer", `${BUDGET_KEY}: 0x15f90`, notBudgetLine(`${BUDGET_KEY}: 0x15f90`)],
  ["an integer with underscores", `${BUDGET_KEY}: 90_000`, notBudgetLine(`${BUDGET_KEY}: 90_000`)],
  ["a quoted string", `${BUDGET_KEY}: "90000"`, notBudgetLine(`${BUDGET_KEY}: "90000"`)],
  ["a float", `${BUDGET_KEY}: 90000.5`, notBudgetLine(`${BUDGET_KEY}: 90000.5`)],
  [
    "a trailing comment",
    `${BUDGET_KEY}: 90000 # mine`,
    notBudgetLine(`${BUDGET_KEY}: 90000 # mine`),
  ],
  ["a tab after the colon", `${BUDGET_KEY}:\t90000`, notBudgetLine(`${BUDGET_KEY}:\t90000`)],
  ["two spaces after the colon", `${BUDGET_KEY}:  90000`, notBudgetLine(`${BUDGET_KEY}:  90000`)],
  ["trailing whitespace", `${BUDGET_KEY}: 90000 `, notBudgetLine(`${BUDGET_KEY}: 90000 `)],
  ["an indented key", `  ${BUDGET_KEY}: 90000`, notBudgetLine(`  ${BUDGET_KEY}: 90000`)],
  ["a flow mapping", `{${BUDGET_KEY}: 90000}`, notBudgetLine(`{${BUDGET_KEY}: 90000}`)],
  ["a flow-sequence pair", `[${BUDGET_KEY}: 90000]`, notBudgetLine(`[${BUDGET_KEY}: 90000]`)],
  ["an explicit key", `? ${BUDGET_KEY}\n: 90000`, notBudgetLine(`? ${BUDGET_KEY}`)],
  ["a tag", `!!str ${BUDGET_KEY}: 90000`, notBudgetLine(`!!str ${BUDGET_KEY}: 90000`)],
  ["an anchor", `&a ${BUDGET_KEY}: 90000`, notBudgetLine(`&a ${BUDGET_KEY}: 90000`)],
  ["a value on the next line", `${BUDGET_KEY}:\n  90000`, notBudgetLine(`${BUDGET_KEY}:`)],
  ["a quoted key", `"${BUDGET_KEY}": 90000`, notBudgetLine(`"${BUDGET_KEY}": 90000`)],
  [
    "a sequence entry's key",
    `items:\n  - ${BUDGET_KEY}: 90000`,
    notBudgetLine(`  - ${BUDGET_KEY}: 90000`),
  ],
  [
    "a comment mentioning the key",
    `# ${BUDGET_KEY}: 90000`,
    notBudgetLine(`# ${BUDGET_KEY}: 90000`),
  ],
  [
    "a trailing comment mentioning the key",
    `other: 1 # see ${BUDGET_KEY}`,
    notBudgetLine(`other: 1 # see ${BUDGET_KEY}`),
  ],
  [
    "the key named inside another key's value",
    `description: see ${BUDGET_KEY}: 5`,
    notBudgetLine(`description: see ${BUDGET_KEY}: 5`),
  ],
  [
    "the key after a comma",
    `other: 1, ${BUDGET_KEY}: 5`,
    notBudgetLine(`other: 1, ${BUDGET_KEY}: 5`),
  ],
  [
    "a block-scalar line naming the key",
    `notes: |\n  set ${BUDGET_KEY} here`,
    notBudgetLine(`  set ${BUDGET_KEY} here`),
  ],
  [
    "the key twice",
    `${BUDGET_KEY}: 90000\n${BUDGET_KEY}: 80000`,
    `\`${BUDGET_KEY}\` is set more than once`,
  ],
]) {
  test(`a tier holding ${name} reloads nothing and logs the path and error`, async ($, on) => {
    const tier = `${ROOT}/.sdlc/repo-config.yml`;
    const log = await compactBroken($, on, {
      [tier]: `schema-version: 1\n${line}\n`,
      [`${ROOT}/.sdlc/user-config.yml`]: `schema-version: 1\n${BUDGET_KEY}: 90003\n`,
    });
    expect(log).toContain(`${tier}: ${error}`);
  });
}

test("a valid budget line beside a comment mentioning the key reloads nothing", async ($, on) => {
  const tier = `${ROOT}/.sdlc/repo-config.yml`;
  const log = await compactBroken($, on, {
    [tier]: `schema-version: 1\n${BUDGET_KEY}: 90017\n# ${BUDGET_KEY} was 80000\n`,
  });
  expect(log).toContain(`${tier}: \`# ${BUDGET_KEY} was 80000\` is not a`);
});

test("a tier with no schema-version reloads nothing and logs the path", async ($, on) => {
  const tier = `${ROOT}/.sdlc/repo-config.yml`;
  const log = await compactBroken($, on, { [tier]: `${BUDGET_KEY}: 90000\n` });
  expect(log).toContain(`${tier}: \`schema-version\` is absent`);
});

test("a budget below the floor is logged with the floor", async ($, on) => {
  const tier = `${ROOT}/.sdlc/repo-config.yml`;
  const log = await compactBroken($, on, { [tier]: `schema-version: 1\n${BUDGET_KEY}: 50000\n` });
  expect(log).toContain(`${tier}: \`${BUDGET_KEY}\` is 50000, below the floor of ${MIN_BUDGET}`);
});

for (const [name, config, budget] of [
  ["the floor itself", `schema-version: 1\n${BUDGET_KEY}: ${MIN_BUDGET}\n`, MIN_BUDGET],
  ["an integer with leading zeros", `schema-version: 1\n${BUDGET_KEY}: 0090001\n`, 90001],
  [
    "unlisted keys with quoted and dotted names",
    `schema-version: 1\n"odd key": x\nmerge.wait: skip\n'other': 2\n${BUDGET_KEY}: 90011\n`,
    90011,
  ],
  [
    "a line that is no key of its own",
    `schema-version: 1\nthis is not yaml\n${BUDGET_KEY}: 90013\n`,
    90013,
  ],
] as const) {
  test(`a tier holding ${name} sets the budget`, async ($, on) => {
    const rule = `${ROOT}/docs/rules/a.md`;
    const logs = logged(on, { [rule]: "rule", [`${ROOT}/.sdlc/repo-config.yml`]: config });
    const text = reload(await $.session.compact({ trigger: "auto", messages: [read(rule)] }));
    expect(text).toContain(`budget of ${budget} tokens`);
    expect(logs).toEqual([]);
  });
}

for (const tier of [
  `${HOME}/.config/sdlc/user-config.yml`,
  `${ROOT}/.sdlc/repo-config.yml`,
  `${ROOT}/.sdlc/user-config.yml`,
]) {
  for (const code of ["EACCES", "ELOOP"]) {
    test(`${tier}, reported as not existing and failing its read with ${code}, reloads nothing and logs the path and error`, async ($, on) => {
      const rule = `${ROOT}/docs/rules/a.md`;
      const logs: string[] = [];
      host(on, {
        read: (path) => (path === tier ? { deny: `failed: ${code}` } : { [rule]: "rule" }[path]),
        exists: (path) => path === rule,
        logs,
      });
      const result = await $.session.compact({ trigger: "auto", messages: [read(rule)] });
      expect(result.messages).toEqual([SUMMARY]);
      expect(logs).toHaveLength(1);
      expect(logs[0]).toContain(`${tier}: `);
      expect(logs[0]).toContain(`failed: ${code}`);
    });
  }
}

test("a repo root that cannot be checked reloads nothing and logs the error", async ($, on) => {
  const log = await compactBroken($, on, {}, { [`${ROOT}/.git`]: "failed: EACCES" });
  expect(log).toContain(`${ROOT}: no repo root found: `);
  expect(log).toContain("failed: EACCES");
});

/**
 * Compacts a conversation that ran an sdlc skill, in a session started below the repo root, with
 * `config` as the repo's tier. Returns the compacted messages and the `$.ui.log` texts.
 */
async function compactBelowRoot($, on, config: string) {
  const files: Record<string, string> = {
    [`${ROOT}/.git`]: "",
    [`${ROOT}/.sdlc/repo-config.yml`]: config,
  };
  const logs: string[] = [];
  host(on, {
    read: (path) => files[path] ?? (path.includes("/sdlc/") ? "text" : undefined),
    exists: (path) => path in files,
    logs,
    start: `${ROOT}/packages/a`,
  });
  const messages = [typed("sdlc:orchestrate")];
  return { result: await $.session.compact({ trigger: "auto", messages }), logs };
}

test("in a session started below the repo root, the repo's tier sets the budget and the tenets key", async ($, on) => {
  const config = `schema-version: 1\n${BUDGET_KEY}: 90023\n${TENETS_KEY.name}: off\n`;
  const { result, logs } = await compactBelowRoot($, on, config);
  const text = reload(result);
  expect(text).toContain("budget of 90023 tokens");
  expect(text).toMatch(TENETS_ENTRY);
  expect(logs).toEqual([]);
});

test("in a session started below the repo root, a broken repo tier reloads nothing and logs the path and error", async ($, on) => {
  const { result, logs } = await compactBelowRoot($, on, `${BUDGET_KEY}: 90000\n`);
  expect(result.messages).toEqual([SUMMARY]);
  expect(logs).toHaveLength(1);
  expect(logs[0]).toContain(`${ROOT}/.sdlc/repo-config.yml: \`schema-version\` is absent`);
});

test("a broken tier names its error in no message the model receives", async ($, on) => {
  const tier = `${ROOT}/.sdlc/repo-config.yml`;
  const stale = {
    role: "user",
    text: `${MARKER}\n\nFiles, most recently used first:`,
    toolUses: [],
  };
  const logs: string[] = [];
  host(on, {
    read: (path) => ({ [tier]: `schema-version: 1\n${BUDGET_KEY}: 5\n` })[path],
    compacted: { messages: [SUMMARY, stale] },
    logs,
  });
  const result = await $.session.compact({
    trigger: "auto",
    messages: [read(`${ROOT}/docs/rules/a.md`)],
  });
  expect(result.messages).toEqual([SUMMARY]);
  expect(logs).toHaveLength(1);
});

// A `$.ui.log` call the stub refuses is dropped and resolves, so `$.session.root` stands in for a
// call that rejects after the compaction resolved.
test("a call that rejects after the compaction resolved still removes a reload message", async ($, on) => {
  const stale = {
    role: "user",
    text: `${MARKER}\n\nFiles, most recently used first:`,
    toolUses: [],
  };
  host(on, {
    compacted: { messages: [SUMMARY, stale] },
    refuseRoot: "the session has no root",
  });
  const result = await $.session.compact({
    trigger: "auto",
    messages: [read(`${ROOT}/docs/rules/a.md`)],
  });
  expect(result.messages).toEqual([SUMMARY]);
});

test("uses recorded while a tier was broken are reloaded once it is repaired", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a.md`;
  const tier = `${ROOT}/.sdlc/repo-config.yml`;
  const files: Record<string, string> = {
    [rule]: "rule",
    [tier]: `schema-version: 1\n${BUDGET_KEY}: 5\n`,
  };
  const logs: string[] = [];
  host(on, { read: (path) => files[path], logs });
  const broken = await $.session.compact({ trigger: "auto", messages: [read(rule)] });
  expect(broken.messages).toEqual([SUMMARY]);
  files[tier] = `schema-version: 1\n${BUDGET_KEY}: 90021\n`;
  const text = reload(await $.session.compact({ trigger: "auto", messages: [SUMMARY] }));
  expect(text).toContain(block(rule, "rule"));
  expect(text).toContain("budget of 90021 tokens");
  expect(logs).toHaveLength(1);
});

test("a file that cannot be read is named with its error, and the compaction completes", async ($, on) => {
  const gone = `${ROOT}/docs/rules/gone.md`;
  const rule = `${ROOT}/docs/rules/a.md`;
  stub(on, { [rule]: "rule" });
  const text = reload(
    await $.session.compact({ trigger: "manual", messages: [read(gone), read(rule)] }),
  );
  expect(text).toMatch(new RegExp(`^- \\(could not be read: .*ENOENT.*\\) ${gone}$`, "m"));
  expect(text).toContain(block(rule, "rule"));
});

test("a file used before an earlier compaction is still reloaded at a later one", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a.md`;
  const later = `${ROOT}/docs/rules/b.md`;
  const unresolved = /^- \(could not be read: .+\) skill git-tools:git-branch-sync$/m;
  stub(on, { [rule]: "rule", [later]: "later" });
  const first = reload(
    await $.session.compact({
      trigger: "auto",
      messages: [read(rule), ...launched("git-tools:git-branch-sync")],
    }),
  );
  expect(first).toMatch(unresolved);
  // The earlier reload message is left out of the transcript, so nothing can be read off it.
  const second = reload(
    await $.session.compact({ trigger: "auto", messages: [SUMMARY, read(later)] }),
  );
  expect(second).toContain(block(rule, "rule"));
  expect(second).toContain(block(later, "later"));
  expect(second).toMatch(unresolved);
  expect(second.indexOf(`- (appended below) ${later}\n`)).toBeLessThan(
    second.indexOf(`- (appended below) ${rule}\n`),
  );
  const third = reload(await $.session.compact({ trigger: "auto", messages: [SUMMARY] }));
  expect(third).toContain(block(rule, "rule"));
  expect(third).toContain(block(later, "later"));
});

test("an earlier reload message's text is never read as a use", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a.md`;
  const later = `${ROOT}/docs/rules/b.md`;
  stub(on, { [rule]: "rule", [later]: "later" });
  const earlier = {
    role: "user",
    text: `${MARKER}\n\nFiles, most recently used first:\n- (appended below) ${rule}\n\n${block(rule, "rule")}`,
    toolUses: [],
  };
  const text = reload(
    await $.session.compact({ trigger: "auto", messages: [SUMMARY, earlier, read(later)] }),
  );
  expect(text).toContain(block(later, "later"));
  expect(text).not.toContain(rule);
});

test("uses are recorded under XDG_STATE_HOME, by session and by loop", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a.md`;
  const written = stub(on, { [rule]: "rule" }, {}, { XDG_STATE_HOME: "/xdg-state" });
  reload(await $.session.compact({ trigger: "auto", messages: [read(rule)] }));
  reload(await $.session.compact({ trigger: "auto", agentId: "a1", messages: [read(rule)] }));
  const dir = `/xdg-state/sdlc/reload-after-compact/${SESSION}`;
  expect(Object.keys(written).sort()).toEqual([`${dir}/agent-a1.json`, `${dir}/main.json`]);
});

test("a state file that cannot be read is named with its error, and the compaction completes", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a.md`;
  stub(on, { [rule]: "rule" }, { [`${STATE}/main.json`]: "EACCES: permission denied" });
  const text = reload(await $.session.compact({ trigger: "auto", messages: [read(rule)] }));
  expect(text).toContain(`- ${STATE}/main.json: `);
  expect(text).toContain("EACCES: permission denied");
  expect(text).toContain(block(rule, "rule"));
});

test("a state file that holds no state is named with its error, and the compaction completes", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a.md`;
  stub(on, { [rule]: "rule", [`${STATE}/main.json`]: "not json" });
  const text = reload(await $.session.compact({ trigger: "auto", messages: [read(rule)] }));
  expect(text).toContain(`- ${STATE}/main.json: not JSON`);
  expect(text).toContain(block(rule, "rule"));
});

test("a state file whose use has a field of the wrong type is named, and rewritten", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a.md`;
  const state = `${STATE}/main.json`;
  const written = stub(on, {
    [rule]: "rule",
    [state]: JSON.stringify({ uses: [{ skill: "x", path: 5 }], orchestrate: "none" }),
  });
  const text = reload(await $.session.compact({ trigger: "auto", messages: [read(rule)] }));
  expect(text).toContain(`- ${state}: not a state file this hook wrote`);
  expect(text).toContain(block(rule, "rule"));
  expect(JSON.parse(written[state])).toEqual({ uses: [{ path: rule }], orchestrate: "none" });
});

test("a state file that cannot be written is named with its error, and the compaction completes", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a.md`;
  host(on, {
    read: (path) => (path === rule ? "rule" : undefined),
    refuseWrite: "EROFS: read-only file system",
  });
  const text = reload(await $.session.compact({ trigger: "auto", messages: [read(rule)] }));
  expect(text).toContain(`- ${STATE}/main.json: `);
  expect(text).toContain("EROFS: read-only file system");
  expect(text).toContain(block(rule, "rule"));
});

test("nothing is appended when the transcript loaded nothing", async ($, on) => {
  stub(on, {});
  const result = await $.session.compact({
    trigger: "auto",
    messages: [read(`${ROOT}/src/main.go`)],
  });
  expect(result.messages).toEqual([SUMMARY]);
});

test("a skipped compaction passes through untouched", async ($, on) => {
  mock.env(on, { HOME });
  on("session.compact", () => ({ skip: "blocked" }));
  const result = await $.session.compact({
    trigger: "manual",
    messages: [read(`${ROOT}/docs/rules/a.md`)],
  });
  expect(result).toEqual({ skip: "blocked" });
});

test("a reload already in the result is replaced, and its text is not read", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a.md`;
  const later = `${ROOT}/docs/rules/b.md`;
  const stale = {
    role: "user",
    text: `${MARKER}\n\nFiles, most recently used first:\n- (appended below) ${rule}`,
    toolUses: [],
  };
  host(on, {
    read: (path) => ({ [rule]: "rule", [later]: "later" })[path],
    compacted: { messages: [SUMMARY, stale] },
  });
  const text = reload(await $.session.compact({ trigger: "auto", messages: [read(later)] }));
  expect(text).toContain(block(later, "later"));
  expect(text).not.toContain(rule);
});

test("a reload in the result is dropped when there is nothing fresh to reload", async ($, on) => {
  const stale = { role: "user", text: `${MARKER}\n\nNothing named.`, toolUses: [] };
  host(on, { compacted: { messages: [SUMMARY, stale] } });
  const result = await $.session.compact({
    trigger: "auto",
    messages: [read(`${ROOT}/src/main.go`)],
  });
  expect(result.messages).toEqual([SUMMARY]);
});

test("a reload in the result naming opening files is dropped once the run is past its opening", async ($, on) => {
  const preFlight = `${SKILLS}/orchestrate/lib/pre-flight.md`;
  const stale = {
    role: "user",
    text: `${MARKER}\n\nFiles, most recently used first:\n- (appended below) ${preFlight}`,
    toolUses: [],
  };
  host(on, {
    read: (path) => path,
    exists: () => false,
    compacted: { messages: [SUMMARY, stale] },
  });
  const text = reload(
    await $.session.compact({
      trigger: "auto",
      messages: [typed("sdlc:orchestrate"), read(preFlight), spawn("sdlc:issue-developer")],
    }),
  );
  expect(text).toMatch(/^- \(appended below\) .*\/sdlc\/skills\/orchestrate\/SKILL\.md$/m);
  expect(text).not.toContain("pre-flight.md");
});

const TENETS_ENTRY = /^- \(appended below\) .*\/sdlc\/tenets\/base-tenets\.md$/m;
const TIER = `${ROOT}/.sdlc/repo-config.yml`;
const OFF = `schema-version: 1\n${TENETS_KEY.name}: off\n`;
const OTHER_SKILL = `${HOME}/.claude/plugins/cache/market/other/1.0.0/skills/orchestrate`;

/**
 * Stubs a disk with `config` as the repo's tier, on which every skill file declares itself typable
 * but `reference-resolution`'s, and every other file but a missing config tier reads as `text`.
 * A typable skill's body holds `user-invocable: false`, which counts only in the frontmatter.
 * `agents` are the session's agents. Returns the text of every `$.ui.log` call the hook makes.
 */
function tenetsHost(on, config: string, agents: object[] = []): string[] {
  const logs: string[] = [];
  on("agent.list", () => ({ value: agents }));
  host(on, {
    read: (path) => {
      if (path === TIER) return config;
      if (path.endsWith("-config.yml")) return undefined;
      if (path.endsWith("/reference-resolution/SKILL.md")) {
        return "---\nname: reference-resolution\nuser-invocable: false\n---\n\ntext";
      }
      return path.endsWith("/SKILL.md") ? "---\nname: a\n---\n\nuser-invocable: false" : "text";
    },
    exists: (path) => path === TIER,
    logs,
  });
  return logs;
}

for (const [name, messages] of [
  ["typed", [typed("sdlc:orchestrate")]],
  ["invoked by Claude", launched("sdlc:orchestrate-slug")],
] as const) {
  test(`with the key off, a conversation that ran an sdlc skill, ${name}, has the tenets reloaded, and again at a later compaction`, async ($, on) => {
    tenetsHost(on, OFF);
    const first = reload(await $.session.compact({ trigger: "auto", messages }));
    expect(first).toMatch(TENETS_ENTRY);
    const second = reload(await $.session.compact({ trigger: "auto", messages: [SUMMARY] }));
    expect(second).toMatch(TENETS_ENTRY);
  });

  test(`with the key on, a conversation that ran an sdlc skill, ${name}, has no tenets reloaded`, async ($, on) => {
    tenetsHost(on, "schema-version: 1\n");
    const text = reload(await $.session.compact({ trigger: "auto", messages }));
    expect(text).toContain("/SKILL.md");
    expect(text).not.toContain("base-tenets.md");
  });
}

for (const [name, messages] of [
  ["ran an sdlc skill no human can type", launched("sdlc:reference-resolution")],
  ["ran another plugin's skill", skill("other:orchestrate", OTHER_SKILL)],
  ["only read an sdlc skill's file", [read(`${SKILLS}/orchestrate/SKILL.md`)]],
  ["read a rule file", [read(`${ROOT}/docs/rules/a.md`)]],
] as const) {
  test(`with the key off, a conversation that ${name} has no tenets reloaded`, async ($, on) => {
    tenetsHost(on, OFF);
    const text = reload(await $.session.compact({ trigger: "auto", messages }));
    expect(text).not.toContain("base-tenets.md");
  });
}

for (const [name, type, config, isReloaded] of [
  ["with the key off, one of sdlc's agents has the tenets reloaded", "sdlc:issue-fixer", OFF, true],
  ["with the key off, another agent has no tenets reloaded", "general-purpose", OFF, false],
  [
    "with the key on, one of sdlc's agents has no tenets reloaded",
    "sdlc:issue-fixer",
    "schema-version: 1\n",
    false,
  ],
] as const) {
  test(name, async ($, on) => {
    tenetsHost(on, config, [
      { id: "a0", status: "running", type: "sdlc:issue-developer" },
      { id: "a1", status: "running", type },
    ]);
    const result = await $.session.compact({ trigger: "auto", agentId: "a1", messages: [SUMMARY] });
    if (isReloaded) expect(reload(result)).toMatch(TENETS_ENTRY);
    else expect(result.messages).toEqual([SUMMARY]);
  });
}

test("a tier that gives the tenets key another value reloads nothing and logs the path and error", async ($, on) => {
  const logs = tenetsHost(on, `schema-version: 1\n${TENETS_KEY.name}: maybe\n`);
  const result = await $.session.compact({
    trigger: "auto",
    messages: [typed("sdlc:orchestrate")],
  });
  expect(result.messages).toEqual([SUMMARY]);
  expect(logs).toHaveLength(1);
  expect(logs[0]).toContain(`${TIER}: \`${TENETS_KEY.name}: maybe\` is not a`);
});

const SURFACES = ["terminal", "desktop", "vscode", "mobile"] as const;
/** What the `ui.render` stub draws, standing for Claude Code's own drawing of a row. */
const DRAWN = "drawn by Claude Code";

/** What Claude Code passes to a `ui.render` hook for a user message's row, apart from the app. */
function row(text: string) {
  return {
    plugin: "sdlc",
    component: "UserMessage",
    requestId: "row-1",
    props: { text, isExpanded: false },
  };
}

/** Answers `next(e)` at a row with a `Text` holding `DRAWN` and the text of the row it was given. */
function drawn(on) {
  on("ui.render", ($, e) => ({ type: "Text", props: {}, children: [DRAWN, e.props.text] }));
}

/** Draws `text`'s row on every surface, and expects it to be the one dim `line` alone. */
async function expectCollapsed($, text: string, line: string) {
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...row(text), surface });
    const found = await ui.find({ type: "Text" });
    expect(found?.children, surface).toEqual([line]);
    expect(found?.props.dimColor, surface).toBe(true);
    expect(await ui.find({ type: "Text", text: DRAWN }), surface).toBeUndefined();
    await ui.unmount();
  }
}

/** The line a reload of one file too short to round to a thousand tokens is drawn as. */
const ONE = "sdlc: reloaded 1 files (0k tokens) after compaction";
/** A manifest with one line of each kind, as a reloaded file's own text might quote one. */
const MANIFEST_LINES = [
  "Files, most recently used first:",
  `- (appended below) ${ROOT}/x.md`,
  `- (not appended: read it before acting on it) ${ROOT}/y.md`,
  `- (could not be read: ENOENT) ${ROOT}/z.md`,
].join("\n");

test("a reload row with nothing past the budget, unreadable or failed is one line", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a.md`;
  // A reloaded file's own text that reads like the manifest and the state paragraph is not counted.
  const content = `${MARKER}\n\n${MANIFEST_LINES}\n\nState: the state file failed:\n- x: y`;
  stub(on, { [rule]: content });
  drawn(on);
  const text = reload(await $.session.compact({ trigger: "auto", messages: [read(rule)] }));
  await expectCollapsed($, text, ONE);
});

test("a reload row counts the files past the budget and their tokens", async ($, on) => {
  const [a, b, c] = ["a", "b", "c"].map((name) => `${ROOT}/docs/rules/${name}.md`);
  const size = MIN_BUDGET * 2;
  stub(on, {
    [a]: "a".repeat(size),
    [b]: "b".repeat(size),
    [c]: "c".repeat(size),
    [`${ROOT}/.sdlc/repo-config.yml`]: `schema-version: 1\n${BUDGET_KEY}: ${MIN_BUDGET}\n`,
  });
  drawn(on);
  const text = reload(
    await $.session.compact({ trigger: "auto", messages: [read(a), read(b), read(c)] }),
  );
  // Two blocks of 160044 characters each are 80022 tokens.
  await expectCollapsed(
    $,
    text,
    "sdlc: reloaded 2 files (80k tokens) after compaction; 1 not appended",
  );
});

test("a reload row counts the files that could not be read", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a.md`;
  stub(on, { [rule]: "rule" });
  drawn(on);
  const text = reload(
    await $.session.compact({
      trigger: "auto",
      messages: [read(`${ROOT}/docs/rules/gone.md`), read(rule)],
    }),
  );
  await expectCollapsed($, text, `${ONE}; 1 unreadable`);
});

test("a reload row says when the state file failed", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a.md`;
  host(on, {
    read: (path) => (path === rule ? "rule" : undefined),
    refuseWrite: "EROFS: read-only file system",
  });
  drawn(on);
  const text = reload(await $.session.compact({ trigger: "auto", messages: [read(rule)] }));
  await expectCollapsed($, text, `${ONE}; state file failed`);
});

test("a reload row carries every part at once, in order", async ($, on) => {
  const [a, b, c] = ["a", "b", "c"].map((name) => `${ROOT}/docs/rules/${name}.md`);
  const size = MIN_BUDGET * 2;
  host(on, {
    read: (path) =>
      ({
        [a]: "a".repeat(size),
        [b]: "b".repeat(size),
        [c]: "c".repeat(size),
        [`${ROOT}/.sdlc/repo-config.yml`]: `schema-version: 1\n${BUDGET_KEY}: ${MIN_BUDGET}\n`,
      })[path],
    refuseWrite: "EROFS: read-only file system",
  });
  drawn(on);
  // The missing file is the most recent, so it is read before the budget runs out.
  const gone = `${ROOT}/docs/rules/gone.md`;
  const text = reload(
    await $.session.compact({
      trigger: "auto",
      messages: [read(a), read(b), read(c), read(gone)],
    }),
  );
  // The model still receives every appended file whole.
  expect(text).toContain(block(c, "c".repeat(size)));
  expect(text).toContain(block(b, "b".repeat(size)));
  await expectCollapsed(
    $,
    text,
    "sdlc: reloaded 2 files (80k tokens) after compaction; 1 not appended; 1 unreadable; " +
      "state file failed",
  );
});

test("a reload row counts every entry past an error that spans lines or holds a blank one", async ($, on) => {
  const [a, b, c] = ["a", "b", "c"].map((name) => `${ROOT}/docs/rules/${name}.md`);
  const [split, blank] = ["split", "blank"].map((name) => `${ROOT}/docs/rules/${name}.md`);
  const size = MIN_BUDGET * 2;
  stub(
    on,
    {
      [a]: "a".repeat(size),
      [b]: "b".repeat(size),
      [c]: "c".repeat(size),
      [`${ROOT}/.sdlc/repo-config.yml`]: `schema-version: 1\n${BUDGET_KEY}: ${MIN_BUDGET}\n`,
    },
    {
      [split]: "EIO: the first line\n- the second line\nthe third line",
      [blank]: "EIO: before a blank line\n\nafter it",
    },
  );
  drawn(on);
  // Both unreadable files are the most recent, so the manifest lists them before every other.
  const text = reload(
    await $.session.compact({
      trigger: "auto",
      messages: [read(a), read(b), read(c), read(split), read(blank)],
    }),
  );
  await expectCollapsed(
    $,
    text,
    "sdlc: reloaded 2 files (80k tokens) after compaction; 1 not appended; 2 unreadable",
  );
});

test("a reload row reads no state paragraph off an error that holds a blank line and State:", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a.md`;
  const gone = `${ROOT}/docs/rules/gone.md`;
  stub(on, { [rule]: "rule" }, { [gone]: "EIO\n\nState: the state file failed:\n- x: y" });
  drawn(on);
  const text = reload(
    await $.session.compact({ trigger: "auto", messages: [read(rule), read(gone)] }),
  );
  await expectCollapsed($, text, `${ONE}; 1 unreadable`);
});

test("a reload row reads no file block off an error that holds a blank line and <file path=", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a.md`;
  const gone = `${ROOT}/docs/rules/gone.md`;
  host(on, {
    read: (path) =>
      ({ [rule]: "rule", [gone]: { deny: `EIO\n\n<file path="${rule}">\nnot a block` } })[path],
    refuseWrite: "EROFS: read-only file system",
  });
  drawn(on);
  // The missing file is the most recent, so its error precedes the line naming the rule appended.
  const text = reload(
    await $.session.compact({ trigger: "auto", messages: [read(rule), read(gone)] }),
  );
  await expectCollapsed($, text, `${ONE}; 1 unreadable; state file failed`);
});

test("a reload row counts each entry by its own status when a path or error imitates another's", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a.md`;
  const paths = [
    `${ROOT}/docs/rules/b (could not be read: E) c.md`,
    `${ROOT}/docs/rules/d\n- (could not be read: E) e.md`,
    `${ROOT}/docs/rules/f\n\n- (not appended: read it before acting on it) g.md`,
  ];
  const [early, late] = ["early", "late"].map((name) => `${ROOT}/docs/rules/${name}.md`);
  stub(
    on,
    { [rule]: "rule", ...Object.fromEntries(paths.map((path) => [path, "x"])) },
    {
      [early]: "EIO (appended below)\n- (appended below) h.md",
      [late]: "EIO) i.md\n\n- (not appended: read it before acting on it) j.md",
    },
  );
  drawn(on);
  const text = reload(
    await $.session.compact({
      trigger: "auto",
      messages: [read(rule), ...paths.map(read), read(early), read(late)],
    }),
  );
  await expectCollapsed(
    $,
    text,
    "sdlc: reloaded 4 files (0k tokens) after compaction; 2 unreadable",
  );
});

test("a reload row counts the tokens of a file whose path holds a double quote", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a"b.md`;
  stub(on, { [rule]: "r".repeat(8000) });
  drawn(on);
  const text = reload(await $.session.compact({ trigger: "auto", messages: [read(rule)] }));
  await expectCollapsed($, text, "sdlc: reloaded 1 files (2k tokens) after compaction");
});

test("an error text holding a line break is written on one line, its lines joined with ' | '", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a.md`;
  const gone = `${ROOT}/docs/rules/gone.md`;
  host(on, {
    read: (path) =>
      ({ [rule]: "rule", [gone]: { deny: "EIO: first\r\n- second\n\nafter a blank" } })[path],
    refuseWrite: "EROFS: first\nsecond",
  });
  const text = reload(
    await $.session.compact({ trigger: "auto", messages: [read(rule), read(gone)] }),
  );
  const lines = text.split("\n");
  const entry = lines.find((line) => line.startsWith("- (could not be read: "));
  expect(entry?.endsWith(": EIO: first | - second |  | after a blank) " + gone)).toBe(true);
  const note = lines.find((line) => line.startsWith(`- ${STATE}/main.json: `));
  expect(note?.endsWith(": EROFS: first | second")).toBe(true);
});

test("a manifest path holding a line break is written on one line, its lines joined with ' | '", async ($, on) => {
  const rule = `${ROOT}/docs/rules/a\r\nb\n\nc.md`;
  stub(on, { [rule]: "rule" });
  const text = reload(await $.session.compact({ trigger: "auto", messages: [read(rule)] }));
  expect(text.split("\n")).toContain(`- (appended below) ${ROOT}/docs/rules/a | b |  | c.md`);
  // The model still receives the file under its own path.
  expect(text).toContain(block(rule, "rule"));
});

for (const [name, text] of [
  ["any other user message", "Please review the PR."],
  ["a message holding the marker past its start", `See ${MARKER} above.`],
]) {
  test(`${name}'s row is drawn as next(e) draws it`, async ($, on) => {
    drawn(on);
    for (const surface of SURFACES) {
      const ui = await $.ui.mount({ ...row(text), surface });
      const found = await ui.find({ type: "Text" });
      expect(found?.children, surface).toEqual([DRAWN, text]);
      await ui.unmount();
    }
  });
}
