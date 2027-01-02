# sdlc changelog

## 0.132.0 — 2027-01-01

A run no longer stops on an instruction that a test shows to be false.
When an issue asked for something that one of the repository's
instructions said a tool cannot do, and a test showed that the tool can,
the run still stopped, and asked you a question whose answer was in its
own report.

- **A developer or fixer deletes an instruction that a test shows false,
  and goes on**, where it used to stop the run and leave the instruction
  in place. It deletes every restatement of the claim in code and
  instruction Markdown too, and reports the claim, the test and the
  test's output. Left in place, a false claim misleads the next session
  that reads it.
- **Documentation that repeats the deleted claim is repaired on the same
  PR.** The developer or fixer does not edit it: it hands each such file
  to `docs-writer`.
- **Only a claim about what a tool can or cannot do is tested.** On a
  choice the repository made, the agent still stops: a choice cannot be
  tested, and whether it still holds is yours to say. It also still
  stops when the test does not show the claim false, or when no test can
  be run, and reports the test and its output, or why none could be run.
- **Two contradicting sentences still always count as an open
  decision**, with an instruction that a test shows to be false as the
  exception.

## 0.131.0 — 2026-12-31

sdlc's own tenets are rewritten so that they can be acted on, and a run
and a grooming no longer stop on a decision you would never notice.
Until now most tenets were one sentence that repeated the name, and the
instructions a run follows asked for every decision to be settled
beforehand and held a PR to every rule in the repository's
instructions.

The tenets:

- **The rule "A flag and its cargo" replaces "Memorable"** among the
  rules `/sdlc:tenets-test` grades a tenet by. It asks a tenet for a
  short name, then what someone who lives by it does and never does,
  and how it usually goes wrong, in the active voice and the present
  tense. An issue's tenet needs no name. A tenet you can keep to the
  letter while missing its point says too little, and a sentence that
  says again what the name or another sentence says is not needed.
  "Memorable" took out every clause that did not change what a tenet
  commits to, which left a name and a sentence that repeated it.
- **All of sdlc's tenets are rewritten**, in `tenets/component-tenets.md`
  and in the same order. Each now says what living by it looks like and
  how it goes wrong.
- **Two tenets have a new name.** "Quality design" is now "Solve only
  the problem", and "Humans groom" is now "Better together".
- **"Claude executes" no longer leaves open what the spec and the
  default branch leave open.** Claude picks the simplest way that gives
  you the same result, and stops only when the ways differ in what you
  get.
- **"Better together" starts before grooming**: you and Claude write a
  spec together from the first line of the problem.

What the spec of a PR is:

- **The spec is the problem and the design of each issue the PR
  closes, and every tenet that applies to them.** It was the whole body
  of each issue, which took in the files-affected list, a floor only,
  and left out every tenet above the issue.
- **For now a run's agents apply the base tenets and any tenets the
  issue itself states**, and search for no others.

Open decisions:

- **An open decision stops a run or a grooming only when it counts.** It
  counts when the possible answers differ in what you get, which is
  what you see, do or can rely on once the change has landed, and
  neither the issue nor the default branch settles it.
- **Every other open decision no longer stops either.** The readiness
  check does not report it as a gap, where it used to ask that every
  decision a developer would otherwise make is settled in the issue.
  A developer or fixer does not stop on it: it picks the simplest way
  that gives you the same result, and goes on.
- **Two things always count**: two sentences that contradict each
  other, one of them in the repository's instructions included, and a
  fix that would add a state, a mode, a config key, a file format or a
  rule the spec does not state.
- **An agent that stops on a decision that does not count is replaced
  by a fresh one**, told that the decision does not count and to pick
  the simplest way. A second stop on the same thing stops the run.
- **A developer or fixer now stops on a contradicted repository
  statement also when a test shows the statement false.** It used to
  delete such a statement. It leaves it in place and reports the test
  and its output with the stop.

Broken rules:

- **A broken rule blocks a PR only when one of the repository's checks
  enforces it**, the style check included, whoever finds it. Such a
  finding needs no use shown and is ruled a fix.
- **A broken rule that no check enforces no longer blocks a PR by
  itself.** A finding about one is dropped unless it shows what goes
  wrong in use, and one that does is ruled by what goes wrong, not by
  the rule. Until now a PR was held to every rule the repository holds
  its files to. A rule that has to block a PR gets a check, or goes in
  the issue.

The readiness check's output:

- **The bar item "No unanswered design decisions" is now "No open
  decision that counts"**, and its gap line says why the decision
  counts.
- **A `[no-match]` or `[no-match-multiline]` pattern that matches in a
  file the files-affected list does not name as `update` or `delete`**
  is reported under "Acceptance criteria", where it was under "No
  unanswered design decisions".

## 0.130.0 — 2026-12-29

A decision is no longer put to you as a form with options and a
recommendation. You and Claude talk it through until you say it is
settled, and nothing changes before your yes. Until now the options
were the agent's own, made up because the form demanded at least two,
and each question was settled apart from the others, so a design was
never looked at as a whole.

**Two config keys are removed: `decision-detail` and
`decision-format`.** No question is laid out by a script any more, so
there is no view or layout to choose. A config file that still sets
either is read as before, and the key is ignored. Remove it when you
next edit the file.

**`yq` is no longer needed.** The `sdlc-decision` script, the only part
of the plugin that used it, is gone.

How a decision is made:

- **It opens with the problem and the considerations.** A consideration
  is something true that bears on the decision, with where it comes
  from. None says what to do, and one always says what happens if
  nothing is done. How the repository already does the thing is one of
  them.
- **Claude gives one view or none**, never a set of answers to pick
  from. A view says what it would do, why, and what that costs or
  drops. When it has no answer it can defend, it says so.
- **It is written in plain words.** Ask for the exact evidence and it
  is shown. The output of a test is shown wherever the test is
  reported. The replies `details` and a request for the other layout no
  longer mean anything special.
- **A question of yours gets an answer, and the turn ends there.** The
  decision is not put to you again, and you are not asked whether it is
  settled. You say when it is.
- **A turn that asks you something ends with the question**, and the
  question ends with a question mark.

Grooming:

- **The opening list of gaps proposes no answer to a design question.**
  A sentence that forbids a change, and a repository statement the
  issue contradicts, are design questions like any other.
- **Design questions are talked through one at a time, and none is
  final by itself.** When no question is left, `/sdlc:orchestrate-groom`
  shows the whole design as it will read, with what is new in it, and
  your yes is to the whole.
- **The criteria and the files-affected list are written after that
  yes**, and go into the issue in the same edit as the design.
  `ready-rewrite-approval` now decides only whether those two wait for
  a yes of their own. Under `auto` they are printed and the rewrite
  goes on. Neither value skips the yes to the whole design.
- **A session you stop early can write the design so far into the
  issue**, on your yes, with what is still open stated as open and
  without acceptance and files-affected sections. The issue is then not
  ready. No open question is stored for the next session to resume on:
  it goes through the whole design again.
- **The readiness check's line for a contradicted capability claim**
  quotes the test and its output and says whether the test showed the
  claim false. It no longer proposes deleting the statement.

During a run:

- **A stopped run says what abandoning loses, then asks whether to
  abandon the PR or discuss it.** It gives its view only when you ask,
  and does not say whether it has one.
- **A direction that changes the PR is kept in the final section of the
  PR body**, with what stopped the run. When that section was already
  written, the PR goes back to draft and the section is written anew.
  A direction that changes nothing on the PR is kept nowhere.
- **A plan with an install always waits**, whatever `plan-confirm`
  says. It shows the command, the directory and whether an external
  version can move, and asks one question that names the install. One
  yes covers the plan and the install, and a batch whose install gets
  no yes is held out of the run. With no install on the plan,
  `plan-confirm: auto` never waits.
- **A loop's end that waits, a merge that does not come, and a value to
  pick from a list** are asked as plain questions. At a loop's end and
  at the wait for a merge, any answer but going on stops the run.

Removed with the form:

- **Nothing stores the questions put to you or your answers.** A
  decision is kept where it takes effect: a design in the issue, the
  reason a PR was abandoned in the issue and on the PR, and a direction
  in the PR body. The `decisions/` directories earlier versions wrote
  under the review state are read by nothing. Those of a PR go with
  `/sdlc:orchestrate-cleanup --review-state`; an `issue<N>/` directory
  is yours to delete.
- **`/sdlc:orchestrate-analysis` prints no decisions table.** It still
  lists each wait on you, with the question and the first line of your
  answer.
- **The `sdlc-decision` executable is gone**, with the numbered
  records, option ids, recommendations, decision classes and
  superseding records it kept.

## 0.129.0 — 2026-12-28

A run of `/sdlc:orchestrate` no longer designs as it goes. It rules on
every finding by one table, stops when a fix would need a decision the
issues do not make, and asks you to abandon the PR or discuss it when
it cannot land. Until now a finding that exposed a gap in an issue's
design came to you as a decision, and your answer went into the issue
in the middle of the run. The next round then reviewed the new
mechanism and found its edges, so a loop often did not end, and a run
that could not finish left a draft PR that kept its issue from being
run again.

**Two config keys are removed: `outside-criteria-finding` and
`recurring-finding-class`.** No run raises the decisions they settled,
and no config key changes how a finding is ruled. A config file that
still sets either is read as before, and the key is ignored. Remove it
when you next edit the file.

What counts as a finding, and how one is ruled:

- **A finding that something goes wrong counts only when it comes up in
  use**, of what the issue describes or of what the default branch
  already does and the issue does not change, or in a case the issue
  names. Whoever raises it shows that it does. A setup built to make it
  go wrong shows only that it can, and such a finding is dropped. A new
  skill, `sdlc:what-counts-as-a-finding`, holds these rules, and every
  agent that looks for, tests or fixes a finding loads it.
- **One table rules every finding**, whatever its severity and wherever
  it comes from. A finding is fixed when the issues are unmet, when the
  change does more than they ask, when the default branch is broken, or
  when the change breaks a rule the repository holds its files to.
- **Any other finding does not block.** No round fixes it. It is listed
  for you under "Needs Your Attention" in the summary and in the final
  section of the PR, with what the orchestrator would do about it, an
  issue of its own included.
- **A loop ends when a round leaves no finding to fix**, whatever the
  review's verdict. That is also what `loop-end` and `docs-loop-end`
  now mean by a clean end.
- **The independent pass's findings are ruled by the same table.** One
  ruled a fix sends the PR back to its loop, and a fresh pass runs
  afterwards. Every reviewer of a pass now runs, whatever an earlier
  one reported.
- **There is no separate rule for a regression any more.** A PR that
  breaks the default branch is a finding to fix like any other, and no
  longer lets a loop run past its round cap.

What stops a run, and what happens then:

- **A run stops on a design flaw**: a fix that needs a decision the
  issues do not make, or an edit to an issue. A finding class that
  comes back after it was fixed is one, and so are two criteria that
  cannot both hold.
- **It also stops on** a rebase conflict the fixer cannot resolve, a
  loop at its round cap with a finding still to fix, and any failure
  that leaves the PR open once the run's remedies are used up.
- **A stopped run asks you one thing: abandon the PR, or discuss it.**
  The question carries no recommendation, and the run proposes no way
  out unless you ask what it thinks. While you discuss, it changes
  nothing. When you give a direction, it states back what it will do
  and acts only on your yes.
- **Abandoning runs `/github-prs:pr-abandon` with the reason**, then
  the cleanup, then the summary, which lists the PR in an Abandoned
  table. The issues go back to Backlog with no assignee and an
  `## Abandoned` section that holds the reason. This needs `github-prs`
  0.16.0 or later.
- **An abandoned issue is groomed before it runs again.** The readiness
  check reports the `## Abandoned` section as a gap, and
  `/sdlc:orchestrate-groom` puts the reason to you before any other gap
  and removes the section once it is dealt with.
- **No run ends on a draft PR.** The summary's "Left Draft" table is
  gone. An answer to a loop's end other than going on stops the run, as
  does declining to keep waiting for a merge.
- **Nobody edits an issue's body during a run.** When the problem, the
  tenets or the design of an issue has to change, the PR is abandoned
  and the issue is groomed again.
- **A run that disagrees with an instruction in an issue ends before
  any agent starts**, and names `/sdlc:orchestrate-groom` as the next
  step. It was a decision on the plan before.

Batches and round caps:

- **A batch is delivered whole or not at all.** What stops one issue
  stops the batch, and the developer no longer drops an issue to
  deliver the rest.
- **An agent that stops before its PR is open opens the draft PR
  first**, for the whole batch, so every stop has a PR to abandon or go
  on with.
- **A failed seed moves the batch's issues to Backlog** with no
  assignee, and asks nothing: there is no branch and no work to lose.
- **Round caps count every round of a loop on the PR.** A loop the PR
  is sent back to counts on from the rounds it already ran, where it
  counted from one before. A loop that goes on past its cap, on your
  direction, stops again after the rounds you name, or after as many
  rounds as the cap.

Decisions, briefs and reports:

- **`sdlc-decision` has a `run-adjustment` class in place of
  `merge-state`**, and no `outside-criteria-finding` or
  `recurring-finding-class` class. A record of class `run-adjustment`,
  `rebase-conflict` or `loop-cap-reached` holds two options, abandon
  and discuss, and `ask` refuses one that carries a recommendation or a
  reason. `answer` closes it on the abandon option, or on `none` with
  the statement you said yes to, and refuses a pick of the discuss
  option. The log and `print` hold `none` where the recommendation
  stands.
- **Such a record stays open while you discuss**, and no later record
  supersedes it.
- **`/sdlc:orchestrate-analysis` counts a pick on such a record as
  neither equal to a recommendation nor different from one.**
- **A fixer brief lists its findings as numbered items**, each with the
  ruling `— fix`, and names the findings to fix, never a whole class. The
  time report lists them, and still reads the briefs an earlier version
  posted.
- **A review says why a theorem could not be settled.** The round's
  review file gives the reason beside the theorem's claim, and the
  summary lists each such theorem from there under "Needs Your
  Attention".
- **"Needs Your Attention" holds what you should know or act on once
  the run is over**, whatever state a PR ended in. It was limited to
  what had to be acted on to merge, unblock or trust a PR.

## 0.128.0 — 2026-12-27

sdlc now carries its base tenets and loads them into every session.
They say how Claude works with you: what needs your yes, what counts as
shown, how a decision is made with you, and what is kept simple and
written once. Until now sdlc took these from the org's tenets, which an
org that installs sdlc does not have, and nothing loaded them into a
session or an agent anyway.

- **The base tenets are in `tenets/base-tenets.md`**, numbered by
  priority.
- **Every session and every agent gets their text**, sdlc's or not,
  beside `CLAUDE.md`, and again after a compaction. A new hook,
  `base-tenets`, adds it, because an instruction to read a file can be
  ignored.
- **`base-tenets-in-every-session: off` turns that off.** The key is
  new, takes `on` or `off`, and is `on` by default. Set it in any
  config tier with `/sdlc:sdlc-config-user`, `/sdlc:sdlc-config-repo`
  or `/sdlc:sdlc-config-global`.
- **sdlc's own commands and agents always have them**, because they
  rely on them. Every sdlc skill you can type carries the text at its
  head, whether you typed it or Claude invoked it, under either value.
  With the key `off`, each of sdlc's agents gets it at the head of its
  brief, and `reload-after-compact` brings it back after a compaction
  for those agents and for a conversation that ran such a skill.
- **The base tenets are level 0, above the org's level 1.** An org
  overrides one in its own tenets: a tenet there carries a sub-item
  that names the base tenet, as in `tenet:0.Loss needs a yes`, quotes
  it, and says why. sdlc loads the base tenets' text as it stands and
  reads no org's tenets, so an override reaches a session only where
  the org's tenets are loaded too.
- **`/sdlc:tenets-test` takes level 0**, given in the list like any
  other level, so a tenet that repeats a base tenet and an override of
  one can be tested.
- **sdlc's own tenets lose "Shown, not assumed" and "Derived, not
  authored"**, with their overrides, and "Just enough" becomes tenet 9.
  The base tenets now say more than those two did: they have Claude
  check an assumption rather than ask about it, and make criteria a
  model works out a judgement and not a derivation.
- **A config file with an error turns the every-session load off.**
  `base-tenets` then acts as with the key `off` and prints one line
  naming the file and what is wrong with it. It checks only that the
  file can be read, its `schema-version` and its own key.

The `reload-after-compact` hook changes with it:

- **The smallest `reload-after-compact-token-budget` is now `80000`**,
  up from `64000`, because the files the floor has to hold have grown.
  A config that sets `64000` to `79999` is now an error: nothing is
  reloaded after a compaction, and a line says so each time, until the
  value is raised.
- **A config file that exists and cannot be reached is now reported**,
  as any other config error is. It was taken for a file that is not
  there.
- **The repo's config files are read at the root of the working tree**
  when the session started in a directory below it.
- **A skill invoked without a plugin prefix is looked for in a new
  order**: the `.claude/` of Claude Code's managed settings directory,
  then the config directory, then the project, then the plugins. The
  project came first before.
- **In the project, the hook looks in the directory the session started
  in and each directory above it**, up to the root of the working tree,
  or on up outside one, stopping below your home directory. For a
  linked worktree whose root has no `.claude/skills`, the main
  checkout's `.claude/` follows.

## 0.127.0 — 2026-12-26

`/sdlc:orchestrate-cleanup --all` no longer deletes files that running
sessions are using. It deleted the scratchpad of every session but its
own, running or not and of any repository, and everything under
`.claude/tmp/` while another session of the repository was using it.

- **`--all` deletes the scratchpads of this repository's dead sessions
  only.** It keeps a running session's scratchpad, and neither lists
  nor deletes that of another repository's session. A session is this
  repository's when it was started in the primary clone or one of its
  worktrees, under any Claude account on the machine, and is running
  when the process its session record names is alive and started at the
  time the record gives.
- **`--all` keeps `.claude/tmp/` while another session of this
  repository is running or a locked worktree remains**, and prints one
  `keep .claude/tmp:` line saying why, with the PID and name of each
  such session.
- **A locked worktree no longer keeps the scratchpads.** A running
  agent's session is running, and that keeps its scratchpad.
- **`--all --scratchpad` also deletes the scratchpads of this
  repository's other running sessions.** Each line names its session's
  PID and name, and the session running the cleanup keeps its own.
- **`--all --tmp` deletes everything in `.claude/tmp/` anyway**, after
  an `in-use .claude/tmp:` line naming the PID and name of each other
  running session of this repository.
- **A session record that cannot be read stops `--all` with nothing
  deleted**, since its session would otherwise pass for a dead one. A
  folder the cleanup cannot look into is passed over, and `.claude/tmp/`
  is kept when that folder is an account's `sessions/`.
- **`sdlc-orchestrate-cleanup --scratchpad <path>` is now
  `--own-scratchpad <path>`**, the scratchpad of the session running
  the cleanup. `--scratchpad` and `--tmp` are switches that go with
  `--all` only; with a PR either is a usage error, and the per-PR form
  deletes what it did before.

## 0.126.0 — 2026-12-25

sdlc has a tenet about delivering: **"Claude delivers.** A run that does
not land its PR has failed." Until now the tenets said how a run builds
right, and when it stops, asks or holds back, and none said a run is
there to deliver. A run that kept stopping was a good run by the tenets
alone, and nothing weighed against stopping when a design was reviewed
against them.

- **It ranks 8th in `tenets/component-tenets.md`, directly below
  "Humans groom".** The tenets below it each move down one, with their
  wording unchanged.
- **It ranks below "Spec and main" and the tenets above that one**
  because a PR that designs its own way there, misses the problem or
  breaks main is not delivered.
- **It ranks below "Humans groom"** because a run whose spec has to
  change is abandoned, though that fails it. Asking for the change
  during the run could save the PR, and would put design in it that
  nobody reviewed.

## 0.125.0 — 2026-12-23

sdlc's tenets no longer repeat the org's, and a tenet can now override
one it inherits. Three of sdlc's tenets said something the org's tenets
also say, and an org tenet outranks every sdlc tenet, so the org's form
applied whatever sdlc's said.

- **"Loss needs a yes" now comes from the org's tenets.** sdlc's tenet
  said the same thing, so it is removed from
  `tenets/component-tenets.md`, and the tenets below it each move up
  one.
- **"Shown, not assumed" and "Derived, not authored" override the
  org's tenets of the same names.** Each carries a sub-item that names
  the org's tenet, quotes it and says why. sdlc's narrower wording now
  applies at the rank sdlc gives it: at the org's rank, the first would
  sit above "Humans groom" and let a run ask the human about an untested
  assumption, and the second would sit above "Intent wins" and put
  derived criteria over the problem.
- **The rules for writing a tenet allow an override**, in
  `skills/lib/tenets-for-tenets.md`. A sub-item of a tenet names an
  inherited tenet by its level and its name or number, quotes it, and
  says why it overrides it. The overridden tenet then applies only in
  the overriding tenet's words and at its rank.
- **`/sdlc:tenets-test` honors an override.** A tenet that another in
  the list overrides is left out of the leave-one-out and Well-ordered
  tests, and its `Leave one out:` line reads `overridden by <number>`.
  The skill ranks by number alone, so it would otherwise test the order
  the override undoes.

## 0.124.0 — 2026-12-23

`/sdlc:orchestrate-ready` is renamed `/sdlc:orchestrate-groom`. The old
name was easy to mistake for `/sdlc:orchestrate-readiness`: one grooms
an issue with you, the other only checks it. The skill grooms an issue
exactly as before.

- **The skill has no alias.** `/sdlc:orchestrate-ready` no longer
  exists, so invoke `/sdlc:orchestrate-groom <issue>` instead.
- **The config key `orchestrate-ready-statuses` is renamed
  `orchestrate-groom-statuses`**, with the same values and the same
  default, and no alias either. If you set `orchestrate-ready-statuses`
  in an sdlc config file, rename it there: the old key is now ignored,
  as any key sdlc does not list is, so grooming allows the default
  statuses until you do.
- The skill's scratch directory is now
  `.claude/tmp/orchestrate-groom-<N>/`.

`/sdlc:orchestrate-readiness` keeps its name, and "orchestrate-ready"
is still the word for an issue that has passed the check and for the
status it is then given.

## 0.123.1 — 2026-12-23

Tenets 10 and 11 now cover an agent's brief as well as an issue. Until
now no tenet covered what a brief holds, so none weighed against one
restating what its agent can read from the source, where the copy could
differ from it.

- **Tenet 10, "Derived, not authored"**, adds that a brief states
  nothing its agent can read. An issue may still restate what another
  document holds, so that it stands alone; a brief has no such need,
  because its agent reads the source.
- **Tenet 11 is renamed from "Just enough spec" to "Just enough"**, and
  adds that a brief holds what its agent needs and nothing else.

Both tenets keep their numbers, and so their priorities. The briefs a
run writes are unchanged.

## 0.123.0 — 2026-12-22

sdlc now states its tenets, the rules a tenet is written to, and a
skill that tests tenets against those rules. Until now nothing written
said which side sdlc takes when two goods pull apart, and nothing
stopped a tenet from restating another, prescribing one design, or
saying nothing.

- **sdlc's tenets** are in `tenets/component-tenets.md`, as one
  numbered list of a short name and a statement each. The number is the
  priority: when two tenets pull apart, the lower number wins.
- **The rules for writing a tenet** are in
  `skills/lib/tenets-for-tenets.md`. They hold for a tenet at any
  level, the org, the repo, a component or an issue, and each rule but
  Durable comes with a test. The file also gives the tests on a set of
  tenets: leave one out, and no cap on how many a level holds.
- **`/sdlc:tenets-test "<numbered list of tenets>"`** grades each tenet
  on every rule that has a test, pass or fail with the evidence, then
  applies the leave-one-out and Well-ordered tests across the list. An
  item numbered `<level>.<n>` sits on that level and inherits the items
  on the levels above it; a list of bare numbers is one level that
  inherits nothing. The skill reads no issue and changes nothing.

No run or grooming session reads the tenets yet.

## 0.122.0 — 2026-12-21

Jira support is removed, following its removal from the `issues`
plugin.

- **sdlc no longer reads the `issues:` key** of
  `.issues/repo-config.md`. No script, skill or agent chooses a path by
  tracker.
- **The readiness stamp no longer special-cases a Jira tracker.**
  `sdlc-readiness-stamp check` used to answer `full` there without
  reading the issue, and `write` refused. Both now read the issue on
  every run.
- **`sdlc-readiness-check` no longer accepts `closed-by: unsupported`**
  as naming no pull request, since `/issue-view` no longer prints it.

## 0.121.1 — 2026-12-12

`/sdlc:orchestrate`'s plan asks for a resolving install only when a
member issue's files-affected section lists a lockfile —
`pnpm-lock.yaml`, `package-lock.json` or `yarn.lock` — tagged `update`
or `new`. A package manifest, such as `package.json` or
`pnpm-workspace.yaml`, no longer raises the question, whatever its tag.

A manifest tagged `update` says the manifest changes, not that the
lockfile does, so a batch that only bumped a `version`, edited a script
or changed metadata waited on an install nothing needed. An issue whose
change does regenerate a lockfile must now list that lockfile in its
files-affected section for the plan to ask.

## 0.121.0 — 2026-12-05

A decision question is now laid out as Markdown. The old layout ran
Problem, Options, Recommendation and Why together with no blank line,
told two options apart only by an indent that a wrapped line broke, and
repeated the recommended option's whole sentence on the Recommendation
line.

- **`decision-format` sets the layout**, `markdown` or `text`, and
  defaults to `markdown`. It can be set at every config tier and
  applies under both `decision-detail` values, which still set how much
  a question shows. `text` is the layout printed before this version,
  unchanged.
- **The Markdown layout** gives the record and each problem a heading,
  puts `Problem` and `Options` in bold on lines of their own, makes
  each option a bullet opening on its bold id with its evidence and
  cost nested under it, and names the recommended option by its id
  alone, with the reason under it.
- **A Markdown question shows free text as the record holds it.**
  Markup characters, an `&` that would open an entity, and a line
  opening on a heading, list or quotation marker are escaped rather
  than rendered, and leading whitespace and line breaks are kept, a
  carriage return or a carriage return and line feed included. A code
  span the text carries still renders as code.
- **Evidence is shown as code**: a path, a quoted line and a one-line
  command as code spans, a command's output as a fenced block. A
  command, a path or a quote spanning several lines is a fenced block
  of its own. Each is delimited by more backticks than its text holds.
- **You can ask to see an open question in the other layout.** The same
  record is printed again in it, which answers nothing and writes no
  new record.
- **`sdlc-decision ask` now requires `--format <markdown|text>`.**
  Without it, or with any other value, `ask` is refused with exit 2 and
  stores nothing, so a caller that passes only `--detail` must add it.
- **`sdlc-decision question` takes `--format` together with
  `--detail`**, to print a record in any view and layout. Either flag
  without the other is a usage error, as is `--format` on `answer`,
  `print` or `pending`. With neither, `question` prints the question as
  `ask` printed it.

A record's option ids, its log and the files it stores are the same
under either layout.

## 0.120.1 — 2026-12-05

`/sdlc:orchestrate-slug` now prints the session name as a plain-English
phrase. It printed a kebab-case slug cut off after five words, which was
hard to read and could end mid-phrase, as in
`move-sdlc-config-resolution-into #879`. The same issue is now named
`Move sdlc config resolution into sdlc-config and add orchestrate-config #879`.

- **The name is sentence case**, its words separated by spaces, with no
  punctuation. An identifier keeps its own spelling, a hyphen inside it
  included, and a command name loses its slash and colon.
- **The name is a complete phrase.** It never ends on a preposition, an
  article or a conjunction, and is never a title cut off at a word
  count.
- **The whole line is at most 80 characters**, the issue references
  included, so the more issues you give, the shorter the phrase.
- **One issue** keeps its title whole when the line fits, and is
  reworded into a shorter complete phrase when it does not.

What you pass, what is refused, and the read-only guarantee are
unchanged.

## 0.120.0 — 2026-12-04

`/sdlc:orchestrate-slug <issue>…` prints a name for the Claude Code
session that works on the issues given, so you no longer compose one by
hand. The name is one line: a kebab-case slug of at most five words,
then each issue as `#N` in the order you gave them, as in
`config-viewer-session-slug #879 #880`.

- **One issue** is named after its title, lowercased, in at most five
  words.
- **Several issues** get a slug composed from their titles that names
  what the issues share. It is chosen without asking you.
- **An issue is given as `N` or `#N`.** A longer form, such as
  `owner/repo#N` or a URL, is refused, and an issue that does not
  resolve stops the skill with the error it met. Either way no name is
  printed.

The skill only reads: it writes no file and changes no issue, branch or
PR.

## 0.119.0 — 2026-12-04

Quote marks no longer exempt a plain `problem`. Under
`decision-detail: plain`, `sdlc-decision ask` left alone a `problem`
holding two or more double quote marks of one kind. That keyed on
punctuation, not on whether code reached you: two scare-quoted words, or
a pair of inch marks, let every backticked literal and `<path>:<line>`
in the `problem` through.

- **A `problem` is checked exactly as `does`, `cost` and `why` are**,
  whatever quote marks it holds. A record that relied on the exemption
  is now refused with exit 3.
- **Heading markers and placeholders are now refused**, in each of those
  slots, alongside a backticked literal and a `<path>:<line>`. A heading
  marker is two to six `#` and a space, so a single `#` before a number,
  as in an issue reference, is none. A placeholder is lowercase letters,
  digits, hyphens or underscores between `<` and `>`, such as `<url>`;
  one holding an uppercase letter or a space, such as `<N>`, is not
  refused. Each refusal names the slot and the form it holds.
- **A plain question still quotes text inside double quotes** when the
  exact words are what you decide on, such as an issue's sentence or a
  command to approve. The quote holds none of the refused forms: a
  sentence written with backticks is quoted with them removed, and its
  exact form is in the option's evidence.

`decision-detail: detailed` accepts what it did before.

## 0.118.1 — 2026-12-04

Single quote marks and apostrophes no longer exempt a plain `problem`.
Under `decision-detail: plain`, `sdlc-decision ask` leaves alone a
`problem` that quotes something, and it took two single marks as a
quotation. Two ordinary apostrophes, as in "the fixer's change isn't
covered", were enough, so such a problem reached you with a backticked
literal or a `<path>:<line>` in it.

Only double quote marks count now: a `problem` holding two or more
straight double marks, or two or more curly double marks in either
direction, is exempt as a whole. Any other plain `problem` holding a
backticked literal or a `<path>:<line>` is refused with exit 3, whatever
single marks it holds. `does`, `cost` and `why` are checked as before.

## 0.118.0 — 2026-12-04

A decision question was written for an auditor: code terms in every
problem and option, and file quotes or command output under each
option. Choosing often took asking for a restatement first.

- **Decision questions are in plain words by default.** A new config
  key, `decision-detail`, takes `plain` or `detailed`, defaults to
  `plain`, and can be set at every config tier. A plain question says
  what each option does and what it costs you, with no file path, line
  number, flag name, script name or quoted code, prints every option's
  cost, `none` included, and repeats the recommended option's text
  beside its id. Its evidence is still required and checked, but not
  shown.
- **Reply `details` to see the evidence.** A plain question closes by
  offering it. The same record is shown again with its evidence, in the
  same words, and still waits on your choice: the reply answers nothing
  and no new record is written.
- **`decision-detail: detailed` keeps the earlier question.** It prints
  what a question printed before this version, evidence included.
- **`sdlc-decision ask` requires `--detail <plain|detailed>`.** Without
  it `ask` exits 2 and stores nothing. Under `plain` it refuses, with
  exit 3 and the slot named, a record whose `problem`, `does`, `cost`
  or `why` holds a `<path>:<line>` or a backticked literal. A `problem`
  holding two or more quote marks of one kind — straight double,
  straight single, curly double or curly single — quotes something, and
  is exempt from that refusal as a whole, so a problem can show a
  command or an issue's sentence exactly; `does`, `cost` and `why` are
  always checked.
- **`sdlc-decision question` takes `--detail <plain|detailed>`.** It
  prints any record in the view named, whichever view it was asked in,
  a record asked under an earlier version included. Without `--detail`
  it prints the question as it was asked.

To keep the questions as they were, set `decision-detail: detailed`.

## 0.117.0 — 2026-12-03

Two changes to the stages from merge readiness to merge. A PR could
have its branch changed while it was marked ready, and so be merged
before the gate and the independent pass had seen its new head. And a
PR came to you for things that needed no decision: a slow check, a
check that never ran, a `BLOCKED` state with no visible cause, and a
failing check or a requested change whose fix was already settled.

- **A PR goes back to draft, and its issues to In Progress, before its
  head moves again.** Once `pr-finalizer` has started on a PR, a return
  to the merge-readiness stage or to a review loop first converts the
  PR to a draft and sets the issues it closes back to In Progress. That
  covers a PR the monitor sends back, a regression the PR introduces, a
  reopened review loop, and a close-out run again after it failed
  partway. Before, a PR sent back by the monitor stayed ready, and
  every one of these paths left the issues In Review. A documentation
  loop no longer runs on a PR marked ready.
- **A failed return to draft stops the PR's stages.** Nothing that
  moves the head runs and no issue's status changes. A PR found merged
  or closed is handled as the monitor handles one; any other is listed
  in the summary as needing your attention, with the error.
- **Failing checks and requested changes are fixed without asking where
  no decision is needed.** A required check that ran and did not pass,
  or a standing review requesting changes by a reviewer with write
  access, sends the PR to the loop for the class of file the fix
  changes, with what the issue or the repository settles ruled on for
  the fixer. You are asked only what neither settles, in the log's or
  the reviewer's words. A failure the branch did not cause, such as a
  lost runner, is re-run once in place of a fix. A check that fails
  again after its fix, or after that re-run, is put to you. Choosing to
  leave a failing required check ends the PR's stages, and the summary
  lists it as needing your attention.
- **A handled review is marked on the PR.** Once every request of a
  review is fixed or ruled on, the run posts a comment carrying
  `<!-- sdlc:requested-changes <review url> -->`, and the review no
  longer counts as a blocker, though GitHub shows it until its reviewer
  reviews again.
- **A required check that did not run is re-run.** One that was
  cancelled, failed to start or went stale is re-run through GitHub
  Actions: at once on the run's first attempt, and on a later attempt
  only 30 minutes after it ended. The merge-readiness stage waits on it
  as on a running check, 60 s at a time and up to 10 times, after
  which neither holds the stage.
- **The merge-readiness stage no longer asks about a state.** A
  `BLOCKED` state, a check still unfinished after the last wait, a
  merge state GitHub has not computed and a state it has no name for
  each end the stage with the state reported. A draft is reported as
  `DRAFT`, and a PR waiting on a required review as `BLOCKED (awaiting
  review)` or `BLOCKED (awaiting re-review)`; none is called ready or
  mergeable. Its questions are a conflict the fixer escalated, a
  regression the fixer names, a branch it could not free, and a gate
  it could not read. A ruling can no longer name a state to proceed as,
  a check to stop waiting on, or a remedy for a state other than
  `BEHIND` and `DIRTY`.
- **`pr-monitor` returns on blockers.** `sdlc-pr-monitor` ends on the
  new terminal lines `CHECKS FAILING` and `CHANGES REQUESTED`, the first
  when both hold, and the PR goes back through the merge-readiness
  stage as on `BEHIND`. Before, it polled on through a required check
  that failed after the PR was marked ready. It also re-runs a required
  check that did not run, on each poll of a PR neither behind nor in
  conflict, which is the one change it makes; it no longer changes
  nothing on GitHub.
- **New executable `sdlc-pr-blockers [--rerun] <PR>`.** It prints one
  line per blocker and nothing when there is none: `failing <check>
  <url>`, `not-run <check> <url>` and `changes-requested <review url>`.
  A check that is optional, queued, running or never created is no
  blocker, and neither is a review of the run's own, a review a later
  one by the same reviewer supersedes, or one marked handled. `--rerun`
  also requests the re-runs above. A re-run GitHub refuses is reported
  on stderr and leaves the exit status alone, and so is a refused read
  of the Actions run a check belongs to, whose job is then not re-run.
  Checks and reviews are read across every page. A later page GitHub
  promised that comes back without its checks or reviews fails the
  read with exit 1, since ending quietly there would report a PR with
  unread blockers as having none. It keeps no state, and reads a PR's
  comments whatever their total size.
- **A round cap counts rounds per run of a loop, not per PR.**
  `code-review-max-rounds` and `docs-review-max-rounds` each cap one
  run of their loop, and a run starts when the loop starts or is
  reopened, so a reopened loop counts its rounds from one. A PR sent
  back to a loop that had used its cap would otherwise be put to you on
  its first round.
- **`sdlc-pr-adjustments` leaves out the handled-review comments.** A
  comment with a requested-changes marker line is the run's own output,
  so the next round does not read it as an adjustment of yours.
- **One rule says which reviews are an independent pass's.** The
  pipeline-review test and `sdlc-pr-blockers` share it, so a review an
  independent pass posted is never taken for a reviewer's requested
  change.

Requires github-prs 0.13.0, whose `/pr-ready-to-merge` prints the
`draft:` line: a gate report without one is returned as a question.

## 0.116.0 — 2026-12-02

The readiness check graded each acceptance criterion on its own, so an
issue whose criteria left part of its design untested still got a
`ready` verdict.

- **The readiness bar has a Coverage item.** A full check maps each
  commitment the design makes to the criteria that cover it, and
  reports each commitment with none as a gap, naming the commitment
  and, when it sits under a design heading, that heading. A commitment
  is a behavior, constraint or exclusion the body states as what the
  change delivers; motivation and problem statements are not. An
  exclusive claim, such as "never calls X", is a commitment of its own,
  apart from the behavior beside it. A criterion covers its commitment
  under whatever heading the body carries it.
- **`/sdlc:orchestrate-ready` proposes a criterion for each uncovered
  commitment.** The candidates join the closing approval of the
  acceptance criteria, whether or not the body already has criteria;
  before, criteria were derived from the design only for a body with
  none. They are worked out once every design question is answered,
  against the design as the rewrite will leave it, so a commitment in a
  sentence the rewrite takes out gets no candidate, while a commitment
  in a restatement put in that sentence's place gets one. A criterion
  the body carries under a heading other than the two acceptance
  sections and `## Acceptance` joins the approval too, and the rewrite
  moves it into its acceptance section.
- **A commitment left with no criterion leaves the issue not ready.**
  When you decline a proposed criterion and its commitment stays in the
  design with none covering it, grooming ends with the issue not ready
  and its report names the commitment. Nothing records a declined
  criterion between sessions, so the next grooming session proposes a
  criterion for that commitment again.
- **A heading that says files are not affected is no longer taken for a
  mistitled files-affected list.** A section such as
  `## Files not affected` or `## No files affected` gets no retitle
  gap, and its bullets are not read as the list. A negating word that
  does not negate "affected", as in
  `## Files affected (floor, not a fence)`, changes nothing: that
  heading is still retitled.
- **The acceptance sections missing beside an `## Acceptance` section
  are added without a question only when that section holds a bullet
  to move under them.** Beside one with no bullet, the missing sections
  are settled in the closing approval, like any body with no criteria.

An issue stamped `ready` under an earlier version gets a full check the
next time it is checked, and `/sdlc:orchestrate` refuses it when that
check finds an uncovered commitment.

## 0.115.1 — 2026-12-01

Several skills named their `.claude/tmp/` scratch as a relative path,
which resolves against the shell's working directory. A main-session
run whose shell sat in a subdirectory wrote that scratch there, such as
under `plugins/sdlc/.claude/tmp/`, where `/sdlc:orchestrate-cleanup`
never removed it: the cleanup sweeps only the `.claude/tmp/` at the top
level of the primary clone.

In this entry the repo root is what `git rev-parse --show-toplevel`
prints in the main session, which is the primary clone's top level for
a session run there.

- **Main-session `.claude/tmp/` scratch lands under the repo root.**
  The files `/sdlc:orchestrate-ready` and `/sdlc:orchestrate` write
  under `.claude/tmp/` go to the repo root's `.claude/tmp/` whatever
  the shell's working directory. What `/sdlc:orchestrate` stages in the
  session scratchpad stays there.
- **`/sdlc:orchestrate` names its `.claude/tmp/` directory after the
  issue.** The fixer briefs and review-adjustment comments it writes go
  under the repo root's `.claude/tmp/orchestrate-<issue-number>/`,
  numbered by the lowest-numbered issue the PR closes.
- **`/sdlc:git-review-pr` stages the review body under its reviewer's
  worktree.** The reviewer writes the body to a `<task-slug>` directory
  under the `.claude/tmp/` at its own worktree's top level, whatever
  its shell's working directory.

Scratch an earlier version left in a subdirectory's `.claude/tmp/` is
not swept; remove it by hand.

## 0.115.0 — 2026-12-01

When you answered a decision with a question, the discussion that
followed could change the decision, and the run had no way to put the
changed decision to you. It could only print the stored record again,
so you read a recommendation in the run's own words above a stored one
for something else. A new record did not help, because the old one
stayed open and kept being reported as waiting on you.

- **A reshaped decision is asked as a new record.** When a discussion
  changes any part of an open decision, its problem statement, an
  option, the recommendation or the reason, the run asks the decision
  as it now stands as a new record that supersedes the old one. A
  record is printed again as stored only when the run still stands
  behind every part of it.
- **`sdlc-decision ask --supersedes <n>`.** One call stores the new
  record and closes every problem still open on record `<n>` as
  superseded by it, or does neither. It refuses, storing nothing, when
  record `<n>` does not exist or has no open problem. A problem you
  had already picked for keeps its pick.
- **A superseded problem is closed.** `sdlc-decision pending` no
  longer reports it, and `sdlc-decision answer` refuses the superseded
  record, naming the record that replaced it.
- **`sdlc-decision print` shows it.** A superseded problem's line ends
  `superseded by <m>` after its recommendation, and so does the
  `decision` line of a record with one. The fields before it are where
  they were.
- **`/sdlc:orchestrate-analysis` counts it apart.** The per-class
  decisions table gains a `Superseded` column. A superseded problem
  counts as asked, and in no pick column.

## 0.114.0 — 2026-12-01

The readiness stamp could not be written from a clone that had fallen
behind the default branch, and the missing stamp was treated as
harmless: `/sdlc:orchestrate-ready` set the issue's ready status and
reported it ready with no stamp on it. The write now catches the clone
up itself, and a write that fails stops the run.

- **`sdlc-readiness-stamp write --fast-forward`.** With the option,
  `write` runs `git pull --ff-only` on the default branch before it
  stamps, in a clean working tree on that branch and nowhere else. When
  the commits it pulled change none of the stamp's files, it stamps the
  new tip. When they change one, it writes no stamp and prints a
  `touched <path>` line per changed file. It also refuses when the pull
  fails, printing the pull's error, when the checkout holds commits
  origin lacks, and when `--commit` is not an ancestor of the new tip.
  Without the option, `write` behaves as before.
- **The pull moves `origin/<default branch>` in any clone.** It updates
  that ref even where the clone's fetch refspec does not map the
  default branch, so the stamp names the tip that was pulled.
- **Both skills that write the stamp pass the option.** A run on a
  clone behind origin stamps the issue rather than leaving it
  unstamped. When a file the verdict relied on changed in the pulled
  commits, the readiness check runs again at the new tip. A `ready`
  verdict from it is stamped by a second write, unless that check was
  itself skipped on a stamp that already matches. Any other verdict
  leaves the issue not ready.
- **A failed stamp write is a hard stop.** `/sdlc:orchestrate-ready`
  sets the status only after the stamp is written. When the write
  fails, it sets no status and reports the issue as not ready.
  `/sdlc:orchestrate` stops at its readiness gate, before any branch,
  spawn or status change. Each prints the script's output verbatim.

## 0.113.0 — 2026-11-30

Every PR post sdlc makes now names its poster and the user it ran for.
Once GitHub writes run as an App, every PR body, comment and review
shows the same `<slug>[bot]` author, so each one ends with a signature
line:

```text
Posted by <poster> for <user>
```

- **What is signed.** The PR body as it is opened and as
  `pr-finalizer` rewrites it, every fixer brief, every
  review-adjustments comment, the review of each round, each
  reviewer's comment review in an independent pass, and each
  review-detail comment. Issue bodies and issue comments, the
  readiness stamp included, are not signed, and commits keep the
  identity git gives them.
- **Who it names.** `<poster>` is the agent that posted the body, or
  `orchestrate` for a post the main session makes; a review-detail
  comment names `pr-finalizer`. `<user>` is the name `github-whoami`,
  from the `github-tools` plugin, prints for the checkout's
  repository, whether or not an App identity is configured.
- **New executable, `sdlc-posted-by <poster> <file>`.** It signs a
  body file in place. A signature the file already ends in is
  replaced, so a body signed twice carries one line.
- **An unsigned body is not posted.** When `github-whoami` is missing
  or exits non-zero, the file is left as it was, nothing is posted,
  and the step fails: with `sdlc-posted-by`'s own message, which says
  to enable the `github-tools` plugin, when `github-whoami` is
  missing, and with `github-whoami`'s message when it exits non-zero.
- **An opened PR body is signed twice.** The closing lines are
  appended below the body as the PR is opened, so `issue-developer`
  and `docs-writer` sign the posted body again and put it back, and
  the signature comes last. When that second signing fails the PR
  stays open, the agent's report gains a `Re-sign failed:` line, the
  run carries on with that PR, and `pr-finalizer`'s rewrite of the
  body puts the signature last and records the failure in the final
  section.
- **`pr-merge-readiness` has a `Failed:` outcome.** It returns one
  when it cannot sign the fixer brief: it posts nothing, spawns no
  fixer, and names the failed step with its message. The run treats
  it as an escalation, and a retry spawns `pr-merge-readiness` again.

## 0.112.0 — 2026-11-30

An issue body could carry a sentence that froze a file or component,
such as "the skill moves with its content unchanged". The readiness
check accepted it, and a run could then quote it to leave unfixed
something the PR broke. Both ends are closed.

- **No prohibitions in an issue body.** The readiness bar gains an
  item, **No prohibitions**. It fails a sentence that forbids changing,
  moving, editing or touching a named file, directory, component or
  behavior, whatever its wording: "unchanged", "as is", "do not touch",
  "leave alone", "out of scope to edit". A sentence stating a behavior
  that must still hold after the change passes. The gap quotes the
  sentence and asks for it restated as that behavior.
- **Grooming restates one.** `/sdlc:orchestrate-ready` puts the gap to
  you with the restatement it proposes. The one you accept replaces
  the prohibition in the body, and a criterion that tests the behavior
  joins the acceptance criteria.
- **A regression the PR introduces is fixed in the PR.** A regression
  is behavior that works on the default branch and that the PR's head
  breaks. One the PR's diff introduces is in scope whatever the issue's
  acceptance criteria cover. It is never a finding outside the issue,
  so `outside-criteria-finding` does not apply to it, and no sentence
  of the issue settles it with no fix. The run fixes it without asking
  you, an agent's escalation about it included. It is put to you only
  when its fix conflicts with a sentence of the issue, before the next
  fix round, each option carrying the issue edit it needs. It is never
  carried as a note or left for after the PR is ready.
- **The file it is in names the loop that fixes it.** One in code or
  instruction Markdown is the code loop's, and one in documentation
  the documentation loop's. A documentation regression found in the
  code loop joins the edits handed to `docs-writer`, and the code loop
  runs on. One found anywhere else outside its loop sends the PR back
  to that loop without a question: a documentation round, merge
  readiness, the independent pass, the close-out, or a ready PR being
  watched. A `pr-monitor` watching the PR is stopped, a PR already
  marked ready goes back to draft, and the stages after the loop run
  again once a round closes the regression.
- **Nothing ends while one is open.** Its loop runs past
  `code-review-max-rounds` or `docs-review-max-rounds`, the latter for
  a regression in documentation, and the PR is not marked ready.
- **The independent pass can now send a PR back.** A reviewer that
  reports a regression the PR introduces ends the pass, and no later
  reviewer runs. A `FAIL` for any other reason still holds nothing
  back.
- **Reports name regressions.** `issue-fixer`'s report gains a
  `Regressions:` line, for each one it found and did not fix or was
  given and left unfixed. The reviewer's report gains a
  `Regression follow-ups:` line, for each follow-up suggestion that
  reports one, and such a suggestion recommends the fix in the PR,
  never a new issue. `pr-merge-readiness` returns a regression its
  fixer names as a question, ahead of `documentation loop needed`.

## 0.111.0 — 2026-11-30

A PR now gets an **independent pass** before it is marked ready: a
final review by one or more review skills, run on the PR's head after
the merge-readiness gate has passed it. The review rounds all argue
from theorems; the pass looks at the finished PR by another method.

- **What runs.** By default one reviewer, `code-review:high`: Claude
  Code's `code-review` skill at level `high`. A reviewer entry is one
  of:
  - `code-review:<level>`, with `<level>` one of `low`, `medium`,
    `high`, `xhigh` and `max`. The level is required, and `ultra` is
    not accepted.
  - `security-review`, Claude Code's `security-review` skill. It
    compares the PR's head with the default branch, so for a PR based
    on another branch it reviews more than the PR's own commits.
  - `skill:<name>`, any other skill that reports its findings, each
    with a file and a line, or reports that it found none.
- **What you get.** The reviewers run one at a time, in list order,
  each whatever an earlier one reported. Each posts one comment review
  on the PR opening with `PASS` or `FAIL`: `PASS` when its skill
  reports no finding, `FAIL` when it reports any, fails, or reports
  something that cannot be read either way. The pass is `PASS` only
  when every reviewer reported `PASS`. The run's summary gains an
  `Independent Pass` column, the final section of the PR body lists
  the reviewers with their verdicts, and the status line's phase reads
  `independent review` while the pass runs.
- **What it does not do.** It fixes nothing, asks nothing and holds
  nothing back. A PR whose pass is `FAIL` is marked ready like any
  other, and the findings on its reviews are yours to act on before
  you merge.
- **Turning it off.** Set `independent-review: off`, with
  `/sdlc:sdlc-config-user`, `/sdlc:sdlc-config-repo` or
  `/sdlc:sdlc-config-global`. The default is `on`.
- **Choosing the reviewers.** Set `independent-review-reviewers` to a
  list of one or more entries, with the same verbs. An entry holding a
  colon is single-quoted in the file:
  `independent-review-reviewers: ['code-review:high', security-review]`.
  An entry outside the forms above stops a run when it reads its
  config.

A pass belongs to one head. A ready PR that falls behind its base or
into conflict goes back through merge readiness and then through the
pass and the close-out again: a pass already on the PR's head is
reused, and a head that moved gets a fresh one.

`/sdlc:git-review-pr <PR> --skill <name> [--level <level>]` runs one
reviewer outside a run, as a one-reviewer pass, and relays its verdict
and detail. `--level` is required with `--skill code-review` and
refused with any other skill.

Two parts are new: the `skill-pr-reviewer` agent, which is one reviewer
of a pass, and the `sdlc-final-review-persist` executable, which stores
each pass under `final-review/` in the PR's review state and derives
its verdict.

A pass's review is never counted as a review round. Each carries a
marker line:

```text
<!-- sdlc:independent-review <k> <position>:<entry> -->
```

A review with that line is left out of the round numbering
`sdlc-pr-round` prints and of the cut `sdlc-pr-adjustments` reads
comments from, even when its body also carries a review-round stamp
line. For the same reason `sdlc-agent-result-persist --mode summary`
now exits 3 on a round's review that has a line which is that marker in
a section it copies, since the posted review would otherwise read as a
pass's.

## 0.110.0 — 2026-11-30

`sdlc-agent-result-persist` and `sdlc-orchestrate-analysis` exit by the
statuses every other sdlc executable uses, so a caller tells a read
that found nothing from a read that failed by the status alone. Both
used to exit 2 for every failure, and `sdlc-agent-result-persist` kept 3
for a `dispose` that found a theorem with no result file. A script that
branches on either one's exit 2 needs the new meanings:

- **0** — the script did what it says.
- **1** — a command the script ran failed, and the message names it: a
  failed write, a `--from` file that exists but cannot be read, a
  repository `github-ref` cannot resolve from the checkout's `origin`.
- **2** — a usage error, and nothing was read: an unknown mode or flag,
  a missing required flag, a flag or operand the mode does not take, a
  malformed value, a `--from` or `--edits` path naming no file.
- **3** — `sdlc-agent-result-persist`'s own negative outcome, and the
  message says which:
  - a read that finds nothing — `print` or `print-in-flight` with no
    round log, `print-records`, `print-round-records` or `print-review`
    with no such file, `summary` with no records or no review;
  - a refusal — an empty or malformed payload in `leave` or `review`, a
    `leave` whose result-file path carries whitespace, a carry
    `records --carry`, `next` or `dispose` refuses, a `--round` below a
    round that already holds records, in those three, in a generator's
    `leave` and in `print-records`, an `anchor` naming the round's head
    under another type, a `summary` over a review lacking a section it
    copies;
  - the repository's state sitting at both its old-layout path and its
    current one, in every mode but `repos`.

`sdlc-orchestrate-analysis` has no negative outcome of its own, so it
exits 0, 1 or 2 and never 3; a PR `pr-view` refuses is its usage error.

Exit 3 from `--mode dispose` no longer means only a theorem with no
result file for its stage: a refused carry and a `severity-override`
that is no severity exit 3 as well, so read the message to tell them
apart.

The time report used to read any failed `sdlc-agent-result-persist`
read as a missing round log or records file, and listed it under what
it could not find. It now lists a source as missing only when the read
exits 3, and on any other failure stops and exits 1 naming the call.
State at both layout paths is such a failure, in the time
report and in `sdlc-pr-adjustments` alike: each exits 1 with the
message naming both paths, and neither treats it as a missing log or
records file.

`sdlc-pr-round`, `sdlc-pr-adjustments` and
`sdlc-pr-post-theorem-records` tell an absent review, round log or
records file by that exit 3, and no longer by the wording of the
message.

## 0.109.0 — 2026-11-29

The readiness bar item "Sandbox fit" is now "In-repo work only", so a
gap list names what the item checks: the issue body asks only for
changes an implementer makes inside the repository. A sentence asking
for a deploy, an action in a cloud account or another repository, or a
manual step fails it, and the gap line quotes that sentence.

`### Mechanical` gains check keys beside `[no-match]`, so a criterion
that asserts presence, or that spans lines, no longer has to be
`### Semantic`:

- `[match] <ERE> in <path>…` — at least one line of each named file
  matches the ERE.
- `[match-multiline] <regex> in <path>…` — the regex matches somewhere
  in the whole content of each named file.
- `[no-match-multiline] <regex> in <path>…` — the regex matches nowhere
  in the whole content of any named file.

A multiline key takes a Perl regex, applied to the whole file with the
`m` and `s` modifiers off unless the regex sets them inline. It is Perl
because macOS `grep` has no `-P`.

`sdlc-readiness-check` runs `[no-match-multiline]` at check time, as it
does `[no-match]`, and reports each match by the line it starts on. It
never matches `[match]` or `[match-multiline]` against a file, since
both fail before implementation by design: they pass when the
files-affected section lists every path they name.

The pattern of every pattern key, `[no-match]` included, is now
compiled at check time, and one the tool rejects is a gap quoting the
first line of its error. `[no-match]` used to report a bad ERE only
when a file it named existed. A file a prohibition key cannot read now
fails the check rather than reading as a bad pattern.

## 0.108.0 — 2026-11-29

sdlc no longer carries its own rules for what an issue or PR reference
looks like, or for which repository a checkout is. Both come from
`github-ref`, of the new `github-tools` plugin, which sdlc now depends
on and which is installed and enabled with it.

The verbs you run:

- `/sdlc:orchestrate`, `/sdlc:orchestrate-ready`, `/sdlc:git-review-pr`,
  `/sdlc:orchestrate-cleanup` and `/sdlc:orchestrate-analysis` take an
  issue or a PR only as `N` or `#N`. Each acts only on the repository
  Claude Code runs in, and refuses `repo#N`, `owner/repo#N`,
  `host/owner/repo#N` and a URL, saying so. The last three used to take
  a PR in any of those forms.
- That repository is the one the checkout's `origin` remote names. In a
  fork with an `upstream` remote, or a checkout where
  `gh repo set-default` named another repository, sdlc used to act on
  the repository `gh` chose, and now acts on `origin`'s.

The executables:

- Every executable that takes a PR or an issue, as `--pr`, `--issue` or
  an operand, takes it as `N`, `#N`, `repo#N`, `owner/repo#N`,
  `host/owner/repo#N` or the item's URL, where it used to demand the
  canonical `host/owner/repo#N`. A form that leaves out parts takes
  them from the checkout's `origin` repository, and state is keyed on
  the canonical reference either way, so a short form and its full form
  name the same state. An executable that parses the reference itself
  lists the forms when it refuses one for its shape.
- `sdlc-decision --issue` takes an issue URL.
- `sdlc-readiness-check` and `sdlc-readiness-stamp` take every issue
  form, and exit 2 on an issue outside the checkout's `origin`
  repository. Under a Jira tracker `sdlc-readiness-stamp` answers
  before it reads the issue argument, so there it checks neither the
  argument's form nor its repository, where it used to refuse one that
  was not a number.
- `sdlc-agent-result-persist --mode dispose --issues` takes every issue
  form for each member, a form that leaves out parts taking them from
  the PR's repository, keys it on its number, and refuses a member in
  another repository than the PR's, the names compared ignoring case.
- `sdlc-agent-result-persist` refuses a `--pr` value, an `--issues`
  member or a `--mode list` operand by what `github-ref` said about it:
  a message naming the refused host, owner or repo and its value when
  one part is at fault, and the message listing the accepted forms
  otherwise.
- `/sdlc:orchestrate-analysis` names, under "Missing sources", a
  closing issue whose URL `github-ref` refuses, and leaves that issue's
  decision records out of the count.
- An executable that reaches a `github-ref` call when `github-ref` is
  not on `PATH` exits with an error. `sdlc-readiness-check` and
  `sdlc-orchestrate-analysis` look for it once their arguments are
  checked, and `sdlc-readiness-stamp` does too, except under a Jira
  tracker, where it answers first and never needs it.
- `sdlc-orchestrate-cleanup` needs `github-ref` under `--pr`, which
  runs it, and under `--review-state`, with `--pr` or with `--all`,
  which reads the review state through `sdlc-agent-result-persist`,
  which runs it. Without it each of those fails. `--all` without
  `--review-state` runs without it, `--stale-locks` included, but keeps
  every issue branch: `issue-view` cannot report an issue's state
  without `github-ref` either, and an issue whose state is unread
  counts as open.
- Names are checked by one rule under every locale: a reference holding
  a non-ASCII letter is refused under a UTF-8 locale too.

Inside a run:

- Every brief the orchestrator and the reviewer write names each issue
  and the PR as `#N`. The agent that receives one resolves it itself,
  once, before any command names the item.
- The new `sdlc:reference-resolution` skill states that rule: resolve
  with `github-ref item`, the reference in single quotes so the shell
  does not read `#N` as a comment, then name the item by its canonical
  reference or its number. It is preloaded into every agent that
  receives a reference. A resolve that fails is an escalation.
- `/sdlc:orchestrate-readiness` takes its issue in any form, and
  resolves it to the issue's number before it reads anything.
- A new PR's seed state is keyed by resolving the PR's number, not the
  URL its developer reported, so it lands where every later round
  reads it whatever letter case the URL carried.

The status line:

- A spawned agent is filed under the PR its brief names with `--pr N`
  or `--pr #N`, or with a `PR #N` that opens the brief. An issue number
  in a brief names no PR, and neither does a `--pr` operand in a longer
  form, so a brief that names only issues, the seed reviewer's
  included, is no longer recorded under a PR.
- The hook resolves the repository once per session, by running
  `github-ref origin` in the directory the session started in.
- The hook finds the enabled `github-tools` through
  `claude plugin list --json`, once per session, and runs
  `github-ref origin` and the progress read with that plugin's `bin/`
  on `PATH`, since a process a hook starts has no plugin directory on
  its own. With no enabled `github-tools` to find, neither read can
  run, and each fails as any failed read does.

## 0.107.0 — 2026-11-27

The code loop now notices a base that moves under a PR. Whether a PR
still merges with its base used to be asked only at close-out, by the
merge-readiness gate, so a conflict with a base that moved mid-loop
showed up after the last review and was resolved with base code no
round had reviewed.

- The in-loop mergeability check runs after every round that puts
  commits on the branch, before `code-documenter`. It is read-only. The
  base has moved when its tip is not an ancestor of the PR's head; on a
  moved base, the overlap is the paths both sides changed since their
  merge base, with a renamed path counted under its old and its new
  name.
- The check works from the fetched refs alone. It does not ask GitHub
  whether the PR is mergeable and waits on no running check.
- A non-empty overlap starts a rebase round: the orchestrator posts a
  fixer brief carrying the overlapping files and any conflicts a trial
  merge reports, `issue-fixer` rebases the branch onto its base, and
  the check, `code-documenter`, `style-checker` and the review run over
  the rebased branch.
- A conflict `issue-fixer` cannot settle makes it abort the rebase and
  push nothing, and is put to you. Any other stop of a rebase round is
  an escalation. Either way the next rebase-round brief quotes what the
  previous round stopped on, on a `Previous round's stop:` line, and
  carries the ruling on a `Ruling on the previous round's stop:` line.
- A rebase round does not count against `code-review-max-rounds`. The
  documentation loop runs neither the check nor a rebase round.
- On a rebase brief, a rebase round's or a merge-readiness one,
  `issue-fixer` checks the branch out, runs the tests and pushes once
  each. The rebase takes the place of only the steps that address
  findings; its instructions used to spell the checkout and the push a
  second time for a merge-readiness rebase.
- The documentation edits a rebase round defers, and the documentation
  files whose conflicts it resolved, reach `docs-writer` in the
  documentation loop.
- The run's summary has an `In-loop Rebases` column counting a PR's
  rebase rounds. `Readiness Remedies` counts only the remedies the
  merge-readiness gate drove.
- The final section `pr-finalizer` writes into the PR body names each
  in-loop rebase as one, with the conflicts its brief carried, rather
  than as a fix.

## 0.106.0 — 2026-11-27

A review round with nothing to assess now gets past the assess stage.
An assessment of no candidates that found no coverage gap used to be
empty, and `sdlc-agent-result-persist --mode leave` refuses an empty
report, so the stage stayed in flight and the round posted no review.
Any round whose changes the carried theorems already covered could
stop there.

- Every `theorem-assessor` assessment, the seed's included, ends with
  `COUNT: candidates <n>, adds <m>`: the candidate blocks above the
  `ADDS` line, and the add blocks below it. An assessment that found
  nothing is the single line `COUNT: candidates 0, adds 0`.
- `sdlc-agent-result-persist --mode leave --stage assess` refuses,
  exit 2 and storing nothing, an assessment whose last non-blank line
  is not that count line, or whose numbers do not match its blocks.
- An empty assessment is still refused, so an assessor that wrote
  nothing is never read as one that found nothing.
- A round whose assessment is `COUNT: candidates 0, adds 0` settles
  the assess stage with no new theorems, and the review is settled
  from the carried records.

## 0.105.0 — 2026-11-27

The agents that write a PR record memory again, and nothing in this
plugin curates it.

- `issue-developer`, `issue-fixer`, `code-documenter`, `style-checker`
  and `docs-writer` declare `memory: project`. With memory turned on in
  Claude Code, each reads and writes its own entries under
  `.claude/agent-memory/`.
- None of them commits a memory file or copies one anywhere at the end
  of a run. An entry written inside an agent's worktree is removed with
  that worktree unless something outside this plugin keeps it: the
  `memory-tools` plugin, when enabled, records each write as it
  happens.
- The `agent-memory-scrubber` agent is removed. No run had spawned it
  since 0.101.0.
- The status line no longer has a `memory scrub` phase.

## 0.104.0 — 2026-11-27

The merge monitor retries a poll that fails on a recoverable error. It
used to end on the first failed poll, whatever the cause, so one
dropped connection to GitHub stopped the watch on a PR that was still
open and unchanged, and nothing restarted it.

- A failed poll is recoverable when its error names a connection
  error, a timeout, a rate limit, or an HTTP 429 or 5xx response. Every
  other failure ends the watch at once, as before.
- A recoverable failure is tried again after a fixed wait, with no
  backoff. It does not count as an unchanged poll, and a poll that
  completes restarts the count of consecutive failures.
- New config keys set the retry: `merge-poll-error-retry-seconds`, the
  wait, default `30`, and `merge-poll-error-max-retries`, how many
  consecutive failures are retried before the next one ends the watch,
  default `15`.
- `sdlc-pr-monitor` takes both as required arguments, as
  `sdlc-pr-monitor <PR> <interval> <bound> <retry-wait> <max-retries>`,
  and refuses any other argument count. Each retried failure prints a
  `Polled <PR>: recoverable failure <k>/<max-retries>: <error>` line.
- `sdlc-pr-monitor` now writes one temporary file, holding the last
  call's error output, and removes it on exit.

## 0.103.0 — 2026-11-27

The readiness check traces an issue body against the code, and a
`ready` verdict is stamped on the issue so that a later check repeats
only what could have changed. Needs `issues` 0.20.0 or later.

- A full check now includes a trace. For each behavior the body
  specifies and each acceptance criterion, it reads the code the body
  names or calls, confirms that names, interfaces and validators behave
  as the body assumes and that the criterion can pass, and follows any
  state the change introduces through success, stop and re-run. It runs
  no command the body spells.
- A `ready` verdict is recorded as one comment on the issue, headed
  `## Orchestrate readiness`: a hash of the body and the blocked-by
  edges, the graded commit of the default branch, the sdlc version, and
  the files the verdict relied on. Any account's stamp counts.
- With a stamp whose hash and version match, a later check skips its
  model-graded part when the default branch has changed none of the
  stamped files, and otherwise grades only whether that diff breaks the
  body. It runs in full when the body or a blocked-by edge changed,
  another sdlc version wrote the stamp, the stamp is missing or
  unreadable, the stamped commit is not an ancestor of the default
  branch, or the mechanical check found a gap. The mechanical check
  itself runs every time.
- `sdlc-readiness-stamp`, a new executable, owns the stamp. `check <N>`
  prints `match`, `diff <commit>..<head>` with the stamped files the
  diff touched and kept, or `full` and the reason. `write <N> --commit
  <sha> --file <path>...` writes the stamp, adding the body's
  files-affected paths itself.
- `write` refuses, writing nothing, unless the working tree is clean
  and its HEAD, `--commit` and the freshly fetched default branch are
  one commit. It stores an absolute `--file` path inside the working
  tree relative to its root, drops one leading `./`, and refuses a path
  that is absolute outside the working tree or has an empty, `.` or
  `..` component.
- The script finds the tracker in `.issues/repo-config.md` whether or
  not blank lines precede the front matter. Under a Jira tracker
  `check` prints `full` and `write` writes nothing.
- `/sdlc:orchestrate-ready` writes the stamp after its final `ready`
  verdict, once no design question waits on an answer, and does so on
  a board with no status to set as well. `/sdlc:orchestrate` writes it
  after a `ready` verdict from a narrowed or full check. Neither writes
  after a skipped check, and a refused write is reported and leaves the
  verdict `ready`.
- `/sdlc:orchestrate-ready` runs the check again after it records that
  the groomed issue is blocked by another, since that edge is part of
  what the check graded.

## 0.102.0 — 2026-11-27

`/sdlc:orchestrate-cleanup` leaves a running agent's work alone. It
used to unlock and remove every worktree in its scope whatever the lock
said, and `--all` removed every local branch but the default branch and
every other session's scratchpad, so a cleanup run while other
orchestrate runs were in flight destroyed their work in progress,
unpushed commits included.

- Every locked worktree is kept, with the branch it has checked out,
  whatever its lock reason. A worktree with a kept worktree inside its
  directory is kept too.
- Only two kinds of local branch are deleted: a `worktree-agent-<id>`
  branch whose worktree is removed or already gone, and an issue branch
  once all its issues are closed. An issue whose state cannot be read
  counts as open. The per-PR form considers no issue branch but the
  PR's own.
- Scratchpads and `.claude/tmp/` are kept while a locked worktree
  remains. The per-PR form counts only the PR's own worktrees, and
  holds back the PR's `.claude/tmp/` entries.
- `--stale-locks`, new on both forms, also removes the locked worktree
  of a dead agent: one whose lock names a process that is gone, or that
  started at another time than the lock records. A worktree whose lock
  names a running process, or that is locked for any other reason, is
  kept with the flag too.
- The per-PR form releases the locks of the PR's own finished agents
  and removes their worktrees, with or without `--stale-locks`: those
  the PR's state records, locked by the session the cleanup runs in.
  `--all` makes no such exception.
- Each thing kept prints a `keep` line saying why, `would-keep` under
  `--dry-run`. A keep is no failure and leaves the exit status as it
  was.
- The readiness refusal for an issue a local branch names no longer
  points at `/sdlc:orchestrate-cleanup`, which now keeps an open
  issue's branch. It names `git branch -D <branch>`, once no run is
  using the branch.

## 0.101.0 — 2026-11-26

sdlc agents no longer record or curate memory. With Claude Code's auto
memory off, no agent read or wrote any, so the capture step and the
curation pass did nothing. Where they did run, the curation commit
landed after the last review round and reached the ready flip
unreviewed.

- `issue-developer`, `issue-fixer`, `code-documenter`, `style-checker`
  and `docs-writer` declare no memory and copy nothing into the
  session's inbox at the end of a run.
- Neither `/sdlc:orchestrate` nor `pr-merge-readiness` spawns
  `agent-memory-scrubber`.
- The run's reports carry no memory-curation lines.
- The `agent-memory-scrubber` agent still ships and does what it did
  when you spawn it yourself. No run does.

## 0.100.0 — 2026-11-25

The plugin follows a session started under another Claude Code config
directory. It looks for Claude Code's own files under
`CLAUDE_CONFIG_DIR` when that variable is set and not empty, and under
`$HOME/.claude` otherwise, where it used to look under `$HOME/.claude`
always. With the variable unset, nothing changes.

- Every agent reads the global `CLAUDE.md` in the directory
  `claude-home` prints. `claude-home` comes with the `cc-tools` plugin
  from 0.12.0 on, so that is now the oldest `cc-tools` this plugin
  works with.
- `reload-after-compact` finds your own skills, the installed-plugin
  registry and the plugin cache under the config directory, and leaves
  the files under its `rules/` to Claude Code, which restores them
  itself.
- `sdlc-agent-result-persist` records each review agent's transcript
  path under the config directory's `projects/`.

## 0.99.1 — 2026-11-24

A review round posts its review again. `theorem-based-pr-reviewer`
staged the review body by writing `summary.md` with the `Write` tool,
and the harness refuses a subagent that write, so a reviewer running as
a subagent posted no review.

- The reviewer posts its review from a file
  `sdlc-agent-result-persist --mode summary --out` writes, so no step
  has a model copy the body.
- `sdlc-agent-result-persist --mode summary` takes an optional
  `--out <path>`. With it, the mode writes the bytes it otherwise prints
  to that path and prints nothing; without it, the output is unchanged.
- The body is rendered whole before it replaces the file at the path,
  so a render that fails or is refused leaves that file as it was.
- `--out` is refused with an empty path, a path that is a directory, a
  path whose parent directory is missing, and in every other mode. The
  script creates no directory.

## 0.99.0 — 2026-11-23

The README is now a user manual: what the plugin does, why you would
want it, what it needs, how to start and what a run looks like, and
what it leaves to you, followed by the config keys and the rosters of
skills, agents, executables, hooks and files written.

- The rules for changing the plugin itself, which the README used to
  hold, load from the plugin's own `CLAUDE.md`, and the table of which
  file owns which statement from `docs/rules/owners.md`.
- `issue-developer` and `issue-fixer` describe `/issue-view` as
  preloaded through their `skills:` frontmatter, and no longer as
  invoked through the `Skill` tool.

## 0.98.0 — 2026-11-23

Agents no longer read READMEs as instructions, this plugin's included.
A README is documentation for people, so a rule that only a README
states no longer reaches an agent.

- The readiness check's search for a repo statement an issue
  contradicts counts no README as an instruction file. In place of the
  root `README.md` of each plugin the issue touches, it reads the nested
  `CLAUDE.md`, and the on-demand files it routes, of every directory
  the issue touches.
- `theorem-generator` takes the sweep sections it writes consistency
  theorems from out of those same files, and no longer out of each
  touched plugin's README.
- The rule for editing this plugin, that changing what an agent does
  also edits the orchestrator skill that briefs it, loads from the
  plugin's own `CLAUDE.md`.

## 0.97.0 — 2026-11-23

The merge monitor no longer hands back without an outcome. `pr-monitor`
could end its turn partway through its polling and report nothing
about the PR; the run then stopped watching an open PR, so a merge went
unreported and the post-merge cleanup never started.

- `sdlc-pr-monitor` is a single run. The agent starts it once, in the
  background, and it polls until the PR merges, closes unmerged, falls
  `BEHIND` or `DIRTY`, or sits unchanged for the bound's number of
  polls. It no longer stops short of a time limit to be called again,
  and takes exactly a PR, an interval and a bound.
- `merge-poll-interval-seconds` has no upper cap. A value above `540`,
  which used to abort the run at pre-flight, is now accepted.
- `pr-monitor` waits on the run with `Monitor` watches that follow the
  run's output, one at a time, and never with a timer. A turn it ends
  while the run is going is not a report: `/sdlc:orchestrate` waits
  for the agent's next hand-back and spawns no second monitor on the
  PR.
- A run that ends with no outcome and no error, as one killed by a
  signal does, is reported as an error giving its exit code and last
  line.
- Before it reports, `pr-monitor` stops every background task and
  watch it started, including any that would expire on its own.

## 0.96.0 — 2026-11-22

The `/sdlc:orchestrate` status line now shows a review round's stage
and theorem counts, which it never did, and names the issues the run is
on and the round in every part of a loop:

```text
PR #812 (#745 #746) · code loop r2 · theorem-based-pr-reviewer › disprove 15/31 theorems
```

- The reviewer's row stays on the line, with the round's stage, while
  its disprovers and verifiers run. The reviewer ends its turn while it
  waits on them, and the line used to drop it then, so `disprove` and
  `verify` read `PR #812 · code loop r1` with no agent and no count.
- The run's issues lead the line in every phase. Before a PR exists
  the line starts with them alone, `#745 #746`, from `readiness`
  onward; on a PR they follow it in parentheses. They are the issues
  the run's readiness checks were run on, in that order, so a session
  resumed mid-run, which saw no readiness check, shows a PR without
  them.
- A PR shows its own issues once it has a review round. In a run of
  several batches a PR's line carries all the run's issues until that
  PR's first review round starts, and from then on the issues that
  review was briefed with.
- A loop shows a round before its first review: the next one. Rounds
  number on across both loops, so a fresh code loop shows `r1`, a doc
  loop after code rounds r1 and r2 shows `r3`, and a code loop
  re-entered after doc round r3 shows `r4`. Until now `code loop` and
  `doc loop` carried no round while the `code-documenter`,
  `style-checker` and `docs-writer` ran ahead of that review.
- An `issue-fixer` or `code-documenter` row names the round whose
  findings it answers, while the phase keeps that round:
  `code loop r1 · issue-fixer › r1 findings`. A session resumed at
  such a spawn shows the same, as long as the PR's latest round was
  reviewed in that loop.
- The seed row names its running children, as any row with no stage
  and no findings round does:
  `#745 · seed · theorem-based-pr-reviewer › theorem-generator`, then
  `› theorem-assessor`.
- A trailing PR, `| #<n> <phase>`, carries no issues.

## 0.95.0 — 2026-11-22

`/sdlc:orchestrate` and `/sdlc:orchestrate-ready` refuse an issue that
is already done or already being worked. Until now the readiness check
graded the issue's body and nothing else, so a closed issue, an issue
with an open PR, and an issue another session had started all passed
when their bodies were well specified.

An issue is refused, before its body is graded, when any of these
holds:

- It is closed.
- An open PR closes it. A PR that was merged or closed unmerged does
  not count.
- A local branch in this clone names it, alone or in a batch. The
  refusal names the branch and says to run `/sdlc:orchestrate-cleanup`
  on it. Nothing resumes on a leftover branch.
- Its status is not one the skill allows, in a repository with a status
  slot. An issue with no status, off the board or on it with the field
  empty, is refused too. A repository with no status slot skips this
  check.

What each skill does on a refusal:

- `/sdlc:orchestrate` prints each refusal and stops the whole run,
  before any branch or PR exists.
- `/sdlc:orchestrate` checks every member of a batch again directly
  before it sets that batch In Progress, so an issue another session
  started after the first check is caught. On a refusal it sets none of
  the batch's issues In Progress, assigns none, and starts no developer
  for the batch.
- `/sdlc:orchestrate-ready` prints each refusal and ends the session.
  It rewrites no body and sets no status after one.
- Neither skill offers to resolve a refusal: reopening an issue,
  closing a PR, deleting a branch and changing a status stay yours.

Two new sdlc config keys hold the allowed statuses:

| Key | Skill | Default |
| --- | --- | --- |
| `orchestrate-statuses` | `/sdlc:orchestrate` | `[Todo, Ready]` |
| `orchestrate-ready-statuses` | `/sdlc:orchestrate-ready` | `[Backlog, Todo, Ready]` |

- Each is a list of one or more status names, the first sdlc config
  keys to hold a list. A higher tier's list replaces a lower one's
  whole, never merges with it.
- A name is matched against the issue's status ignoring case. A listed
  name the board lacks matches nothing and is no error.
- With no sdlc config file the defaults apply, so an issue at `Backlog`
  can be groomed but not orchestrated, and an issue at `In Progress` or
  `Done` is refused by both skills. If your board names its statuses
  differently, set both keys before your next run.
- `/sdlc:sdlc-config-global`, `/sdlc:sdlc-config-repo` and
  `/sdlc:sdlc-config-user` ask for each list, offering the board's
  status options and taking typed names beside them. When the board's
  options cannot be read — outside a git working tree, or in a
  repository with no status slot configured — the question is still
  asked and takes typed names alone.

`sdlc-readiness-check` changes with this:

- It takes `--allow-status <name>`, repeatable and required. A call
  with none is a usage error, exit 2, and checks nothing.
- A refusal exits 4 and prints one line per refusal, apart from exit 3
  for gaps in the body.
- It needs `git-issue-branch`, from `git-tools`, on `PATH` beside
  `issue-view`, and exits 1 without either.
- It still writes nothing to the issue on any exit.

The open-PR refusal relies on the `closed-by:` row `/issue-view` prints
from `issues` 0.19.0. With an older `issues` installed the row is
missing, and the check fails rather than passes: it exits 1 with a
message naming the `issue-view` it needs, and both skills stop on it.
Update `issues` to 0.19.0 or later alongside this version.

## 0.94.0 — 2026-11-21

An agent in the review pipeline is finished only when it has stored
its own result. An agent's report reaches its parent whenever the
agent ends a turn, and it can end a turn and keep working, so a parent
that judged the round on the report could act while the agent was
still running.

- The reviewer no longer writes off a theorem agent that reported back
  without storing a result. That agent stays in flight until it stores
  its result or its 15-minute deadline passes, and only past the
  deadline is it stopped and replaced. Before, it was stopped and
  replaced at once, while the original could go on to write its result.
  `sdlc-agent-result-persist --mode next` no longer prints
  `returned-unsaved`.
- `/sdlc:orchestrate` no longer re-spawns the reviewer as soon as it
  reports a round in progress. It first waits on the round's log until
  the round posts its review or no theorem agent is in flight, and
  re-spawns only when the wait ends with neither. Each pass of the wait
  reads `--mode next` before it re-derives the round, so a review
  posted as the last agents finish is not missed. Before, the first
  reviewer could go on to post its review while the second ran a round
  that counted against the PR's round cap.
- A review the round posted is the round's result, whether it posted
  during that wait or before the orchestrator waited at all, and the
  orchestrator acts on its verdict. It used to ask you whether the
  round stood or the reviewer should be re-spawned.
- `/sdlc:git-review-pr` waits on the round's log the same way before
  it tells you a round did not finish, and relays a review that posted
  under an in-progress report. It reads the round's number before it
  spawns the reviewer, so it still knows which round to relay once the
  review is posted.
- `sdlc-agent-result-persist --mode next` now also prints the agents
  in flight, and those spawned and yet to start, in a stage past the
  one the round is in, and an agent spawned for a theorem no records
  file names yet. The waits above rely on both.

A generated theorem list has to end with a count of its theorems.

- The generator closes its list with exactly
  `COUNT: mechanical <m>, semantic <s>`, after any retirements. The
  closing count had no fixed format before, and nothing read it.
- `sdlc-agent-result-persist --mode leave --stage generate` refuses a
  list whose last line is not that line, or whose counts do not match
  the settle modes of its records, and stores nothing. The generator
  corrects the line and tries again, within the three `leave` calls it
  already had for a refused list.

The reviewer's instructions are split by the moment they apply at.
What a review does is unchanged.

- `agents/theorem-based-pr-reviewer.md` keeps what every turn of a
  round needs, and names each of the files below once, where it
  applies.
- `skills/lib/theorem-based-pr-reviewer/resume.md` holds how a round
  is resumed and how an overdue agent is written off. The reviewer
  reads it when it finds a round already under way, or an agent past
  its deadline.
- `skills/lib/theorem-based-pr-reviewer/review-body.md` holds the
  sections of the argued review, the finding format, the field rules
  of the records file, and the calls that store the round and post its
  review. The reviewer reads it once the round's verdicts are derived.

## 0.93.0 — 2026-11-21

`/sdlc:orchestrate-ready` raises one design gap per turn. It used to
put every open design gap of an issue to you in a single question.

- Each turn's question holds one design gap, and the next is raised
  only after you answered that one.
- The opening report still lists every gap with its proposed default
  answer, so you can see how long the conversation is, and now says
  that the design gaps come one per turn.
- Design gaps an earlier session left open are put to you again one
  question per turn. A question that session wrote with several gaps
  in it comes back whole.
- Decisions that are grouped on purpose are still asked together: a
  plan's decision items, and the style findings of
  `/sdlc:orchestrate`.

## 0.92.0 — 2026-11-20

Round 0, the seed of a batch's theorem set, now runs through
`theorem-based-pr-reviewer`, so the seed's generator tier follows the
same rubric as every other round's.

- `/sdlc:orchestrate` spawns the reviewer once per batch on a **seed
  brief** — the batch's issues and the default issue source branch,
  and no PR — in place of spawning `theorem-generator` and
  `theorem-assessor` itself. The reviewer picks the generator's tier by
  its own rubric, read against the issue bodies, spawns both agents,
  posts no review, and reports back the candidate list, the assessment
  and the tier that ran.
- The seed could previously run at `high` or `xhigh`, tiers the rubric
  never picks, with no override given. It now runs at `low` or
  `medium` unless you name a tier: one you volunteer at the plan still
  overrides the rubric for the seed and for every review round on the
  batch's PR.
- How the seed is settled is unchanged: `seed-review` decides, as
  before, whether you rule on the list, it is accepted as emitted, or
  the assessment's recommendations are applied.
- The status line shows `seed` while that reviewer runs, and a session
  resumed mid-run shows the line again from it. A standalone
  `/sdlc:git-review-pr` still shows no line.
- `/sdlc:orchestrate-analysis` counts the seed reviewer's time as other
  agent work, not as a review round, and measures the wait for your
  seed ruling from that reviewer's report. It takes a reviewer for the
  seed's only when it was spawned before the run's first
  `issue-developer`: in a transcript with no `issue-developer` spawn,
  the seed reviewer counts as a review round and no seed-ruling wait
  is measured.

A carried theorem whose subject is gone no longer blocks the review.

- A disprover has a fourth verdict, `SUBJECT REMOVED`, for a claim
  about code, text or a symbol that does not exist at the head under
  review. Its report quotes the claim's subject and names the search
  that came back empty.
- A theorem carried from an earlier round that gets this verdict is
  retired as `subject removed`, with no finding and no effect on any
  verdict, and the review lists it on its skipped line. Before, such a
  theorem retired only when the generator noticed the removal; one it
  missed came back `UNSETTLED` and the round was `BLOCKED` on a PR with
  no finding, until a human rejected the theorem and another round ran.
- The verdict is decided by what the claim requires, not by how the
  subject went missing. A claim that requires the PR to add or keep
  its subject — an acceptance criterion calling for text the branch
  does not carry, say — is `DISPROVED`, and the absence is its
  counterexample. A claim that only describes the subject is
  `SUBJECT REMOVED`. A claim that asserts the subject's absence is
  checked like any other, and survives when the absence holds.
- A theorem generated in the same round as the verdict is not retired:
  it is reported as unsettled, a pipeline defect, since no later change
  removed what it was written about.

## 0.91.0 — 2026-11-20

An `/sdlc:orchestrate` run now pins one status line under the prompt,
showing where the run is:

```text
PR #812 · code loop r2 · theorem-based-pr-reviewer › disprove 15/31 theorems
```

- The line names the PR the run is on, the phase it is in —
  `readiness`, `plan`, `seed`, `develop`, `code loop`, `doc loop`,
  `memory scrub`, `merge readiness`, `finalizer`, `monitor` or
  `cleanup` — and the agents running, a name running more than once
  written as `<name>×<n>`. A part with nothing to show is left out.
- During a review round, `code loop` and `doc loop` carry the round as
  `r<round>`, and the reviewer is followed by the round's stage, with
  the theorems settled out of those in the stage during `disprove` and
  `verify`. The round stays with its loop: a PR that moves from one
  loop to the other shows no round until a reviewer runs in the loop it
  entered, and a PR that comes back to a loop from any other phase
  shows that loop's round again.
- Any other agent with running children is followed by their names.
- Every other PR that still has a running agent follows as
  `| #<n> <phase>`, or as `| #<n>` when nothing has set a phase for
  it.
- The line appears when `/sdlc:orchestrate` is invoked. A session
  resumed mid-run shows it again from the next `sdlc:` agent the main
  conversation spawns other than `theorem-based-pr-reviewer`, so a
  standalone `/sdlc:git-review-pr` shows no line. It is redrawn as the
  run moves and every 5 seconds while an `sdlc:` agent is running, and
  cleared when the run's cleanup ends or the session does.
- `/orchestrate-status off` turns the line off, `on` turns it on, and
  no argument flips it. The command runs while a turn is in flight and
  costs no model turn. The line is on when a session starts, and the
  choice lasts the session.

`sdlc-agent-result-persist` gains `--mode progress --pr <ref>`, the
read the line takes a round's progress from: one tab-separated line
giving a PR's latest round, its type, its stage and how many of the
stage's theorems are settled, and nothing for a PR with no round log.

`hooks/hooks.json` now names one module, `hooks/register.ts`, which
registers the plugin's hook files, since the hook engine takes one
module per plugin.

## 0.90.0 — 2026-11-19

The readiness bar gains two items, and `/sdlc:orchestrate-ready` now
asks the human only the design decisions a body leaves open, and sets
an issue Ready only once each has the human's answer.

The readiness bar:

- **Outcome, not method** fails a body that prescribes implementation
  steps instead of outcomes: a fix per finding of a linter, type
  checker, test run or scanner, a file and line given as where to make
  a change, or a tool's diagnosis stated as fact. A config file's
  content, a name, a placement, a policy, an interface a consumer
  depends on, and an observable outcome such as "the tool reports
  clean" all still pass. Grooming restates each failing sentence as its
  outcome, without a question.
- **No contradicted repo statement** fails a body that specifies
  something a `CLAUDE.md`, a file under `docs/rules/`, a skill, an
  agent file or a touched plugin's root `README.md` forbids, unless the
  body says the statement is deleted, replaced with given text, or
  given a named exception with its reason. The check searches those
  files on every run and reports what it searched on a `Searched:` line
  ahead of the gaps.
- A gap with only one possible repair is labelled `mechanical:` — an
  `## Acceptance` section, the acceptance headings missing beside one,
  a sentence failing "Spec quality", and a files-affected list under a
  level-2 heading other than `## Files affected (floor)`. A mistitled
  list is recognised only under a level-2 heading naming files
  affected, over items that open with a backticked path or end in a
  files-affected tag, and its bullets are then read as the list.

Grooming, `/sdlc:orchestrate-ready`:

- A design question's record must now name the existing pattern: the
  `path:line` in the repository that already does the thing, or the
  exact search that found none. `sdlc-decision ask` refuses a
  `design-gap` problem without it and prints it in the question as
  `Existing pattern:`. A pattern that exists is option 1 and the
  recommendation, unless the reason given says why it does not fit.
- Mechanical gaps and "Outcome, not method" gaps are repaired in the
  rewrite and listed in the final report, with no question.
- No question is raised about a system the repository holds no source
  or config for, such as another repository or a remote backend. The
  body states in one sentence what the change assumes of it. A "Sandbox
  fit" gap is handled the same way, and the out-of-repo work it removed
  is offered as a side-effect issue.
- A "Self-contained" or "Dependency posture" gap is put to the human,
  and the body is changed only as the answer says.
- The rule against a multiple-choice form is gone: every design gap is
  a decision record with two to four options, and the options of a
  decision too open to enumerate are candidate proposals. An answer in
  free text is still accepted.
- The status is flipped only when the readiness check passes and
  `sdlc-decision pending` finds no design gap waiting on an answer. A
  body that passes the check on the skill's own proposed text is no
  longer enough.
- A design gap a reply left unanswered is asked again on its own
  record, at the start of the next session included, instead of in a
  new record.
- New config key `ready-rewrite-approval`, `ask` or `auto`, default
  `ask`. Under `auto` the closing approval of the acceptance criteria
  and the files-affected list is skipped once every design gap is
  answered, and the skill prints what it wrote.

A contradicted repo statement during `/sdlc:orchestrate`:

- `issue-developer` and `issue-fixer` no longer settle a conflict
  between an issue and a rule the repo chose. They stop and report the
  statement and its file, and the orchestrator puts it to the human
  with the issue edit inside each option.
- A statement about what the harness or a tool can do is deleted, with
  every restatement of it, only after a read-only test showed it false,
  and the test and its output are reported. One that is not tested, or
  not shown false, goes to the human like a rule.
- The plugin carries this rule itself. The section of this
  marketplace's root `CLAUDE.md` that had the implementer settle such a
  conflict inside the PR is removed.

`sdlc-decision`:

- New mode `pending (--pr <ref> | --issue <ref>)` exits 4, naming each
  one, while a `design-gap` problem has no ruling and no answer, and 0
  otherwise.
- New mode `question (--pr <ref> | --issue <ref>) --decision <n>`
  prints a record's question again, exactly as `ask` printed it. `ask`
  now stores the question beside the record. For a record stored before
  this version, `question` renders the same text from the record, which
  needs `yq`.
- `answer` accepts a record again while any of its problems is still
  open, and records picks only for those. Each reply is appended to the
  stored replies, starting on a line of its own.
- `answer` stores its files whole or not at all, and reports a failed
  write as `cannot store <path>`, as `ask` does.

The `reload-after-compact` hook now reloads the readiness skill for the
whole of an orchestrate run, where it used to drop it once the run's
first agent was spawned.

## 0.89.0 — 2026-11-18

After a compaction, the `reload-after-compact` hook's reload message
is drawn on screen as one summary line, instead of a row holding the
full text of every reloaded file. The model still receives the full
text.

- The line reads
  `sdlc: reloaded <A> files (<T>k tokens) after compaction`, followed
  by `; <B> not appended`, `; <C> unreadable` and `; state file failed`,
  each only when it applies. `<A>` counts the files appended, `<B>`
  those past the reload budget and `<C>` those that could not be read,
  and `<T>` is the appended text in tokens, counted as characters ÷ 4
  and rounded to the nearest thousand. It is drawn dim, on every
  surface.
- Every other user message is drawn as before.
- In the reload message's list of files, each entry now states its
  status ahead of its path: `- (appended below) <path>`,
  `- (not appended: read it before acting on it) <path>` or
  `- (could not be read: <error>) <path>`. Before this version the
  path came first.
- Every path and error text in that list, and every state-file error
  in the message's `State:` paragraph, is now written on one line, its
  lines joined with ` | `.

## 0.88.0 — 2026-11-18

Every question `/sdlc:orchestrate` and `/sdlc:orchestrate-ready` put to
the human now goes through a checked decision record with numbered
options, and an unconfigured run no longer stops for a finding outside
the issue it can fix in the PR, or for a finding class that recurs.

Needs `issues` 0.15.0, and mikefarah `yq` v4 or later on `PATH`.

Changed behaviour with no config. To get the old questions back, set
either key to `ask` with a `sdlc-config-*` verb:

| Key | Values | Default |
| --- | --- | --- |
| `outside-criteria-finding` | `ask` \| `fix-in-pr` | `fix-in-pr` |
| `recurring-finding-class` | `ask` \| `fix-class` | `fix-class` |

- New executable `sdlc-decision`. `ask` takes a YAML record of the
  problems one turn raises. Each problem carries a class, a problem
  statement, two to four options, one recommended option and the
  reason for it, and each option carries what it does, its evidence
  and its cost to the human. `ask` refuses a record with a slot empty
  or malformed, naming every failing slot, and checks that a `file:`
  evidence's quote is on the line it names. It never runs a `command:`
  evidence.
- A question is printed with its problems numbered `P1`, `P2`, … and
  each problem's options `P1.1`, `P1.2`, …, so a reply of option ids
  maps to one option per problem. The human can still answer in their
  own words.
- `sdlc-decision answer` stores the option picked for each problem and
  the reply verbatim, and `sdlc-decision print` lists the stored
  records of a PR or an issue. Records are kept under
  `${XDG_STATE_HOME:-$HOME/.local/state}/sdlc/<host>/<owner>/<repo>/`,
  in `pr<N>/decisions/` for a PR and `issue<N>/decisions/` for a
  grooming session or a batch whose PR is not open yet.
- Every remaining question either skill asks goes through
  `sdlc-decision`: a plan's decision items, a developer's out-of-scope
  change, a paused style finding, a design decision, a relayed
  escalation, a loop's end, and whether to keep waiting on a merge. A
  plan that carries decision items ends on that question in place of
  `Ready to proceed?`, and the reply also confirms the plan. The plan's
  own confirmation prompt and the per-theorem seed rulings under
  `seed-review: ask` keep their shapes.
- A problem never has fewer than two options or more than four. A
  longer list of candidates is shown as the three ranked first, beside
  an option to name another or, for a decision the human can decline,
  to skip it. A list of one is taken as the pick, with no
  question and no record, unless the decision is one the human can
  decline.
- A decision can be declined only where the skill asking it states
  what skipping it does, and then one of its options is that outcome.
- `/sdlc:orchestrate-ready` resolves the sdlc config before its first
  question and prints each value beside its tier. Its grooming
  questions are decision records too; a free-text answer is stored
  beside the pick `none`.
- New standing ruling `outside-criteria-finding`. Under `fix-in-pr`,
  the default, a finding whose fix lies outside the issue's acceptance
  criteria, or an observation no review filed, is fixed in the PR with
  no question, and the issue is edited where the fix departs from its
  text. That applies only when every file the fix touches is in this
  repository, the PR is still a draft, and the orchestrator can name
  one fix with no condition attached, backed by evidence. Any other
  such finding is still put to the human.
- New standing ruling `recurring-finding-class`. Under `fix-class`,
  the default, a finding class filed on two consecutive rounds gets
  one fixer brief covering every instance of the class, with no
  question. A class that recurs again after that brief is put to the
  human.
- A decision a standing ruling resolved is named in the report of the
  round that resolved it, and the PR's final section records it as
  that config key's ruling.
- A finding still open at a loop's round cap now reaches the human
  only as that loop end's decision, which lists each open finding. It
  is no longer a Needs Your Attention row of the run summary, which
  reverses the 0.83.0 change that made it one. A PR still draft at the
  end of the run because of a pick at a loop's end is listed under a
  new Left Draft table with that pick; one that later went ready or
  merged is listed where that state puts it.
- New config keys `follow-up-issue-type`, `follow-up-issue-priority`,
  `follow-up-issue-status` and `follow-up-issue-assignee`, each
  defaulting to `repo-default`: the fields a follow-up issue the human
  ordered is filed with when the order named none. `repo-default` uses
  the target repository's own default and asks nothing, except for a
  priority or status slot configured with no default. `ask` makes the
  field a question. The assignee key also takes `@me` and `none`,
  which files the issue unassigned.
- When a follow-up issue's type or assignee is asked and the human
  declines, a declined type gets whatever type `/issue-create`
  resolves, and a declined assignee files the issue unassigned.
- Pre-flight prints every new key beside the tier it came from, and
  the `sdlc-config-*` verbs offer them.
- `/sdlc:orchestrate-analysis` reports a Decisions table: per class,
  the questions asked, the records a standing ruling resolved, the
  picks equal to the recommendation, the picks that differ, and the
  answers in free text. It counts the records of the PR, of each issue
  the PR closes, and of each issue its branch names, so a member
  dropped from the PR is still counted.
- `sdlc-decision ask` moves review state from the layout that predates
  the host segment, and writes `repo.yml`, exactly as
  `sdlc-agent-result-persist` does. When that move cannot remove a
  directory it emptied, the failure is now reported and the move still
  succeeds; it used to pass unreported.
- `sdlc-decision print` handles a state path that contains a newline.

## 0.87.0 — 2026-11-17

An unconfigured `/sdlc:orchestrate` run now applies the seed
assessment's recommendations instead of setting them aside, and
`pr-finalizer` corrects PR-body claims the branch contradicts whether
or not a teammate reported them.

Changed default. To keep the old behaviour, set `seed-review:
accept-as-emitted` with a `sdlc-config-*` verb:

| Key | Old default | New default |
| --- | --- | --- |
| `seed-review` | `auto-accept` | `accept-recommended` |

- `seed-review` takes one of `ask`, `accept-as-emitted` and
  `accept-recommended`. `ask` is unchanged: the run shows the seed
  candidates with `theorem-assessor`'s assessment and waits for the
  human's rulings. `accept-as-emitted` is what `auto-accept` did: it
  shows both, accepts every candidate as the generator emitted it, and
  applies no recommendation. `accept-recommended`, new and the default,
  shows both, applies every recommendation — rejects, settle-mode
  changes, merges, splits, rewrites and coverage-gap adds — and
  continues without waiting. Before this version no value applied the
  assessment without a wait.
- `auto-accept` is a deprecated alias for `accept-as-emitted`. A config
  file that sets it keeps its behaviour, pre-flight prints the value as
  `accept-as-emitted` and names the alias beside its tier, and a
  `sdlc-config-*` verb that rewrites the file writes
  `accept-as-emitted` in its place.
- That a seed recommendation applies only when the human adopts it
  still holds under `ask`. `accept-recommended` is the one exception:
  choosing the value adopts every recommendation in advance.
- Under `accept-recommended`, a seed theorem the assessment rejected or
  merged away is recorded as retired with `state-detail:
  assessor-rejected`, and a claim the assessment wrote — by a merge, a
  split, a rewrite or an add — carries `minted-by: assessor`, as on a
  review round.
- Round 0's log carries a new record under `accept-recommended`,
  `seed-review <instant> accept-recommended`, marking the whole seed as
  applied by recommendation. `sdlc-agent-result-persist --mode
  seed-review --round 0 --value accept-recommended` writes it, and is
  refused at any other round and with any other value. Under `ask` and
  `accept-as-emitted` round 0's log is unchanged.
- Where round 0's log carries that record, `/sdlc:orchestrate-analysis`
  lists the seed's rulings as applied by recommendation under config,
  quotes no human reply for them and labels no wait as the seed
  ruling, and the PR's final section attributes the seed's rulings to
  the recommendations rather than to the human.
- `pr-finalizer` checks every factual claim in the PR body above its
  own section — what the change does, and which identifiers, queries,
  files and settings it uses — against the branch at its head and the
  round records. Each claim that evidence contradicts is listed under
  "Corrections to the body above", quoted, with what is true now and
  the commit or round that shows it. Before this version only a stale
  claim a teammate's report named was corrected, so a claim a later
  fixer round falsified could reach the merged PR uncorrected. The
  body above the section is still never rewritten, a claim the
  evidence neither confirms nor contradicts is left alone, and a claim
  a report also named is listed once.

## 0.86.0 — 2026-11-17

Every theorem list a generator produces is now assessed by a new
agent, `theorem-assessor`, before any disprover runs. Before this
version only the seed list was assessed, by the orchestrator itself,
so a duplicate, a compound claim, or a claim that only a run of the
merged change could settle went to a disprover unchallenged on a
review round.

- New agent `theorem-assessor`. It recommends one action per theorem —
  accept, reject, change settle mode, merge, split or rewrite — and
  proposes a theorem for each acceptance criterion or stated behavior
  no theorem tests. Beyond what the seed assessment judged, it asks
  whether a disprover can settle the claim before merge, from the
  branch's tree and commands it can run locally.
- At the seed, `/sdlc:orchestrate` spawns the assessor instead of
  assessing the list itself. What the human sees and rules on is
  unchanged, and so are both `seed-review` values: `auto-accept` still
  shows the assessment and applies none of it.
- On a review round, the reviewer spawns the assessor on the theorems
  the round's generator emitted and applies every recommendation
  without asking. The posted review lists each recommendation applied
  other than an accept. A round with no delta and no new adjustment
  comment spawns neither agent, and a theorem made from an adjustment
  comment is never assessed.
- A theorem the assessor rejected or merged away is recorded as
  retired with `state-detail: assessor-rejected`. A `--full` round
  disproves it again, as it does every retired theorem but one a human
  refuted.
- A theorem whose claim the assessor wrote — by a merge, a split, a
  rewrite or an add applied on a review round — carries `minted-by:
  assessor` in the round's records, and the PR's final section
  attributes it to the assessor rather than to the generator or the
  human. A seed claim the human adopted carries no such line.
- `sdlc-agent-result-persist` accepts `--stage assess`, and `--mode
  next` prints an `assess` arm between `generate` and `disprove`. A
  reviewer whose resume passes end in that stage returns `in progress:
  assess — raise it`, as it does for `generate`.
- `/sdlc:orchestrate-analysis` reports each round's assessment as an
  `assessor` phase of its own, and measures the wait for the seed
  ruling from the seed assessor's report rather than the seed
  generator's.
- The review detail posted to a PR carries each round's assessment
  directly after the generator's list.

## 0.85.0 — 2026-11-16

An unconfigured `/sdlc:orchestrate` run now stops for the human less
often, the plan confirm and the batch size are configurable, and
`pr-monitor` no longer leaves a background task running after it
reports.

Changed defaults. To keep an old one, set the key to its old value
with a `sdlc-config-*` verb:

| Key | Old default | New default |
| --- | --- | --- |
| `seed-review` | `ask` | `auto-accept` |
| `merge-poll-interval-seconds` | `120` | `60` |
| `merge-max-unchanged-polls` | `15` | `720` |
| `code-review-max-rounds` | `5` | `10` |
| `loop-end` | `ask` | `auto-when-clean` |
| `docs-loop-end` | `ask` | `auto-when-clean` |

- With no config, the seed theorem list is accepted as generated, and
  a loop whose last review round is APPROVED with no open finding ends
  with no question. A loop at its round cap, or one the human's ruling
  ended, still asks.
- With no config, the monitor loop polls every 60 seconds and asks
  whether to keep waiting after 12 hours without a change in state,
  where it polled every 120 seconds and asked after 30 minutes.
- New config key `plan-confirm`: whether Execution waits for the human
  to confirm the plan. The plan is shown under every value. `ask`
  always waits. `auto` continues without waiting unless the plan
  carries a decision item. `auto-single-batch`, the default, continues
  without waiting only when the plan has exactly one batch and no
  decision item. A plan that does not wait ends with a line saying so
  and naming the value. Before this version every plan waited; set
  `plan-confirm: ask` to keep that.
- New config key `max-issues-per-batch`, a positive integer, default
  `8`: the most issues one batch holds. A batch the grouping would
  make larger is split into more batches. It replaces a fixed limit of
  5 issues per batch, and the plan no longer tells the human to split a
  run of more than 8 issues into two sessions.
- Pre-flight prints both new keys beside the tier each came from, and
  the `sdlc-config-*` verbs offer them.
- The orchestrator no longer asks the human for a `theorem-generator`
  tier. The seed generator runs at the tier the review rubric picks. A
  tier the human names unprompted, at the plan or later, still
  overrides the rubric for that batch.
- `pr-monitor` no longer hands back its report while a background task
  it started is still running. When the harness moves one of its
  polling calls to the background, it waits on that call and acts on
  its result as on a foreground call's. Before it reports, on every
  outcome, it stops every background task and watch it started and
  confirms each has ended, and its report says whether a call was
  moved to the background.

## 0.84.0 — 2026-11-16

`/sdlc:orchestrate` recovers on its own from a branch a dead agent
still holds, and asks for a resolving install at the plan rather than
escalating for one mid-run. Both need `git-tools` 0.12.0.

- An agent whose `git-branch-sync checkout` finds its branch held by
  another worktree reports exit 13. The orchestrator, or
  `pr-merge-readiness` for an agent it spawned, runs `git-branch-sync
  reclaim` on the branch and re-spawns that agent once. It passes
  `--holder-ended` only when the holder is an agent it spawned whose
  call has returned.
- `reclaim` refuses a branch with unfinished work, so this releases
  nothing unsaved. A second exit 13, or a `reclaim` that refuses, goes
  to the human with the output verbatim: a Needs Your Attention row
  from the orchestrator, the question from `pr-merge-readiness`.
- A batch needs a resolving install when a member issue's
  files-affected section lists a lockfile or a package manifest tagged
  `update` or `new`. The plan shows such a batch as a decision item
  with the install command, its directory, and whether any external
  version can move. The batch does not spawn until the human says yes.
- The developer of an approved batch pushes its manifest changes and
  stops, opening no PR. The orchestrator runs the approved command in
  that developer's worktree, commits and pushes the lockfile change,
  and spawns a fresh developer to finish the batch on the same branch.
- An install that fails, or that changes any file but a lockfile, is a
  Needs Your Attention row with its output verbatim.
- A developer continuing on a branch checks it out rather than creating
  one, and reports each member from every commit the branch carries.
- The developer's `Scope:` block is taken from the branch's whole diff
  against the source branch `git-branch-create` reported. On a
  continued branch, where it created none, the developer reads
  `default-issue-source-branch` itself.

## 0.83.0 — 2026-11-15

`/sdlc:orchestrate`'s review loops are now configurable, a Low finding
is fixed like any other, and a documentation round with no theorems can
post its review.

- New config keys `code-review-max-rounds` and
  `docs-review-max-rounds`: the most review rounds the code loop and
  the documentation loop run per PR. Each takes a positive integer or
  `unlimited`, and defaults to `5`, the cap both loops had before.
  Under `unlimited` a loop runs until a review approves with no
  findings.
- New config keys `loop-end` and `docs-loop-end`, each `ask` or
  `auto-when-clean`, default `ask`. `loop-end` governs the code loop's
  end, before the documentation loop starts; `docs-loop-end` governs
  the documentation loop's end, before the merge stages and the ready
  flip. Under `auto-when-clean`, a loop whose last review round is
  APPROVED with no open finding of any severity ends with no question
  and the next stage starts. A loop at its round cap, or one the
  human's ruling ended, still asks. Each key is set on its own, and
  with neither set every loop end waits for the human as before.
- Pre-flight prints all four new keys beside the tier each came from,
  and the `sdlc-config-*` verbs offer them.
- An APPROVED round with an open Low finding now runs a fixer round,
  with no question to the human. A loop ends on a round approved with
  no findings, and a Low still open at a loop's cap is escalated with
  the other open findings.
- The run summary's Low Findings table is gone. A finding still open at
  a cap, a Low included, is a Needs Your Attention row naming the key
  of the loop it persisted in.
- A style-check finding against text the issue body requires is settled
  by the orchestrator, quoting the issue's sentence, and is no longer
  put to the human.
- For a defect the PR's own diff introduced, the orchestrator
  recommends the fix in that PR, never a follow-up issue or leaving it.
- `sdlc-agent-result-persist --mode records` stores an empty payload,
  from `--from` or stdin, as an empty records file. A first
  documentation round whose generator emitted no theorems used to be
  refused there, which stopped the reviewer before it posted. `--mode
  review` and `--mode leave` still refuse an empty payload.

## 0.82.0 — 2026-11-15

The cleanup now keeps review state by default. It used to delete a
merged PR's review state after every `/sdlc:orchestrate` run, and every
PR's on an `--all` sweep, which destroyed what
`/sdlc:orchestrate-analysis` reads and what a round is diagnosed from.

- `/sdlc:orchestrate-cleanup` and `sdlc-orchestrate-cleanup` take a new
  flag, `--review-state`, in both forms. With it, review state is
  deleted as before: the PR's under `<PR>`, every PR's in the
  repository under `--all`. Without it, review state is neither listed
  nor deleted, and no `review-state` line is printed, `--dry-run`
  included.
- `/sdlc:orchestrate`'s post-merge cleanup passes no `--review-state`,
  so a merged PR's review state survives the run until the human
  deletes it.
- The `<PR>` form still removes the worktrees and branches of the
  agents the PR's state names, with or without the flag.
- Under `--all`, the list shown before the go-ahead includes review
  state only when `--review-state` was passed.

## 0.81.0 — 2026-11-13

A review round run after a close-out now reaches the PR, and a piece of
review detail too large for one comment is posted in full rather than
replaced by a pointer at local state the post-merge cleanup deletes.

- A detail chunk's first line is now
  `<!-- sdlc:theorem-records <first>-<last> <i>/<N> -->`, naming the
  lowest and highest round its chain holds. The seed's round-0 records
  ride in a chain without widening its range, unless no round has a
  log, when they post as `0-0`. Chunks in the old `<i>/<N>` form are
  still recognized, so `sdlc-pr-adjustments` keeps leaving them out.
- `sdlc-records-chain` groups chunks by range plus total, so chunks of
  two chains with the same total never combine, and prints one
  `complete\t<first>-<last>\t<N>` line per complete chain, oldest
  first. A complete old-form chain prints `-` as its range, and each
  `partial` line carries the range too.
- Supplementary chains: `sdlc-pr-post-theorem-records` posts one chain
  holding only the rounds above the highest round a complete chain on
  the PR already covers, with a round type's latest records only when
  their round is among them. Nothing already posted is posted again,
  and with no round above the covered one it posts nothing and exits 0.
  A partial chain and an old-form chain cover no round, so the next
  close-out posts a whole chain beside either.
- Its stdout is now one
  `existing chain: rounds <first>-<last>, <N> comments` line per
  complete chain already there that names its rounds, then
  `posted chain: rounds <first>-<last>, <N> comments` and the comment
  URLs when it posted one.
- Oversized-piece splitting: a piece too large for one chunk is split
  across consecutive chunks of its chain, and the "Too large to post"
  placeholder is gone. A split breaks between lines, and only a line
  too long for a chunk is cut, at a UTF-8 character boundary. A code
  fence open at a break is closed in that chunk and reopened in the
  next, and each continuation chunk opens with its file's heading plus
  `(continued)`. A fence a file leaves open is closed at that file's
  end, in a split piece and a whole one alike. A chain needing more
  than 9999 chunks exits 6 and posts nothing.
- `pr-finalizer`'s final section lists each chain with the rounds it
  holds as where the detail is, and never names local state for a
  round's detail.
- Only the human may reopen the review loop after a close-out, at any
  point before merge. The orchestrator returns a PR already marked
  ready to draft with `/github-prs:pr-draft` first, and the next
  close-out posts the rounds the chains are missing and flips it ready
  again.

## 0.80.0 — 2026-11-13

After a context compaction, a conversation gets back the full text of
the skills and rule files it was working from, rather than the
compaction summary's truncated account of them. The plugin now ships a
hook, `reload-after-compact`, that appends that text in one message
once the compaction has run.

- It reloads every skill the compacted loop invoked, through the
  `Skill` tool or as a slash command, and every `.md` file the loop
  opened with `Read` under a `rules/` or `skills/` directory. A plugin
  skill is found in its plugin's installed version, and a skill named
  without a plugin under the project's `.claude/skills/`, then
  `~/.claude/skills/`, then the installed plugins.
- It does not reload a `CLAUDE.md` or a file under `~/.claude/rules/`,
  which the harness re-injects itself, an agent definition, or any file
  opened under an `agents/` directory.
- A subagent's compaction reloads what that subagent invoked and read,
  and the main conversation's reloads its own.
- Once an `/sdlc:orchestrate` run has spawned its first agent, the
  files that serve only its opening — the readiness skill and the
  pre-flight and plan lib files — are no longer reloaded.
- A file used before an earlier compaction is reloaded again at a later
  one. The hook carries each loop's uses in a state file under
  `${XDG_STATE_HOME:-$HOME/.local/state}/sdlc/reload-after-compact/`,
  keyed by session and loop, rather than reading them back from an
  earlier reload message. Earlier reload messages are removed, so the
  conversation holds at most one.
- A new config key, `reload-after-compact-token-budget`, caps the
  reload, with tokens counted as characters ÷ 4. It defaults to
  `100000` and takes an integer of at least `64000`, written as one
  `reload-after-compact-token-budget: <digits>` line starting in the
  first column. Files are appended most recently used first, and the
  ones past the budget are listed by absolute path with an instruction
  to read each before acting on it.
- When a config tier file cannot be read, fails its `schema-version`
  check or holds an invalid budget line, the hook reloads nothing and
  writes one log line to the human naming the path and the error. It
  never falls back to the default for a broken tier. Any other line
  containing the key's name, a commented-out one or a second budget
  line included, makes the tier invalid.
- A file that cannot be read is named in the reload message with its
  error, and the compaction still completes.

## 0.79.0 — 2026-11-12

A review the pipeline did not post — a code-scanning review, a human
review — no longer shifts a PR's round numbers or moves the adjustments
cut, and a round number with no log no longer hides the rounds above it.

- The review body `sdlc-agent-result-persist --mode summary` renders
  opens with a stamp, `<!-- sdlc:review-round <n> -->`, naming its
  round. A review carrying the stamp on any line is a pipeline review;
  so is an unstamped one with both a `## Verdicts` and a
  `## Review method` line, as reviews posted before this version are.
  No other review is one.
- `sdlc-pr-round` numbers the round under way from the PR's pipeline
  reviews and its rounds' state rather than from its review count: the
  round after the highest stamped one, or, with no stamp, after the
  round holding the newest posted review's file. A round above that
  already begun and not yet posted keeps its number. A failed state
  read exits 1.
- `sdlc-agent-result-persist --mode rounds` lists each round from 1
  that has a log, ascending, leaving out the seed round and voided
  rounds.
- The review detail `pr-finalizer` posts, and the rounds its final
  section reports, cover every round that mode lists. Both used to
  count up from round 1 and stop at the first number with no log, which
  dropped every round on a PR whose first round was numbered 2.
- `sdlc-pr-adjustments` cuts at the newest pipeline review, so a comment
  posted before a code-scanning or human review still reaches the next
  round as an adjustment.

## 0.78.0 — 2026-11-11

A theorem disprover that cannot settle a claim from the tree and the
commands it can run now reports it `UNSETTLED` rather than `SURVIVED`,
so a survival resting on general knowledge no longer reaches the review
as a checked claim.

- The `UNSETTLED` report carries a `REASON` naming what settling the
  claim needs — a live run, a remote event, a runtime — and a `CHECKED`
  coverage record. Its theorem is disposed
  `unsettled-disprover-unsettled`, which blocks the review and is
  reported as a pipeline defect.
- An `UNSETTLED` report missing either line is malformed, disposed
  `unsettled-disprover-malformed` as before.

## 0.77.0 — 2026-11-08

The theorem-based reviewer no longer writes off a child that is still
running, and stops one it does write off before re-spawning its
theorem.

- A notification saying a child may still be running — one a child
  produces when it ends a turn over background work of its own — is
  interim: the reviewer records no `return` for it and writes nothing
  off. Only a final notification gets a `return`, so `returned-unsaved`
  now means a child that finished without saving. The theorem
  generator, disprover and verifier each never end a turn while
  background work of their own is running.
- Every write-off of a child the reviewer spawned, a `returned-unsaved`
  one included, runs `TaskStop` on that child before its theorem is
  re-spawned: a child that handed back can still be running, and its
  late `leave` would overwrite its replacement's. A child the reviewer
  did not spawn is still never stopped.
- `sdlc-agent-result-persist --mode wait` blocks until a `leave` lands
  in the stage, the earliest awaited child's deadline passes, or there
  is no child to wait on, then prints one line and exits. The reviewer
  runs it in the background before ending any turn that waits on a
  stage, so its run survives a child in the waiting state and it wakes
  at a deadline even when no notification arrives.
- `--mode next` prints a theorem whose child is spawned but has not yet
  entered as `spawned`, never `outstanding`, with the deadline measured
  from its last `spawn`; the reviewer spawns nothing on a `spawned`
  line. A theorem is awaited exactly when its last `spawn` in the stage
  is followed by neither an `enter` nor a `stopped`, decided by the
  order of the records and never by comparing counts. After a `-`
  write-off of a child that never entered, the theorem prints
  `outstanding` again unless an earlier child of it is still in flight.
- The reviewer records every child it spawns with `--mode agent` by the
  id its `Agent` call returned, so a child written off before its
  `enter` still names its worktree for cleanup. `--mode stopped` takes
  `-` as the agent id for such a child.
- The in-flight derivation is stated once and applied alike by
  `--mode print-in-flight`, `--mode next` and `--mode wait`.
- `--mode repos` refuses every flag but `--mode`, with exit 2, before
  it lists anything.

## 0.76.0 — 2026-11-04

`/sdlc:orchestrate` rules on what the repo already settles, the issue
body included, and puts only the rest to you, with its own analysis
beside it.

- A teammate's escalation, a Design Decision a review names, an
  out-of-scope observation and a merge-readiness question each get the
  same check first: a decision the repo settles becomes the
  orchestrator's ruling, quoting the sentence that settles it, and you
  are not asked. What stays open reaches you with the teammate's report
  whole, followed by what the orchestrator checked, which options
  survive, any option missed, and a recommendation, under labels the
  orchestrator assigned.
- A fixer-brief finding line can now end `— in scope: <sentence>` or
  `— settled, no fix: <sentence>`; the `— outside the issue; dropped`
  ending is gone, and `/sdlc:orchestrate-analysis` names each kind.
- Every ruling you give that settles a finding, rejects or changes a
  theorem, overrides a severity, or overrides an issue's requirement a
  theorem tests is posted as a review adjustment before the fixer brief
  that acts on it, so no later round re-files what you settled. An
  override no theorem tests travels in the fixer brief alone, as an
  owner ruling.
- An approved round's Low findings are put to you before the
  close-out, each to leave as it is or file as a follow-up issue, and
  the wrap-up lists them in a table of their own.
- The orchestrator may `Write` and `Edit` files in its session
  scratchpad, where it already keeps run state.

## 0.75.0 — 2026-11-01

Agents keep working under the permission gate's file-work redirect,
now on by default in linked worktrees.

- `pr-finalizer` cuts and reassembles a PR body with the new
  `sdlc-pr-body` script instead of `awk` and a redirected `cat`.
- The new `sdlc-extract-lines` copies a line range between files, and
  refuses a range the source does not reach.

## 0.74.0 — 2026-10-31

Resuming a review round is now deterministic. The persist script
derives the round's arm, each theorem's disposition, class, severity
and state, the verdicts and the posted body. The reviewer runs it and
keeps only the judgment calls. Severity floors and caps on top of the
consequence class are gone.

## 0.73.1 — 2026-10-28

The `[lint-clean]` readiness key now names the `markdownlint-cli2`
binary on `PATH`, because the `npx` form fails where the tool is
installed as a binary.

## 0.73.0 — 2026-10-28

The theorem generator is one agent, spawned with a per-call `effort`.
The `-medium`, `-high` and `-xhigh` definitions are gone, and the
reviewer's `--generator <agent-name>` override is now
`--generator-effort <low|medium|high|xhigh>`.

## 0.72.0 — 2026-10-25

`/sdlc:orchestrate` assesses the seed theorem candidates before asking
you to rule. Each theorem gets a recommended action and a reason, and
coverage gaps come with proposed additions. The recommendations are
advice: only what you adopt takes effect.

## 0.71.0 — 2026-10-21

Documentation gets its own review loop after the code loop, with the
same round rules and a separately counted bound.

- `docs-writer` implements the loop, and `style-checker` and the
  reviewer take `--mode documentation`.
- `/sdlc:git-review-pr` passes a `--mode` through.

## 0.70.0 — 2026-10-19

The issue grammar splits `## Acceptance` into
`## Code and instruction Markdown acceptance`, which the review loop
settles, and `## Documentation acceptance`, which goes to `docs-writer`
rather than sending an implementer at a file it cannot edit. Either
section may stand alone, in any order, so a documentation-only issue can
be orchestrated.

- Readiness gaps: a leftover `## Acceptance`, neither section present, a
  section with no bullet, a bullet spanning both classes or filed under
  the wrong section, and a `### Mechanical` line that is not a bullet or
  its continuation.
- Existing issues are not migrated. `/sdlc:orchestrate-ready` moves a
  leftover section's bullets into the two sections when it grooms one.

## 0.69.0 — 2026-10-18

`/sdlc:orchestrate-cleanup` now runs one script that asks nothing for
a single PR, or sweeps the whole repo with `--all` after one go-ahead.
It replaces `/sdlc:cleanup-interim-work`, and an orchestrate run's
post-merge tail no longer asks a cleanup question.

- `<PR>` removes that merged or closed PR's review state, the worktrees
  and branches of the agents recorded for it, any worktree holding a
  branch the run deletes, its local head branch and its `.claude/tmp/`
  scratch. It refuses an open PR and another repository's PR.
- `--all` removes the repo's review state, every worktree under
  `.claude/worktrees/`, every local branch but the default, all
  `.claude/tmp/` entries and other sessions' scratchpads.
- Removal is forced, so dirty and locked worktrees go too. Nothing on
  `origin` is deleted.
- `--dry-run` lists what would go and removes nothing.
- A real run ends by pruning and fast-forwarding the default branch.

## 0.68.0 — 2026-10-18

File classes now come from the global Claude configuration, and
`sdlc:documentation-definition` is gone. `code-documenter` now covers
comments in instruction Markdown as well as code.

## 0.67.2 — 2026-10-18

`pr-monitor` waits inside foreground script calls and stays in one
turn. Previously a hand-back after each poll could leave several
monitors polling the same PR.

`merge-poll-interval-seconds` is now capped at 540: the config reader
aborts on a higher value. A monitor script error ends the PR's stages
with a row under Needs Your Attention instead of another monitor.

## 0.67.1 — 2026-10-16

Internal rename of an orchestrate procedure file; no behavior change.

## 0.67.0 — 2026-10-13

Every agent but `pr-monitor` now declares `Read`, `Write` and `Edit`,
so agents can follow the direction to use those tools rather than Bash.
`pr-monitor` waits with `Monitor`.

`Skill` leaves every `tools:` list. An agent still gets the skills it
preloads, but can no longer find and invoke others, which keeps it on
task.

## 0.66.0 — 2026-10-12

Git sequences the agents spelled out move to
`git-tools:git-branch-sync`. `issue-fixer` and `agent-memory-scrubber`
use it throughout, and `issue-developer`, `code-documenter`,
`docs-writer` and `style-checker` for their checkout, push or release
steps. Resolving a conflict stays with the agent.

## 0.65.0 — 2026-10-11

A `### Mechanical` bullet now opens with a key from a fixed vocabulary
instead of naming a command. The new `sdlc-readiness-check` grades the
bullets, so text from an issue body never reaches a shell. Only
`[no-match]` runs anything, a grep with the pattern as one argument, and
a path that resolves outside the repo root is refused.

## 0.64.0 — 2026-10-11

The reviewer's definition is roughly halved by removing restatements
and rationale; behavior does not change.

## 0.63.1 — 2026-10-11

The agents and plan stop restating the issue-branch grammar and slug
rules, which `git-tools` now owns. The reviewer's `--issues` takes `N`
or `#N`, space-separated; comma-separated lists are gone.

## 0.63.0 — 2026-10-08

`pr-finalizer` posts a PR's review detail with one call to the new
`sdlc-pr-post-theorem-records`, replacing piece-by-piece retyping into
scratch files.

## 0.62.0 — 2026-10-08

Review children are written off sooner and more accurately.

- A child that returns without its `leave` is written off when its
  notification arrives, not after the deadline.
- A `stopped` record names the child it writes off, so a late one
  cannot write off a replacement.
- A generator's `leave` refuses colliding new ids while it can still
  renumber.

## 0.61.0 — 2026-10-08

Fixed PR and branch reads that agents assembled by hand are now scripts
(`sdlc-pr-round`, `sdlc-pr-adjustments`, `sdlc-fixer-brief`,
`sdlc-records-chain`) or the new `github-prs:pr-files` and
`git-tools:git-range`. The reviewer no longer removes spawned worktrees;
that is left to `/sdlc:cleanup-interim-work`.

## 0.60.0 — 2026-10-05

`sdlc-agent-result-persist` names a PR by one
`--pr <host>/<owner>/<repo>#<n>` reference in place of `--repo` and a
bare number, and `--mode list` prints that form. `--mode list` takes
its repository as an optional operand, and
`/sdlc:orchestrate-cleanup` passes the same optional repository through.
`/sdlc:git-review-pr` and `/sdlc:orchestrate-analysis` accept any PR
form `pr-view` does.

## 0.59.0 — 2026-10-04

Every `gh` call targets the repository's own host, so a checkout on a
GitHub Enterprise host no longer fails. Review state now sits under
`sdlc/<host>/<owner>/<repo>/`, and the persist script moves existing
state there on its first run, refusing if state exists at both paths.
`/sdlc:orchestrate-cleanup` asks you for the host of an old-layout
directory, offering `github.com`, and reports a directory whose
`repo.yml` names another path.

## 0.58.1 — 2026-10-04

A review child's staged report name now includes the round, so a later
round in the same session cannot find the earlier round's report.

## 0.58.0 — 2026-10-04

The persist script now builds a round's carried records, so the
reviewer no longer needs a program the auto-mode classifier denies. The
generator reads carried records from state rather than from its brief.
A round whose previous head can no longer be fetched still carries the
stored records.

## 0.57.0 — 2026-10-03

The files-affected list is a floor, not a ceiling. The pre-review scope
gate fires only on a plugin the issues do not name or a rename or
deletion they do not specify. Instruction Markdown becomes a file class
of its own, edited by the implementers rather than `docs-writer`. An
implementer reports a documentation edit it owes on a fixed
`Deferred to docs-writer:` line, which goes to `docs-writer` rather
than to you.

## 0.56.0 — 2026-09-28

`/sdlc:orchestrate-ready` now files a side-effect issue in another
repo with `/issue-create --repo` instead of a raw `gh` call.

## 0.55.0 — 2026-09-27

`/git-cleanup-branches-and-worktrees` moves here from `git-tools` as
`/sdlc:cleanup-interim-work`, so `git-tools` no longer needs a
dependency on `github-prs`. It indexes what runs leave behind in the
repo (`.claude/tmp/` scratch, harness scratchpads, worktrees, and local
and remote branches), grades each item, asks which to remove and removes
only those. `--index-only` reports without removing.

Every PR call in the agents and skills now goes through a `github-prs`
verb, and `/sdlc:orchestrate-cleanup` uses the moved sweep.

## 0.54.0 — 2026-09-27

`pr-merge-readiness` now sends a `DIRTY` PR to `issue-fixer` as it does
`BEHIND`. You get a conflict question only when the fixer could not
resolve the conflict.

## 0.53.2 — 2026-09-26

An in-scope review finding goes straight to the fixer. The reviewer no
longer offers a rejection alternative or asks you to confirm intent.
You can still reject a finding through an adjustment comment.

## 0.53.1 — 2026-09-26

`leave` refuses a disprover or verifier report that answers a different
theorem, which previously could stop a round from approving.

## 0.53.0 — 2026-09-26

Theorem agents persist reports from a file named with `--from` instead
of a heredoc. Reports quoting `git` text were being refused by the
harness's worktree-isolation guard.

## 0.52.0 — 2026-09-26

`/sdlc:orchestrate-ready` resolves status options through
`/issue-field-options` instead of reading the repo config itself. This
also makes it work on a Jira repo, and it stops when the status slot is
unconfigured.

## 0.51.0 — 2026-09-24

`pr-finalizer` reaches review state only through the persist script and
`Read`, never a raw shell command, and sizes detail chunks in scratch
files. It reports a gate refusal as the refused command, the gate's
message and the route taken, never as a claim about a tool.

## 0.50.1 — 2026-09-24

The developer's brief now asks for design decisions it stopped on, with
options, rather than decisions it made.

## 0.50.0 — 2026-09-23

The readiness check grades `### Mechanical` bullets against the tree, so
the same body and tree always get the same verdict.

- A bullet asserting absence is run, read-only. A site it reports is a
  gap unless its file is tagged `update` or `delete` under files
  affected.
- A bullet requiring presence is not run, since it fails before
  implementation. It is a gap unless its target file is listed.
- A bullet whose check would write to the tree is a gap.

## 0.49.0 — 2026-09-22

`/sdlc:orchestrate` fixes style findings without asking fix-or-ignore.
A finding pauses for you only when its rule cannot settle it: the last
fixer left it unfixed, it came back after a fix, or the rule would
contradict the issue. An ignore holds for the rest of the PR's loop.
`/sdlc:orchestrate-analysis` also reports rulings on findings that name
no theorem.

## 0.48.1 — 2026-09-22

A shared-helper edit the issue specifies now passes the scope gate
without a question. An unspecified one still comes to you.

## 0.48.0 — 2026-09-22

The seed ruling, merge wait and monitor poll bounds are configurable
through global user, shared repo and repo user YAML tiers, written by
`/sdlc:sdlc-config-global`, `/sdlc:sdlc-config-repo` and
`/sdlc:sdlc-config-user`. Defaults match the earlier behavior.

## 0.47.0 — 2026-09-22

Adds `/sdlc:orchestrate-analysis <PR>`, a read-only report of where an
orchestrate run's wall-clock time went.

## 0.46.1 — 2026-09-22

Each theorem generator now states its own name and tier, so a low-tier
spawn can no longer file its list under another tier's name. The review
reports the tier the generator recorded, and names both tiers when that
differs from the one spawned.

## 0.46.0 — 2026-09-22

Adds `/sdlc:orchestrate-cleanup`, which deletes the review state of
merged and closed PRs and then sweeps merged branches and stale
worktrees.

## 0.45.1 — 2026-09-22

Removes restated agent-memory contracts from the agents; behavior does
not change.

## 0.45.0 — 2026-09-21

The orchestrate skill loads each phase's procedure only when its moment
arrives. The polling loops become the `pr-merge-readiness` and
`pr-monitor` agents.

## 0.44.0 — 2026-09-19

A PR's close-out is gated on merge readiness and can be re-run. The
flow loops until the gate passes, replaces the finalizer's section
rather than stacking it, and watches the PR until it merges.

- `CLEAN` and `UNSTABLE` proceed. `BEHIND` goes to `issue-fixer` to
  rebase without asking. `DIRTY` shows you the conflicts and asks.
- `BLOCKED` stops and reports, unless a missing review is its only cause,
  which proceeds, or it lists only running checks, which it waits on.
- The flow polls every 120 seconds and asks after 15 unchanged polls.
- Confirmed PRs close out one at a time. After the last, the run cleans
  up once and returns the primary clone to the default branch.

## 0.43.1 — 2026-09-17

Reorganizes the orchestrate skill, naming its phases by heading and
moving the agent-memory scrubber section to where it applies.

## 0.43.0 — 2026-09-17

Adds `sdlc:orchestrate-readiness`, the one owner of the readiness bar,
the issue-body grammar and the gap-list check. The bar gains a
files-affected item.

`/sdlc:orchestrate` now runs the check on every issue first. An issue
below the bar stops the run before any branch or PR, printing its gaps
and naming `/sdlc:orchestrate-ready`.

## 0.42.0 — 2026-09-16

`/sdlc:orchestrate` seeds the theorem set from the issues and asks you
to rule on it before the developer runs, so work beyond the issues
shows up against a list you already own. You accept, reject, re-mode or
merge each theorem. `/sdlc:orchestrate-ready` adds a
`## Files affected (floor)` section to the bar for the seed to read.

## 0.41.0 — 2026-09-16

`code-documenter`, `docs-writer` and `style-checker` are narrowed to
what each reads and writes, leaving claim verification to the review
pipeline. `style-checker` takes rules only from a guide's
`## For Authors and Checkers` section. It and `code-documenter` report a
global guide they cannot read rather than checking nothing silently.

## 0.40.0 — 2026-09-15

`class` is split into `settle-mode` and `CONSEQUENCE-CLASS`. A token in
the wrong slot could previously drop a theorem out of severity
derivation and still report `APPROVED`.

- A report with an absent or unknown consequence class is malformed. A
  finding whose class cannot be derived is filed at High.
- An unsettled theorem now blocks approval: the review reports it as a
  pipeline defect and the verdict is `BLOCKED`.
- The verifier re-reads every quote at the round's own head and rejects
  one that is absent there.

## 0.39.0 — 2026-09-15

Acceptance-criterion theorems persist across rounds and retire like
any other, and a human rejection or severity override holds for the
rest of the PR.

## 0.38.0 — 2026-09-15

The issue's acceptance section becomes the ceiling of the fix loop,
enforced through scope slots. The orchestrate skill is also cut by
removing what other files state, and the reviewer's report ends in a
fixed `Return:` line.

## 0.37.0 — 2026-09-11

`doc-updater` is replaced by `code-documenter` and `style-checker`,
which run before each review, and `docs-writer`, which runs once after
you confirm the loop has ended. Documentation leaves the review loop.

## 0.36.0 — 2026-09-10

Theorem records and argued reviews live under XDG state. The posted
review shrinks to an index, avoiding GitHub's comment cap, and the full
detail is posted to the PR once when the fix loop concludes.

## 0.35.0 — 2026-09-10

`/sdlc:orchestrate-ready` now requires an `## Acceptance` section whose
bullets are claims a reviewer can try to disprove, and tightens what
counts as self-contained.

## 0.34.0 — 2026-09-09

An out-of-scope observation is ruled on while the PR is open, not held
for the final report, and becomes a follow-up issue only if you ask.
Each batch's issues are also assigned to the default assignee when
their developer starts, even in a repo with no status slot.

## 0.33.0 — 2026-09-08

The review round log moves to XDG state, keyed by owner, repo and PR,
so a new session can resume a round. `--scratchpad` is gone.

## 0.32.0 — 2026-09-04

`/sdlc:orchestrate` no longer removes and narrates worktrees as each
teammate returns; it runs the `git-tools` cleanup sweep once at the end.
That sweep does not reach a worktree left at a detached HEAD, so at this
version a run reclaims no teammate worktree that released its branch.

## 0.31.2 — 2026-09-02

Theorem generation names the style guides at their current paths. Stale
paths had silently produced no style theorems.

## 0.31.1 — 2026-09-02

`agent-memory-scrubber` may land transfers in any of the repo's
documentation files, not only `CLAUDE.md` and `docs/`, and reports
which files it created.

## 0.31.0 — 2026-09-01

A stalled review round resumes from its record file instead of
restarting, keeping the theorems it already settled. If the PR's head
moved, the round is set aside rather than mixing verdicts from two trees.

## 0.30.0 — 2026-08-27

Review children persist their own results outside every worktree, so a
lost task notification no longer loses a result. One notification that
arrives carries the round past every lost one; if none arrives, nothing
wakes the reviewer. This adds the `sdlc-agent-result-persist` script.

A re-spawned reviewer now stops on the existing record rather than
restarting the round from nothing.

## 0.29.1 — 2026-08-26

The reviewer appends to its round state file instead of rewriting it
from memory, which had left returned disprovers uncounted.

## 0.29.0 — 2026-08-27

Guidance from the repo's top-level instructions moves into this
plugin's README, with references in the agents and skills updated.

## 0.28.0 — 2026-08-26

The reviewer posts through `pr-review-submit --verdict`: `APPROVED` as
`approve`, and `NEEDS_CHANGES` and `BLOCKED` as `request_changes`.
A self-review downgrade is now that skill's job.

## 0.27.0 — 2026-08-26

The review loop can now converge. Rounds keep a state file so they no
longer hang mid-fan-out, a finding fixed by a PR-body edit can clear,
and a cleared acceptance criterion stays cleared.

## 0.26.0 — 2026-08-25

`doc-updater` applies the instruction-Markdown retention test to what
is already in a file it touches and deletes what fails, rather than
only appending. `agent-memory-scrubber` relays what curation cut from
destination files and verifies against the skill's `Commit:` line.

## 0.25.0 — 2026-08-24

Follows the `issues` plugin's config files to their new paths under
`.issues/` and `$XDG_CONFIG_HOME/issues/`.

## 0.24.1 — 2026-08-23

The verifier wait is bounded at 15 minutes, so a verifier that never
reports can no longer park a round.

## 0.24.0 — 2026-08-22

The disprover wait is a stated, bounded resume loop. A partial tally no
longer ends a round, and a child that dies cannot park one. This also
closes a loophole in the generator tier rule.

## 0.23.0 — 2026-08-22

The reviewer can stage its review body to a file, so a body too large
for a command-line argument can post.

## 0.22.1 — 2026-08-20

Theorem agents now rely on the permission gate to deny primary-clone
reads, and their guidance focuses on extracting evidence from `HEAD`
rather than another ref.

## 0.22.0 — 2026-08-20

Re-review rounds converge. The theorem list persists across rounds with
stable ids, and each round works from the commits added since the last.

- A theorem that survives retires. `--full` re-attacks every recorded
  theorem, since a default round never re-checks a retired one.
- Your adjustments reach later rounds only as a PR comment the
  orchestrator posts.
- Review is now the `theorem-based-pr-reviewer` agent, which both
  `/sdlc:orchestrate` and `/sdlc:git-review-pr` spawn.
- The generator defaults to low effort, with medium by rubric. High and
  `xhigh` come only from `--generator`.

## 0.21.0 — 2026-08-19

Agent memory no longer travels on the issue branch. Writers copy it to
a session inbox, and `agent-memory-scrubber` transfers what is durable.

## 0.20.1 — 2026-08-19

Theorem disprovers and verifiers must read inside their own worktree,
because a primary-clone read returns plausible pre-branch content.

## 0.20.0 — 2026-08-19

Style guides become a theorem source, so style findings arrive
reproduced and verified like any other.

## 0.19.0 — 2026-08-19

The fixer's methods move into `issue-fixer`, which previously never
read them. Duplicated contracts and briefs are removed.

## 0.18.2 — 2026-08-18

`theorem-disprover` and `counterexample-verifier` gain `WebFetch` and
`WebSearch`, so a claim resting on an external source can be settled.

## 0.18.1 — 2026-08-18

Removes foreground-only spawn guidance, since subagents now run only in
the background.

## 0.18.0 — 2026-08-17

Adds `/sdlc:orchestrate-ready`, which grooms one issue to the bar
`/sdlc:orchestrate` needs, and the plugin's README.

## 0.17.0 — 2026-08-13

Theorem generation adds a stakes question after falsifiability, so
true but inert claims are not emitted. Generator tiers are picked by
blast radius.

## 0.16.0 — 2026-08-13

Every disproved theorem now gets an adversarial `counterexample-verifier`
before it can become a finding. The posted review becomes an argued
report, and severity is transcribed from a consequence class.

## 0.15.0 — 2026-08-12

The orchestrator's spawn prompts may no longer pre-solve the task, and
new rules govern how it consumes teammates' reports.

## 0.14.0 — 2026-08-11

PR review is rebuilt as a theorem pipeline: a generator states
disprovable claims, parallel disprovers each try to break one, and
severities and verdicts follow mechanically. This replaces the
checklist-driven `pr-reviewer` agents.

## 0.13.0 — 2026-08-06

The review protocol moves into a preloaded skill, with effort-tier
reviewer variants on top of it.

## 0.12.0 — 2026-08-06

`issue-developer`, `issue-fixer` and `pr-reviewer` now default to
`effort: medium`, making it the whole fleet's declared effort.

## 0.11.0 — 2026-08-03

`/sdlc:orchestrate` supports batches: an ordered set of issues on one
branch, delivered as one PR that closes them all. A single issue is a
batch of one and behaves as before.

## 0.10.0 — 2026-08-02

`doc-updater` runs after every `issue-fixer` round, and agents must
verify prose claims about how code works against the code. A pass with
no documentation impact commits nothing, and only `pr-reviewer` runs
count toward the review-round cap.

## 0.9.2 — 2026-08-02

`issue-developer` and `issue-fixer` may use the harness scratchpad, but
only for a file that must outlive the repo or session.

## 0.9.1 — 2026-08-01

`agent-memory-scrubber` now runs after whatever touches the branch
last, rather than exactly once after the last review.

## 0.9.0 — 2026-07-30

Raises agent defaults: `issue-developer` and `issue-fixer` to `opus` at
`xhigh`, `pr-reviewer` to `fable` at `xhigh`, and `doc-updater` and
`agent-memory-scrubber` to `opus`. Explicit spawn arguments still
override these.

## 0.8.0 — 2026-07-25

Adds `agent-memory-scrubber`, which curates agent memory after every
writer has captured. Curation moves out of `doc-updater` into the
`cc-tools` `/agent-memory-cleanup` skill the new agent runs, so the
plugin now depends on `cc-tools`.

## 0.7.0 — 2026-07-16

`pr-reviewer` grades severity by consequence, separates non-findings
from findings, and cannot approve over an open Critical, High or Medium
finding. The orchestrate fix loop is widened to match: `issue-fixer` runs
on every `NEEDS_CHANGES` and addresses every finding, Low included, and
the review-round cap rises to 5.

## 0.6.0 — 2026-07-16

Branch creation now comes from `git-tools:git-branch-create`, and the
plugin depends on `git-tools` in place of the retired `gh` plugin.

## 0.5.0 — 2026-07-16

Branch and PR mechanics move out to the new `gh` and `github-prs`
plugins. Agents invoke their skills instead of parsing the repo config,
and the plugin's own repo-config reader is removed.

## 0.3.3 — 2026-07-13

Agent memory no longer vanishes with worktrees. Writers commit their
raw entries to the branch, and `doc-updater` curates them. `pr-reviewer`
runs after `doc-updater`, so its entries are curated one PR late.

## 0.3.2 — 2026-07-11

Removes the unhonored `permissionMode` key and stale tool names from
agent front matter; behavior does not change.

## 0.3.1 — 2026-07-11

Pins `effort` on all agents so they stop inheriting the spawning
session's level: `doc-updater` at `medium`, the others at `high`.

## 0.3.0 — 2026-07-09

`issue-developer`, `issue-fixer` and `doc-updater` move to `sonnet`;
`pr-reviewer` stays on `opus` as the verification gate.

## 0.2.0 — 2026-07-09

`doc-updater` gains writing-style and in-code documentation rules, so
its commits can now touch source files as well as Markdown.

## 0.1.0 — 2026-06-22

The plugin at the initial snapshot: the `/sdlc:orchestrate` flow and
`/sdlc:git-review-pr`, with the `issue-developer`, `issue-fixer`,
`doc-updater` and `pr-reviewer` agents.
