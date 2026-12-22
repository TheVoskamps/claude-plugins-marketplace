# `/issue-*` shared reference (`skills/lib/issue.md`)

This file holds what the `/issue-*` verbs share that is not code: how
a GitHub repository and an issue reference are written, and the schema
of the `github-project:` block in `.issues/repo-config.md`.

Every verb is a script in this plugin's `bin/`, named after the verb,
and every script sources `bin/lib/issues-common.sh`. That code is the
only statement of the GitHub calls: the repo-config read, node-ID and
field/option ID resolution, the GraphQL documents, the post-write
re-reads, and the error wording. A verb's `SKILL.md` says when to run
its script, with which arguments, and what the output means.

## Repositories and issue references

A verb argument that names a GitHub repository takes any repository
reference `github-ref repo` parses, and one that names an existing
issue — every verb's issue operand, and `/issue-create --parent` — any
issue reference `github-ref item --type issue` parses, `N` carrying
the repo-config's `issue-link-prefix` included. `github-ref` is the
github-tools plugin's, and holds the forms and the rules each part of
a reference is checked against; a reference it refuses is a usage
error. A form that leaves out its repository, owner or host takes it
from the current repository — the one the checkout's `origin` remote
names. Outside a git checkout, or with no `origin`, there is no
current repository: `repo` and `repo#N` are usage errors, and
`owner/repo` goes to `gh`'s default host.

The verbs take issues only. An operand that names a pull request — a
`https://host/owner/repo/pull/N` URL before any call, a number once it
is read — aborts with exit 1, naming it as a pull request.

A verb acts on an operand in its own repository, on its own host, and
only that repository's repo-config governs it. A run reads the current
repository's repo-config only when it acts there: an operand in the
current repository, or `/issue-create`, `/issue-field-options` and,
without `--project` or a URL, `/issue-list` with no `<repo>`. A
checkout whose repo-config is invalid, or that has none, stops a verb
on its own issues and not on another repository's. `/issue-list` with
`--project` or a URL lists the board those name, so no repo-config
governs it: the local file is read unvalidated for its
`issue-link-prefix` alone, and an invalid or missing local repo-config
does not stop it. For an operand in another repository, the
repo-config that governs it is that repository's
`.issues/repo-config.md`, read from its default branch:

- a repo-config there that fails the read aborts the verb before it
  reads or writes the issue, with the canonical wording — an `issues:`
  value other than `GitHub`, or an unsupported schema-version, among
  them;
- a verb that reads a project-board slot or the issue-types map reads
  that repository's `github-project:` block. Where the repository has
  no repo-config, or no such block, a setter aborts naming the
  repository, and `/issue-view` prints no slot rows;
- with no repo-config there, every other verb proceeds.

A printed issue reference takes the shortest form that names the
issue back: `#N` in the current repository, `repo#N` under its owner
on its host, `owner/repo#N` on its host, and `host/owner/repo#N` on
another host. A `repo` spelled exactly as the current repo-config's
`issue-link-prefix` takes `owner/repo#N` under its owner too, so no
printed reference opens with the prefix followed by `#`.

## Repo-config parsing

Every `/issue-*` verb reads a repo-config —
`<repo-root>/.issues/repo-config.md`, or another repository's —
following the read contract in `skills/lib/repo-config.md`, and
requires **schema-version 6**. The scripts do so in
`issues-common.sh`.

The read resolves **two sections**:

1. **Front-matter** — the canonical keys: `source-control`, `issues`,
   `issue-link-prefix`, `default-issue-source-branch`,
   `default-pr-target-branch`, `issue-branch-naming-prefix`. Used for
   the tracker check and issue-link formatting.
2. **`github-project:` block in the body** — optional. Parsed as YAML.
   When present, supplies the project ID, per-slot field configuration,
   and issue type IDs for the current repo. Schema:

   ```yaml
   github-project:
     project-id: PVT_kwDO...   # ProjectV2 node ID
     fields:
       status:
         kind: single-select
         id: PVTSSF_lADO...    # single-select field ID
         default: Todo
         options:
           Backlog:     <option-id>
           Todo:        <option-id>
           In Progress: <option-id>
           In review:   <option-id>
           Done:        <option-id>
       priority:
         kind: number
         id: PVTF_lADO...      # number-field ID
         default: 3
         min: 1
         max: 9
       size:
         kind: label
         namespace: "size:"
         default: M
         options: [XS, S, M, L, XL]
     issue-types:
       default: Feature
       Bug:     IT_kwDO...
       Feature: IT_kwDO...
       Goal:    IT_kwDO...
       Problem: IT_kwDO...
   ```

   The IDs shown are illustrative. Per-repo IDs are populated by
   `/repo-config` (which discovers them with the `issues-discover`
   script) and are stable for the life of the project board.

### Field kinds (`fields.<slot>.kind`)

Each populated slot under `fields:` carries a `kind:` discriminator
that tells the verb how to read and write it. There is **no implicit
default `kind:`** — every populated slot declares its kind. There is
**no backwards-compat shim** for the old `type: number` /
`type: single-select` shape; a repo on the old shape is invalid and
must be regenerated by re-running `/repo-config`.

The schema does not enumerate the allowed slot names. The
conceptually-standard slots today are `status`, `priority`, and
`size`, but verbs read whatever slot they're looking for and dispatch
on its `kind:`. A new verb that wants e.g. an `effort` slot just
declares one in repo-config under any of the kinds below.

The kinds:

- **`kind: number`** — a number-typed project field. `min` and `max`
  bound the accepted range; out-of-range values abort the verb
  cleanly (e.g. `/issue-set-priority N 10` aborts when `max: 9`)
  rather than writing nonsense to the board.

  ```yaml
  fields:
    priority:
      kind: number
      id: PVTF_...
      default: 3
      min: 1
      max: 9
  ```

- **`kind: single-select`** — a single-select project field with an
  `options:` map from canonical option name to option ID. Same shape
  `fields.status` uses, applied uniformly to any slot:

  ```yaml
  fields:
    priority:
      kind: single-select
      id: PVTSSF_...
      default: P1
      options:
        P0: <option-id>
        P1: <option-id>
        P2: <option-id>
  ```

- **`kind: label`** — a label **namespace**, not a project field at
  all. The verb manages the slot by adding/removing labels via
  `gh issue edit --add-label/--remove-label`. Concrete labels are
  formed as `<namespace><option>`, e.g. `size:XS`, `size:S`, etc.
  `options:` is a flat list (not a map) because labels carry no
  per-option ID — the label name is its own identifier.

  ```yaml
  fields:
    size:
      kind: label
      namespace: "size:"
      default: M
      options: [XS, S, M, L, XL]
  ```

  A slot owns only the labels its `options` form. Setting it adds
  the requested one and removes the slot's others, so at most one is
  ever set; a namespace label outside `options` (`size:XXL` above) is
  left alone.

- **`kind: skip`** — the slot is explicitly declared as unused: the
  repo does not track it. No other keys are allowed:

  ```yaml
  fields:
    priority:
      kind: skip
  ```

  A slot **absent** from `fields:` means exactly what `kind: skip`
  means. The two spellings are equivalent by design — `kind: skip`
  makes "we deliberately don't track this here" visible, and omission
  serves a repo whose author never thought about the slot — so a
  config may use either, and there is no third "missing slot" form.

- **`kind: issue-field`** — a **native GitHub Issue Field** (the
  preview feature that attaches ProjectV2-style fields directly to an
  issue, independent of any project board). Unlike `kind: number` and
  `kind: single-select` — which read/write a *project item's* field
  value and therefore require the issue to be on the configured board —
  an `issue-field` slot reads and writes the value **on the issue
  itself**, so it works regardless of board membership. That
  board-independence is the selling point of this kind.

  The kind ships the **single-select** native-field shape only.
  GitHub's two single-select native fields back two slots: `Priority`
  (`dataType: SINGLE_SELECT`, the `priority` slot, introduced by `#29`)
  and `Effort` (`dataType: SINGLE_SELECT`, options `High` / `Medium` /
  `Low`, the `size` slot, added by `#32`). The kind is fully parametric
  on `field-id` / `field-name` / `options`, so any slot can be backed
  by any single-select native field with no verb changes — the `size`
  slot reads and writes identically to `priority`, just against a
  different field id and option set. The slot carries
  `data-type: single-select`, the native field's node `id` under
  `field-id:`, the human-readable field name under `field-name:` (used
  for display and error messages), and an `options:` map from canonical
  option name to the option's node `id` — the same name→id map shape
  `kind: single-select` uses, except the IDs are native-field option
  IDs (`IFSSO_...`), not project single-select option IDs:

  ```yaml
  fields:
    priority:
      kind: issue-field
      data-type: single-select
      field-id: IFSS_...        # native issue-field node ID
      field-name: Priority      # for display / error messages
      default: Medium
      options:
        Urgent: IFSSO_...
        High:   IFSSO_...
        Medium: IFSSO_...
        Low:    IFSSO_...
    size:                       # backed by the native Effort field (#32)
      kind: issue-field
      data-type: single-select
      field-id: IFSS_...        # the Effort field's node ID
      field-name: Effort        # for display / error messages
      default: Medium
      options:                  # the Effort field's own — not t-shirt
        High:   IFSSO_...
        Medium: IFSSO_...
        Low:    IFSSO_...
  ```

  Scoping note: at the time `#29` was scoped, the `IssueFieldCommon`
  interface exposed no node `id`, so native fields were addressable
  only by `name`. Re-introspection against the live schema
  found the concrete `IssueFieldSingleSelect` object type
  **does** expose a stable node `id`, and `setIssueFieldValue`'s input
  (`IssueFieldCreateOrUpdateInput`) addresses the field by that node
  ID, not by name. The slot therefore stores `field-id:` as the
  authoritative identifier and keeps `field-name:` only for display.
  `#32` added the `Effort` single-select native field as the `size`
  slot's backing, reusing this same machinery unchanged. The remaining
  native fields (`Start date`, `Target date`) and the `DATE` / `NUMBER`
  / `TEXT` / `MULTI_SELECT` data-types are still **out of scope**; a
  future slot that needs them extends `data-type:` and the per-type
  value shape accordingly.

### Locating the `github-project:` block

Scan the body (everything after the closing front-matter `---`) for a
line that starts with `github-project:` at column 0. The block runs
until the next column-0 non-blank line (a new top-level key) or EOF.
Parse the indented YAML beneath it.

The block is optional. A repo without a Project V2 board omits it
entirely, and then configures no project, no `issue-types:` map and no
slot: every slot reads as unconfigured, as if declared `kind: skip`.
