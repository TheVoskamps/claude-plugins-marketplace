# A run stops on a design flaw and asks: abandon or discuss

Status: accepted, 2026-12-28, in sdlc 0.129.0. Amended 2026-12-31, in
sdlc 0.131.0: what the spec is, and which open decisions stop a run.
Amended 2027-01-01, in sdlc 0.132.0: an instruction that a test shows to
be false does not stop a run.

## Context

A run of `/sdlc:orchestrate` used to design on the fly. A finding that
exposed a gap or a flaw in an issue's design went to the human as a
decision with a recommended option. The answer went into a fixer brief,
and the issue's body was edited to match. The next round then reviewed
against the edited issue and found the edges of the new mechanism.

A loop ended only when a review found nothing, so a loop often did not
end. A run that could not finish left a draft PR behind, and that PR
kept its issue from being run again.

The tenet the decision rests on: a blocked issue costs more than a lost
branch.

## Decision

A run builds to the spec and never changes it. The spec is the problem
and the design of each issue the PR closes, and every tenet that applies
to them. When a run cannot land its PR as the spec stands, it stops, and
the human chooses between abandoning the PR and discussing it.

### What stops a run

- A design flaw: a fix that turns on an open decision that counts, or
  needs an edit to the spec. So is a PR whose criteria pass while the
  problem stays unsolved.
- A rebase conflict the fixer cannot resolve.
- A review loop at its round cap with a finding still to fix.
- Any failure that leaves the PR open and unlanded once the remedies the
  run has are used up.
- The human choosing to stop waiting for a ready PR to merge.

Each of these is a sign of a design flaw:

- the change or a fix turns on an open decision that counts;
- two criteria cannot both hold;
- a finding class comes back after it was fixed.

A finding class is the findings the review files under one theorem. For
a style finding it is the same rule broken at the same place in the same
file.

### When an open decision counts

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
  rule the spec does not state.

The exception covers only a statement that reads as a capability claim,
one about what a tool can or cannot do. A developer or fixer runs a test
of such a statement. When the test shows it false, the agent deletes the
claim and every restatement of it in code and instruction Markdown,
reports the test and its output, and goes on. Documentation that repeats
the claim goes to `docs-writer`, which repairs it on the same PR. On a
policy claim, a choice the repo made, and on a capability claim that the
test does not show false or that cannot be tested, the agent stops.

Grooming and a run use the same test. The readiness check reports an
open decision as a gap only when it counts. A developer or fixer stops
on one only when it counts, and for any other picks the simplest way
that gives the human the same result, and goes on.

When an agent stops on a decision that does not count, the orchestrator
handles it as it handles a stop on something the issue already answers:
a fresh agent gets a ruling in its brief. In place of the sentence that
answers it, the ruling says that the decision does not count, and to
pick the simplest way that gives the human the same result. A second
stop on the same thing stops the run.

### What the human is asked

The orchestrator reports what stopped the run, with the evidence, and
puts one decision: abandon the PR, or discuss it. The decision carries
no recommendation and no reason for one, and the orchestrator offers no
design and no resolution of its own unless the human asks what it
thinks.

A discussion changes nothing. When the human gives a direction, the
orchestrator states back what it will do and acts only on the human's
yes to that statement. A direction never changes the problem, the tenets
or the design of an issue: when one of those has to change, the PR is
abandoned and the issue is groomed again.

### What abandoning does

The PR is closed and its branches deleted. Its issues go back to Backlog
with no assignee, each carrying the reason in an `## Abandoned` section.
The readiness check reports that section as a gap, and grooming puts the
reason to the human before anything else. The issue can run again once
it is groomed.

### What goes with it

- Nobody edits an issue's body during a run.
- Whatever stops one issue of a batch stops the whole batch. No issue is
  dropped from a batch to deliver the rest.
- An agent that stops on a decision or a failure before its PR is open
  pushes what it has and opens the draft PR first, with an empty commit
  when it has none. When an agent's report names no pull request, the
  orchestrator opens it from the agent's branch.
- A round cap counts every round of its loop on the PR, a loop that was
  opened again included.

## Why

- **Why stop, and not ask a design question.** A run that puts a design
  question with options of its own is designing inside the run. The
  answer is a decision nobody reviewed, and the next round reviews the
  mechanism it added.
- **Why the spec is frozen.** A changed spec needs its review again, and
  its criteria, the theorems and the code already written may no longer
  hold.
- **Why only a decision that counts stops a run.** A developer always
  decides something, so a run that stops on every open decision stops on
  trifles, and a check that asks for every decision beforehand finds one
  every time it runs. A stop on a choice the human would never notice
  costs them more than the choice. When the ways differ in what the
  human gets, it is the human's to decide, and a run is no place to ask.
- **Why the same test in grooming and in a run.** Otherwise a run stops
  on a decision that grooming rightly let pass.
- **Why a contradicted instruction counts.** When both sentences stay,
  later sessions follow either one, and which of them holds is something
  the human relies on.
- **Why a run goes on past an instruction a test shows false.** The test
  has settled it. A stop costs the whole run, and gives the human
  nothing to decide.
- **Why the false claim is deleted.** Left in place, it misleads the
  next session that reads it.
- **Why only a capability claim.** A choice the repo made cannot be
  tested, and whether it still holds is the human's to say.
- **Why a fix that adds to the design counts.** What it adds was never
  reviewed.
- **Why the orchestrator does not pick the way itself.** The agent has
  the code in front of it.
- **Why a class that comes back is a flaw.** The fix did not end it, so
  the spec leaves something open. Another fix fills that in with a
  guess, and a fix for the whole class makes more guesses at once.
- **Why a style finding too.** The style-fix loop has no cap, and a
  style fix that does not hold means two rules clash or the rule does
  not fit the text.
- **Why a decision at all.** Abandoning discards undelivered work, and
  that needs the human's yes.
- **Why no recommendation.** Whatever stopped the run, the spec and main
  leave the way on open. A resolution the orchestrator offers is a
  guess, and for a conflict the fixer could not resolve it is a guess at
  what the fixer already failed at.
- **Why state a direction back.** A reply read as direction and acted on
  is the orchestrator designing from its own interpretation.
- **Why abandon, and not leave a draft.** A draft PR that no run can
  pick back up blocks its issue.
- **Why abandon is offered on a rebase conflict.** Main changed after
  the PR was built against it, and may have removed what the PR was
  changing.
- **Why a round cap asks.** The cap guards cost, and how much more to
  spend is something the spec and main leave open. No config key holds
  the number of further rounds, because the human is answering anyway.
- **Why Backlog, and not Ready.** The issue was groomed, and its run
  still failed. In Ready it could be run again as it was.
- **Why the section is a gap, and not a refusal.** A refusal ends
  grooming, and grooming is where the reason is dealt with.
- **Why the PR is opened before the stop.** Every stop with work to lose
  then has a PR to abandon or to go on with, so each is done one way.
- **Why the whole batch stops.** Dropping one issue is a second way to
  stop, and it leaves that issue In Progress, named by a branch still in
  use. Cutting one out later fails too: fix rounds answer findings
  across issues in one commit, and choosing which commits to keep is an
  open decision that counts.

## Consequences

- No run ends with a draft PR left waiting on a design answer.
- Abandoning costs the branch. Any later run starts the work over, on
  the groomed spec.
- A run puts no design question to the human.
- The config keys that settled a class of run-time decision in advance,
  `outside-criteria-finding` and `recurring-finding-class`, are gone: no
  run raises those decisions.
