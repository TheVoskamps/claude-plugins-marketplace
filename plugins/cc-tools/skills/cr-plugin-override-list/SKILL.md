---
name: cr-plugin-override-list
description: List this account's cr plugin overrides, one line each with the plugin, the source it came from, the source's kind, its repository and the commit.
allowed-tools: Bash(cr-plugin-override list)
---

# List plugin overrides

```text
/cc-tools:cr-plugin-override-list
```

No arguments. Run this and print its stdout as it stands, or say that
the account has no plugin overrides when it prints nothing:

```bash
cr-plugin-override list
```

On a non-zero exit, relay its stderr verbatim and stop.
