import { expect, mock, test } from "claude-code/testing";

import { COMMAND, NO_TEXT, register, USAGE } from "../hooks/orchestrate-status.ts";

const PR = "github.com/o/r#812";
/** The two PRs as a brief names them. */
const PR_N = "#812";
const OTHER_N = "#813";
const ROOT = "/plugins/sdlc/0.91.0";
/** The progress read's executable, under whichever directory the plugin root is in a test. */
const PERSIST = "/bin/sdlc-agent-result-persist";
const TAB = "\t";
const GITHUB_TOOLS_ROOT = "/plugins/github-tools/0.1.0";
/** The working directory the tests' sessions start in. */
const CWD = "/work";
const TIER = `${CWD}/.sdlc/repo-config.yml`;
const TENETS = "the tenets";

/** A `claude plugin list --json` run listing `entries`. */
function pluginList(...entries: object[]) {
  return { exitCode: 0, stdout: JSON.stringify(entries), stderr: "" };
}

/** The plugin list every test reads unless it sets its own: github-tools enabled. */
const PLUGINS = pluginList(
  { id: "github-tools@thevoskamps", enabled: false, installPath: "/plugins/github-tools/0.0.1" },
  { id: "github-tools@thevoskamps", enabled: true, installPath: GITHUB_TOOLS_ROOT },
);

/** Whether `argv` is a run of `github-ref origin`. */
function isOrigin(argv: readonly string[]): boolean {
  return argv.at(-2) === "github-ref" && argv.at(-1) === "origin";
}

/** What `github-ref origin` answers in these tests' checkout, the repository of `PR`. */
const ORIGIN = { exitCode: 0, stdout: "github.com|o|r\n", stderr: "" };

type Agent = { id: string; status: string; type: string; parentId?: string };

/** What the stubs below answer with, and what they saw the module do. */
type Host = {
  /** The text of every `$.ui.status` call, `undefined` for a clear. */
  lines: (string | undefined)[];
  logs: string[];
  /** The `argv` of every `$.process.run` call but those of `claude plugin list` and `origin`. */
  runs: string[][];
  /** The `argv` of every `$.process.run` call that ran `github-ref origin`. */
  origins: string[][];
  /** The working directory each `github-ref origin` run was given, in run order. */
  originCwds: (string | undefined)[];
  /** How many times `$.process.run` ran `claude plugin list --json`. */
  pluginLists: number;
  /** What `$.process.run` resolves to for `claude plugin list --json`. */
  plugins: { exitCode: number; stdout: string; stderr: string };
  registered: object[];
  /** What `$.agent.list()` resolves to. */
  agents: Agent[];
  /** What `$.process.run` resolves to. */
  progress: { exitCode: number; stdout: string; stderr: string };
  /** A reason to reject `$.agent.list` with, or `undefined` to answer `agents`. */
  refuseList?: string;
  /** A reason to reject `$.process.run` with, or `undefined` to answer `progress`. */
  refuseRun?: string;
  /** A reason to reject `$.ui.status` with, or `undefined` to record the line. */
  refuseStatus?: string;
  /** Whether `github-ref origin` exits 3, as one that cannot resolve the checkout does. */
  failOrigin?: boolean;
  /** Whether the read of the base tenets rejects. */
  refuseTenets?: boolean;
  /** The text of the config tier `TIER`, or `undefined` when no tier exists. */
  config?: string;
  clock: { advance: (ms: number) => Promise<void> };
};

/**
 * Stubs everything the module reaches: each spawn is answered with the agent id `a<n>`, counting
 * from 1, and every event's own result is a value a test can tell came from its stub. `env` is
 * the session's environment.
 */
function host(on, env: Record<string, string> = {}): Host {
  const state: Host = {
    lines: [],
    logs: [],
    runs: [],
    origins: [],
    originCwds: [],
    pluginLists: 0,
    plugins: PLUGINS,
    registered: [],
    agents: [],
    progress: { exitCode: 0, stdout: "", stderr: "" },
    clock: mock.clock(on),
  };
  let spawned = 0;
  mock.env(on, env);
  on("ui.status", ($, e) => {
    if (state.refuseStatus !== undefined) return { deny: state.refuseStatus };
    state.lines.push(e.text);
    return { value: undefined };
  });
  on("ui.log", ($, e) => {
    state.logs.push(e.text);
    return { value: undefined };
  });
  on("agent.list", () =>
    state.refuseList !== undefined ? { deny: state.refuseList } : { value: state.agents },
  );
  on("process.run", ($, e) => {
    if (e.argv.join(" ") === "claude plugin list --json") {
      state.pluginLists++;
      return { value: state.plugins };
    }
    if (isOrigin(e.argv)) {
      state.origins.push(e.argv);
      state.originCwds.push(e.init?.cwd);
      if (state.failOrigin) return { value: { exitCode: 3, stdout: "", stderr: "" } };
      return { value: ORIGIN };
    }
    state.runs.push(e.argv);
    return state.refuseRun !== undefined ? { deny: state.refuseRun } : { value: state.progress };
  });
  on("command.register", ($, e) => {
    state.registered.push(e);
    return { value: undefined };
  });
  // What `base-tenets.ts` reads on a spawn and a skill prompt.
  on("session.root", () => ({ value: CWD }));
  on("fs.stat", () => ({ deny: "failed: ENOENT" }));
  on("fs.read", ($, e) => {
    if (e.path === TIER && state.config !== undefined) return { value: state.config };
    const isTenets = e.path.endsWith("/tenets/base-tenets.md") && !state.refuseTenets;
    return isTenets ? { value: TENETS } : { deny: "failed: ENOENT" };
  });
  on("agent.spawn", () => ({ model: "claude-test", agentId: `a${++spawned}` }));
  on("skill.prompt", ($, e) => ({ text: `expanded ${e.skill}` }));
  on("tool.call", () => ({ result: "contents" }));
  on("turn.complete", () => ({ text: "turn stub" }));
  on("session.start", () => ({ cwd: CWD }));
  on("session.end", () => ({ sessionId: "s1" }));
  return state;
}

/** `host`, with the session started in `CWD`, as a real session is before any brief. */
async function started($, on, env: Record<string, string> = {}): Promise<Host> {
  const state = host(on, env);
  await $.session.start({ surface: "terminal", isInteractive: true, cwd: CWD });
  return state;
}

/** The line the module last pinned, `undefined` when it last cleared it or pinned none. */
function shown(state: Host): string | undefined {
  return state.lines.at(-1);
}

function orchestrate($) {
  return $.skill.prompt({
    skill: "sdlc:orchestrate",
    text: "the skill",
    frontmatter: {},
    source: "plugin",
    pluginName: "sdlc",
  });
}

/** What `orchestrate` resolves to: the stub's text, under the tenets `base-tenets.ts` adds. */
const EXPANDED = { text: `${TENETS}\n\nexpanded sdlc:orchestrate` };

function cleanup($) {
  return $.skill.prompt({
    skill: "sdlc:orchestrate-cleanup",
    text: "the skill",
    frontmatter: {},
    source: "plugin",
    pluginName: "sdlc",
  });
}

/** A main-loop spawn of `type` with `prompt` as its brief, or one inside `parent` when given. */
function spawn($, type: string, prompt = "go", parent?: string) {
  return $.agent.spawn({
    tool_use_id: "toolu_1",
    prompt,
    description: "a task",
    subagentType: type,
    parentModel: "claude-test",
    background: false,
    fork: false,
    ...(parent === undefined ? {} : { parentAgentId: parent }),
  });
}

function turnEnd($, agentId?: string) {
  return $.turn.complete({
    turnId: "t",
    answer: "",
    durationMs: 1,
    isAborted: false,
    reason: "answer",
    usage: null,
    ...(agentId === undefined ? {} : { agentId }),
  });
}

function running(id: string, type: string, parentId?: string): Agent {
  return { id, status: "running", type, ...(parentId === undefined ? {} : { parentId }) };
}

function progressLine(...fields: (string | number)[]) {
  return { exitCode: 0, stdout: `${fields.join(TAB)}\n`, stderr: "" };
}

// --- the line ------------------------------------------------------------------------------------

test("a run in readiness before any brief names a PR reads readiness", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  expect(shown(state)).toBe("readiness");
});

test("a run in the code loop with a reviewer in disprove names the PR, round, stage and counts", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  state.progress = progressLine(1, "code-and-instruction-markdown", "reviewed", "-", "-");
  state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await spawn(
    $,
    "sdlc:theorem-based-pr-reviewer",
    `PR ${PR_N} review --mode code-and-instruction-markdown`,
  );
  state.progress = progressLine(2, "code-and-instruction-markdown", "disprove", 15, 31);
  state.agents = [
    running("a1", "sdlc:theorem-based-pr-reviewer"),
    running("c1", "sdlc:theorem-disprover", "a1"),
  ];
  await turnEnd($, "c1");
  expect(shown(state)).toBe(
    "PR #812 · code loop r2 · theorem-based-pr-reviewer › disprove 15/31 theorems",
  );
  const [, , command, ...args] = state.runs.at(-1) ?? [];
  expect(command.endsWith(PERSIST)).toBe(true);
  expect(args).toEqual(["--mode", "progress", "--pr", PR]);
});

test("generate and assess show the stage alone, and another round's stage is not shown", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await spawn($, "sdlc:theorem-based-pr-reviewer", `PR ${PR_N} review`);
  expect(shown(state)).toBe("PR #812 · code loop r1 · theorem-based-pr-reviewer");
  state.progress = progressLine(1, "code-and-instruction-markdown", "assess", 0, 1);
  await turnEnd($, "a1");
  expect(shown(state)).toBe("PR #812 · code loop r1 · theorem-based-pr-reviewer › assess");
  state.progress = progressLine(3, "code-and-instruction-markdown", "generate", 0, 1);
  await turnEnd($, "a1");
  expect(shown(state)).toBe("PR #812 · code loop r1 · theorem-based-pr-reviewer");
});

test("a round under way fixes the reviewer at that round", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  state.progress = progressLine(4, "documentation", "verify", 1, 2);
  state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await spawn($, "sdlc:theorem-based-pr-reviewer", `PR ${PR_N} review --mode documentation`);
  expect(shown(state)).toBe(
    "PR #812 · doc loop r4 · theorem-based-pr-reviewer › verify 1/2 theorems",
  );
});

test("a run in monitor shows no round, and with no agent running ends at the phase", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  state.progress = progressLine(2, "code-and-instruction-markdown", "reviewed", "-", "-");
  state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await spawn($, "sdlc:theorem-based-pr-reviewer", `PR ${PR_N} review`);
  expect(shown(state)).toBe("PR #812 · code loop r3 · theorem-based-pr-reviewer");
  state.agents = [running("a2", "sdlc:pr-monitor")];
  await spawn($, "sdlc:pr-monitor", `PR ${PR_N} monitor`);
  expect(shown(state)).toBe("PR #812 · monitor · pr-monitor");
  state.agents = [];
  await turnEnd($);
  expect(shown(state)).toBe("PR #812 · monitor");
});

test("an agent completed, failed or killed is not on the line", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await spawn($, "sdlc:issue-developer");
  await spawn($, "sdlc:issue-developer");
  await spawn($, "sdlc:issue-developer");
  await spawn($, "sdlc:issue-developer");
  state.agents = [
    { id: "a1", status: "completed", type: "sdlc:issue-developer" },
    { id: "a2", status: "failed", type: "sdlc:issue-developer" },
    { id: "a3", status: "killed", type: "sdlc:issue-developer" },
    { id: "a4", status: "idle", type: "sdlc:issue-developer" },
  ];
  await turnEnd($);
  expect(shown(state)).toBe("develop · issue-developer");
});

test("a name running more than once is counted, and children are listed under their parent", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await spawn($, "sdlc:issue-developer");
  await spawn($, "sdlc:issue-developer");
  await spawn($, "sdlc:pr-merge-readiness", `PR ${PR_N} gate`);
  state.agents = [
    running("a1", "sdlc:issue-developer"),
    running("a2", "sdlc:issue-developer"),
    running("a3", "sdlc:pr-merge-readiness"),
    running("c1", "sdlc:issue-fixer", "a3"),
    running("c2", "sdlc:issue-fixer", "a3"),
    { id: "c3", status: "completed", type: "sdlc:issue-fixer", parentId: "a3" },
  ];
  await turnEnd($);
  expect(shown(state)).toBe("PR #812 · merge readiness · pr-merge-readiness › issue-fixer×2");
  await spawn($, "sdlc:issue-developer");
  state.agents.push(running("a4", "sdlc:issue-developer"));
  await turnEnd($);
  expect(shown(state)).toBe("develop · issue-developer×3 | #812 merge readiness");
});

test("every other PR with a running agent is appended with its phase", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await spawn($, "sdlc:docs-writer", `PR ${OTHER_N} write`);
  await spawn($, "sdlc:pr-finalizer", `PR ${PR_N} finalize`);
  state.agents = [running("a1", "sdlc:docs-writer"), running("a2", "sdlc:pr-finalizer")];
  await turnEnd($);
  expect(shown(state)).toBe("PR #812 · finalizer · pr-finalizer | #813 doc loop");
});

test("another PR whose running agent set no phase is appended by its number alone", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await spawn($, "general-purpose", `PR ${OTHER_N} look`);
  await spawn($, "sdlc:issue-developer", "Issue #5");
  state.agents = [running("a1", "general-purpose"), running("a2", "sdlc:issue-developer")];
  await turnEnd($);
  expect(shown(state)).toBe("develop · issue-developer | #813");
});

test("before the doc loop's first reviewer, the doc loop shows the round after the code loop's latest", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  state.progress = progressLine(2, "code-and-instruction-markdown", "reviewed", "-", "-");
  state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await spawn($, "sdlc:theorem-based-pr-reviewer", `PR ${PR_N} review`);
  expect(shown(state)).toBe("PR #812 · code loop r3 · theorem-based-pr-reviewer");
  state.progress = progressLine(3, "code-and-instruction-markdown", "reviewed", "-", "-");
  state.agents = [running("a2", "sdlc:docs-writer")];
  await spawn($, "sdlc:docs-writer", `PR ${PR_N} write`);
  expect(shown(state)).toBe("PR #812 · doc loop r4 · docs-writer");
  state.progress = progressLine(4, "documentation", "generate", 0, 1);
  state.agents = [running("a3", "sdlc:theorem-based-pr-reviewer")];
  await spawn($, "sdlc:theorem-based-pr-reviewer", `PR ${PR_N} review --mode documentation`);
  expect(shown(state)).toBe("PR #812 · doc loop r4 · theorem-based-pr-reviewer › generate");
});

test("before a fresh code loop's first reviewer, a pre-review agent shows r1", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  state.agents = [running("a1", "sdlc:code-documenter")];
  await spawn($, "sdlc:code-documenter", `PR ${PR_N} document`);
  expect(shown(state)).toBe("PR #812 · code loop r1 · code-documenter");
  state.agents = [running("a2", "sdlc:style-checker")];
  await spawn($, "sdlc:style-checker", `PR ${PR_N} check --mode code-and-instruction-markdown`);
  expect(shown(state)).toBe("PR #812 · code loop r1 · style-checker");
  const [, , command, ...args] = state.runs.at(-1) ?? [];
  expect(command.endsWith(PERSIST)).toBe(true);
  expect(args).toEqual(["--mode", "progress", "--pr", PR]);
});

test("a fixer keeps the round under review on the phase, and names it as the round it answers", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  state.progress = progressLine(2, "code-and-instruction-markdown", "reviewed", "-", "-");
  state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await spawn($, "sdlc:theorem-based-pr-reviewer", `PR ${PR_N} review`);
  state.progress = progressLine(3, "code-and-instruction-markdown", "reviewed", "-", "-");
  state.agents = [running("a2", "sdlc:issue-fixer")];
  await spawn($, "sdlc:issue-fixer", `PR ${PR_N} fix`);
  expect(shown(state)).toBe("PR #812 · code loop r3 · issue-fixer › r3 findings");
  state.agents = [running("a3", "sdlc:code-documenter")];
  await spawn($, "sdlc:code-documenter", `PR ${PR_N} document`);
  expect(shown(state)).toBe("PR #812 · code loop r3 · code-documenter › r3 findings");
});

test("a loop's round survives other phases and returns with the loop, and the other loop drops it", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  state.progress = progressLine(2, "code-and-instruction-markdown", "reviewed", "-", "-");
  state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await spawn($, "sdlc:theorem-based-pr-reviewer", `PR ${PR_N} review`);
  state.agents = [];
  await spawn($, "sdlc:pr-merge-readiness", `PR ${PR_N} gate`);
  expect(shown(state)).toBe("PR #812 · merge readiness");
  await spawn($, "sdlc:issue-fixer", `PR ${PR_N} fix`);
  expect(shown(state)).toBe("PR #812 · code loop r3");
  state.progress = progressLine(3, "code-and-instruction-markdown", "reviewed", "-", "-");
  state.agents = [running("a4", "sdlc:theorem-based-pr-reviewer")];
  await spawn($, "sdlc:theorem-based-pr-reviewer", `PR ${PR_N} review --mode documentation`);
  expect(shown(state)).toBe("PR #812 · doc loop r4 · theorem-based-pr-reviewer");
  state.agents = [];
  await spawn($, "sdlc:pr-merge-readiness", `PR ${PR_N} gate`);
  await spawn($, "sdlc:docs-writer", `PR ${PR_N} write`);
  expect(shown(state)).toBe("PR #812 · doc loop r4");
  await spawn($, "sdlc:issue-fixer", `PR ${PR_N} fix`);
  expect(shown(state)).toBe("PR #812 · code loop r5");
});

test("a fixer re-entering the code loop after a reviewed doc round shows the next round", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  state.progress = progressLine(3, "documentation", "generate", 0, 1);
  state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await spawn($, "sdlc:theorem-based-pr-reviewer", `PR ${PR_N} review --mode documentation`);
  expect(shown(state)).toBe("PR #812 · doc loop r3 · theorem-based-pr-reviewer › generate");
  state.progress = progressLine(3, "documentation", "reviewed", "-", "-");
  state.agents = [running("a2", "sdlc:issue-fixer")];
  await spawn($, "sdlc:issue-fixer", `PR ${PR_N} fix`);
  expect(shown(state)).toBe("PR #812 · code loop r4 · issue-fixer");
});

test("with no reviewer round fixed, a fixer answers a reviewed round only of its own loop's type", async ($, on) => {
  const state = await started($, on);
  state.progress = progressLine(3, "documentation", "reviewed", "-", "-");
  state.agents = [running("a1", "sdlc:issue-fixer")];
  await spawn($, "sdlc:issue-fixer", `PR ${PR_N} fix`);
  expect(shown(state)).toBe("PR #812 · code loop r4 · issue-fixer");
  state.progress = progressLine(3, "-", "reviewed", "-", "-");
  await turnEnd($, "a1");
  expect(shown(state)).toBe("PR #812 · code loop r3 · issue-fixer › r3 findings");
});

test("a reviewer still running from the other loop leaves the PR's loop at the next round", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  state.progress = progressLine(2, "code-and-instruction-markdown", "reviewed", "-", "-");
  state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await spawn($, "sdlc:theorem-based-pr-reviewer", `PR ${PR_N} review`);
  state.agents.push(running("a2", "sdlc:docs-writer"));
  await spawn($, "sdlc:docs-writer", `PR ${PR_N} write`);
  expect(shown(state)).toBe("PR #812 · doc loop r4 · theorem-based-pr-reviewer, docs-writer");
});

// --- the fan-out, the issue set and the seed -----------------------------------------------------

const REVIEW_BRIEF = [
  `--pr ${PR_N} --issues 745 746 --branch issue-745-x`,
  "--mode code-and-instruction-markdown",
].join("\n");

for (const [stage, settled, members] of [
  ["disprove", 15, 31],
  ["verify", 4, 9],
] as const) {
  test(`with the reviewer not running and its children running, the line shows ${stage} counts for its PR`, async ($, on) => {
    const state = await started($, on);
    await orchestrate($);
    state.progress = progressLine(1, "code-and-instruction-markdown", "reviewed", "-", "-");
    state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
    await spawn($, "sdlc:theorem-based-pr-reviewer", REVIEW_BRIEF);
    state.progress = progressLine(2, "code-and-instruction-markdown", stage, settled, members);
    const child = stage === "disprove" ? "sdlc:theorem-disprover" : "sdlc:counterexample-verifier";
    state.agents = [
      { id: "a1", status: "completed", type: "sdlc:theorem-based-pr-reviewer" },
      running("c1", child, "a1"),
      running("c2", child, "a1"),
    ];
    await turnEnd($, "c1");
    expect(shown(state)).toBe(
      `PR #812 (#745 #746) · code loop r2 · theorem-based-pr-reviewer › ${stage} ${settled}/${members} theorems`,
    );
    expect(state.runs.at(-1)?.slice(3)).toEqual(["--mode", "progress", "--pr", PR]);
    state.agents = [running("c1", child, "a1")];
    await turnEnd($, "c1");
    expect(shown(state)).toBe(
      `PR #812 (#745 #746) · code loop r2 · theorem-based-pr-reviewer › ${stage} ${settled}/${members} theorems`,
    );
  });
}

test("a grandchild is attributed to its main-loop ancestor's PR through the list's parentIds", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await spawn($, "sdlc:pr-merge-readiness", `PR ${PR_N} gate`);
  await spawn($, "sdlc:pr-monitor", `PR ${OTHER_N} monitor`);
  state.agents = [
    running("a2", "sdlc:pr-monitor"),
    { id: "c1", status: "completed", type: "sdlc:issue-fixer", parentId: "a1" },
    running("g1", "general-purpose", "c1"),
  ];
  await spawn($, "general-purpose", `PR ${OTHER_N} look`, "c1");
  await turnEnd($);
  expect(shown(state)).toBe("PR #813 · monitor · pr-monitor | #812 merge readiness");
});

/** The main loop's `Skill` call of the readiness check on `issue`. */
function readiness($, issue: string, agentId?: string) {
  return $.tool.call({
    tool: "Skill",
    skill: "sdlc:orchestrate-readiness",
    args: issue,
    ...(agentId === undefined ? {} : { agentId }),
  });
}

/** `issues`, each as `#<n>`, joined by `separator`. */
function refs(issues: readonly string[], separator = " ") {
  return issues.map((n) => `#${n}`).join(separator);
}

/** The developer brief for `issues`, as the orchestrator words it for a batch of one or more. */
function developerBrief(...issues: string[]) {
  return issues.length === 1
    ? `You are fixing issue #${issues[0]} in this repo.\n\nImplement the batch end-to-end.`
    : `You are fixing issues ${refs(issues, ", ")} in this\nrepo, as one batch: one branch.`;
}

/** The code-documenter brief for `pr` on `branch`, as the orchestrator words it. */
function documenterBrief(pr: string, branch: string) {
  return `PR ${pr} has new commits on it.\nBranch: ${branch}\n\nDocument the code.`;
}

for (const issues of [["745"], ["745", "746"]]) {
  const set = refs(issues);
  test(`before any PR, the issue set ${set} leads readiness, plan, seed and develop`, async ($, on) => {
    const state = await started($, on);
    await orchestrate($);
    for (const [i, issue] of issues.entries()) {
      await readiness($, issue);
      expect(shown(state)).toBe(`${refs(issues.slice(0, i + 1))} · readiness`);
    }
    await $.tool.call({ tool: "Read", file_path: `${ROOT}/skills/orchestrate/lib/plan.md` });
    expect(shown(state)).toBe(`${set} · plan`);
    state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
    await spawn($, "sdlc:theorem-based-pr-reviewer", `--issues ${issues.join(" ")}\n--branch main`);
    expect(shown(state)).toBe(`${set} · seed · theorem-based-pr-reviewer`);
    state.agents = [running("a2", "sdlc:issue-developer")];
    await spawn($, "sdlc:issue-developer", developerBrief(...issues));
    expect(shown(state)).toBe(`${set} · develop · issue-developer`);
  });
}

test("a subagent's readiness call, or another skill's, names no issue", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await readiness($, "745", "a9");
  await $.tool.call({ tool: "Skill", skill: "sdlc:orchestrate-cleanup", args: "746" });
  expect(shown(state)).toBe("readiness");
});

test("a new PR's line leads with the run's issues from its first code-documenter, before any reviewer brief", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await readiness($, "745");
  await readiness($, "746");
  await spawn($, "sdlc:issue-developer", developerBrief("745"));
  state.agents = [running("a2", "sdlc:code-documenter")];
  await spawn($, "sdlc:code-documenter", documenterBrief(PR_N, "issue-745-x"));
  expect(shown(state)).toBe("PR #812 (#745 #746) · code loop r1 · code-documenter");
});

test("in a run of two batches, a PR leads with the run's issues until its first reviewer brief, then with that brief's", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await readiness($, "745");
  await readiness($, "750");
  await spawn($, "sdlc:issue-developer", developerBrief("745"));
  await spawn($, "sdlc:issue-developer", developerBrief("750"));
  state.agents = [running("a3", "sdlc:code-documenter")];
  await spawn($, "sdlc:code-documenter", documenterBrief(PR_N, "issue-745-x"));
  expect(shown(state)).toBe("PR #812 (#745 #750) · code loop r1 · code-documenter");
  state.agents = [running("a4", "sdlc:theorem-based-pr-reviewer")];
  await spawn(
    $,
    "sdlc:theorem-based-pr-reviewer",
    `--pr ${PR_N} --issues 745 --branch issue-745-x`,
  );
  expect(shown(state)).toBe("PR #812 (#745) · code loop r1 · theorem-based-pr-reviewer");
  state.agents = [running("a5", "sdlc:code-documenter")];
  await spawn($, "sdlc:code-documenter", documenterBrief(OTHER_N, "issue-750-x"));
  expect(shown(state)).toBe("PR #813 (#745 #750) · code loop r1 · code-documenter");
  state.agents = [running("a6", "sdlc:theorem-based-pr-reviewer")];
  await spawn(
    $,
    "sdlc:theorem-based-pr-reviewer",
    `--pr ${OTHER_N} --issues 750 --branch issue-750-x`,
  );
  expect(shown(state)).toBe("PR #813 (#750) · code loop r1 · theorem-based-pr-reviewer");
  state.agents = [running("a7", "sdlc:issue-fixer")];
  await spawn($, "sdlc:issue-fixer", `PR ${PR_N} fix`);
  expect(shown(state)).toBe("PR #812 (#745) · code loop r1 · issue-fixer › r1 findings");
});

test("no running agent, an agent outside the plugin or one the run never recorded included, removes the run's issues", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await readiness($, "745");
  await readiness($, "746");
  state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await spawn($, "sdlc:theorem-based-pr-reviewer", "--issues 760\n--branch main");
  expect(shown(state)).toBe("#745 #746 · seed · theorem-based-pr-reviewer");
  state.agents = [
    running("z9", "sdlc:issue-fixer"),
    running("a1", "sdlc:theorem-based-pr-reviewer"),
  ];
  await turnEnd($);
  expect(shown(state)).toBe("#745 #746 · seed · issue-fixer, theorem-based-pr-reviewer");
  await spawn($, "sdlc:issue-developer", developerBrief("750"));
  await spawn($, "general-purpose", "Look around");
  state.agents = [running("a2", "sdlc:issue-developer"), running("a3", "general-purpose")];
  await turnEnd($);
  expect(shown(state)).toBe("#745 #746 · develop · issue-developer, general-purpose");
  state.agents = [running("a4", "sdlc:docs-writer"), running("a3", "general-purpose")];
  await spawn(
    $,
    "sdlc:docs-writer",
    "You are writing the documentation for issue #760 in this repo.",
  );
  expect(shown(state)).toBe("#745 #746 · doc loop r1 · docs-writer, general-purpose");
  state.agents = [running("a5", "sdlc:code-documenter"), running("z8", "general-purpose")];
  await spawn($, "sdlc:code-documenter", documenterBrief(PR_N, "issue-745-x"));
  expect(shown(state)).toBe("PR #812 (#745 #746) · code loop r1 · code-documenter");
});

test("a trailing PR carries no issue set", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await readiness($, "745");
  await spawn($, "sdlc:theorem-based-pr-reviewer", `--pr ${OTHER_N} --issues 750 --branch b`);
  await spawn($, "sdlc:pr-monitor", `PR ${PR_N} monitor`);
  state.agents = [
    running("a1", "sdlc:theorem-based-pr-reviewer"),
    running("a2", "sdlc:pr-monitor"),
  ];
  await turnEnd($);
  expect(shown(state)).toBe("PR #812 (#745) · monitor · pr-monitor | #813 code loop");
});

test("the seed row nests its running generator and then its assessor by name, with no progress read", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await readiness($, "745");
  state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await spawn($, "sdlc:theorem-based-pr-reviewer", "--issues 745\n--branch main");
  state.agents = [
    running("a1", "sdlc:theorem-based-pr-reviewer"),
    running("c1", "sdlc:theorem-generator", "a1"),
  ];
  await turnEnd($, "c1");
  expect(shown(state)).toBe("#745 · seed · theorem-based-pr-reviewer › theorem-generator");
  state.agents = [
    { id: "a1", status: "completed", type: "sdlc:theorem-based-pr-reviewer" },
    running("c2", "sdlc:theorem-assessor", "a1"),
  ];
  await turnEnd($, "c2");
  expect(shown(state)).toBe("#745 · seed · theorem-based-pr-reviewer › theorem-assessor");
  expect(state.runs).toEqual([]);
});

// --- the signals ---------------------------------------------------------------------------------

const SPAWNS: [string, string, string][] = [
  ["sdlc:theorem-based-pr-reviewer", "--issues 5 --branch main", "seed"],
  ["sdlc:issue-developer", "Issue #5", "develop"],
  ["sdlc:code-documenter", `PR ${PR_N} document`, "PR #812 · code loop r1"],
  ["sdlc:issue-fixer", `PR ${PR_N} fix`, "PR #812 · code loop r1"],
  [
    "sdlc:style-checker",
    `PR ${PR_N} check --mode code-and-instruction-markdown`,
    "PR #812 · code loop r1",
  ],
  ["sdlc:theorem-based-pr-reviewer", `PR ${PR_N} review`, "PR #812 · code loop r1"],
  ["sdlc:docs-writer", `PR ${PR_N} write`, "PR #812 · doc loop r1"],
  ["sdlc:style-checker", `PR ${PR_N} check --mode documentation`, "PR #812 · doc loop r1"],
  [
    "sdlc:theorem-based-pr-reviewer",
    `PR ${PR_N} review --mode documentation`,
    "PR #812 · doc loop r1",
  ],
  ["sdlc:pr-merge-readiness", `PR ${PR_N} gate`, "PR #812 · merge readiness"],
  [
    "sdlc:skill-pr-reviewer",
    `--pr ${PR_N} --pass 1 --skill code-review`,
    "PR #812 · independent review",
  ],
  ["sdlc:pr-finalizer", `PR ${PR_N} finalize`, "PR #812 · finalizer"],
  ["sdlc:pr-monitor", `PR ${PR_N} monitor`, "PR #812 · monitor"],
];

for (const [type, brief, line] of SPAWNS) {
  test(`a main-loop spawn of ${type} briefed "${brief}" reads ${line}`, async ($, on) => {
    const state = await started($, on);
    await orchestrate($);
    await spawn($, type, brief);
    expect(shown(state)).toBe(line);
  });
}

test("the main loop's read of the plan lib file sets plan, and another read sets nothing", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await $.tool.call({ tool: "Read", file_path: `${ROOT}/skills/orchestrate/lib/pre-flight.md` });
  expect(shown(state)).toBe("readiness");
  await $.tool.call({ tool: "Read", file_path: `${ROOT}/skills/orchestrate/lib/plan.md` });
  expect(shown(state)).toBe("plan");
});

test("a subagent's read of the plan lib file sets no phase", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await $.tool.call({
    tool: "Read",
    file_path: `${ROOT}/skills/orchestrate/lib/plan.md`,
    agentId: "a9",
  });
  expect(shown(state)).toBe("readiness");
});

test("a spawn inside another agent sets no phase and names no PR", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await spawn($, "sdlc:issue-developer");
  await spawn($, "sdlc:pr-monitor", `PR ${PR_N} monitor`, "a1");
  await spawn($, "sdlc:docs-writer", `PR ${PR_N} write`, "a1");
  expect(shown(state)).toBe("develop");
});

test("the cleanup skill sets cleanup, and the main loop's turn ending in it clears the line", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await spawn($, "sdlc:pr-monitor", `PR ${PR_N} monitor`);
  await cleanup($);
  expect(shown(state)).toBe("PR #812 · cleanup");
  await turnEnd($, "a1");
  expect(shown(state)).toBe("PR #812 · cleanup");
  await turnEnd($);
  expect(shown(state)).toBeUndefined();
  await turnEnd($);
  await spawn($, "sdlc:theorem-based-pr-reviewer", `PR ${PR_N} review`);
  expect(shown(state)).toBeUndefined();
});

test("a phase-setting spawn begun after the cleanup prompt keeps the run past the main loop's turn end", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await spawn($, "sdlc:pr-monitor", `PR ${PR_N} monitor`);
  await cleanup($);
  expect(shown(state)).toBe("PR #812 · cleanup");
  await spawn($, "sdlc:pr-monitor", `PR ${PR_N} monitor`);
  expect(shown(state)).toBe("PR #812 · monitor");
  const drawn = state.lines.length;
  await turnEnd($);
  expect(state.lines.length).toBe(drawn + 1);
  expect(shown(state)).toBe("PR #812 · monitor");
});

test("after the cleanup prompt, a phase-setting spawn and then a no-phase spawn for another PR end the run at the main loop's turn end", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await spawn($, "sdlc:pr-monitor", `PR ${PR_N} monitor`);
  await cleanup($);
  await spawn($, "sdlc:pr-monitor", `PR ${PR_N} monitor`);
  expect(shown(state)).toBe("PR #812 · monitor");
  await spawn($, "general-purpose", `PR ${OTHER_N} look`);
  expect(shown(state)).toBe("PR #813 · cleanup");
  await turnEnd($, "a3");
  expect(shown(state)).toBe("PR #813 · cleanup");
  await turnEnd($);
  expect(shown(state)).toBeUndefined();
});

test("after the cleanup prompt, a phase-setting spawn and then a no-phase spawn naming no PR end the run at the main loop's turn end", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await spawn($, "sdlc:pr-monitor", `PR ${PR_N} monitor`);
  await cleanup($);
  await spawn($, "sdlc:pr-monitor", `PR ${PR_N} monitor`);
  expect(shown(state)).toBe("PR #812 · monitor");
  await spawn($, "general-purpose", "go");
  expect(shown(state)).toBe("cleanup");
  await turnEnd($, "a3");
  expect(shown(state)).toBe("cleanup");
  await turnEnd($);
  expect(shown(state)).toBeUndefined();
});

test("the phase follows the latest signal, backwards included", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await spawn($, "sdlc:pr-monitor", `PR ${PR_N} monitor`);
  await spawn($, "sdlc:pr-merge-readiness", `PR ${PR_N} gate`);
  expect(shown(state)).toBe("PR #812 · merge readiness");
});

test("a reviewer spawned with no run under way pins no line", async ($, on) => {
  const state = await started($, on);
  state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await spawn($, "sdlc:theorem-based-pr-reviewer", `PR ${PR_N} review`);
  await turnEnd($, "a1");
  await turnEnd($);
  expect(state.lines).toEqual([]);
  expect(state.runs).toEqual([]);
});

test("a reviewer briefed with a bare --pr, as a standalone review is, pins no line", async ($, on) => {
  const state = await started($, on);
  state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await spawn($, "sdlc:theorem-based-pr-reviewer", "--pr 812");
  expect(state.lines).toEqual([]);
  expect(state.runs).toEqual([]);
});

test("a reviewer spawned on its seed brief with no run under way starts a run in seed, its --issues no issue set", async ($, on) => {
  const state = await started($, on);
  state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await spawn($, "sdlc:theorem-based-pr-reviewer", "--issues 5 --branch main");
  expect(shown(state)).toBe("seed · theorem-based-pr-reviewer");
});

test("a main-loop spawn of another sdlc agent starts a run", async ($, on) => {
  const state = await started($, on);
  state.progress = progressLine(1, "code-and-instruction-markdown", "reviewed", "-", "-");
  state.agents = [running("a1", "sdlc:issue-fixer")];
  await spawn($, "sdlc:issue-fixer", `PR ${PR_N} fix`);
  expect(shown(state)).toBe("PR #812 · code loop r1 · issue-fixer › r1 findings");
});

test("with no reviewer round fixed, a code-documenter answers the PR's latest round only once it is reviewed", async ($, on) => {
  const state = await started($, on);
  state.progress = progressLine(2, "code-and-instruction-markdown", "reviewed", "-", "-");
  state.agents = [running("a1", "sdlc:code-documenter")];
  await spawn($, "sdlc:code-documenter", `PR ${PR_N} document`);
  expect(shown(state)).toBe("PR #812 · code loop r2 · code-documenter › r2 findings");
  state.progress = progressLine(3, "code-and-instruction-markdown", "generate", 0, 1);
  await turnEnd($, "a1");
  expect(shown(state)).toBe("PR #812 · code loop r4 · code-documenter");
});

test("the orchestrate skill starts a fresh run", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await spawn($, "sdlc:pr-monitor", `PR ${PR_N} monitor`);
  await orchestrate($);
  expect(shown(state)).toBe("readiness");
});

test("the session's end clears the line", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await $.session.end({ reason: "other" });
  expect(shown(state)).toBeUndefined();
});

// --- the timer -----------------------------------------------------------------------------------

test("the line is redrawn every 5 seconds while an sdlc agent is running, and not while none is", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  state.agents = [running("a1", "sdlc:issue-developer")];
  await spawn($, "sdlc:issue-developer");
  const drawn = state.lines.length;
  await state.clock.advance(5000);
  expect(state.lines.length).toBe(drawn + 1);
  state.agents = [];
  await state.clock.advance(5000);
  expect(state.lines.length).toBe(drawn + 2);
  await state.clock.advance(20000);
  expect(state.lines.length).toBe(drawn + 2);
});

// --- what the hooks return -----------------------------------------------------------------------

test("every hook but the command's returns what next resolved", async ($, on) => {
  host(on);
  await $.session
    .start({ surface: "terminal", isInteractive: true, cwd: "/work" })
    .then((r) => expect(r).toEqual({ cwd: "/work" }));
  expect(await orchestrate($)).toEqual(EXPANDED);
  expect(
    await $.tool.call({ tool: "Read", file_path: `${ROOT}/skills/orchestrate/lib/plan.md` }),
  ).toEqual({
    result: "contents",
  });
  expect(await spawn($, "sdlc:issue-developer")).toEqual({ model: "claude-test", agentId: "a1" });
  expect(await turnEnd($)).toEqual({ text: "turn stub" });
  expect(await $.session.end({ reason: "other" })).toEqual({ sessionId: "s1" });
});

test("a rejected agent list or progress read leaves each hook's value unchanged", async ($, on) => {
  const state = await started($, on);
  state.refuseList = "no list";
  expect(await orchestrate($)).toEqual(EXPANDED);
  state.refuseList = undefined;
  state.refuseRun = "cannot start";
  state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
  expect(await spawn($, "sdlc:theorem-based-pr-reviewer", `PR ${PR_N} review`)).toEqual({
    model: "claude-test",
    agentId: "a1",
  });
  expect(await turnEnd($, "a1")).toEqual({ text: "turn stub" });
  expect(shown(state)).toBe("PR #812 · code loop · theorem-based-pr-reviewer");
});

test("the line is drawn when the base tenets cannot be read", async ($, on) => {
  const state = await started($, on);
  state.refuseTenets = true;
  await orchestrate($);
  expect(shown(state)).toBe("readiness");
});

test("a brief's opening PR #N is read when the base tenets go at the brief's head", async ($, on) => {
  const state = await started($, on);
  state.config = "schema-version: 1\nbase-tenets-in-every-session: off\n";
  await spawn($, "sdlc:issue-fixer", `PR ${PR_N} fix`);
  expect(shown(state)).toBe("PR #812 · code loop r1");
});

test("a rejected status line leaves the cleanup's turn end and the session's end unchanged", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await spawn($, "sdlc:pr-monitor", `PR ${PR_N} monitor`);
  await cleanup($);
  state.refuseStatus = "no status";
  expect(await turnEnd($)).toEqual({ text: "turn stub" });
  expect(await $.session.end({ reason: "other" })).toEqual({ sessionId: "s1" });
});

test("a hook whose own work throws logs the error and leaves its value unchanged", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  // A non-string agent type makes the spawn's own handling throw.
  expect(await spawn($, 5 as never, `PR ${PR_N} fix`)).toEqual({
    model: "claude-test",
    agentId: "a1",
  });
  expect(state.logs.some((line) => line.startsWith(`${COMMAND}: `))).toBe(true);
  expect(await turnEnd($)).toEqual({ text: "turn stub" });
  expect(shown(state)).toBe("readiness");
});

test("a failed progress read is logged once per run", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  state.progress = { exitCode: 2, stdout: "", stderr: "sdlc-agent-result-persist: boom\n" };
  state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await spawn($, "sdlc:theorem-based-pr-reviewer", `PR ${PR_N} review`);
  await turnEnd($, "a1");
  expect(shown(state)).toBe("PR #812 · code loop · theorem-based-pr-reviewer");
  const logged = state.logs.filter((line) => line.includes("boom"));
  expect(logged).toHaveLength(1);
  expect(logged[0]).toContain("exited 2");
});

// --- github-tools on the progress read's PATH ---------------------------------------------------

test("the progress read runs with the enabled github-tools bin/ ahead of PATH, listed once per session", async ($, on) => {
  const state = await started($, on, { PATH: "/usr/bin:/bin" });
  await orchestrate($);
  state.progress = progressLine(1, "code-and-instruction-markdown", "assess", 0, 1);
  state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await spawn($, "sdlc:theorem-based-pr-reviewer", `PR ${PR_N} review`);
  await turnEnd($, "a1");
  expect(shown(state)).toBe("PR #812 · code loop r1 · theorem-based-pr-reviewer › assess");
  const [env, path, command] = state.runs.at(-1) ?? [];
  expect([env, path]).toEqual(["/usr/bin/env", `PATH=${GITHUB_TOOLS_ROOT}/bin:/usr/bin:/bin`]);
  expect(command.endsWith(PERSIST)).toBe(true);
  expect(state.runs.length).toBeGreaterThan(1);
  expect(state.pluginLists).toBe(1);
});

test("a brief's PR takes its repository from github-ref origin, run once per session with the github-tools bin/ ahead of PATH", async ($, on) => {
  const state = await started($, on, { PATH: "/usr/bin:/bin" });
  await orchestrate($);
  state.agents = [running("a1", "sdlc:issue-fixer")];
  await spawn($, "sdlc:issue-fixer", `PR ${OTHER_N} has a fixer brief waiting on it.`);
  expect(shown(state)).toBe("PR #813 · code loop r1 · issue-fixer");
  state.agents.push(running("a2", "sdlc:theorem-based-pr-reviewer"));
  await spawn($, "sdlc:theorem-based-pr-reviewer", `--pr ${PR_N} --issues #745 --branch b`);
  expect(shown(state)).toBe(
    "PR #812 (#745) · code loop r1 · theorem-based-pr-reviewer | #813 code loop",
  );
  expect(state.origins).toEqual([
    ["/usr/bin/env", `PATH=${GITHUB_TOOLS_ROOT}/bin:/usr/bin:/bin`, "github-ref", "origin"],
  ]);
  expect(state.runs.at(-1)?.slice(3)).toEqual(["--mode", "progress", "--pr", PR]);
  expect(state.pluginLists).toBe(1);
  await $.session.start({ surface: "terminal", isInteractive: true, cwd: CWD });
  await orchestrate($);
  await spawn($, "sdlc:issue-fixer", `PR ${PR_N} has a fixer brief waiting on it.`);
  expect(state.origins).toHaveLength(2);
});

test("github-ref origin runs in the working directory the session's start names", async ($, on) => {
  const state = host(on);
  await $.session.start({ surface: "terminal", isInteractive: true, cwd: "/repo/one" });
  await orchestrate($);
  await spawn($, "sdlc:issue-fixer", `PR ${PR_N} has a fixer brief waiting on it.`);
  await $.session.start({ surface: "terminal", isInteractive: true, cwd: "/repo/two" });
  await orchestrate($);
  await spawn($, "sdlc:issue-fixer", `PR ${PR_N} has a fixer brief waiting on it.`);
  expect(state.originCwds).toEqual(["/repo/one", "/repo/two"]);
});

test("with no session start seen, github-ref origin does not run and the read is logged", async ($, on) => {
  const state = host(on);
  await orchestrate($);
  state.agents = [running("a1", "sdlc:issue-fixer")];
  await spawn($, "sdlc:issue-fixer", `PR ${PR_N} has a fixer brief waiting on it.`);
  expect(shown(state)).toBe("code loop r1 · issue-fixer");
  expect(state.origins).toEqual([]);
  expect(
    state.logs.filter((line) =>
      line.includes("github-ref origin has no session working directory"),
    ),
  ).toHaveLength(1);
});

for (const [label, prompt] of [
  ["a bare --pr operand", `--pr 812 --issues 745 --branch b`],
  ["a #N --pr operand", `--pr ${PR_N}\n--branch b`],
  ["an opening PR #N", `PR ${PR_N} has new commits on it.\nBranch: b`],
  ["an opening PR #N after blank lines", `\n\nPR ${PR_N} has new commits on it.`],
] as const) {
  test(`a brief's PR is read from ${label}`, async ($, on) => {
    const state = await started($, on);
    await orchestrate($);
    state.agents = [running("a1", "sdlc:style-checker")];
    await spawn($, "sdlc:style-checker", prompt);
    expect(shown(state)).toBe("PR #812 · code loop r1 · style-checker");
  });
}

// Briefs that name issues, in every form, and no PR by an opening `PR #N` or a `--pr` operand
// `N` or `#N`: each is recorded under no PR, and reads no repository.
const ISSUE_ONLY_BRIEFS: [string, string][] = [
  ["sdlc:issue-developer", "You are fixing issues #745, #746 in this repo, as one batch."],
  ["sdlc:issue-developer", "You are fixing issue github.com/o/r#745 in this repo."],
  ["sdlc:docs-writer", "You are writing the documentation for issues #745, #746 in this repo."],
  ["sdlc:docs-writer", "Fix the docs for github.com/o/r#745 and PR #812 later."],
  ["sdlc:issue-developer", "Implementation order: #745, #746\nmentions PR #812 mid-brief"],
  ["sdlc:issue-fixer", "--pr github.com/o/r#812 names its PR in another form"],
];

for (const [type, prompt] of ISSUE_ONLY_BRIEFS) {
  test(`the brief ${JSON.stringify(prompt)} records ${type} under no PR`, async ($, on) => {
    const state = await started($, on);
    await orchestrate($);
    await readiness($, "745");
    state.agents = [running("a1", type)];
    await spawn($, type, prompt);
    expect(shown(state)?.startsWith("#745 · ")).toBe(true);
    expect(state.origins).toEqual([]);
  });
}

for (const issues of ["#745 #746", "github.com/o/r#745 github.com/o/r#746", "745 746"]) {
  test(`a reviewer brief with --issues ${issues} and no --pr is the seed`, async ($, on) => {
    const state = await started($, on);
    await orchestrate($);
    await readiness($, "745");
    await readiness($, "746");
    state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
    await spawn($, "sdlc:theorem-based-pr-reviewer", `--issues ${issues}\n--branch main`);
    expect(shown(state)).toBe("#745 #746 · seed · theorem-based-pr-reviewer");
    expect(state.origins).toEqual([]);
  });
}

for (const [label, plugins] of [
  ["not installed", pluginList({ id: "other@thevoskamps", enabled: true, installPath: "/x" })],
  [
    "installed and not enabled",
    pluginList({ id: "github-tools@thevoskamps", enabled: false, installPath: GITHUB_TOOLS_ROOT }),
  ],
  ["a plugin list that fails", { exitCode: 1, stdout: "", stderr: "boom" }],
  ["a plugin list that is no JSON", { exitCode: 0, stdout: "nope", stderr: "" }],
] as const) {
  test(`github-tools ${label}: the brief's PR read fails and is logged, the spawn is recorded with no PR, and nothing runs`, async ($, on) => {
    const state = await started($, on);
    state.plugins = plugins;
    await orchestrate($);
    state.progress = progressLine(1, "code-and-instruction-markdown", "assess", 0, 1);
    state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
    await spawn($, "sdlc:theorem-based-pr-reviewer", `PR ${PR_N} review`);
    await turnEnd($, "a1");
    // Recorded, and not taken for the seed brief, which names no PR: the read could not say.
    expect(shown(state)).toBe("code loop r1 · theorem-based-pr-reviewer");
    expect(state.runs).toEqual([]);
    expect(state.origins).toEqual([]);
    expect(state.logs.filter((line) => line.includes("claude plugin list --json"))).toHaveLength(1);
  });
}

test("an origin github-ref cannot resolve fails every brief's PR read for the session, each logged, and is read once", async ($, on) => {
  const state = await started($, on);
  state.failOrigin = true;
  await orchestrate($);
  state.agents = [running("a1", "sdlc:issue-fixer")];
  await spawn($, "sdlc:issue-fixer", `PR ${PR_N} has a fixer brief waiting on it.`);
  state.failOrigin = false;
  state.agents.push(running("a2", "sdlc:theorem-based-pr-reviewer"));
  await spawn($, "sdlc:theorem-based-pr-reviewer", `--pr ${PR_N} --branch b`);
  // Recorded, and the reviewer not taken for the seed brief, which names no PR.
  expect(shown(state)).toBe("code loop r1 · issue-fixer, theorem-based-pr-reviewer");
  expect(state.origins).toHaveLength(1);
  expect(state.logs.filter((line) => line.includes("github-ref origin exited 3"))).toHaveLength(2);
});

// --- the error paths, through a hand-built `$` ---------------------------------------------------
//
// The engine drops a `$.ui.log` it cannot deliver rather than throwing, and refuses a value it
// cannot clone, so neither a throwing write nor a thrown value with no text reaches the module
// through `host`. These tests call the hooks `register` registers with a `$` whose every call
// they decide.

/** A thrown value that has no text: `String` of it throws. */
const NO_TEXT_VALUE = Object.create(null);

type Run = { exitCode: number; stdout: string; stderr: string };
type Next = (e: object) => Promise<object>;

/** What the hand-built `$` does on each call, and what it saw the module do. */
type Direct = {
  logs: string[];
  /** Whether `$.ui.log` throws instead of recording its line. */
  isLogBroken: boolean;
  register: () => Promise<void>;
  list: () => Promise<Agent[]>;
  run: () => Promise<Run>;
  /** What a `github-ref origin` run answers, or `undefined` for `ORIGIN`. */
  originAnswer?: Run;
  status: (text: string | undefined) => void;
  /** The callback of the redraw timer the module started, while one runs. */
  tick?: () => void;
  /**
   * Runs the first hook the module registered on `event` whose matcher `e` satisfies, key for key,
   * with `e`, its `next` resolving to `result`. A hook registered with no matcher takes every `e`.
   */
  hook: (event: string, e: object, result?: object) => Promise<unknown>;
};

function direct(): Direct {
  type Hook = ($: object, e: object, next: Next) => Promise<unknown>;
  const hooks: { event: string; matcher: object; hook: Hook }[] = [];
  register((event: string, ...rest: unknown[]) => {
    const matcher = rest.length > 1 ? (rest[0] as object) : {};
    hooks.push({ event, matcher, hook: rest[rest.length - 1] as never });
  });
  const state: Direct = {
    logs: [],
    isLogBroken: false,
    register: async () => undefined,
    list: async () => [],
    run: async () => ({ exitCode: 0, stdout: "", stderr: "" }),
    status: () => undefined,
    hook: (event, e, result = {}) => {
      const found = hooks.find(
        (each) =>
          each.event === event &&
          Object.entries(each.matcher).every(([key, value]) => e[key] === value),
      );
      if (found === undefined) throw new Error(`no hook on ${event}`);
      return found.hook($, e, async () => result);
    },
  };
  const $ = {
    plugin: { root: ROOT },
    agent: { list: () => state.list() },
    process: {
      run: async (argv: readonly string[]) =>
        argv.join(" ") === "claude plugin list --json"
          ? PLUGINS
          : isOrigin(argv)
            ? (state.originAnswer ?? ORIGIN)
            : state.run(),
    },
    env: { get: async () => undefined },
    command: { register: () => state.register() },
    clock: {
      every: (ms: number, fn: () => void) => {
        state.tick = fn;
        return { cancel: () => (state.tick = undefined) };
      },
    },
    ui: {
      status: (text: string | undefined) => state.status(text),
      log: (text: string) => {
        if (state.isLogBroken) throw new Error("no log");
        state.logs.push(text);
      },
    },
  };
  return state;
}

/**
 * Ends any earlier test's session and starts a fresh one in `CWD`: these tests share one module
 * instance, and the end stops the timer an earlier run left, so that this test starts its own.
 */
async function directSession(state: Direct) {
  await state.hook("session.end", {});
  await state.hook("session.start", { cwd: CWD });
}

/** Starts a run in a fresh session, per `directSession`. */
async function directOrchestrate(state: Direct) {
  await directSession(state);
  await state.hook("skill.prompt", { skill: "sdlc:orchestrate" });
}

function directReview(state: Direct, id: string) {
  return state.hook(
    "agent.spawn",
    { subagentType: "sdlc:theorem-based-pr-reviewer", prompt: `PR ${PR_N} review` },
    { agentId: id },
  );
}

function failedRead(text: string): () => Promise<Run> {
  return async () => ({ exitCode: 2, stdout: "", stderr: `sdlc-agent-result-persist: ${text}\n` });
}

for (const [label, answer, logged] of [
  [
    "exits with a status but 0 and 2",
    { exitCode: 127, stdout: "", stderr: "sh: github-ref: not found\n" },
    "github-ref origin exited 127: sh: github-ref: not found",
  ],
  [
    "prints a line that is no repository",
    { exitCode: 0, stdout: "github.com|o|r|812|pr\n", stderr: "" },
    "github-ref origin printed `github.com|o|r|812|pr`, not a repository",
  ],
] as const) {
  test(`a github-ref origin that ${label} is logged, and the spawn is recorded with no PR`, async () => {
    const state = direct();
    await directSession(state);
    const lines: (string | undefined)[] = [];
    state.status = (text) => lines.push(text);
    state.originAnswer = answer;
    await state.hook(
      "agent.spawn",
      { subagentType: "sdlc:issue-fixer", prompt: `PR ${PR_N} has a fixer brief waiting on it.` },
      { agentId: "a1" },
    );
    state.originAnswer = undefined;
    expect(state.logs.some((line) => line.includes(logged))).toBe(true);
    expect(lines.filter((line) => line !== "")).toEqual(["code loop r1"]);
  });
}

test("a failed read's line whose write threw is not written in a later run", async () => {
  const state = direct();
  await directOrchestrate(state);
  state.isLogBroken = true;
  state.run = failedRead("first");
  state.list = async () => [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await directReview(state, "a1");
  state.isLogBroken = false;
  await directOrchestrate(state);
  state.run = failedRead("second");
  state.list = async () => [running("a2", "sdlc:theorem-based-pr-reviewer")];
  await directReview(state, "a2");
  await state.hook("turn.complete", {});
  expect(state.logs).toHaveLength(1);
  expect(state.logs[0]).toContain("second");
});

test("a line whose write threw is written ahead of the next line in the same run", async () => {
  const state = direct();
  await directOrchestrate(state);
  state.isLogBroken = true;
  state.run = failedRead("first");
  state.list = async () => [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await directReview(state, "a1");
  state.isLogBroken = false;
  state.list = async () => {
    throw new Error("no list");
  };
  await state.hook("turn.complete", {});
  expect(state.logs).toHaveLength(2);
  expect(state.logs[0]).toContain("first");
  expect(state.logs[1]).toBe(`${COMMAND}: the agent list was not read: no list`);
});

/** A promise and the calls that settle it, for a call a test holds open across a later run. */
function held<T>(): { promise: Promise<T>; resolve: (v: T) => void; reject: (e: unknown) => void } {
  let resolve: (v: T) => void = () => undefined;
  let reject: (e: unknown) => void = () => undefined;
  const promise = new Promise<T>((yes, no) => {
    resolve = yes;
    reject = no;
  });
  return { promise, resolve, reject };
}

/** Lets every callback already queued run, so that a held call has been reached. */
function settle() {
  return new Promise((resolve) => setTimeout(resolve, 0));
}

test("a progress read that fails once a later run has started writes no line in it", async () => {
  const state = direct();
  await directOrchestrate(state);
  const read = held<Run>();
  state.run = () => read.promise;
  state.list = async () => [running("a1", "sdlc:theorem-based-pr-reviewer")];
  const first = directReview(state, "a1");
  await settle();
  state.list = async () => [];
  await directOrchestrate(state);
  read.reject(new Error("first"));
  await first;
  state.run = failedRead("second");
  state.list = async () => [running("a2", "sdlc:theorem-based-pr-reviewer")];
  await directReview(state, "a2");
  expect(state.logs).toHaveLength(1);
  expect(state.logs[0]).toContain("second");
});

test("a progress read that resolves once a later run has started draws nothing", async () => {
  const state = direct();
  const lines: (string | undefined)[] = [];
  state.status = (text) => void lines.push(text);
  await directOrchestrate(state);
  const read = held<Run>();
  state.run = () => read.promise;
  state.list = async () => [running("a1", "sdlc:theorem-based-pr-reviewer")];
  const first = directReview(state, "a1");
  await settle();
  state.list = async () => [];
  await directOrchestrate(state);
  expect(lines.at(-1)).toBe("readiness");
  read.resolve({ exitCode: 0, stdout: `3${TAB}code${TAB}disprove${TAB}1${TAB}2\n`, stderr: "" });
  await first;
  expect(lines.at(-1)).toBe("readiness");
});

test("an agent list that resolves once a later run has started draws nothing", async () => {
  const state = direct();
  const lines: (string | undefined)[] = [];
  state.status = (text) => void lines.push(text);
  await directOrchestrate(state);
  const list = held<Agent[]>();
  state.list = () => list.promise;
  const first = state.hook(
    "agent.spawn",
    { subagentType: "sdlc:pr-monitor", prompt: `PR ${PR_N} monitor` },
    { agentId: "a1" },
  );
  await settle();
  state.list = async () => [];
  await directOrchestrate(state);
  list.resolve([running("a1", "sdlc:pr-monitor")]);
  await first;
  expect(lines.at(-1)).toBe("readiness");
  expect(state.tick).toBeUndefined();
});

test("a spawn that resolves once a later run has started sets nothing in it", async () => {
  const state = direct();
  const lines: (string | undefined)[] = [];
  state.status = (text) => void lines.push(text);
  await directOrchestrate(state);
  const spawned = held<object>();
  const first = state.hook(
    "agent.spawn",
    { subagentType: "sdlc:pr-monitor", prompt: `PR ${PR_N} monitor` },
    spawned.promise as never,
  );
  await settle();
  await directOrchestrate(state);
  spawned.resolve({ agentId: "a1" });
  await first;
  await state.hook("turn.complete", {});
  expect(lines.at(-1)).toBe("readiness");
});

test("a spawn begun in a run that has since ended starts no run when it resolves", async () => {
  const state = direct();
  const lines: (string | undefined)[] = [];
  state.status = (text) => void lines.push(text);
  await directOrchestrate(state);
  const spawned = held<object>();
  const first = state.hook(
    "agent.spawn",
    { subagentType: "sdlc:pr-monitor", prompt: `PR ${PR_N} monitor` },
    spawned.promise as never,
  );
  await settle();
  await state.hook("session.end", {});
  spawned.resolve({ agentId: "a1" });
  await first;
  await state.hook("turn.complete", {});
  expect(lines.at(-1)).toBeUndefined();
});

for (const isWriterFirst of [true, false]) {
  test(`spawns begun while no run is under way are all recorded, the ${isWriterFirst ? "later" : "earlier"} resolving first`, async () => {
    const state = direct();
    const lines: (string | undefined)[] = [];
    state.status = (text) => void lines.push(text);
    await directSession(state);
    const fixer = held<object>();
    const writer = held<object>();
    const first = state.hook(
      "agent.spawn",
      { subagentType: "sdlc:issue-fixer", prompt: `PR ${PR_N} fix` },
      fixer.promise as never,
    );
    const second = state.hook(
      "agent.spawn",
      { subagentType: "sdlc:docs-writer", prompt: `PR ${OTHER_N} write` },
      writer.promise as never,
    );
    await settle();
    state.list = async () => [running("a1", "sdlc:issue-fixer"), running("a2", "sdlc:docs-writer")];
    const resolveFixer = async () => {
      fixer.resolve({ agentId: "a1" });
      await first;
    };
    const resolveWriter = async () => {
      writer.resolve({ agentId: "a2" });
      await second;
    };
    await (isWriterFirst ? resolveWriter : resolveFixer)();
    await (isWriterFirst ? resolveFixer : resolveWriter)();
    await state.hook("turn.complete", {});
    expect(lines.at(-1)).toBe("PR #813 · doc loop r1 · docs-writer | #812 code loop");
  });
}

/** A main-loop spawn kind the module treats apart, with no run under way, as its type and brief. */
type Kind = { name: string; type: string; prompt: string };

const OTHER_AGENT: Kind = {
  name: "a non-sdlc agent",
  type: "general-purpose",
  prompt: `PR ${PR_N} look`,
};
const REVIEW: Kind = {
  name: "the reviewer",
  type: "sdlc:theorem-based-pr-reviewer",
  prompt: `PR ${PR_N} review`,
};
const FIXER: Kind = { name: "an issue-fixer", type: "sdlc:issue-fixer", prompt: `PR ${PR_N} fix` };
const DOCUMENTER: Kind = {
  name: "a code-documenter",
  type: "sdlc:code-documenter",
  prompt: `PR ${PR_N} document`,
};

/**
 * Begins a main-loop spawn of `kind` through the hand-built `$`, and returns the call that
 * resolves it with the agent id `id` and waits for its hook.
 */
function heldSpawn(state: Direct, kind: Kind, id: string): () => Promise<void> {
  const spawned = held<object>();
  const done = state.hook(
    "agent.spawn",
    { subagentType: kind.type, prompt: kind.prompt },
    spawned.promise as never,
  );
  return async () => {
    spawned.resolve({ agentId: id });
    await done;
  };
}

/**
 * Ends any earlier test's run in a fresh session, per `directSession`, then records every line the
 * module draws and every progress read it runs from here on.
 */
async function noRun(state: Direct): Promise<{ lines: (string | undefined)[]; reads: number[] }> {
  await directSession(state);
  const seen = { lines: [] as (string | undefined)[], reads: [] as number[] };
  state.status = (text) => void seen.lines.push(text);
  state.run = async () => {
    seen.reads.push(1);
    return { exitCode: 0, stdout: "", stderr: "" };
  };
  return seen;
}

// Two spawns overlapping from the no-run state, for one PR, resolved in both orders: the line the
// run draws is the same either way.
const SIBLINGS: [Kind, Kind, string][] = [
  [OTHER_AGENT, FIXER, "PR #812 · code loop r1 · general-purpose, issue-fixer"],
  [REVIEW, FIXER, "PR #812 · code loop r1 · theorem-based-pr-reviewer, issue-fixer › r1 findings"],
  [FIXER, DOCUMENTER, "PR #812 · code loop r1 · issue-fixer, code-documenter"],
];

for (const [one, two, line] of SIBLINGS) {
  for (const [first, second] of [
    [one, two],
    [two, one],
  ]) {
    test(`with no run under way, ${first.name} resolving before ${second.name} draws ${line}`, async () => {
      const state = direct();
      const seen = await noRun(state);
      const resolveOne = heldSpawn(state, one, "a1");
      const resolveTwo = heldSpawn(state, two, "a2");
      await settle();
      state.list = async () => [running("a1", one.type), running("a2", two.type)];
      await (first === one ? resolveOne : resolveTwo)();
      await (first === one ? resolveTwo : resolveOne)();
      await state.hook("turn.complete", {});
      expect(seen.lines.at(-1)).toBe(line);
    });
  }
}

// Two spawns overlapping from the no-run state that neither starts a run: the line stays clear and
// no progress is read, in both orders.
const IDLE_SIBLINGS: [Kind, Kind][] = [
  [OTHER_AGENT, REVIEW],
  [REVIEW, REVIEW],
  [OTHER_AGENT, OTHER_AGENT],
];

for (const [one, two] of IDLE_SIBLINGS) {
  for (const isOneFirst of [true, false]) {
    const [first, second] = isOneFirst ? [one, two] : [two, one];
    test(`with no run under way, ${first.name} resolving before ${second.name} draws no line`, async () => {
      const state = direct();
      const seen = await noRun(state);
      const resolveOne = heldSpawn(state, one, "a1");
      const resolveTwo = heldSpawn(state, two, "a2");
      await settle();
      state.list = async () => [running("a1", one.type), running("a2", two.type)];
      await (isOneFirst ? resolveOne : resolveTwo)();
      await (isOneFirst ? resolveTwo : resolveOne)();
      await state.hook("turn.complete", {});
      expect(seen.lines).toEqual([]);
      expect(seen.reads).toEqual([]);
    });
  }
}

test("a reviewer that resolves before an issue-fixer for another PR is recorded in the fixer's run", async () => {
  const state = direct();
  const seen = await noRun(state);
  const resolveReview = heldSpawn(state, REVIEW, "a1");
  const resolveFixer = heldSpawn(state, { ...FIXER, prompt: `PR ${OTHER_N} fix` }, "a2");
  await settle();
  state.list = async () => [running("a1", REVIEW.type), running("a2", FIXER.type)];
  await resolveReview();
  await resolveFixer();
  expect(seen.lines.at(-1)).toBe("PR #813 · code loop r1 · issue-fixer | #812 code loop");
  state.list = async () => [
    running("a1", REVIEW.type),
    running("a2", FIXER.type),
    running("a3", "sdlc:style-checker"),
  ];
  await state.hook(
    "agent.spawn",
    { subagentType: "sdlc:style-checker", prompt: `PR ${PR_N} check` },
    { agentId: "a3" },
  );
  expect(seen.lines.at(-1)).toBe(
    "PR #812 · code loop r1 · theorem-based-pr-reviewer, style-checker | #813 code loop",
  );
});

const OTHER_FIXER: Kind = {
  ...FIXER,
  name: "an issue-fixer for another PR",
  prompt: `PR ${OTHER_N} fix`,
};

// A reviewer for one PR and an issue-fixer for another, overlapping, in each order they can begin:
// the PR of the spawn begun last is the current one, whichever of the two resolves first, with no
// run under way when they begin and with one under way.
const CROSS_PR: [Kind, Kind, string][] = [
  [REVIEW, OTHER_FIXER, "PR #813 · code loop r1 · issue-fixer | #812 code loop"],
  [OTHER_FIXER, REVIEW, "PR #812 · code loop r1 · theorem-based-pr-reviewer | #813 code loop"],
];

for (const isRunning of [false, true]) {
  for (const [begunFirst, begunLast, line] of CROSS_PR) {
    for (const isLastFirst of [false, true]) {
      const [first, second] = isLastFirst ? [begunLast, begunFirst] : [begunFirst, begunLast];
      test(`${isRunning ? "during a run" : "with no run under way"}, ${begunFirst.name} begun before ${begunLast.name}, ${first.name} resolving first, draws ${line}`, async () => {
        const state = direct();
        const seen = await noRun(state);
        if (isRunning) await state.hook("skill.prompt", { skill: "sdlc:orchestrate" });
        const resolveFirst = heldSpawn(state, begunFirst, "a1");
        const resolveLast = heldSpawn(state, begunLast, "a2");
        await settle();
        state.list = async () => [running("a1", begunFirst.type), running("a2", begunLast.type)];
        await (first === begunFirst ? resolveFirst : resolveLast)();
        await (second === begunFirst ? resolveFirst : resolveLast)();
        await state.hook("turn.complete", {});
        expect(seen.lines.at(-1)).toBe(line);
      });
    }
  }
}

test("a pending reviewer whose agent has finished changes nothing in the run a later spawn starts", async () => {
  const state = direct();
  const seen = await noRun(state);
  const resolveReview = heldSpawn(state, REVIEW, "a1");
  await settle();
  state.list = async () => [running("a1", REVIEW.type)];
  await resolveReview();
  const disprover = "sdlc:theorem-disprover";
  state.list = async () => [running("a2", disprover)];
  await state.hook(
    "agent.spawn",
    { subagentType: disprover, prompt: `PR ${PR_N} check` },
    { agentId: "a2" },
  );
  expect(seen.lines.at(-1)).toBe("PR #812 · theorem-disprover");
  expect(seen.reads).toEqual([]);
});

test("a pending spawn whose agent has finished does not take the current PR from the run's starter", async () => {
  const state = direct();
  const seen = await noRun(state);
  const resolveFixer = heldSpawn(state, OTHER_FIXER, "a1");
  const resolveReview = heldSpawn(state, REVIEW, "a2");
  await settle();
  state.list = async () => [running("a2", REVIEW.type)];
  await resolveReview();
  state.list = async () => [running("a1", FIXER.type)];
  await resolveFixer();
  expect(seen.lines.at(-1)).toBe("PR #813 · code loop r1 · issue-fixer");
});

test("a spawn that joins the pending ones while a starter reads the agent list is judged by a later read", async () => {
  const state = direct();
  const seen = await noRun(state);
  const resolveReview = heldSpawn(state, REVIEW, "a2");
  const list = held<Agent[]>();
  state.list = () => list.promise;
  const starter = state.hook(
    "agent.spawn",
    { subagentType: FIXER.type, prompt: `PR ${OTHER_N} fix` },
    { agentId: "a1" },
  );
  await settle();
  state.list = async () => [running("a1", FIXER.type), running("a2", REVIEW.type)];
  await resolveReview();
  list.resolve([running("a1", FIXER.type)]);
  await starter;
  expect(seen.lines.at(-1)).toBe("PR #813 · code loop r1 · issue-fixer | #812 code loop");
});

/** Calls `fn` now when `n` is 0, and otherwise once `n` more microtasks have run. */
function afterMicrotasks(n: number, fn: () => void) {
  if (n === 0) return fn();
  let chain = Promise.resolve();
  for (let i = 1; i < n; i++) chain = chain.then(() => undefined);
  void chain.then(fn);
}

// A reviewer whose spawn resolves in the same synchronous block as the starter's agent list, or
// some microtasks after it, is judged by a list read after it joined the pending ones.
for (const gap of [0, 1, 2, 3, 4, 5, 6, 7, 8]) {
  test(`a spawn that joins the pending ones ${gap} microtasks after a starter's list resolves is judged by a later read`, async () => {
    const state = direct();
    const seen = await noRun(state);
    const review = held<object>();
    const reviewed = state.hook(
      "agent.spawn",
      { subagentType: REVIEW.type, prompt: REVIEW.prompt },
      review.promise as never,
    );
    const list = held<Agent[]>();
    state.list = () => list.promise;
    const starter = state.hook(
      "agent.spawn",
      { subagentType: FIXER.type, prompt: `PR ${OTHER_N} fix` },
      { agentId: "a1" },
    );
    await settle();
    state.list = async () => [running("a1", FIXER.type), running("a2", REVIEW.type)];
    list.resolve([running("a1", FIXER.type)]);
    afterMicrotasks(gap, () => review.resolve({ agentId: "a2" }));
    await Promise.all([reviewed, starter]);
    await state.hook("turn.complete", {});
    expect(seen.lines.at(-1)).toBe("PR #813 · code loop r1 · issue-fixer | #812 code loop");
  });
}

// Two main-loop spawns for one PR overlapping during a run: the phase is the one the spawn begun
// last sets, whichever resolves first.
for (const isLastFirst of [true, false]) {
  test(`during a run, a docs-writer begun after pr-merge-readiness sets the phase, the ${isLastFirst ? "writer" : "gate"} resolving first`, async () => {
    const state = direct();
    const seen = await noRun(state);
    await state.hook("skill.prompt", { skill: "sdlc:orchestrate" });
    const resolveGate = heldSpawn(
      state,
      { name: "pr-merge-readiness", type: "sdlc:pr-merge-readiness", prompt: `PR ${PR_N} gate` },
      "a1",
    );
    const resolveWriter = heldSpawn(
      state,
      { name: "docs-writer", type: "sdlc:docs-writer", prompt: `PR ${PR_N} write` },
      "a2",
    );
    await settle();
    state.list = async () => [running("a2", "sdlc:docs-writer")];
    await (isLastFirst ? resolveWriter : resolveGate)();
    await (isLastFirst ? resolveGate : resolveWriter)();
    await state.hook("turn.complete", {});
    expect(seen.lines.at(-1)).toBe("PR #812 · doc loop r1 · docs-writer");
  });
}

// An issue-fixer begun before a documentation reviewer and a docs-writer, during a run: the doc
// loop's round stays on the line, whether the fixer resolves before or after the writer.
for (const isFixerLast of [true, false]) {
  test(`during a run, an issue-fixer begun before the doc loop's reviewer keeps its round, the fixer resolving ${isFixerLast ? "last" : "first"}`, async () => {
    const state = direct();
    const seen = await noRun(state);
    await state.hook("skill.prompt", { skill: "sdlc:orchestrate" });
    const resolveFixer = heldSpawn(state, FIXER, "a1");
    await settle();
    if (!isFixerLast) await resolveFixer();
    state.list = async () => [running("a2", REVIEW.type)];
    await state.hook(
      "agent.spawn",
      { subagentType: REVIEW.type, prompt: `PR ${PR_N} review --mode documentation` },
      { agentId: "a2" },
    );
    state.list = async () => [running("a3", "sdlc:docs-writer")];
    await state.hook(
      "agent.spawn",
      { subagentType: "sdlc:docs-writer", prompt: `PR ${PR_N} write` },
      { agentId: "a3" },
    );
    if (isFixerLast) await resolveFixer();
    await state.hook("turn.complete", {});
    expect(seen.lines.at(-1)).toBe("PR #812 · doc loop r1 · docs-writer");
  });
}

test("a spawn for another PR begun before the cleanup prompt and resolving after it leaves the run in cleanup and ends it at the main loop's turn end", async () => {
  const state = direct();
  const seen = await noRun(state);
  await state.hook("skill.prompt", { skill: "sdlc:orchestrate" });
  await state.hook(
    "agent.spawn",
    { subagentType: "sdlc:pr-monitor", prompt: `PR ${PR_N} monitor` },
    { agentId: "a1" },
  );
  const resolveFixer = heldSpawn(state, OTHER_FIXER, "a2");
  await settle();
  await state.hook("skill.prompt", { skill: "sdlc:orchestrate-cleanup" });
  expect(seen.lines.at(-1)).toBe("PR #812 · cleanup");
  await resolveFixer();
  expect(seen.lines.at(-1)).toBe("PR #813 · cleanup");
  await state.hook("turn.complete", { agentId: "a2" });
  expect(seen.lines.at(-1)).toBe("PR #813 · cleanup");
  await state.hook("turn.complete", {});
  expect(seen.lines.at(-1)).toBeUndefined();
});

test("a spawn for another PR begun before the plan read and resolving after it leaves the run in plan", async () => {
  const state = direct();
  const seen = await noRun(state);
  await state.hook("skill.prompt", { skill: "sdlc:orchestrate" });
  await state.hook(
    "agent.spawn",
    { subagentType: FIXER.type, prompt: FIXER.prompt },
    { agentId: "a1" },
  );
  const resolveFixer = heldSpawn(state, OTHER_FIXER, "a2");
  await settle();
  await state.hook("tool.call", {
    tool: "Read",
    file_path: `${ROOT}/skills/orchestrate/lib/plan.md`,
  });
  expect(seen.lines.at(-1)).toBe("PR #812 · plan");
  await resolveFixer();
  expect(seen.lines.at(-1)).toBe("PR #813 · plan");
  await state.hook("turn.complete", {});
  expect(seen.lines.at(-1)).toBe("PR #813 · plan");
});

// Two spawns begun with no run under way, the first resolving before a run's end or a fresh
// orchestrate prompt and the second after it: nothing either recorded reaches the line a later
// spawn draws, whichever kind resolved first.
const BOUNDARIES: [string, (state: Direct) => Promise<unknown>][] = [
  ["a run's end", (state) => directSession(state)],
  [
    "a fresh orchestrate prompt",
    (state) => state.hook("skill.prompt", { skill: "sdlc:orchestrate" }),
  ],
];

for (const [boundary, cross] of BOUNDARIES) {
  for (const [early, late] of [
    [OTHER_AGENT, FIXER],
    [REVIEW, FIXER],
    [FIXER, REVIEW],
    [FIXER, DOCUMENTER],
  ]) {
    test(`${early.name} resolving before ${boundary} and ${late.name} after it reach no line a later spawn draws`, async () => {
      const state = direct();
      const seen = await noRun(state);
      const resolveEarly = heldSpawn(state, early, "a1");
      const resolveLate = heldSpawn(state, late, "a2");
      await settle();
      state.list = async () => [running("a1", early.type), running("a2", late.type)];
      await resolveEarly();
      await cross(state);
      await resolveLate();
      state.list = async () => [
        running("a1", early.type),
        running("a2", late.type),
        running("a3", "sdlc:pr-monitor"),
      ];
      await state.hook(
        "agent.spawn",
        { subagentType: "sdlc:pr-monitor", prompt: `PR ${OTHER_N} monitor` },
        { agentId: "a3" },
      );
      expect(seen.lines.at(-1)).toBe("PR #813 · monitor · pr-monitor");
    });
  }
}

test("spawns that both resolve after a run's end or a fresh orchestrate prompt set nothing", async () => {
  for (const [, cross] of BOUNDARIES) {
    for (const [first, second] of [
      [REVIEW, FIXER],
      [FIXER, REVIEW],
    ]) {
      const state = direct();
      const seen = await noRun(state);
      const resolveFirst = heldSpawn(state, first, "a1");
      const resolveSecond = heldSpawn(state, second, "a2");
      await settle();
      state.list = async () => [running("a1", first.type), running("a2", second.type)];
      await cross(state);
      const atBoundary = seen.lines.at(-1);
      await resolveFirst();
      await resolveSecond();
      await state.hook("turn.complete", {});
      expect(seen.lines.at(-1)).toBe(atBoundary);
      expect(seen.reads).toEqual([]);
    }
  }
});

test("a thrown value with no text is logged as such by every catch", async () => {
  const state = direct();
  state.register = async () => {
    throw NO_TEXT_VALUE;
  };
  // The session's start, inside `directOrchestrate`, runs the throwing register.
  await directOrchestrate(state);
  const spawned = { agentId: "a1" };
  const unprintableType = {
    startsWith: () => {
      throw NO_TEXT_VALUE;
    },
  };
  const result = await state.hook(
    "agent.spawn",
    { subagentType: unprintableType, prompt: "go" },
    spawned,
  );
  expect(result).toBe(spawned);
  state.list = async () => {
    throw NO_TEXT_VALUE;
  };
  await state.hook("turn.complete", {});
  state.list = async () => [running("a2", "sdlc:theorem-based-pr-reviewer")];
  state.run = async () => {
    throw NO_TEXT_VALUE;
  };
  await directReview(state, "a2");
  expect(state.logs).toEqual([
    `${COMMAND}: the command did not register: ${NO_TEXT}`,
    `${COMMAND}: ${NO_TEXT}`,
    `${COMMAND}: the agent list was not read: ${NO_TEXT}`,
    `${COMMAND}: ${NO_TEXT}`,
  ]);
});

test("a timer redraw that fails with a thrown value with no text logs it rather than rejecting", async () => {
  const state = direct();
  await directOrchestrate(state);
  state.list = async () => [running("a1", "sdlc:issue-developer")];
  await state.hook("agent.spawn", { subagentType: "sdlc:issue-developer", prompt: "go" }, {});
  state.status = () => {
    throw NO_TEXT_VALUE;
  };
  state.tick?.();
  await new Promise((resolve) => setTimeout(resolve, 0));
  expect(state.logs).toEqual([`${COMMAND}: the line was not drawn: ${NO_TEXT}`]);
});

// --- the command ---------------------------------------------------------------------------------

test("the session's start registers the command", async ($, on) => {
  const state = host(on);
  await $.session.start({ surface: "terminal", isInteractive: true, cwd: "/work" });
  expect(state.registered).toHaveLength(1);
  expect(state.registered[0]).toMatchObject({
    name: COMMAND,
    argumentHint: "[on|off]",
    immediate: true,
  });
});

test("off clears the line and stops the timer, and on redraws it at the phase reached", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  state.agents = [running("a1", "sdlc:issue-developer")];
  await spawn($, "sdlc:issue-developer");
  const off = await $.command.run({ command: COMMAND, args: "off" });
  expect(off.text).toBe("orchestrate status line: off");
  expect(shown(state)).toBeUndefined();
  const drawn = state.lines.length;
  await state.clock.advance(20000);
  await spawn($, "sdlc:pr-monitor", `PR ${PR_N} monitor`);
  await turnEnd($);
  expect(state.lines.length).toBe(drawn);
  state.agents = [running("a2", "sdlc:pr-monitor")];
  const back = await $.command.run({ command: COMMAND, args: "on" });
  expect(back.text).toBe("orchestrate status line: on");
  expect(shown(state)).toBe("PR #812 · monitor · pr-monitor");
});

test("off runs no progress read", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  await $.command.run({ command: COMMAND, args: "off" });
  state.agents = [running("a1", "sdlc:theorem-based-pr-reviewer")];
  await spawn($, "sdlc:theorem-based-pr-reviewer", `PR ${PR_N} review`);
  await turnEnd($, "a1");
  expect(state.runs).toEqual([]);
});

test("no argument flips the line, and any other argument answers the usage and changes nothing", async ($, on) => {
  const state = await started($, on);
  await orchestrate($);
  expect((await $.command.run({ command: COMMAND, args: "" })).text).toBe(
    "orchestrate status line: off",
  );
  expect(shown(state)).toBeUndefined();
  expect((await $.command.run({ command: COMMAND, args: "maybe" })).text).toBe(USAGE);
  await turnEnd($);
  expect(shown(state)).toBeUndefined();
  expect((await $.command.run({ command: COMMAND, args: "" })).text).toBe(
    "orchestrate status line: on",
  );
  expect(shown(state)).toBe("readiness");
  expect((await $.command.run({ command: COMMAND, args: "off on" })).text).toBe(USAGE);
  expect(shown(state)).toBe("readiness");
});
