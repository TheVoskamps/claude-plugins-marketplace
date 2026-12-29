# A decision is talked through, and kept where it takes effect

Status: accepted, 2026-12-29, in sdlc 0.130.0.

## Context

An sdlc skill used to put a decision to the human as a form. A script,
`sdlc-decision`, checked and stored each one as a numbered record of
problems, options and a recommendation, and printed the question. The
script demanded at least two options, so the agent made them up, and
they leaned toward whatever finished soonest.

The human picked one. Each question was settled apart from the others,
and a run built designs nobody had thought through as a whole. A
question about a decision got the decision rewritten and asked again,
in place of an answer.

## Decision

Claude and the human come to a decision by talking it through, and the
decision is kept where it takes effect. No script checks a question,
and nothing stores one.

### How a decision is made

The skill opens with the problem and the considerations. It may say
what it would do and why, and what that costs or drops, when it has an
answer it can defend. Then the two discuss: either can question, add a
consideration or change their mind, for as long as the human wants. The
human says when it is settled. Only then does the skill show what
changes, and nothing changes before the human's yes.

- A consideration is something true that bears on the decision, with
  where it comes from. It never says what to do. One of them always
  says what happens if nothing is done.
- The skill writes all of it in plain words, the source of a
  consideration included. It shows the exact evidence when the human
  asks for it. The output of a test is shown wherever the test is
  reported.
- The skill gives one view or none, never a set to pick from. When it
  has no answer it can defend, it says so.
- When the human asks something, the skill answers, and the turn ends
  on the answer. It does not put the decision again, and does not ask
  whether the decision is settled.
- Before it raises a design question, the skill searches the repository
  for how it already does the thing. What it finds is a consideration.

This assumes that no instruction a user loads makes Claude put a
decision as a set of options.

### Grooming settles a design as a whole

Grooming opens with the verdict and the list of every gap, and the list
gives no proposed answer to a design question. A restatement of a
prohibition, and what happens to a contradicted repository statement,
are design questions like any other.

Grooming talks its design questions through one at a time, and no
answer is final by itself: a later one can reopen it. When no question
is left, grooming shows the whole design as it will read, and says what
in it is new. The human and the skill go over it as one piece, and the
human's yes is to the whole.

After that yes, grooming writes the criteria and the files-affected
list from the agreed design, and rewrites the issue with the design,
the criteria and the list in one edit. `ready-rewrite-approval` decides
only whether the criteria and the list wait for a yes of their own. It
never skips the yes to the whole design.

A design question the readiness check finds after the rewrite is talked
through the same way, and the issue is rewritten again only on a new
yes to the whole design. A gap that changes nothing in the design, such
as a missing criterion, needs no new yes to the design.

When the human stops before the issue is rewritten with an agreed
design and its criteria, grooming offers to write the design as far as
it goes, with what is still open in it. Written so, the issue has no
acceptance and no files-affected section, and is not ready.

Grooming sets an issue ready only when the readiness check finds no gap
and the human has said yes to the whole design. An issue the check
finds ready at the start needs no yes, because nothing in it changes.

### During a run

During a run, the orchestrator and the human decide only about the run:
abandon it, or how it goes on within its spec. They talk it through as
above, except that when a run stops:

- the orchestrator quotes the evidence of what stopped it at once, and
  does not wait to be asked for it;
- it asks whether to abandon the PR or discuss it, and says what
  abandoning loses, in place of considerations and of what happens if
  nothing is done;
- it gives its view only when the human asks, and does not say that it
  has one or has none.

It acts on a direction only after the human's yes to its statement of
what it will do.

### Where a decision is kept

A decision is kept where it takes effect, with its why:

- a design, in the issue;
- why a run was abandoned, in the issue and on the PR, where
  `/github-prs:pr-abandon` puts it;
- a direction that changes the PR, in the PR's final section, with what
  stopped the run. When that section was already written, the close-out
  runs again and writes it anew.

A direction that changes nothing on the PR, such as to keep watching
it, is not kept. There is no other record.

### Every other question

A question that is a means to an end is a plain question in the skill's
own words. When the answer is one of a list of values, such as a
status, the question shows the list, and says what happens when the
human picks none, where the skill allows that.

A plan with an install shows the install command, the directory it runs
in, and whether any external version can move. Such a plan always
waits, and asks one question, which names the install. One yes covers
the plan and the install.

### The question comes last

When grooming or the orchestrator asks the human something, its turn
ends with the question, and the question ends with a question mark. A
turn that only answers the human has no question.

## Why

- **Why no options.** A menu has the human choose between an agent's
  ideas, and an agent's ideas favor what finishes soonest.
- **Why the skill may give its view.** Facts and a question alone leave
  the human to work the answer out alone.
- **Why the view says what it costs or drops.** The human would
  otherwise have to find that out.
- **Why always say what happens if nothing is done.** It is the answer
  an agent does not offer.
- **Why an answer ends the turn.** Asking after each answer whether
  that settles it hurries the human.
- **Why the gap list has no answers.** The human sees every question
  before any is discussed, and an answer beside each would settle it
  before that.
- **Why the whole design gets the yes.** Answers that are each right
  can still not fit together, and nobody sees that when each is settled
  by itself.
- **Why a design written early has no criteria.** Criteria come from an
  agreed design, and without them the readiness check never finds the
  issue ready.
- **Why no design decisions during a run.** Nobody reviews the design
  as a whole for them. A change to the spec means abandoning the run
  and going back to grooming.
- **Why the evidence at once on a stop.** The human cannot direct a
  run, such as one stopped on a rebase conflict, without seeing what
  stopped it.
- **Why no view unasked on a stop.** A run that proposes how to go on
  is designing inside the run.
- **Why no record.** It would say again what the issue or the PR
  already says.
- **Why the question comes last, with a question mark.** The human sees
  what is asked without searching for it, and a tool that passes only
  the questions on, such as a Slack relay, can recognize one by its
  question mark.

## Consequences

- `sdlc-decision` is gone, with everything only it used: options,
  recommendations, decision classes, standing rulings, the
  existing-pattern slot, and the config keys `decision-detail` and
  `decision-format`. The plugin no longer needs `yq`.
- Nothing reads the records stored so far, and nothing replaces the
  store of the questions put to the human and their answers.
- `sdlc-orchestrate-analysis` reports on no decision record. It still
  shows each wait on the human, with the question and the first line of
  the answer.
- No script checks how a question is worded or laid out. The rules for
  it are prose the skills follow.
- A grooming session stopped before the issue is rewritten with an
  agreed design and its criteria leaves at most a design written
  without criteria. The next session goes through the whole design
  again.
