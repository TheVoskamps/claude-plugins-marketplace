// The plugin's one hooks module: the engine refuses a `hooks.json` whose `modules` holds more than
// one path. It pins a status entry showing the main conversation's context use and the figures of
// its compactions, and `/cc-context-status` turns the entry off and on for the session. The
// entry reads, its parts joined by ` · ` and any part with nothing to show left out:
//
//   ctx 84k/200k (42%) · compacted auto 182k→31k · precomputed 150k→28k
//
// - The context part is `$.session.usage()`'s `context`: `tokens` and `window` in thousands,
//   rounded, then ` (<percent>%)` while `percent` is present. It is left out while `tokens` is
//   absent, or when the usage read fails.
// - The compaction part is the main conversation's latest `manual`, `auto` or `plugin` compaction
//   that did not skip: its trigger and its before and after figures, `-` for an absent one.
// - The precompute part is the main conversation's latest `precompute` that did not skip and
//   carries both figures. The next compaction the compaction part shows drops it.
//
// A subagent's compaction or precompute changes no part. Apart from answering that command, every
// hook returns what `next(e)` resolved, unchanged, and runs its own work through `guard`, so no
// failure of that work reaches the hook's caller.
//
// Every function a hook passes `$` to is declared at the top level of this file, which is the only
// place the engine lets `$` be passed to.

/** The command that turns the entry off and on. */
export const COMMAND = "cc-context-status";
/** The command's answer to an argument other than `on` and `off`. */
export const USAGE = "usage: /cc-context-status [on|off]";

const SEPARATOR = " · ";
const ARROW = "→";
const ABSENT = "-";
// The most lines `writeLog` keeps waiting for a write that does not throw; older ones are dropped.
const MAX_UNWRITTEN = 20;
// What `errorText` gives for a thrown value that cannot be turned into a string.
const NO_TEXT = "a thrown value with no string form";

/** `$.session.usage()`'s `context`: `tokens` is absent before the first response. */
type Context = { tokens?: number; window: number; percent?: number };

/** The host modules the hooks reach through `$`. */
type Mods = {
  session: { usage: () => Promise<{ context: Context }> };
  command: {
    register: (spec: {
      name: string;
      description: string;
      argumentHint?: string;
      immediate?: true;
    }) => Promise<void>;
  };
  ui: {
    status: (text: string | undefined) => void;
    log: (text: string, options?: { to: "transcript" | "debug" }) => void;
  };
};

/** One finished turn: `agentId` is set for a subagent's loop and absent for the main one. */
type TurnEvent = { agentId?: string };
type CommandEvent = { args: string };
/** One compaction: `agentId` is set for a subagent's loop and absent for the main one. */
type CompactEvent = { trigger: string; agentId?: string };
/** What a compaction resolves to: its figures, or in `skip` the reason it did not compact. */
type Compacted = { tokensBefore?: number; tokensAfter?: number; skip?: string };

/** Passes an event on to the hooks after this one, and Claude Code, resolving to its result. */
type Next<E, R = unknown> = (e: E) => Promise<R>;
/** Registers `hook` on `event`, or with `matcher` only for the events it matches. */
type On = {
  (event: string, hook: unknown): unknown;
  (event: string, matcher: object, hook: unknown): unknown;
};

/** Whether the entry is drawn: on when the session starts, and set only by the command. */
let isOn = true;
/** The compaction part's compaction, or `undefined` before the session's first. */
let compaction: { trigger: string; before?: number; after?: number } | undefined;
/** The precompute part's precompute, or `undefined` while the part is left out. */
let precompute: { before: number; after: number } | undefined;
/** How many redraws have begun this session, which numbers each in the order it began. */
let redrawsBegun = 0;
/** The number `redrawsBegun` gave the latest-begun redraw that drew the entry, or 0. */
let drawnOrder = 0;
/** The debug-log lines whose write threw, oldest first, which `writeLog` writes before its own. */
const unwritten: string[] = [];

/**
 * Registers `/cc-context-status` at session start, the hook that answers it, and the hooks that
 * follow the main conversation's turns and every compaction.
 */
export function register(on: On): void {
  on("session.start", async ($: Mods, e: unknown, next: Next<unknown>) => {
    await guard($, () => registerCommand($));
    return next(e);
  });

  on("command.run", { command: COMMAND }, async ($: Mods, e: CommandEvent) => ({
    text: await toggle($, e.args),
  }));

  on("turn.complete", async ($: Mods, e: TurnEvent, next: Next<TurnEvent>) => {
    const result = await next(e);
    if (e.agentId === undefined) await guard($, () => redraw($));
    return result;
  });

  on("session.compact", async ($: Mods, e: CompactEvent, next: Next<CompactEvent, Compacted>) => {
    const result = await next(e);
    if (e.agentId === undefined) await guard($, () => compacted($, e, result));
    return result;
  });
}

/**
 * Runs a hook's own work, resolving whether it resolves, rejects or throws, so that no failure of
 * it reaches the hook: a failure is written to the debug log instead.
 */
async function guard($: Mods, work: () => Promise<void>): Promise<void> {
  try {
    await work();
  } catch (err) {
    writeLog($, `${COMMAND}: ${errorText(err)}`);
  }
}

/**
 * Writes `text` to the debug log, after any lines whose write threw, oldest first. A write that
 * throws keeps its line and every one after it for the next call, rather than throwing, and only
 * the newest `MAX_UNWRITTEN` lines are kept.
 */
function writeLog($: Mods, text: string): void {
  unwritten.push(text);
  if (unwritten.length > MAX_UNWRITTEN) unwritten.splice(0, unwritten.length - MAX_UNWRITTEN);
  for (let line = unwritten[0]; line !== undefined; line = unwritten[0]) {
    try {
      $.ui.log(line, { to: "debug" });
    } catch {
      // A failed write has no log to report it in, so the line waits for the next write.
      return;
    }
    unwritten.shift();
  }
}

/** Registers `/cc-context-status`. */
async function registerCommand($: Mods): Promise<void> {
  await $.command.register({
    name: COMMAND,
    description: "Turn the context use and compaction status entry off or on",
    argumentHint: "[on|off]",
    immediate: true,
  });
}

/**
 * Follows a main-conversation compaction and redraws the entry. One that skipped changes no part.
 * A `precompute` carrying both figures sets the precompute part, and one missing either changes
 * nothing; any other trigger sets the compaction part and drops the precompute part.
 */
async function compacted($: Mods, e: CompactEvent, result: Compacted): Promise<void> {
  if (result.skip === undefined) {
    const before = result.tokensBefore;
    const after = result.tokensAfter;
    if (e.trigger !== "precompute") {
      compaction = { trigger: e.trigger, before, after };
      precompute = undefined;
    } else if (before !== undefined && after !== undefined) {
      precompute = { before, after };
    }
  }
  await redraw($);
}

/**
 * Answers `/cc-context-status`: `off` clears the entry, `on` draws it, and no argument flips it,
 * each answered with the state it left. Any other argument changes nothing and is answered with
 * the usage line.
 */
async function toggle($: Mods, args: string): Promise<string> {
  const arg = args.trim();
  if (arg !== "" && arg !== "on" && arg !== "off") return USAGE;
  isOn = arg === "" ? !isOn : arg === "on";
  if (isOn) {
    await guard($, () => redraw($));
  } else {
    await guard($, async () => $.ui.status(undefined));
  }
  return `context status entry: ${isOn ? "on" : "off"}`;
}

/**
 * Draws the entry while it is on, clearing it when no part has anything to show. A redraw that
 * settles after the entry was turned off, or after a redraw begun later than it has drawn the
 * entry, draws nothing.
 */
async function redraw($: Mods): Promise<void> {
  if (!isOn) return;
  const order = ++redrawsBegun;
  const context = await contextPart($);
  if (!isOn || order < drawnOrder) return;
  drawnOrder = order;
  const parts = [context, compactionPart(), precomputePart()].filter((part) => part !== "");
  $.ui.status(parts.length === 0 ? undefined : parts.join(SEPARATOR));
}

/**
 * The context part, or `''` while `tokens` is absent. A usage read that rejects or throws gives
 * `''` too, with a debug-log line.
 */
async function contextPart($: Mods): Promise<string> {
  let context: Context;
  try {
    context = (await $.session.usage()).context;
  } catch (err) {
    writeLog($, `${COMMAND}: the context use was not read: ${errorText(err)}`);
    return "";
  }
  if (context.tokens === undefined) return "";
  const used = `ctx ${thousands(context.tokens)}/${thousands(context.window)}`;
  return context.percent === undefined ? used : `${used} (${context.percent}%)`;
}

/** The compaction part, or `''` before the session's first compaction. */
function compactionPart(): string {
  if (compaction === undefined) return "";
  return `compacted ${compaction.trigger} ${figures(compaction.before, compaction.after)}`;
}

/** The precompute part, or `''` while there is none to show. */
function precomputePart(): string {
  return precompute === undefined
    ? ""
    : `precomputed ${figures(precompute.before, precompute.after)}`;
}

/** `<before>→<after>`, each in thousands, or `-` for an absent figure. */
function figures(before: number | undefined, after: number | undefined): string {
  const shown = (n: number | undefined) => (n === undefined ? ABSENT : thousands(n));
  return `${shown(before)}${ARROW}${shown(after)}`;
}

/** `n` tokens in thousands, rounded, as `<k>k`. */
function thousands(n: number): string {
  return `${Math.round(n / 1000)}k`;
}

/**
 * An `Error`'s message, or any other thrown value as a string. It never throws: a value whose
 * conversion to a string throws gives `NO_TEXT`.
 */
function errorText(err: unknown): string {
  try {
    return String(err instanceof Error ? err.message : err);
  } catch {
    // The value's own conversion failed, and there is nothing else of it to show.
    return NO_TEXT;
  }
}
