---
name: cr-plugin-override-add
description: Override plugins in this account's cr launches with the versions a pull request, an issue's open pull request, a branch, a tag or a commit carries, loaded ahead of the installed ones.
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

On exit `4`, a plugin a source touches is already overridden from
another source, and stderr names each such plugin and both sources.
Relay stderr verbatim and ask whether to replace the named overrides. On
a yes, run the same command with `--replace` before the first source
and print its stdout; on anything else, stop.

On exit `3`, two of the sources touch the same plugin: relay stderr
verbatim and stop.

On any other non-zero exit, relay its stderr verbatim and stop.
