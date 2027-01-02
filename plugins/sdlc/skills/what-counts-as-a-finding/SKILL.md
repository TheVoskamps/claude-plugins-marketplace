---
name: what-counts-as-a-finding
description: What the spec of a PR is, when a finding that something goes wrong counts, who shows that it does and what happens to one that does not, which findings need no use shown, when a PR breaks main, when a decision an issue leaves open counts and what is done with one that does not, and the signs of a design flaw. Preloaded into the sdlc agents that look for, test or fix findings via their skills frontmatter, and invoked by name from the sdlc skills that rule on findings or grade an issue; not invoked from the user's slash menu.
user-invocable: false
---

# What Counts as a Finding

The **spec** is the problem and the design of each issue the PR closes,
and every tenet that applies to them. Until a run is given the tenets of
the other levels, its agents apply the base tenets and any tenets the
issue itself states, and search for no others.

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
a change the spec does not ask for, and a broken rule that one of the
repo's checks enforces, the style check included, need no use shown: the
diff shows them.

A finding about any other rule in the repo's instructions is like every
other finding: it is dropped unless it shows what goes wrong in use, and
one that does is ruled by what goes wrong, not by the rule.

## Main is broken

Main is broken when behavior on main that the spec does not ask to change
no longer works on the PR's head.

## When an open decision counts

A decision the issue leaves open counts only when the possible answers
differ in what the human gets, and neither the issue nor main settles
it. What the human gets is what they see, do or can rely on once the
change has landed.

Two things always count:

- two sentences that contradict each other, whether both are in the
  issue, or one is in the repo's instructions and the issue does not say
  what happens to it. An instruction that a test shows to be false is the
  exception: the test has settled it;
- a fix that would add a state, a mode, a config key, a file format or a
  rule the spec does not state: that adds to the design, and what it
  adds was never reviewed.

A developer or fixer stops on an open decision only when it counts. For
any other, it picks the simplest way that gives the human the same
result, and goes on.

## Recognizing a design flaw

Each of these is a sign of a design flaw:

- the change or a fix turns on an open decision that counts;
- two criteria cannot both hold;
- a finding class comes back after it was fixed.

A **finding class** is the findings the reviewer files under one theorem.
For a style finding it is the same rule broken at the same place in the
same file. Two fixes that edit the same file do not make a class.

An agent whose fix shows a sign does not guess the decision: it stops on
that fix, and reports it with the sign it saw.
