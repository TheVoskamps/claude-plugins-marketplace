---
name: cr-plugin-override-clear
description: Remove the named plugin overrides cr loads, or every one when none is named.
disable-model-invocation: true
allowed-tools: Bash(cr-plugin-override clear:*)
---

# Clear plugin overrides

```text
/cc-tools:cr-plugin-override-clear [<plugin>…]
```

Run this with the names in `$ARGUMENTS`, none included, without asking
first, and print its stdout as it stands:

```bash
cr-plugin-override clear <plugin>…
```

On a non-zero exit, relay its stderr verbatim and stop.
