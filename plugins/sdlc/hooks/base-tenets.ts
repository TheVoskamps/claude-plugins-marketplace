// Adds the text of `tenets/base-tenets.md` to what Claude reads: to every conversation, beside
// `CLAUDE.md`, when `base-tenets-in-every-session` is `on`; to the brief of each of sdlc's agents
// when it is `off`; and to every sdlc skill a human can type, whatever it is.

import { DEFAULT_TENETS, errorText, readTiers, TENETS_KEY } from "./config-tiers.ts";

/** The base tenets' file, by its path below the plugin's root. */
export const TENETS_FILE = "/tenets/base-tenets.md";
/** The name of the context block that holds the tenets, which Claude reads as its heading. */
export const BLOCK = "sdlcBaseTenets";

/** The host modules the hooks reach through `$`: `plugin.root` is this plugin's own directory. */
type Mods = {
  plugin: { root: string };
  env: { get: (name: string) => Promise<string | undefined> };
  session: { root: () => Promise<string> };
  fs: {
    read: (path: string) => Promise<string>;
    exists: (path: string) => Promise<boolean>;
  };
  ui: { log: (text: string) => void };
};

/** The blocks of the context a conversation's first message carries. */
type Context = { blocks: readonly { name: string; text: string }[] };
/** An agent about to start, or with `resume`, one about to run again. */
type SpawnEvent = { subagentType: string; prompt: string; resume?: object };
/** A skill's text as Claude is about to read it, with the frontmatter its file declares. */
type SkillEvent = { frontmatter: Record<string, unknown> };

/** Passes an event on to the hooks after this one, and Claude Code, resolving to its result. */
type Next<E, R> = (e: E) => Promise<R>;
/** Registers `hook` on `event`, or with `matcher` only for the events it matches. */
type On = {
  (event: string, hook: unknown): unknown;
  (event: string, matcher: object, hook: unknown): unknown;
};

/**
 * Registers the three hooks. `prompt.context` fires once for each conversation, an agent's
 * included, and again after a compaction, so the block it adds is in each once.
 *
 * The `agent.spawn` and `skill.prompt` hooks need their matchers: a module may register an event
 * without one only once, and `orchestrate-status.ts` does for both.
 */
export function register(on: On): void {
  on("prompt.context", async ($: Mods, e: Context, next: Next<Context, Context>) => {
    const result = await next(e);
    if (!(await isInEverySession($))) return result;
    const text = await tenets($);
    if (text === "") return result;
    return { ...result, blocks: [...result.blocks, { name: BLOCK, text }] };
  });

  on(
    "agent.spawn",
    { subagentType: /^sdlc:/ },
    async ($: Mods, e: SpawnEvent, next: Next<SpawnEvent, unknown>) => {
      // Claude Code ignores a changed prompt on a resumed run, whose conversation has its brief.
      if (e.resume !== undefined || (await isInEverySession($))) return next(e);
      return next({ ...e, prompt: underTenets(await tenets($), e.prompt) });
    },
  );

  on(
    "skill.prompt",
    { pluginName: "sdlc" },
    async ($: Mods, e: SkillEvent, next: Next<SkillEvent, { text: string }>) => {
      const result = await next(e);
      if (e.frontmatter["user-invocable"] === false) return result;
      return { ...result, text: underTenets(await tenets($), result.text) };
    },
  );
}

/** `text` with the base tenets at its head, or `text` alone when `tenets` is empty. */
function underTenets(tenets: string, text: string): string {
  return tenets === "" ? text : `${tenets}\n\n${text}`;
}

/**
 * The base tenets' text, without the line break that ends the file. A file that cannot be read
 * gives `''`, with one `$.ui.log` line to the human naming its path and error, rather than
 * rejecting: a hook that throws also drops what the plugin's other hooks on the event do.
 */
async function tenets($: Mods): Promise<string> {
  const path = `${$.plugin.root}${TENETS_FILE}`;
  try {
    return (await $.fs.read(path)).trimEnd();
  } catch (err) {
    $.ui.log(`the base tenets were not added: ${path}: ${errorText(err)}`);
    return "";
  }
}

/**
 * Whether `base-tenets-in-every-session` resolves to `on`. A tier with an error makes it false,
 * with one `$.ui.log` line to the human naming each such tier's path and error, and so does a
 * failure to look for the tiers at all. It never rejects, for the reason `tenets` gives.
 */
async function isInEverySession($: Mods): Promise<boolean> {
  let problem: string;
  try {
    const { values, errors } = await readTiers($, [TENETS_KEY]);
    if (errors.length === 0) return (values.get(TENETS_KEY.name) ?? DEFAULT_TENETS) === "on";
    problem = errors.join("; ");
  } catch (err) {
    problem = errorText(err);
  }
  $.ui.log(
    `base-tenets treats \`${TENETS_KEY.name}\` as off, because a config tier failed: ${problem}`,
  );
  return false;
}
