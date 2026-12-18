---
name: cr-plugin-override-prune
description: Prune cr plugin overrides, by running `cr-plugin-override prune`.
disable-model-invocation: true
allowed-tools: Bash(cr-plugin-override prune)
---

# Prune plugin overrides

```text
/cc-tools:cr-plugin-override-prune
```

No arguments. Run this without asking first, and print its stdout and
its stderr as they stand:

```bash
cr-plugin-override prune
```

On a non-zero exit, relay its stderr verbatim and stop.
