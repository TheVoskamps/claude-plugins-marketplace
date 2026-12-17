---
name: cr-plugin-override-add
description: Add plugins to this account's cr plugin override set from pull requests, issues, branches, tags or commits, each plugin taken from the source's own tree, so the next cr launch, or /reload-plugins, loads it over the installed one.
disable-model-invocation: true
allowed-tools: Bash(cr-plugin-override add:*)
---

# Add plugin overrides

```text
/cc-tools:cr-plugin-override-add <source>…
```

Run this with the sources in `$ARGUMENTS`, each its own argument,
without asking first, and print its stdout as it stands:

```bash
cr-plugin-override add <source>…
```

## Exit 4: a plugin is overridden from another source

Relay its stderr verbatim, then ask the user whether to replace the
overrides it names. On a yes, rerun with `--replace` and handle that run
as this one; on anything else, stop.

```bash
cr-plugin-override add --replace <source>…
```

## Any other non-zero exit

Relay its stderr verbatim and stop. Exit 3 means two sources touch one
plugin; it gets no rerun.
