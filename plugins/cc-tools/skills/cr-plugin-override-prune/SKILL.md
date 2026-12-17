---
name: cr-plugin-override-prune
description: Clear this account's cr plugin overrides whose pull request is merged or closed, or whose branch, tag or commit is on the default branch, and warn of a pull request whose head moved on.
disable-model-invocation: true
allowed-tools: Bash(cr-plugin-override prune)
---

# Prune plugin overrides

```text
/cc-tools:cr-plugin-override-prune
```

No arguments. Run this without asking first, and print its stdout and
its stderr warnings as they stand:

```bash
cr-plugin-override prune
```

On a non-zero exit, relay its stderr verbatim and stop.
