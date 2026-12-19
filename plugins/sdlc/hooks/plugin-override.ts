// How a hook module of this plugin, loaded as a plugin override, finds another plugin of its
// marketplace. An override set is a folder of plugins, one subfolder per plugin, named by the
// plugin and holding `MARKER`, so an override's path names neither its marketplace nor its version.

/** The marketplace an override's plugins are published in. */
export const MARKETPLACE = "thevoskamps";
// Must match the marker cc-tools' `bin/cr-plugin-override` writes into each override's folder.
const MARKER = ".cr-plugin-override.yml";

/** Whether a file exists, as `$.fs.exists` answers it. */
type Exists = (path: string) => Promise<boolean>;
/** A directory's entries, as `$.fs.list` answers them. */
type List = (path: string) => Promise<readonly { name: string }[]>;

/** Whether the plugin in the directory `root` was loaded as an override. */
export function isOverride(root: string, exists: Exists): Promise<boolean> {
  return exists(`${root}/${MARKER}`);
}

/**
 * The directory of `plugin` in the override set the plugin in the directory `root` was loaded
 * from, or `undefined` when that plugin is no override or its set does not hold `plugin`.
 */
export async function overrideSibling(
  root: string,
  plugin: string,
  exists: Exists,
): Promise<string | undefined> {
  if (!(await isOverride(root, exists))) return undefined;
  const dir = `${setDir(root)}/${plugin}`;
  return (await isOverride(dir, exists)) ? dir : undefined;
}

/**
 * The directory of every plugin in the override set the plugin in the directory `root` was loaded
 * from, its own included, in name order, or none when that plugin is no override. A folder of the
 * set without the marker is no plugin. Rejects when the set cannot be listed.
 */
export async function overridePlugins(root: string, exists: Exists, list: List): Promise<string[]> {
  if (!(await isOverride(root, exists))) return [];
  const set = setDir(root);
  const dirs: string[] = [];
  for (const name of (await list(set)).map((entry) => entry.name).sort()) {
    const dir = `${set}/${name}`;
    if (await isOverride(dir, exists)) dirs.push(dir);
  }
  return dirs;
}

/** The override set's folder that holds the plugin directory `root`. */
function setDir(root: string): string {
  return root.slice(0, root.lastIndexOf("/"));
}
