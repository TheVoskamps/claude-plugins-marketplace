---
name: github-repo-view
description: "Report a GitHub repository's fields, such as its owner, name, default branch or visibility, read on that repository's own host. Defaults to the checkout's origin repository."
---

# GitHub Repo View

## Invocation

```text
/github-tools:github-repo-view [<repo>] --json <fields> [--jq <expr>]
```

- `<repo>` (optional): a repository in any form `github-ref repo`
  accepts. With none, the checkout's `origin` repository.
- `--json <fields>` (required) and `--jq <expr>` (optional): what they
  mean to `gh repo view`.

## Execution

Run the `github-repo-view` script, which this plugin puts on `PATH`,
with the arguments as given:

```bash
github-repo-view [<repo>] --json <fields> [--jq <expr>]
```

On exit 0, relay its stdout as it stands. On any other exit, relay its
stderr verbatim and stop.
