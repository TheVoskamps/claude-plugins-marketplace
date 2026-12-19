---
name: cr-plugin-override-prune
description: Clear the plugin overrides whose pull request is merged or closed, or whose branch, tag or commit is on the default branch, and warn about the stale ones.
disable-model-invocation: true
allowed-tools: Bash(cr-plugin-override prune)
---

# Prune plugin overrides

```text
/cc-tools:cr-plugin-override-prune
```

Run this without asking first, and print its stdout and its stderr, which
holds the warnings, as they stand. Say that nothing was cleared when it
prints nothing:

```bash
cr-plugin-override prune
```

On a non-zero exit, relay its stderr verbatim and stop.
