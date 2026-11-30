import { expect, test } from "claude-code/testing";

import { COMMAND, USAGE, register } from "../hooks/cc-context-status.ts";

/** The one message a compaction leaves, and the one the transcript it runs over holds. */
const SUMMARY = { role: "user", text: "The conversation so far.", toolUses: [] };

type Context = { tokens?: number; window: number; percent?: number };
type Compacted =
  | { messages: (typeof SUMMARY)[]; tokensBefore?: number; tokensAfter?: number }
  | { skip: string };

/** What the stubs below answer with, and what they saw the module do. */
type Host = {
  /** The text of every `$.ui.status` call, `undefined` for a clear. */
  lines: (string | undefined)[];
  logs: string[];
  registered: object[];
  /** What `$.session.usage()` gives as `context`. */
  context: Context;
  /** A reason to reject `$.session.usage` with, or `undefined` to answer `context`. */
  refuseUsage?: string;
  /** What the next compaction resolves to. */
  compacted: Compacted;
};

/** Stubs everything the module reaches, with results a test can tell came from their stubs. */
function host(on): Host {
  const state: Host = {
    lines: [],
    logs: [],
    registered: [],
    context: { window: 200000 },
    compacted: { messages: [SUMMARY] },
  };
  on("ui.status", ($, e) => {
    state.lines.push(e.text);
    return { value: undefined };
  });
  on("ui.log", ($, e) => {
    state.logs.push(e.text);
    return { value: undefined };
  });
  on("session.usage", () =>
    state.refuseUsage !== undefined
      ? { deny: state.refuseUsage }
      : { value: { startedAt: 0, context: state.context, rateLimits: [], cost: {} } },
  );
  on("command.register", ($, e) => {
    state.registered.push(e);
    return { value: undefined };
  });
  on("session.compact", () => state.compacted);
  on("turn.complete", () => ({ text: "turn stub" }));
  on("session.start", () => ({ cwd: "/work" }));
  return state;
}

/** The entry the module last pinned, `undefined` when it last cleared it or pinned none. */
function shown(state: Host): string | undefined {
  return state.lines.at(-1);
}

/** Ends a turn in the main conversation, or in `agentId`'s, resolving to what the hooks return. */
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

/** Compacts with `trigger`, resolving to `result`, in the main conversation or in `agentId`'s. */
function compact($, state: Host, trigger: string, result: Compacted, agentId?: string) {
  state.compacted = result;
  return $.session.compact({
    trigger,
    messages: [SUMMARY],
    ...(agentId === undefined ? {} : { agentId }),
  });
}

/** A compaction that compacted, carrying each figure given and leaving out each one absent. */
function figures(tokensBefore?: number, tokensAfter?: number): Compacted {
  return {
    messages: [SUMMARY],
    ...(tokensBefore === undefined ? {} : { tokensBefore }),
    ...(tokensAfter === undefined ? {} : { tokensAfter }),
  };
}

/** Runs `/cc-context-status` with `args`, resolving to the command's answer. */
function run($, args: string) {
  return $.command.run({ command: COMMAND, args });
}

// --- the context part ----------------------------------------------------------------------------

test("the context part shows tokens, window and percent once a response has arrived", async ($, on) => {
  const state = host(on);
  state.context = { tokens: 84400, window: 200000, percent: 42 };
  expect(await turnEnd($)).toEqual({ text: "turn stub" });
  expect(shown(state)).toBe("ctx 84k/200k (42%)");
});

test("the context part is left out before the first response", async ($, on) => {
  const state = host(on);
  await turnEnd($);
  expect(shown(state)).toBeUndefined();
  state.context = { window: 200000 };
  await compact($, state, "manual", figures(182000, 31000));
  expect(shown(state)).toBe("compacted manual 182k→31k");
});

test("the context part reads tokens over window with no percent while percent is absent", async ($, on) => {
  const state = host(on);
  state.context = { tokens: 84000, window: 200000 };
  await turnEnd($);
  expect(shown(state)).toBe("ctx 84k/200k");
});

test("a subagent's turn draws nothing", async ($, on) => {
  const state = host(on);
  state.context = { tokens: 84000, window: 200000, percent: 42 };
  expect(await turnEnd($, "a1")).toEqual({ text: "turn stub" });
  expect(state.lines).toEqual([]);
});

test("a failed usage read leaves the context part out and reaches no caller", async ($, on) => {
  const state = host(on);
  await compact($, state, "auto", figures(182000, 31000));
  state.refuseUsage = "no usage";
  expect(await turnEnd($)).toEqual({ text: "turn stub" });
  expect(shown(state)).toBe("compacted auto 182k→31k");
  const result = await compact($, state, "manual", figures(150000, 20000));
  expect(result).toEqual(figures(150000, 20000));
  expect(shown(state)).toBe("compacted manual 150k→20k");
  expect(state.logs.some((line) => line.includes("no usage"))).toBe(true);
});

// --- the compaction part -------------------------------------------------------------------------

test("each of manual, auto and plugin replaces the compaction part with its trigger and figures", async ($, on) => {
  const state = host(on);
  state.context = { tokens: 31000, window: 200000, percent: 16 };
  await compact($, state, "auto", figures(182000, 31000));
  expect(shown(state)).toBe("ctx 31k/200k (16%) · compacted auto 182k→31k");
  await compact($, state, "manual", figures(90000, 12000));
  expect(shown(state)).toBe("ctx 31k/200k (16%) · compacted manual 90k→12k");
  await compact($, state, "plugin", figures(undefined, 9000));
  expect(shown(state)).toBe("ctx 31k/200k (16%) · compacted plugin -→9k");
  await compact($, state, "plugin", figures());
  expect(shown(state)).toBe("ctx 31k/200k (16%) · compacted plugin -→-");
});

test("the compaction hook returns what the compaction resolved, unchanged", async ($, on) => {
  const state = host(on);
  const result = figures(182000, 31000);
  expect(await compact($, state, "auto", result)).toEqual(result);
  expect(await compact($, state, "auto", { skip: "vetoed" })).toEqual({ skip: "vetoed" });
});

// --- the precompute part -------------------------------------------------------------------------

test("a precompute carrying both figures sets the precompute part", async ($, on) => {
  const state = host(on);
  await compact($, state, "auto", figures(182000, 31000));
  await compact($, state, "precompute", figures(150000, 28000));
  expect(shown(state)).toBe("compacted auto 182k→31k · precomputed 150k→28k");
});

test("a precompute missing either figure changes no part", async ($, on) => {
  const state = host(on);
  await compact($, state, "precompute", figures(150000, 28000));
  await compact($, state, "precompute", figures(160000));
  expect(shown(state)).toBe("precomputed 150k→28k");
  await compact($, state, "precompute", figures(undefined, 20000));
  expect(shown(state)).toBe("precomputed 150k→28k");
});

test("the next manual, auto or plugin compaction drops the precompute part", async ($, on) => {
  const state = host(on);
  for (const trigger of ["manual", "auto", "plugin"]) {
    await compact($, state, "precompute", figures(150000, 28000));
    expect(shown(state)?.endsWith("precomputed 150k→28k")).toBe(true);
    await compact($, state, trigger, figures(150000, 30000));
    expect(shown(state)).toBe(`compacted ${trigger} 150k→30k`);
  }
});

// --- what changes no part ------------------------------------------------------------------------

test("a subagent's compaction or precompute changes no part", async ($, on) => {
  const state = host(on);
  await compact($, state, "auto", figures(182000, 31000));
  await compact($, state, "precompute", figures(150000, 28000));
  const before = state.lines.length;
  await compact($, state, "manual", figures(50000, 5000), "a1");
  await compact($, state, "precompute", figures(40000, 4000), "a1");
  expect(state.lines.length).toBe(before);
  await turnEnd($);
  expect(shown(state)).toBe("compacted auto 182k→31k · precomputed 150k→28k");
});

test("a skipped compaction or precompute changes no part", async ($, on) => {
  const state = host(on);
  await compact($, state, "auto", figures(182000, 31000));
  await compact($, state, "precompute", figures(150000, 28000));
  await compact($, state, "manual", { skip: "vetoed" });
  await compact($, state, "precompute", { skip: "off" });
  expect(shown(state)).toBe("compacted auto 182k→31k · precomputed 150k→28k");
});

// --- the command ---------------------------------------------------------------------------------

test("the session's start registers the command", async ($, on) => {
  const state = host(on);
  await $.session.start({});
  expect(state.registered).toHaveLength(1);
  expect(state.registered[0]).toMatchObject({
    name: COMMAND,
    argumentHint: "[on|off]",
    immediate: true,
  });
});

test("off clears the entry and on draws it again", async ($, on) => {
  const state = host(on);
  state.context = { tokens: 84000, window: 200000, percent: 42 };
  await turnEnd($);
  expect((await run($, "off")).text).toBe("context status entry: off");
  expect(shown(state)).toBeUndefined();
  const drawn = state.lines.length;
  await turnEnd($);
  await compact($, state, "auto", figures(182000, 31000));
  expect(state.lines.length).toBe(drawn);
  expect((await run($, "on")).text).toBe("context status entry: on");
  expect(shown(state)).toBe("ctx 84k/200k (42%) · compacted auto 182k→31k");
});

test("no argument flips the entry, and any other argument changes nothing", async ($, on) => {
  const state = host(on);
  state.context = { tokens: 84000, window: 200000, percent: 42 };
  expect((await run($, "")).text).toBe("context status entry: off");
  expect(shown(state)).toBeUndefined();
  expect((await run($, "maybe")).text).toBe(USAGE);
  await turnEnd($);
  expect(shown(state)).toBeUndefined();
  expect((await run($, "")).text).toBe("context status entry: on");
  expect(shown(state)).toBe("ctx 84k/200k (42%)");
  expect((await run($, "off on")).text).toBe(USAGE);
  expect(shown(state)).toBe("ctx 84k/200k (42%)");
});

// --- a debug-log write that throws, through a hand-built `$` ------------------------------------
//
// The engine drops a `$.ui.log` it cannot deliver rather than throwing, so a throwing write does
// not reach the module through `host`. These tests call the hooks `register` registers with a `$`
// whose every call they decide.

type Next = (e: object) => Promise<object>;

/** What the hand-built `$` does on each call, and what it saw the module do. */
type Direct = {
  logs: string[];
  /** Whether `$.ui.log` throws instead of recording its line. */
  isLogBroken: boolean;
  /** The value `$.session.usage` throws. */
  usageError: unknown;
  /** A value for `$.ui.status` to throw, or `undefined` for it to return. */
  statusError?: unknown;
  /**
   * Runs the first hook the module registered on `event` with `e`, its `next` resolving to
   * `{ text: "turn stub" }`.
   */
  hook: (event: string, e: object) => Promise<unknown>;
};

function direct(): Direct {
  type Hook = ($: object, e: object, next: Next) => Promise<unknown>;
  const hooks: { event: string; hook: Hook }[] = [];
  register((event: string, ...rest: unknown[]) => {
    hooks.push({ event, hook: rest[rest.length - 1] as never });
  });
  const state: Direct = {
    logs: [],
    isLogBroken: false,
    usageError: "no usage",
    hook: (event, e) => {
      const found = hooks.find((each) => each.event === event);
      if (found === undefined) throw new Error(`no hook on ${event}`);
      return found.hook($, e, async () => ({ text: "turn stub" }));
    },
  };
  const $ = {
    session: {
      usage: async () => {
        throw state.usageError;
      },
    },
    command: { register: async () => undefined },
    ui: {
      status: () => {
        if (state.statusError !== undefined) throw state.statusError;
      },
      log: (text: string) => {
        if (state.isLogBroken) throw new Error("no log");
        state.logs.push(text);
      },
    },
  };
  return state;
}

test("a debug-log write that throws reaches no caller", async () => {
  const state = direct();
  state.isLogBroken = true;
  expect(await state.hook("turn.complete", {})).toEqual({ text: "turn stub" });
  expect(state.logs).toEqual([]);
});

test("a line whose write threw is written ahead of the next line", async () => {
  const state = direct();
  state.isLogBroken = true;
  state.usageError = "first";
  await state.hook("turn.complete", {});
  state.isLogBroken = false;
  state.usageError = "second";
  await state.hook("turn.complete", {});
  const mine = state.logs.filter((line) => line.endsWith("first") || line.endsWith("second"));
  expect(mine.map((line) => line.split(": ").at(-1))).toEqual(["first", "second"]);
});

test("a clear that throws when the entry is turned off reaches no caller", async () => {
  const state = direct();
  state.statusError = new Error("no status");
  expect(await state.hook("command.run", { command: COMMAND, args: "off" })).toEqual({
    text: "context status entry: off",
  });
  expect(state.logs.some((line) => line.endsWith("no status"))).toBe(true);
  state.statusError = undefined;
  await state.hook("command.run", { command: COMMAND, args: "on" });
});

test("a usage read throwing a value with no string form logs a line saying so", async () => {
  const state = direct();
  state.usageError = Object.create(null);
  expect(await state.hook("turn.complete", {})).toEqual({ text: "turn stub" });
  expect(state.logs.at(-1)).toBe(
    `${COMMAND}: the context use was not read: a thrown value with no string form`,
  );
});

test("a hook's work throwing a value with no string form reaches no caller", async () => {
  const state = direct();
  state.statusError = Object.create(null);
  expect(await state.hook("turn.complete", {})).toEqual({ text: "turn stub" });
  expect(state.logs.at(-1)).toBe(`${COMMAND}: a thrown value with no string form`);
});
