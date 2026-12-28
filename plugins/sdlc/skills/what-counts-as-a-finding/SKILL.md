---
name: what-counts-as-a-finding
description: When a finding that something goes wrong counts, who shows that it does and what happens to one that does not, when a PR breaks main, and the signs that a fix needs a decision the spec does not make. Preloaded into the sdlc agents that look for, test or fix findings via their skills frontmatter, and invoked by name from the sdlc skill that rules on them; not invoked from the user's slash menu.
user-invocable: false
---

# What Counts as a Finding

The **spec** is the body of each issue the PR closes.

## A finding counts when it comes up in use

A finding that something goes wrong counts only when it comes up:

- in use, of what the issue describes, or of what main already does and
  the issue does not change; or
- in a case the issue names.

Whoever raises the finding shows that it does: name the use, and what
goes wrong in it. A setup built to make it go wrong shows only that it
can.

A finding that does not count is dropped: raise none, and reject one you
are handed, saying why it does not come up, rather than fixing it.

This bar is for a finding that something goes wrong. An unmet criterion,
a change the spec does not ask for, and text that breaks a rule the repo
holds its files to need no use shown: the diff shows them.

## Main is broken

Main is broken when behavior on main that the spec does not ask to change
no longer works on the PR's head.

## Recognizing a design flaw

Each of these shows that a fix needs a decision the spec does not make:

- the fix would add a state, a mode, a config key, a file format or a
  rule the spec does not state;
- a developer or fixer stops on a decision the issue does not answer;
- two criteria cannot both hold;
- a finding class comes back after it was fixed.

A **finding class** is the findings the reviewer files under one theorem.
For a style finding it is the same rule broken at the same place in the
same file. Two fixes that edit the same file do not make a class.

An agent whose fix would need such a decision does not guess it: it stops
on that fix, and reports it with the sign it saw.
