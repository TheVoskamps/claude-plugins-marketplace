// Reads the sdlc config tiers for a hook, which has no brief to receive a value from. It checks
// only what `skills/lib/sdlc-config.md` says a hook checks: that a tier can be read, its
// `schema-version`, and the lines of the keys the hook names.

// `SCHEMA_PIN` must match the pin the "Reading" section of `skills/lib/sdlc-config.md` states.
const SCHEMA_PIN = 1;
const SCHEMA_LINE = /^(["']?)schema-version\1:(?:\s+(.*))?$/;

/**
 * A config key as a hook reads it: a line of it is valid only as `<name>: <value>`, with a value
 * `pattern` matches whole. `form` words that value in an error, and `refuse` gives the error for a
 * value `pattern` admits and the key does not allow, or `undefined` for one it allows.
 */
export type Key = {
  name: string;
  pattern: string;
  form: string;
  refuse?: (value: string) => string | undefined;
};

// The key and its default must match the key table in `skills/lib/sdlc-config.md`.
/** The key that gives every session and every agent the base tenets, `on` when no tier sets it. */
export const TENETS_KEY: Key = {
  name: "base-tenets-in-every-session",
  pattern: "on|off",
  form: "on|off",
};
/** The value of `TENETS_KEY` when no tier sets it. */
export const DEFAULT_TENETS = "on";

/** The host modules reading the tiers takes. */
type Mods = {
  env: { get: (name: string) => Promise<string | undefined> };
  session: { root: () => Promise<string> };
  fs: {
    read: (path: string) => Promise<string>;
    stat: (path: string) => Promise<unknown>;
  };
};

/**
 * Resolves `keys` over the sdlc config tiers, highest tier winning: `values` holds each key a tier
 * sets, by name. A tier whose read reports that it does not exist contributes nothing. A tier whose
 * read fails for any other reason, or that `parseTier` finds an error in, adds each error to
 * `errors` with the tier's path, and the caller uses no value at all when there is one. A search for
 * the repo root that fails leaves no path to read the repo's tiers at, so it is the one error, with
 * the directory the search began at. Outside any working tree, the repo's tiers are read at the
 * session's start directory. Rejects when an environment variable or the session's start directory
 * cannot be read.
 *
 * The read alone decides whether a tier exists, because `$.fs.exists` also resolves to false for a
 * file in a directory that cannot be searched and for a symlink loop.
 */
export async function readTiers(
  $: Mods,
  keys: readonly Key[],
): Promise<{ values: Map<string, string>; errors: string[] }> {
  const home = (await $.env.get("HOME")) ?? "";
  const xdg = await $.env.get("XDG_CONFIG_HOME");
  const configHome = xdg !== undefined && xdg !== "" ? xdg : `${home}/.config`;
  const start = await $.session.root();
  let root: string;
  try {
    root = (await repoRoot($, start)) ?? start;
  } catch (err) {
    return { values: new Map(), errors: [`${start}: no repo root found: ${errorText(err)}`] };
  }
  const tiers = [
    `${configHome}/sdlc/user-config.yml`,
    `${root}/.sdlc/repo-config.yml`,
    `${root}/.sdlc/user-config.yml`,
  ];
  const values = new Map<string, string>();
  const errors: string[] = [];
  for (const path of tiers) {
    let text: string;
    try {
      text = await $.fs.read(path);
    } catch (err) {
      if (!isMissing(err)) errors.push(`${path}: ${errorText(err)}`);
      continue;
    }
    const tier = parseTier(text, keys);
    errors.push(...tier.errors.map((error) => `${path}: ${error}`));
    for (const [name, value] of tier.values) values.set(name, value);
  }
  return { values, errors };
}

/**
 * The root of the working tree that holds the directory `start`: the nearest directory, from
 * `start` up, with a `.git` entry, which is a directory in a clone and a file in a linked worktree.
 * Outside any working tree it is `undefined`. Rejects when a directory cannot be checked, which
 * `$.fs.stat` reports and `$.fs.exists` does not.
 */
export async function repoRoot($: Pick<Mods, "fs">, start: string): Promise<string | undefined> {
  for (let dir = start; ; dir = dir.slice(0, dir.lastIndexOf("/"))) {
    try {
      await $.fs.stat(`${dir}/.git`);
      return dir;
    } catch (err) {
      if (!isMissing(err)) throw err;
    }
    if (!dir.includes("/")) return undefined;
  }
}

/**
 * Whether `err` is what a `$.fs` call on a path that does not exist rejects with. The error carries
 * the system's code only as the end of its message, after the path.
 */
function isMissing(err: unknown): boolean {
  return errorText(err).endsWith(": ENOENT");
}

/**
 * Reads `schema-version` off its own top-level line and each of `keys` off its lines, as
 * `skills/lib/sdlc-config.md` → "The keys" and "Reading" state, and validates them. Every line that
 * contains a key's name, a comment included, is a line of that key, valid only in the form `Key`
 * gives and only once; the first error of each key is reported. Of every other line only
 * `schema-version`'s is read, so the rest of the file's YAML is left to the orchestrator.
 */
function parseTier(
  text: string,
  keys: readonly Key[],
): { values: Map<string, string>; errors: string[] } {
  let schema: string | undefined;
  const values = new Map<string, string>();
  const keyErrors = new Map<string, string>();
  for (const raw of text.split("\n")) {
    const line = raw.replace(/\r$/, "");
    const named = keys.filter((key) => line.includes(key.name));
    for (const key of named) {
      if (keyErrors.has(key.name)) continue;
      const value = new RegExp(`^${key.name}: (${key.pattern})$`).exec(line)?.[1];
      const error =
        value === undefined
          ? `\`${line}\` is not a \`${key.name}: ${key.form}\` line`
          : values.has(key.name)
            ? `\`${key.name}\` is set more than once`
            : key.refuse?.(value);
      if (error !== undefined) keyErrors.set(key.name, error);
      else if (value !== undefined) values.set(key.name, value);
    }
    if (named.length > 0) continue;
    const schemaMatch = SCHEMA_LINE.exec(line);
    if (schemaMatch !== null) schema = (schemaMatch[2] ?? "").replace(/\s+#.*$/, "").trim();
  }
  const schemaError = schemaProblem(schema);
  return {
    values,
    errors: [...(schemaError === undefined ? [] : [schemaError]), ...keyErrors.values()],
  };
}

/** What is wrong with a tier's `schema-version`, or `undefined` for one at or above the pin. */
function schemaProblem(schema: string | undefined): string | undefined {
  if (schema === undefined) return "`schema-version` is absent";
  if (!/^\d+$/.test(schema)) return `\`schema-version\` is \`${schema}\`, not an integer`;
  if (Number(schema) < SCHEMA_PIN) {
    return `\`schema-version\` is ${schema}, lower than the pin ${SCHEMA_PIN}`;
  }
  return undefined;
}

/** An `Error`'s message, or any other thrown value as a string. */
export function errorText(err: unknown): string {
  return err instanceof Error ? err.message : String(err);
}
