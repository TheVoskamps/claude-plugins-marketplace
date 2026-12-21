---
name: cr-plugin-override-list
description: List the plugin overrides cr loads, with the source, kind, repository and commit of each.
disable-model-invocation: true
allowed-tools: Bash(cr-plugin-override list)
---

# List plugin overrides

```text
/cc-tools:cr-plugin-override-list
```

Run this and print its stdout as it stands, or say that there are no
overrides when it prints nothing:

```bash
cr-plugin-override list
```

On a non-zero exit, relay its stderr verbatim and stop.
