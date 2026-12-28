// After a compaction, appends to the compacted conversation the full text of the skills and rule
// files the compacting loop loaded before it, so the loop works from those files rather than from
// the summary's truncated account of them. A reload message the compacted conversation already
// holds is removed, so it holds at most the one this compaction appends. On screen, the reload
// message's row is drawn as one summary line, while the model receives its full text.
//
// With `base-tenets-in-every-session` `off`, the base tenets are one of the files a loop loaded when
// it ran an sdlc skill a human can type, or is one of sdlc's agents: `base-tenets.ts` put them at
// the head of the skill's text or the agent's brief. With the key `on` that module adds them to the
// compacted conversation itself, so the reload leaves them out.

import { TENETS_FILE } from "./base-tenets.ts";
import {
  DEFAULT_TENETS,
  errorText,
  type Key,
  readTiers,
  repoRoot,
  TENETS_KEY,
} from "./config-tiers.ts";

// The key, its default and its floor must match the key table in `skills/lib/sdlc-config.md`,
// since the orchestrator reads them there.
/** The reload budget when no config tier sets one, in tokens counted as characters divided by 4. */
export const DEFAULT_BUDGET = 100000;
/**
 * The smallest budget a config tier may set. It holds an orchestrate run's own skill, lib and
 * interface files past its opening: these files under `skills/`, about 63k tokens as this hook
 * counts them: `orchestrate/SKILL.md`, `orchestrate/lib/issue-lifecycle.md`,
 * `orchestrate/lib/pr-lifecycle.md`, `orchestrate/lib/wrap-up.md`,
 * `orchestrate-readiness/SKILL.md`, `agent-result-persist-interface/SKILL.md`,
 * `theorem-agents-interface/SKILL.md`, `lib/decision-record.md` and `lib/sdlc-config.md`. Any
 * other skill the run invokes, the base tenets, and the files its own work reads, are not counted;
 * the floor's headroom above those files covers them.
 */
export const MIN_BUDGET = 80000;
/** The sdlc config key whose value replaces `DEFAULT_BUDGET`. */
export const BUDGET_KEY = "reload-after-compact-token-budget";
/** The opening of every reload message, by which the hook tells one from any other message. */
export const MARKER = "<reload-after-compact>";

const BUDGET: Key = {
  name: BUDGET_KEY,
  pattern: "[0-9]+",
  form: "<digits>",
  refuse: (value) =>
    Number(value) < MIN_BUDGET
      ? `\`${BUDGET_KEY}\` is ${value}, below the floor of ${MIN_BUDGET}`
      : undefined,
};
const APPENDED = "appended below";
const NOT_APPENDED = "not appended: read it before acting on it";
const UNREADABLE = "could not be read";
const MANIFEST_HEAD = "Files, most recently used first:";
const STATE_HEAD =
  "State: the files used before an earlier compaction may be missing from this reload or a later " +
  "one, because the state file that records them failed:";
const FILE_OPEN = '<file path="';
const CLOSE = "</reload-after-compact>";
const SKILL_BASE = /Base directory for this skill: (.+)/g;
const COMMAND_NAME = /<command-name>\/?([^<\s]+)<\/command-name>/g;
const RULE_DIRS = ["/rules/", "/skills/"];
const AGENTS_DIR = "/agents/";
const ORCHESTRATE = "sdlc:orchestrate";
// The `.claude/` of Claude Code's managed settings directory, which holds an organization's skills:
// on macOS, and on Linux and WSL.
const MANAGED_DIRS = [
  "/Library/Application Support/ClaudeCode/.claude",
  "/etc/claude-code/.claude",
];
// The `.git` file of a linked worktree, naming its entry in the main checkout's `.git/`.
const WORKTREE_GITDIR = /^gitdir: (.+)\/\.git\/worktrees\/[^/]+\s*$/;
// The files that serve only the opening of an orchestrate run, which spawns no agent until
// pre-flight, the readiness gate and the plan are settled. The readiness skill is not one: the
// orchestrator's mid-run handling of a contradicted policy claim uses the terms it defines.
const OPENING_FILES = ["/skills/orchestrate/lib/pre-flight.md", "/skills/orchestrate/lib/plan.md"];

/** One tool call in a transcript message: `text` is the text of the call's result. */
type ToolUse = { tool: string; input: Record<string, unknown>; text?: string };
type Message = { role: "user" | "assistant"; text: string; toolUses?: readonly ToolUse[] };

/**
 * The host modules the hook reaches through `$`: `plugin.root` is the directory of the hook's own
 * plugin install, and `session.root` the directory the session started in, which can be below the
 * repo's root.
 */
type Mods = {
  plugin: { name: string; root: string };
  env: { get: (name: string) => Promise<string | undefined> };
  agent: { list: () => Promise<readonly { id: string; type: string }[]> };
  session: { root: () => Promise<string>; id: () => Promise<string> };
  fs: {
    read: (path: string) => Promise<string>;
    write: (path: string, text: string) => Promise<void>;
    exists: (path: string) => Promise<boolean>;
    stat: (path: string) => Promise<unknown>;
  };
  ui: { log: (text: string, options?: { to: "transcript" | "debug" }) => void };
};

/** What a compaction resolves to: its messages, or in `skip` the reason it did not compact. */
type Compacted = { messages?: readonly Message[]; skip?: string };
/** One loop's compaction: `agentId` is set for a subagent's loop and absent for the main one. */
type CompactEvent = { trigger: string; agentId?: string; messages: readonly Message[] };

/** One file to reload: `label` is its absolute path, or a description when no path resolved. */
type Item = { label: string; seq: number; error?: string };

/**
 * What the walk over a transcript finds, each keyed to the position of its last use: `skills`
 * holds the skills known only by name, which `skillItem` resolves to a file.
 */
type Uses = {
  paths: Map<string, number>;
  skills: Map<string, number>;
};

/**
 * The skills a transcript loaded: `calls` holds the base directory each `Skill` call resolved to,
 * `invoked` the base directories no call claimed, by the index of the message naming them, and
 * `commands` the skill names of the slash commands no base directory was paired with, by the
 * index of the message naming them.
 */
type Skills = {
  calls: Map<ToolUse, string>;
  invoked: Map<number, string[]>;
  commands: Map<number, string[]>;
};

/** One use the state file records: a file's absolute path, or a skill known only by name. */
type Use = { path: string } | { skill: string };

/**
 * Where the loop's most recent `/sdlc:orchestrate` run stands: never invoked, invoked with no
 * `Agent` call since, or past its opening.
 */
type Orchestrate = "none" | "opening" | "opened";

/**
 * What the state file carries from one compaction of a loop to the next: every use, oldest
 * first, and where the loop's orchestrate run stands.
 */
type State = { uses: Use[]; orchestrate: Orchestrate };

/** One install of a plugin, as `installed_plugins.json` records it. */
type Install = { projectPath?: unknown; version?: unknown } | null;

/** Runs the compaction a `session.compact` hook wraps, resolving to what it compacted to. */
type Next = (e: CompactEvent) => Promise<Compacted>;
/**
 * Registers `hook` on `event`, or with `matcher` only at the sites it matches. The form without a
 * matcher returns a handle whose `catch` takes a handler for the hook's throws.
 */
type On = {
  (event: string, hook: unknown): { catch: (handler: unknown) => void };
  (event: string, matcher: object, hook: unknown): unknown;
};

/** A `UserMessage` render site's event: `props.text` is the message's text. */
type RenderEvent = { props: { text?: unknown } };
/** The host modules a `ui.render` hook reaches: `ui.resolve` gives the site's element table. */
type RenderMods = {
  ui: { resolve: (e: RenderEvent) => { Text: (props: object) => unknown } };
};
/** Draws a render site as the hooks after this one, or Claude Code itself, would draw it. */
type Draw = (e: RenderEvent) => unknown;

const NO_STATE: State = { uses: [], orchestrate: "none" };

/**
 * Registers the `session.compact` hook, which lets the compaction run, removes every reload
 * message from its messages, and then appends one fresh reload message after them. When the loop
 * loaded nothing to reload and its state file raised no error, or a config tier failed, it
 * appends none, so the compaction ends with no reload message at all.
 *
 * Registers a `ui.render` hook too, which draws a reload message's row as the one dim line
 * `reloadSummary` words, and leaves every other `UserMessage` row to `next`. It changes only the
 * drawing: the message's text, which the model receives, is the one `session.compact` wrote.
 */
export function register(on: On): void {
  on("ui.render", { component: "UserMessage" }, ($: RenderMods, e: RenderEvent, next: Draw) => {
    const text = e.props.text;
    if (typeof text !== "string" || !text.startsWith(MARKER)) return next(e);
    const { Text } = $.ui.resolve(e);
    return Text({ dimColor: true, children: [reloadSummary(text)] });
  });

  // The `.catch` handler makes a throw after the compaction has resolved leave the compaction
  // standing, as `next` resolved it, less any reload message, so it appends none and keeps none.
  on("session.compact", async ($: Mods, e: CompactEvent, next: Next) => {
    const result = await next(e);
    if (result.skip !== undefined || result.messages === undefined) return result;
    // A result can already carry a reload message, as one core reuses from a precompute does.
    // Its text is never read: the files it named are the uses this hook recorded in the state
    // file when it wrote that message.
    const kept = withoutReload(result.messages);
    const text = await reloadText($, e);
    if (text === "") return { ...result, messages: kept };
    return { ...result, messages: [...kept, { role: "user", text, toolUses: [] }] };
  }).catch(async ($: Mods, e: CompactEvent, next: Next) => {
    const result = await next(e);
    if (result.skip !== undefined || result.messages === undefined) return result;
    return { ...result, messages: withoutReload(result.messages) };
  });
}

/** `messages` without any reload message. */
function withoutReload(messages: readonly Message[]): Message[] {
  return messages.filter((message) => !isReload(message));
}

/**
 * Records the compacting loop's uses in its state file and builds the reload message, or `''`
 * when the loop loaded nothing to reload and the state file raised no error. A file or state file
 * that cannot be read or written is named in the text with its error rather than rejecting. A
 * config tier `readTiers` reports an error for makes it `''` too, with one `$.ui.log` line to the
 * human naming each such tier's path and error, and nothing about it in the text.
 */
async function reloadText($: Mods, e: CompactEvent): Promise<string> {
  const home = (await $.env.get("HOME")) ?? "";
  const config = await configDir($, home);
  const stateNotes: string[] = [];
  let statePath: string | undefined;
  let recorded = NO_STATE;
  try {
    statePath = await stateFile($, home, e.agentId);
    recorded = await readState($, statePath);
  } catch (err) {
    stateNotes.push(`${statePath ?? "the state file"}: ${errorText(err)}`);
  }
  const skills = resolveSkills(e.messages);
  const tenets = `${$.plugin.root}${TENETS_FILE}`;
  const typable = await typableSkills($, e.messages, config);
  const uses = collectUses(e.messages, skills, recorded.uses, typable, tenets);
  const orchestrate = orchestrateState(e.messages, recorded.orchestrate);
  if (statePath !== undefined) {
    // `$.fs.write` creates the file's missing directories, and `$.fs` has no call of its own that
    // creates one, so a loop's first write lands with no directory made beforehand.
    try {
      await $.fs.write(statePath, JSON.stringify({ uses: orderedUses(uses), orchestrate }));
    } catch (err) {
      stateNotes.push(`${statePath}: ${errorText(err)}`);
    }
  }

  // The uses are recorded above even when a tier failed, so the compaction after the tier is
  // repaired still reloads them.
  const { values, errors } = await readTiers($, [BUDGET, TENETS_KEY]);
  if (errors.length > 0) {
    $.ui.log(
      `reload-after-compact reloaded nothing, because a config tier failed: ${errors.join("; ")}`,
    );
    return "";
  }
  const budget = Number(values.get(BUDGET_KEY) ?? DEFAULT_BUDGET);
  const hasTenets = (values.get(TENETS_KEY.name) ?? DEFAULT_TENETS) === "on";

  const items: Item[] = [];
  // An agent's brief precedes every file it used, so the tenets in it are its oldest use.
  if (!hasTenets && (await isOwnAgent($, e.agentId))) items.push({ label: tenets, seq: -1 });
  for (const [path, seq] of uses.paths) items.push({ label: path, seq });
  for (const [name, seq] of uses.skills) {
    const item = await skillItem($, name, seq, config);
    if (item !== undefined) items.push(item);
  }
  const isOpened = orchestrate === "opened";
  const kept = mergeByLabel(items).filter(
    (item) =>
      !isReinjected(item.label, config) &&
      !(isOpened && isOpeningFile(item.label)) &&
      !(hasTenets && item.label.endsWith(TENETS_FILE)),
  );
  if (kept.length === 0 && stateNotes.length === 0) return "";
  kept.sort((a, b) => b.seq - a.seq);

  const manifest: string[] = [];
  const blocks: string[] = [];
  let spent = 0;
  let isOver = false;
  for (const item of kept) {
    const entry = (status: string) => `- (${status}) ${oneLine(item.label)}`;
    if (item.error !== undefined) {
      manifest.push(entry(`${UNREADABLE}: ${oneLine(item.error)}`));
      continue;
    }
    if (isOver) {
      manifest.push(entry(NOT_APPENDED));
      continue;
    }
    let content: string;
    try {
      content = await $.fs.read(item.label);
    } catch (err) {
      manifest.push(entry(`${UNREADABLE}: ${oneLine(errorText(err))}`));
      continue;
    }
    const tokens = Math.ceil(content.length / 4);
    if (spent + tokens > budget) {
      isOver = true;
      manifest.push(entry(NOT_APPENDED));
      continue;
    }
    spent += tokens;
    manifest.push(entry(APPENDED));
    blocks.push(`${FILE_OPEN}${item.label}">\n${content}\n</file>`);
  }
  if (manifest.length === 0) manifest.push("(none)");

  const parts = [
    MARKER,
    "The conversation was just compacted, and its summary truncates or omits the skills and rule " +
      "files the conversation loaded before it. Their full text follows; act on it rather than on " +
      "the summary's account of them. A file listed as not appended is past the reload budget of " +
      `${budget} tokens: read it with the Read tool before acting on it.`,
    [MANIFEST_HEAD, ...manifest].join("\n"),
  ];
  if (stateNotes.length > 0) {
    parts.push([STATE_HEAD, ...stateNotes.map((note) => `- ${oneLine(note)}`)].join("\n"));
  }
  parts.push(...blocks, CLOSE);
  return parts.join("\n\n");
}

/**
 * The one line a reload message's row is drawn as, read off the message's own text: the count of
 * manifest entries of each kind, whether the text carries the state paragraph, and the summed
 * length of the file blocks in tokens, counted as characters divided by 4 and rounded to the
 * thousand.
 *
 * `reloadText` writes every manifest path, error text and state note on one line, so every
 * manifest entry and state note is one line. The manifest and the state paragraph each end at the
 * first blank line after their heading, and the file blocks run from the paragraph after them to
 * the closing tag, one per appended entry, separated by a blank line each. Their summed length is
 * that span less the separators, and no block's text is read.
 * An entry is classified by the status that opens it, ahead of its path and of any error text, so
 * no path or error text changes how it is counted.
 */
function reloadSummary(text: string): string {
  const opening = `\n\n${MANIFEST_HEAD}\n`;
  const at = text.indexOf(opening);
  const start = at < 0 ? text.length : at + opening.length;
  const manifestEnd = paragraphEnd(text, start);
  const manifest = text.slice(start, manifestEnd).split("\n");
  const stateAt = manifestEnd + 2;
  const hasState = text.startsWith(`${STATE_HEAD}\n`, stateAt);
  const blocksAt = hasState ? paragraphEnd(text, stateAt) + 2 : stateAt;
  const blocksEnd = text.endsWith(`\n\n${CLOSE}`) ? text.length - CLOSE.length - 2 : text.length;
  const count = (opening: string) => manifest.filter((line) => line.startsWith(opening)).length;
  const appended = count(`- (${APPENDED}) `);
  const notAppended = count(`- (${NOT_APPENDED}) `);
  const unreadable = count(`- (${UNREADABLE}: `);
  const chars = appended === 0 ? 0 : Math.max(0, blocksEnd - blocksAt - 2 * (appended - 1));
  const parts = [
    `sdlc: reloaded ${appended} files (${Math.round(chars / 4 / 1000)}k tokens) after compaction`,
  ];
  if (notAppended > 0) parts.push(`${notAppended} not appended`);
  if (unreadable > 0) parts.push(`${unreadable} unreadable`);
  if (hasState) parts.push("state file failed");
  return parts.join("; ");
}

/** The index of the first blank line in `text` at or after `from`, or `text`'s length. */
function paragraphEnd(text: string, from: number): number {
  const end = text.indexOf("\n\n", from);
  return end < 0 ? text.length : end;
}

/**
 * The compacting loop's state file:
 * `${XDG_STATE_HOME:-$HOME/.local/state}/sdlc/reload-after-compact/<session>/<loop>.json`, with
 * `<loop>` `main` for the main conversation and `agent-<agentId>` for a subagent's own loop.
 * Rejects when the session id cannot be read, or neither `XDG_STATE_HOME` nor `HOME` is set.
 */
async function stateFile($: Mods, home: string, agentId: string | undefined): Promise<string> {
  const xdg = await $.env.get("XDG_STATE_HOME");
  if ((xdg === undefined || xdg === "") && home === "") {
    throw new Error("neither XDG_STATE_HOME nor HOME is set");
  }
  const stateHome = xdg !== undefined && xdg !== "" ? xdg : `${home}/.local/state`;
  const session = encodeURIComponent(await $.session.id());
  const loop = agentId === undefined ? "main" : `agent-${encodeURIComponent(agentId)}`;
  return `${stateHome}/sdlc/reload-after-compact/${session}/${loop}.json`;
}

/**
 * Claude Code's config directory, `${CLAUDE_CONFIG_DIR:-$HOME/.claude}` with an empty variable
 * counting as unset, or `''` when neither `CLAUDE_CONFIG_DIR` nor `HOME` is set.
 */
async function configDir($: Mods, home: string): Promise<string> {
  const dir = await $.env.get("CLAUDE_CONFIG_DIR");
  if (dir !== undefined && dir !== "") return dir;
  return home === "" ? "" : `${home}/.claude`;
}

/**
 * The state a loop's earlier compactions recorded, or `NO_STATE` when the file does not exist.
 * Rejects when it cannot be read, or does not hold a state this hook wrote.
 */
async function readState($: Mods, path: string): Promise<State> {
  if (!(await $.fs.exists(path))) return NO_STATE;
  const text = await $.fs.read(path);
  let data: unknown;
  try {
    data = JSON.parse(text);
  } catch (err) {
    throw new Error(`not JSON: ${errorText(err)}`);
  }
  const state = data as { uses?: unknown; orchestrate?: unknown } | null;
  const uses = state?.uses;
  const orchestrate = state?.orchestrate;
  if (
    !Array.isArray(uses) ||
    !uses.every(isUse) ||
    (orchestrate !== "none" && orchestrate !== "opening" && orchestrate !== "opened")
  ) {
    throw new Error("not a state file this hook wrote");
  }
  return { uses, orchestrate };
}

/**
 * True for a use as `orderedUses` writes it: an object whose one field is a string `path` or a
 * string `skill`.
 */
function isUse(use: unknown): use is Use {
  if (typeof use !== "object" || use === null || Array.isArray(use)) return false;
  const fields = Object.entries(use);
  return (
    fields.length === 1 &&
    (fields[0][0] === "path" || fields[0][0] === "skill") &&
    typeof fields[0][1] === "string"
  );
}

/** Every use, oldest first, as the state file records them. */
function orderedUses(uses: Uses): Use[] {
  const all: { use: Use; seq: number }[] = [];
  for (const [path, seq] of uses.paths) all.push({ use: { path }, seq });
  for (const [skill, seq] of uses.skills) all.push({ use: { skill }, seq });
  return all.sort((a, b) => a.seq - b.seq).map((entry) => entry.use);
}

/**
 * Walks the recorded uses and then the transcript, oldest first, and records the last position at
 * which each skill and rule file was used, so a use the transcript repeats moves past every
 * recorded one. A skill counts by its file when the transcript names its base directory, and by
 * its name otherwise. A message that runs a skill `typable` names is a use of `tenets`, the base
 * tenets' file, too, whatever the config says, since the key can change before the next compaction.
 */
function collectUses(
  messages: readonly Message[],
  skills: Skills,
  recorded: readonly Use[],
  typable: ReadonlySet<string>,
  tenets: string,
): Uses {
  const paths = new Map<string, number>();
  const names = new Map<string, number>();
  let seq = 0;
  for (const use of recorded) {
    if ("path" in use) paths.set(use.path, seq++);
    else names.set(use.skill, seq++);
  }
  messages.forEach((message, index) => {
    for (const base of skills.invoked.get(index) ?? []) paths.set(`${base}/SKILL.md`, seq++);
    for (const command of skills.commands.get(index) ?? []) names.set(command, seq++);
    for (const use of message.toolUses ?? []) {
      if (use.tool === "Skill") {
        const base = skills.calls.get(use);
        const skill = use.input.skill;
        if (base !== undefined) paths.set(`${base}/SKILL.md`, seq++);
        else if (typeof skill === "string" && skill !== "") names.set(skill, seq++);
      } else if (use.tool === "Read") {
        const path = use.input.file_path;
        if (typeof path === "string" && isRuleFile(path) && !isUnderAgents(path)) {
          paths.set(path, seq++);
        }
      }
    }
    if (skillNames(message).some((name) => typable.has(name))) paths.set(tenets, seq++);
  });
  return { paths, skills: names };
}

/** The names of the skills a message runs, by slash command or `Skill` call. */
function skillNames(message: Message): string[] {
  const names = message.role === "user" && !isReload(message) ? commandNames(message.text) : [];
  for (const use of message.toolUses ?? []) {
    if (use.tool === "Skill" && typeof use.input.skill === "string") names.push(use.input.skill);
  }
  return names;
}

/**
 * The names `messages` run a skill by that are a skill of the hook's own plugin a human can type:
 * one whose file does not declare `user-invocable: false`. A skill whose file cannot be read is not
 * one of them.
 */
async function typableSkills(
  $: Mods,
  messages: readonly Message[],
  config: string,
): Promise<Set<string>> {
  const typable = new Set<string>();
  for (const name of new Set(messages.flatMap(skillNames))) {
    const file = (await skillItem($, name, 0, config))?.label;
    if (file === undefined || !file.startsWith(`${$.plugin.root}/skills/`)) continue;
    let text: string;
    try {
      text = await $.fs.read(file);
    } catch {
      // The error is not reported here. When the reload builds its manifest, it either reads this
      // file and names it with any error, or lists it, unread, as past the budget.
      continue;
    }
    const frontmatter = text.split(/^---$/m)[1] ?? "";
    if (!/^user-invocable: false$/m.test(frontmatter)) typable.add(name);
  }
  return typable;
}

/** True when `agentId` is one of the hook's own plugin's agents, and false for the main loop. */
async function isOwnAgent($: Mods, agentId: string | undefined): Promise<boolean> {
  if (agentId === undefined) return false;
  const agent = (await $.agent.list()).find((each) => each.id === agentId);
  return agent !== undefined && agent.type.startsWith(`${$.plugin.name}:`);
}

/**
 * Where the loop's most recent `/sdlc:orchestrate` run stands after the transcript, starting from
 * where the state file left it. An invocation, as a `Skill` call or a slash command, opens a run,
 * and an `Agent` call after one ends its opening, so its opening files are no longer reloaded. A
 * reload message is no invocation.
 */
function orchestrateState(messages: readonly Message[], recorded: Orchestrate): Orchestrate {
  let state = recorded;
  for (const message of messages) {
    if (message.role === "user" && !isReload(message)) {
      if (commandNames(message.text).includes(ORCHESTRATE)) state = "opening";
    }
    for (const use of message.toolUses ?? []) {
      if (use.tool === "Skill" && use.input.skill === ORCHESTRATE) state = "opening";
      else if (use.tool === "Agent" && state !== "none") state = "opened";
    }
  }
  return state;
}

/** True for a path ending in one of `OPENING_FILES`, under whichever directory holds the plugin. */
function isOpeningFile(path: string): boolean {
  return OPENING_FILES.some((file) => path.endsWith(file));
}

/** True for a Markdown file under a `rules/` or `skills/` directory. */
function isRuleFile(path: string): boolean {
  return path.endsWith(".md") && RULE_DIRS.some((dir) => path.includes(dir));
}

/** True for a file opened under an `agents/` directory, which is not reloaded. */
function isUnderAgents(path: string): boolean {
  return path.includes(AGENTS_DIR);
}

/**
 * True for a file the harness itself re-injects after a compaction: a `CLAUDE.md`, or a file under
 * the `rules/` of `config`, the config directory.
 */
function isReinjected(path: string, config: string): boolean {
  return baseName(path) === "CLAUDE.md" || (config !== "" && path.startsWith(`${config}/rules/`));
}

/**
 * Resolves every `Skill` call to the base directory its expansion names, when the transcript
 * carries the expansion. A call whose own result names one takes it. The other calls of one
 * message take, in call order, the base directories the messages up to the next assistant message
 * name. A base directory no call takes is a skill invoked as a slash command.
 *
 * A slash command's `<command-name>` tag is then paired with a base directory no call took whose
 * last directory is the skill's name, in the tag's own message or else in the user message right
 * after it, so a skill whose tag and expansion arrive apart is recorded once, by its file. A tag
 * left unpaired records the skill by its name.
 *
 * The harness keeps a skill's expansion out of the messages a `session.compact` hook receives,
 * for a `Skill` call and a slash command alike: the call's result reads `Launching skill: <name>`
 * and the slash command's message holds only its `<command-message>`, `<command-name>` and
 * `<command-args>` tags. So most slash commands are recorded by name.
 */
function resolveSkills(messages: readonly Message[]): Skills {
  const calls = new Map<ToolUse, string>();
  const invoked = new Map<number, string[]>();
  const tags = new Map<number, string[]>();
  messages.forEach((message, index) => {
    if (message.role === "assistant" || isReload(message)) return;
    invoked.set(index, baseDirs(message.text));
    tags.set(index, commandNames(message.text));
  });
  messages.forEach((message, index) => {
    const pending: ToolUse[] = [];
    for (const use of message.toolUses ?? []) {
      if (use.tool !== "Skill") continue;
      const own = baseDirs(use.text ?? "")[0];
      if (own !== undefined) calls.set(use, own);
      else pending.push(use);
    }
    for (let i = index + 1; i < messages.length && messages[i].role !== "assistant"; i++) {
      const bases = invoked.get(i) ?? [];
      while (pending.length > 0 && bases.length > 0) calls.set(pending.shift()!, bases.shift()!);
    }
  });
  const paired = new Set<string>();
  const commands = new Map<number, string[]>();
  for (const [index, names] of tags) {
    const unpaired = names.filter((name) => {
      const skill = name.slice(name.indexOf(":") + 1);
      for (const at of [index, index + 1]) {
        const bases = invoked.get(at) ?? [];
        const found = bases.findIndex(
          (base, i) => !paired.has(`${at}:${i}`) && baseName(base) === skill,
        );
        if (found >= 0) {
          paired.add(`${at}:${found}`);
          return false;
        }
      }
      return true;
    });
    if (unpaired.length > 0) commands.set(index, unpaired);
  }
  return { calls, invoked, commands };
}

/** Every skill base directory a text names, in order, without a trailing slash. */
function baseDirs(text: string): string[] {
  return [...text.matchAll(SKILL_BASE)].map((match) => match[1].trim().replace(/\/+$/, ""));
}

/** The skill name in every `<command-name>` tag a text holds, in order, without its slash. */
function commandNames(text: string): string[] {
  return [...text.matchAll(COMMAND_NAME)].map((match) => match[1]);
}

/**
 * Resolves a skill known only by name to its `SKILL.md`. A plugin skill `<plugin>:<name>`
 * resolves to `skills/<name>/SKILL.md` in the plugin's directory, as `pluginDir` finds it. For a
 * name with no plugin prefix the hook takes the first `skills/<name>/SKILL.md` it finds in
 * `MANAGED_DIRS`, then in `config`, the config directory, then in the directories `projectDirs`
 * lists, then in an installed plugin, as `pluginSkill` finds it. With a file in none of them the
 * name resolves to nothing, as a built-in command's does. A plugin whose directory cannot be found,
 * an installed-plugin registry that cannot be read, or a search for the project's directories that
 * fails resolves to an item carrying the error.
 *
 * Claude Code can load skills the search for a name with no plugin prefix does not look for: the
 * project skills `projectDirs` leaves out, the plugin skills `pluginSkill` leaves out, a command
 * file under a `commands/` directory, a skill synced from a claude.ai account, a skill an MCP
 * server provides, and a skill bundled with Claude Code. Such a name resolves to nothing for one of
 * those, or to a skill of the same name that the search does find.
 */
async function skillItem(
  $: Mods,
  name: string,
  seq: number,
  config: string,
): Promise<Item | undefined> {
  const colon = name.indexOf(":");
  try {
    if (colon >= 0) {
      const dir = await pluginDir($, name.slice(0, colon), config);
      return { label: `${dir}/skills/${name.slice(colon + 1)}/SKILL.md`, seq };
    }
    const file =
      (await skillIn($, name, config === "" ? MANAGED_DIRS : [...MANAGED_DIRS, config])) ??
      (await skillIn($, name, await projectDirs($))) ??
      (await pluginSkill($, name, config));
    return file === undefined ? undefined : { label: file, seq };
  } catch (err) {
    return { label: `skill ${name}`, seq, error: errorText(err) };
  }
}

/** The first `skills/<name>/SKILL.md` that exists under `dirs`, in their order. */
async function skillIn(
  $: Mods,
  name: string,
  dirs: readonly string[],
): Promise<string | undefined> {
  for (const dir of dirs) {
    const file = `${dir}/skills/${name}/SKILL.md`;
    if (await $.fs.exists(file)) return file;
  }
  return undefined;
}

/**
 * The `.claude/` directories the hook looks for a project skill in, in order, whether or not each
 * exists: that of the directory `$.session.root()` names, then of each parent up to the root of the
 * working tree, or up to the file system's root outside any working tree. The list ends early below
 * the home directory, whose own `.claude/` is never in it. In a linked worktree with no
 * `.claude/skills` at its root, the main checkout's root follows.
 *
 * Claude Code can load project skills from other directories, which the hook does not search for:
 * once `/cd` has moved the session, those of whichever directory, the old or the new, the list does
 * not start from; those of a directory added with `--add-dir` or `/add-dir`; and those of a
 * directory below the one the list starts from.
 */
async function projectDirs($: Mods): Promise<string[]> {
  const start = await $.session.root();
  const root = await repoRoot($, start);
  const home = (await $.env.get("HOME")) || undefined;
  const dirs: string[] = [];
  for (let dir = start; dir !== home; dir = dirName(dir)) {
    dirs.push(dir);
    if (dir === root || dirName(dir) === dir) break;
  }
  if (root !== undefined && !(await $.fs.exists(`${root}/.claude/skills`))) {
    const main = await mainCheckout($, root);
    if (main !== undefined) dirs.push(main);
  }
  return dirs.map((dir) => `${dir}/.claude`);
}

/**
 * The root of the main checkout when `root` is a linked worktree's, whose `.git` is a file, and
 * nothing for any other `root`. Rejects when that file cannot be read.
 */
async function mainCheckout($: Mods, root: string): Promise<string | undefined> {
  const entry = `${root}/.git`;
  if (!(await $.fs.exists(entry)) || (await $.fs.exists(`${entry}/HEAD`))) return undefined;
  const main = WORKTREE_GITDIR.exec(await $.fs.read(entry))?.[1];
  if (main === undefined || main.startsWith("/")) return main;
  // Git writes a path relative to `root` when `worktree.useRelativePaths` is set.
  let dir = root;
  for (const part of main.split("/")) dir = part === ".." ? dirName(dir) : `${dir}/${part}`;
  return dir;
}

/**
 * The first installed plugin's `skills/<name>/SKILL.md` that exists: the hook's own plugin's,
 * then that of each `<plugin>@<marketplace>` `<config>/plugins/installed_plugins.json` records
 * an install of, in the file's order, each in `<config>/plugins/cache/<marketplace>/<plugin>/`
 * at the version `installedVersion` picks, where `<config>` is the config directory.
 * Resolves to nothing when none of those files exists or the registry does not exist, and rejects
 * when the registry cannot be read or parsed.
 *
 * Claude Code can load plugin skills the hook does not search for: those of a plugin the registry
 * does not record, such as one loaded with `--plugin-dir`, and those a plugin keeps outside its
 * `skills/` directory.
 */
async function pluginSkill($: Mods, name: string, config: string): Promise<string | undefined> {
  const own = `${$.plugin.root}/skills/${name}/SKILL.md`;
  if (await $.fs.exists(own)) return own;
  if (config === "") return undefined;
  const registry = `${config}/plugins/installed_plugins.json`;
  if (!(await $.fs.exists(registry))) return undefined;
  const plugins = await readRegistry($, registry);
  const root = await $.session.root();
  for (const [id, installs] of Object.entries(plugins)) {
    const at = id.lastIndexOf("@");
    const version = installedVersion(installs, root);
    if (at <= 0 || version === undefined) continue;
    const dir = `${config}/plugins/cache/${id.slice(at + 1)}/${id.slice(0, at)}/${version}`;
    const file = `${dir}/skills/${name}/SKILL.md`;
    if (await $.fs.exists(file)) return file;
  }
  return undefined;
}

/**
 * A plugin's directory: the hook's own plugin root for its own plugin, else the plugin's install
 * in the cache. Rejects as `cachedPluginDir` does.
 */
async function pluginDir($: Mods, plugin: string, config: string): Promise<string> {
  return plugin === $.plugin.name ? $.plugin.root : await cachedPluginDir($, plugin, config);
}

/**
 * A plugin's directory in the cache of the marketplace this hook module was installed from:
 * `<config>/plugins/cache/<marketplace>/<plugin>/<version>`, at the version
 * `<config>/plugins/installed_plugins.json` records for the install of `<plugin>@<marketplace>`
 * that `installedVersion` picks, where `<config>` is the config directory. Rejects when that file
 * cannot be read or parsed, or records no such install.
 */
async function cachedPluginDir($: Mods, plugin: string, config: string): Promise<string> {
  const marketplace = baseName(dirName(dirName($.plugin.root)));
  const id = `${plugin}@${marketplace}`;
  const registry = `${config}/plugins/installed_plugins.json`;
  const plugins = await readRegistry($, registry);
  const version = installedVersion(plugins[id], await $.session.root());
  if (version === undefined) throw new Error(`${registry} records no installed version of ${id}`);
  return `${config}/plugins/cache/${marketplace}/${plugin}/${version}`;
}

/**
 * The `plugins` map of `installed_plugins.json`, by `<plugin>@<marketplace>`. Rejects when the
 * file cannot be read or parsed.
 */
async function readRegistry($: Mods, registry: string): Promise<Record<string, unknown>> {
  const text = await $.fs.read(registry);
  let plugins: unknown;
  try {
    plugins = JSON.parse(text)?.plugins;
  } catch (err) {
    throw new Error(`${registry}: ${errorText(err)}`);
  }
  return typeof plugins === "object" && plugins !== null
    ? (plugins as Record<string, unknown>)
    : {};
}

/**
 * The version of the install among `installs` whose `projectPath` is the session's root, or else
 * of the install with no `projectPath`, or `undefined` when neither records one.
 */
function installedVersion(installs: unknown, root: string): string | undefined {
  const list = (Array.isArray(installs) ? installs : []) as Install[];
  const install =
    list.find((entry) => entry?.projectPath === root) ??
    list.find((entry) => entry?.projectPath === undefined || entry?.projectPath === null);
  const version = install?.version;
  return typeof version === "string" && version !== "" ? version : undefined;
}

/** True for a reload message this hook appended at an earlier compaction. */
function isReload(message: Message): boolean {
  return message.role === "user" && message.text.startsWith(MARKER);
}

/** Keeps one item per label, at its most recent use. */
function mergeByLabel(items: Item[]): Item[] {
  const byLabel = new Map<string, Item>();
  for (const item of items) {
    const seen = byLabel.get(item.label);
    if (seen === undefined || item.seq > seen.seq) byLabel.set(item.label, item);
  }
  return [...byLabel.values()];
}

/** `text` on one line, its lines joined with ` | `. */
function oneLine(text: string): string {
  return text.split(/\r\n|\r|\n/).join(" | ");
}

/** The text after a path's last `/`, or the whole path when it has none. */
function baseName(path: string): string {
  return path.slice(path.lastIndexOf("/") + 1);
}

/** The text before a path's last `/`, or `''` when that `/` leads the path or there is none. */
function dirName(path: string): string {
  return path.slice(0, Math.max(path.lastIndexOf("/"), 0));
}
