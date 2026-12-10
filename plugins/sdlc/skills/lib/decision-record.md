# Putting a decision to the human (`skills/lib/decision-record.md`)

This file is the single statement of **how** an sdlc skill puts a
decision to the human through `bin/sdlc-decision`. The record it checks
is what makes a reply mappable to the problem it answers, and what lets
a later run count how the human rules each class. A decision
is any question that asks the human to choose. Which prompts a skill
keeps out of this route, and what it keys its records on, are the
skill's own.

## Write one record for the turn

The record is a YAML file in the session scratchpad, holding every
problem the turn raises, in the shape `bin/sdlc-decision`'s header
defines. How many problems a turn raises is the asking skill's: one
that raises one topic per turn puts that one problem on the record and
keeps the rest for later turns. Each problem names its class from the
script's `CLASSES` constant, `unclassified` when none fits, and its
evidence is what you ran or read.

A `file:` evidence names a file on disk where `ask` runs, which it
reads to check the quote. Text no such file holds — an issue's body, a
PR's comment, a line on a branch the working tree does not have checked
out — is a `command:` evidence instead: the command that printed it,
such as `issue-view <N>` or `git show <branch>:<path>`, and the lines
it printed that the option rests on as its `output:`.

## Write a plain record in plain words

Under `decision-detail: plain`, write each problem's `problem` and
`why`, and each option's `does` and `cost`, as what happens and what it
means for the human: no file paths, line numbers, flag names, script
names or quoted code. Describe behavior in words, such as "the agent
waits up to ten minutes before it gives up", rather than the mechanism
behind it. Quote text inside double quotes only when its exact words are
what the human decides on, such as an issue's sentence or a command to
approve, and leave every literal and location to the evidence: a
sentence written with backticks is quoted with them removed.

`ask`'s plain check exempts no slot for quote marks. It refuses any of
these, anywhere in those four slots:

- a backticked literal;
- a `<path>:<line>`;
- a Markdown heading marker, two to six `#` and a space;
- a placeholder, `<` and lowercase letters, digits, hyphens or
  underscores, then `>`.

The evidence and the existing pattern are written as under `detailed`,
and `ask` checks them the same way; it only leaves them out of what it
prints.

## Look for the existing pattern before writing a design gap

`ask` refuses a `design-gap` problem whose `existing-pattern` slot is
empty. Before writing one, run at least one repo-wide Grep for the
construct, command or name the gap is about, and fill the slot with the
`path:line` that already does the thing, or with the exact search that
found none. When a pattern exists, following it is option 1 and the
recommendation, unless the problem's `why` states what makes it unfit
here.

## Fit a list of candidates to two to four options

`ask` refuses a problem with fewer than two options or more than four.
When a problem's options come from a list — the values a field
accepts, the issues an invocation named, the board options that could
stand in for a status — fit them so. A decision is one the human can
decline only where the skill asking it states what skipping it does.

- **A decision the human can decline** carries an option that skips
  the question, worded as the outcome the skill states, whatever the
  list's length: beside every entry when the list has three or fewer,
  and beside the three you rank first when it is longer.
- **Any other decision** offers every entry when the list has four or
  fewer, and otherwise the three you rank first and an option to name
  another, which the reply then names in its own words.

A list with no entry offers nothing to choose, so it is not put to the
human. Nor is a list of one for a decision the human cannot decline:
its one entry is taken as the pick, and no record is written for it.

## Say whether each option leaves the purpose met

An option's `purpose` slot says what the option does to the purpose of
every issue the record concerns, as each issue's `## Purpose` section
states it:

- `holds` — under this option the owner still gets what every such
  purpose says.
- `unmet` — under this option the owner does not. The option's `does`
  says what the owner would lack.
- `not-applicable` — the option's outcome is not known when it is
  asked. Only two options carry it: each option of a record that asks
  for a missing purpose, and an option that asks the human to name what
  to do.

`ask` refuses a problem of any class when an option lacks the slot,
because any way forward the human is offered can leave the issue
achieving nothing. Build a problem's options by these rules:

- An option that files a follow-up issue, or leaves a finding unfixed,
  is listed only when its `purpose` is `holds`.
- The only `unmet` option a problem lists is sending the issue back to
  grooming.
- When these rules leave one option, it is taken as the pick and no
  record is written, as for a list of one.
- When no way forward is `holds`, the problem's options are sending the
  issue back to grooming and naming what to do instead, and its
  recommendation is sending the issue back.

The second and fourth rules apply only to a decision `/sdlc:orchestrate`
raises; `/sdlc:orchestrate-ready` builds its options as that skill
says.

## Ask through `sdlc-decision ask`

```bash
sdlc-decision ask (--pr <ref> | --issue <ref>) --detail <decision-detail> \
  --format <decision-format> [--ruling <class>=<value>]… [--supersedes <n>] <record-file>
```

Pass `--detail` with the resolved `decision-detail` value, `--format`
with the resolved `decision-format` value, and the `--ruling` arguments
`skills/lib/sdlc-config.md` → "Standing rulings" calls for. A refusal
names each slot it failed on; fix the record and ask again.

## End the turn on what `ask` printed

A problem `ask` printed as `resolved by <class>: <value>` was not
asked: apply its ruling, and carry it to wherever your skill says a
decision a standing ruling resolved is carried. When every problem
reads so, nothing was asked: carry on, with no turn ended and no reply
to record. Otherwise what it printed goes last in the reply, and the
turn ends there. A relayed report and your own analysis go above it. A
Markdown question goes in the reply as printed, outside any code fence,
so it renders.

## Record the reply to a record that asked

```bash
sdlc-decision answer (--pr <ref> | --issue <ref>) --decision <n> \
  --pick P<i>=<option id>… --reply-file <path>
```

Write the reply verbatim to a scratchpad file first. Pick `none` for a
problem the reply answered in its own words, and give no pick for one it
did not address: that problem stays open on its record.

## Show the evidence on a `details` reply

A reply of `details` asks for the evidence, and answers nothing: record
no answer for it, and write no new record. Print the same record with

```bash
sdlc-decision question (--pr <ref> | --issue <ref>) --decision <n> --detail detailed \
  --format <decision-format>
```

and end the turn on what it printed, as on a problem put again below.

A request to see an open question in the other layout is met the same
way, and answers nothing either: record no answer, and write no new
record. Print the same record with `--detail <decision-detail>` and that
layout, `markdown` or `text`, as `--format`.

## Put a problem still open again on its own record

`answer` takes a record again while any of its problems is open. When
you still stand behind every part of the record — its problems, options,
recommendations and whys — put it again on that record, never in a new
one: no plain `ask` closes the old record's problem. Print the record's
question with

```bash
sdlc-decision question (--pr <ref> | --issue <ref>) --decision <n>
```

end the turn on what it printed as on what `ask` printed, putting
nothing else to the human in that turn, since a second record's option
ids would repeat this one's, and record the reply with `answer` on the
same record number, picking only for the problems still open.

## Ask a decision a discussion reshaped as a superseding record

When the human answers an open record with a question, and the
discussion that follows changes any part of it — a problem statement,
an option, a recommendation or a why — never print the old record
again. Write a record for the decision as it now stands, carrying every
problem still open on the old record, and ask it with
`--supersedes <n>`, `<n>` the old record's number. That closes the old
record's open problems, so the human answers only the record they were
last shown; record their reply with `answer` on the new record's
number.
