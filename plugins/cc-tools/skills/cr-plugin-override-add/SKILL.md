---
name: cr-plugin-override-add
description: Add cr plugin overrides from the given sources, by running `cr-plugin-override add`.
disable-model-invocation: true
allowed-tools: Bash(cr-plugin-override add:*)
---

# Add plugin overrides

```text
/cc-tools:cr-plugin-override-add <source>…
```

Run this with the sources in `$ARGUMENTS`, each in single quotes, since
an unquoted `#N` starts a shell comment, without asking first, and print
its stdout as it stands:

```bash
cr-plugin-override add '<source>'…
```

On exit `4`, relay stderr verbatim and ask whether to replace the
overrides it names. On a yes, run the same command with `--replace`
before the first source and print its stdout; on anything else, stop.

On any other non-zero exit, relay its stderr verbatim and stop.
