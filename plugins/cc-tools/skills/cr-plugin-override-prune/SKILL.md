---
name: cr-plugin-override-prune
description: Clear this account's cr plugin overrides whose source is done with, and warn of the ones it keeps that need attention.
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
