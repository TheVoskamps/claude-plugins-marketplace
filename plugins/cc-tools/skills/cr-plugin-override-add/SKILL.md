---
name: cr-plugin-override-add
description: Have cr load plugins from a pull request, an issue's pull request, a branch, a tag or a commit over the installed ones, asking before replacing an override that came from another source.
disable-model-invocation: true
allowed-tools: Bash(cr-plugin-override add:*)
---

# Add plugin overrides

```text
/cc-tools:cr-plugin-override-add <source>…
```

Run this with the sources in `$ARGUMENTS`, each in single quotes, and
print its output as it stands:

```bash
cr-plugin-override add '<source>'…
```

Act on its exit status:

- **0** — say that the next `cr` launch loads the overrides.
- **3** — two of the sources touch one plugin. Relay its stderr verbatim
  and stop.
- **4** — a plugin is already overridden from another source. Relay its
  stderr verbatim and ask the user whether to replace the override it
  names. On a yes, run the same command with `--replace` after `add`; on
  anything else, stop.
- **Any other** — relay its stderr verbatim and stop.
