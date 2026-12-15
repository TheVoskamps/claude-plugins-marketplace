---
name: cr-plugin-override-clear
description: Remove the named plugins from this account's cr plugin override set, or every override when none is named, leaving each plugin's Claude Code data folder alone.
disable-model-invocation: true
allowed-tools: Bash(cr-plugin-override clear:*), Bash(cr-plugin-override clear)
---

# Clear plugin overrides

```text
/cc-tools:cr-plugin-override-clear [<name>…]
```

Run this with the plugin names in `$ARGUMENTS`, each its own argument,
or none, without asking first, and print its stdout as it stands:

```bash
cr-plugin-override clear [<name>…]
```

On a non-zero exit, relay its stderr verbatim and stop.
