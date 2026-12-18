# claude-plugins-marketplace

A [Claude Code plugin marketplace](https://code.claude.com/docs/en/plugin-marketplaces)
for The Voskamps' Claude Code plugins.

## Published plugins

The marketplace currently ships these plugins (one entry each in
`.claude-plugin/marketplace.json`):

- **`issues`** — GitHub issue tracking verbs and repo/user config.
- **`issues-jira`** — optional Jira backend for the issue verbs.
- **`sdlc`** — issue grooming and end-to-end orchestration, with a
  theorem-based PR review pipeline and a report of where a run's time
  went.
- **`github-prs`** — GitHub pull-request operations, from opening,
  reading and diffing a PR through reviewing and commenting on it,
  editing its body, reporting whether it can merge, and linking it to
  the issues it closes — each a bundled script the skill runs.
  GitHub-only by design.
- **`github-setup`** — GitHub repo provisioning: identity, PR
  automation, security and protection posture, and the move from
  private to public.
- **`git-tools`** — git-side helpers for the issue-branch lifecycle
  and for reading a branch's range on `origin`, plus unit-test
  generation.
- **`cc-tools`** — Claude Code meta-skills: global rules, feature/bug
  watchlist status, what's-new-since-last-run — both filtered to the
  topics in your own config, which a suggester widens from this
  machine's Claude configuration on your yes; plus the `cr` session
  launcher, kept current at `~/.local/bin/cr` by a `SessionStart`
  hook, which runs Claude Code under a named account with `--as`, as
  that account's own GitHub user,
  merges per-user host, account, owner and repo settings layers
  under `~/.config/cc-tools/cr-settings/` with a repo's
  `.cc-tools/cr-settings.json` into one `--settings` file, and loads
  plugins taken from a pull request, branch, tag or commit ahead of the
  installed ones; and skills
  that list, add and remove an account directory's symlinks into
  `~/.claude`.
- **`gh-cc-id`** — GitHub identity for Claude Code: mint GitHub App
  installation tokens, by command or git credential helper, from a
  per-machine config keyed by repository, org or enterprise, and role;
  apply them to a session through `gh` and `git` shims and a
  session-environment command, with hooks that give a listed agent its
  role for the pull request its command names; and register the Apps
  and carry them through 1Password onto a machine.
- **`guardrails`** — compiled PreToolUse permission-gate hook: command
  classification and worktree/cross-repo path containment, three-tiered
  (deny-with-teaching, positive-grounds allow, enumerated hard asks)
  with the judgment middle deferred to the automode evaluator.
- **`claude-vm`** — run Claude Code inside an isolated Linux micro-VM
  on macOS with config-driven egress, mounts, guest environment
  variables, and repo isolation.
- **`show-loaded-rules`** — `InstructionsLoaded` hook that surfaces a
  one-line message for every CLAUDE.md / `.claude/rules/*.md` file
  loaded into context, so you can see which rules files are in play
  without running `--verbose`.
- **`show-loaded-skills`** — `UserPromptExpansion` and `PreToolUse`
  (matcher `Skill`) hooks that surface a one-line message every time a
  skill loads, whether typed as a command or invoked by the model.
- **`show-agent-calls`** — `PreToolUse` (matcher `Agent|Task`) hook
  that surfaces the agent type, parameters, and full prompt for every
  subagent spawn, without `--verbose`.
- **`writing-tools`** — writing and text-editing helpers, including
  masking inappropriate language character-for-character.
- **`auto-mode-tools`** — tune and personalize the Claude Code auto
  mode classifier config against this machine's facts.
- **`claude-harness-tools`** — instruments for seeing what the Claude
  Code harness sends to the API: launch a session through a local
  logging reverse proxy that writes every request and response to disk
  verbatim, so two sessions launched identically except for one setting
  can be compared.
- **`memory-tools`** — `PostToolUse` (matcher `Write|Edit`) hook that
  records every write into agent memory or auto memory as a YAML file
  under `${XDG_STATE_HOME:-~/.local/state}/memory-tools/`, filed by
  repository, plus a read-only skill that grades what was captured as
  delete, durable or no code home.
- **`github-tools`** — how a GitHub item is named: the `github-ref`
  executable parses and validates issue, pull-request and repository
  references against one grammar, and resolves a checkout's `origin`
  remote to its repository, `github-whoami` prints the human's name for
  a repository, and `github-repo-view`, with a skill of the same name,
  reports a repository's fields read on that repository's own host.

## Add this marketplace

In Claude Code:

```text
/plugin marketplace add TheVoskamps/claude-plugins-marketplace
```

Then browse and install plugins with:

```text
/plugin
```

Or install one directly by name:

```text
/plugin install <plugin-name>@thevoskamps
```

## Marketplace manifest

The marketplace is defined by `.claude-plugin/marketplace.json`. Each
published plugin is one entry in its `plugins` array. See the
[marketplace schema](https://code.claude.com/docs/en/plugin-marketplaces)
for the entry format.

## Contributing

This is a public repository. Contributions are welcome:

- **Fork** the repository and create a feature branch from the default
  branch.
- **Open a pull request** from your fork. PRs require a passing CI run,
  code-owner review (`@evoskamp`), and all review conversations
  resolved before they can merge.
- **File an issue** to report a bug or propose a change. Any logged-in
  GitHub user can open and comment on issues.

Outside contributors have read access: you can fork, open PRs from your
fork, and file/comment on issues. Push access, merging, and issue
triage are reserved for maintainers.
