# A finding counts only when it comes up in use

Status: accepted, 2026-12-28, in sdlc 0.129.0. Amended 2026-12-31, in
sdlc 0.131.0: what the spec is, and which broken rules block a PR.

## Context

A review round tries to break a PR, and any change can be broken by a
setup nobody has. Every such counterexample used to be a finding. Each
one got a fix, and each fix added code for the next round to break, so a
review loop kept finding things and did not end.

A finding outside the issue's acceptance criteria was either fixed in
the PR under a config key or put to the human as a decision. Both put
work into a PR that its spec did not ask for.

## Decision

### When a finding counts

A finding that something goes wrong counts only when it comes up:

- in use, of what the issue describes, or of what main already does and
  the issue does not change; or
- in a case the issue names.

Whoever raises the finding shows that it does, the orchestrator
included, by naming the use and what goes wrong in it. A setup built to
make it go wrong shows only that it can.

A finding that does not count is dropped. Nobody rules on it, fixes it
or records the drop, and an agent that is handed one rejects it, saying
why it does not come up. What a review agent's own report says about it
stays there.

An unmet criterion, a change the spec does not ask for, and a broken
rule that one of the repo's checks enforces, the style check included,
need no use shown: the diff shows them.

A finding about any other rule in the repo's instructions is like every
other finding: it is dropped unless it shows what goes wrong in use, and
one that does is ruled by what goes wrong, not by the rule.

### One ruling per finding

The spec is the problem and the design of each issue the PR closes, and
every tenet that applies to them. Until a run is given the tenets of the
other levels, its agents apply the base tenets and any tenets the issue
itself states, and search for no others.

Main is broken when behavior on main that the spec does not ask to
change no longer works on the PR's head. Every finding that counts gets
its ruling from the first row that applies, whatever loop or stage it
comes from:

| A finding where | Ruling |
| --- | --- |
| The criteria pass and the problem is unsolved | Stop the run: a design flaw |
| The spec is unmet, whether or not a criterion names it | Fix |
| The PR does more than the spec asks | Fix: take it out |
| Main is broken, or the PR breaks a rule that one of the repo's checks enforces, the style check included | Fix |
| None of the above | It does not block |

Who finds the broken rule makes no difference.

A finding that does not block is fixed by no round. It is listed for the
human, with what the orchestrator would do about it, an issue of its own
included: in the run's summary, and in the final section of the PR.

A loop ends when a round leaves no finding the table says to fix. No
config key changes a ruling.

### Where the rules live

The rules for when a finding counts are one skill,
`sdlc:what-counts-as-a-finding`, loaded by every agent that looks for,
tests or fixes a finding. The table is the orchestrator's.

## Why

- **Why common usage.** Any change can be broken by a setup nobody has.
  Fixing those never ends, and each fix adds code for the next round to
  break.
- **Why whoever raises it shows it.** Showing that something can go
  wrong is not showing that it does.
- **Why the spec is the problem, the design and the tenets, and not the
  issue's body.** The body takes in the files-affected list, which is
  only a floor, and leaves out every tenet above the issue. The
  acceptance criteria are not named because they restate the design, and
  an unmet one still needs no use shown.
- **Why agents search for no other tenets.** Some would find them and
  others would not, and one PR would be judged by two specs.
- **Why only a rule that a check enforces.** Held to every rule in the
  repo's instructions, a PR is held to sentences that are not in its
  spec and never went through grooming. A rule that has to block a PR
  gets a check, or goes in the spec.
- **Why the style check is included.** It holds each changed file to a
  fixed set of rules, so there is an end to what it finds.
- **Why the agents have the rules, and not only the orchestrator.** A
  case nobody meets is cheapest to drop before anyone reproduces it, and
  a fixer has to know a broken main or a design flaw when it meets one.
- **Why the table is not in the skill.** A ruling is the orchestrator's.
- **Why the table asks first whether the PR needs the fix.** A
  suggestion nearly always needs something the spec does not say, and a
  PR that meets its spec and keeps main working is done.
- **Why the last row does not block.** Quality is the spec and main, and
  a finding outside both is not a defect of this PR.
- **Why an issue of its own.** A decision nobody reviewed does not go
  into a PR about something else.
- **Why it is listed in two places.** The summary is where the human
  sees it, and the PR is where it can still be found later.

## Consequences

- A review loop ends once the PR meets its spec and leaves main working,
  whatever else a round turned up.
- A real defect in a setup the issue does not name is not fixed by the
  run. It reaches the human as a listed finding, to be filed as an issue
  where it matters.
- The severity of a finding does not decide whether it is fixed: a Low
  that the table rules a fix is fixed, and a High that does not count is
  dropped.
- A PR that breaks a rule no check enforces, and goes wrong in no use,
  is not held up by it.
