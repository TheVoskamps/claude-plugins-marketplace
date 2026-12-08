---
name: orchestrate-ready
description: Assess whether an issue is specified well enough for /sdlc:orchestrate to run without mid-run escalation, resolve gaps interactively, have theorem-assessor assess the acceptance criteria it writes, editing the design wherever a criterion's commitment changes, rewrite the body in place and re-check it, write the readiness stamp once the check passes, and set its status to the repo's orchestrate-ready status where one is configured.
---

# Orchestrate-Ready Grooming

You are grooming exactly one issue up to the bar `/sdlc:orchestrate`
needs, then flipping its status. That bar is
`sdlc:orchestrate-readiness`'s. Issues are filed at the tracker's
default backlog status; they reach the orchestrate-ready status once
they are sound enough that an
`issue-developer` can implement them without stopping to ask a
question the body should have answered.

Run this **in the main session**, not in a subagent. The whole point
is the conversation with the user: you surface gaps, propose answers,
and the user decides. A subagent cannot ask, so it would have to
answer the open design questions itself — which is the exact failure
this skill exists to prevent.

Every read and write of the issue goes through an `issues:*` skill —
`/issue-view`, `/issue-update`, `/issue-set-status`, and the
relationship verbs. Never hand-roll a `gh api graphql` issue mutation
here: the skills read repo-config, dispatch on the repo's tracker, and
emit the namespace's canonical abort wording, and a raw call silently
skips all of it.

## Resolve the sdlc config first

Before anything else — the questions "Invocation" below asks included —
read `skills/lib/sdlc-config.md` and resolve its three tiers per its
"Reading" section, once. An abort it calls for stops the run before
any question is asked or the issue is read. Print every key's resolved
value beside the tier it came from, one `<key>: <value> (<tier>)` line
per key, under an `sdlc config:` line. Throughout the rest of the run,
each key's name means its resolved value.

## Invocation

```text
/sdlc:orchestrate-ready <issue>
```

Exactly one issue per invocation, as `N` or `#N`. This skill acts only
on the repository Claude Code runs in, so it refuses every longer form
— `repo#N`, `owner/repo#N`, `host/owner/repo#N`, a URL: say that it
takes an issue only as `N` or `#N`, and stop. Resolve the issue before
anything reads it, per the `sdlc:reference-resolution` skill, invoking
it first, with:

```bash
github-ref item --type issue '<issue>'
```

`<N>` below is its number field, and `<ISSUE_REF>`,
which every record key and flag this skill passes on names the issue
by, its canonical reference.

Once the config is resolved, if
`$ARGUMENTS` is empty, ask which issue to groom before proceeding;
that is not a decision, since it
offers nothing to choose between and no issue exists yet to key a
record on. If it names more than one, put to the user which single
issue to groom as a decision, per "Putting a decision to the user",
keyed on the first issue named, with the issues named as its options —
grooming is a conversation per issue, and interleaving two of them
loses track of which decision belongs to which. The user can decline
it: skipping grooms no issue and ends the session.

## Putting a decision to the user

You put a decision to the user only by printing what
`sdlc-decision ask` printed for it. Read `skills/lib/decision-record.md`
the first time a turn raises one, and put every decision through it,
keyed on the issue as `--issue <ISSUE_REF>`. Kernel: what `ask`
printed goes last in the reply and ends the turn, unless it printed
every problem as resolved by a standing ruling. An open design
question is class `design-gap`. A yes to one action you named — filing
a side-effect issue — is an approval, not a decision.

## Procedure

1. **Fetch the issue.**

   ```text
   /issue-view <N>
   ```

   That gives you the body, the labels and assignees, the type, every
   configured project-field slot, and the parent/sub-issue/blockedBy/
   blocking edges in one call. Read the edges from that output rather
   than inferring them.

2. **Run the check, then report the verdict first and the gaps
   after.** Invoke `/sdlc:orchestrate-readiness <N>` with the
   `--allow-status` names `orchestrate-ready-statuses` sets.

   **A `refused` verdict ends the session.** Print each refusal line as
   it stands, a remedy a line names included, and stop: no gap is
   reported or raised, the body is not rewritten, no status is set, and
   no side-effect issue is filed. A refusal is not yours to resolve, so
   add no remedy of your own, and neither run, offer to run nor ask
   about one: the issue's state, its PRs and its branches stay as the
   check found them.

   **A return with no verdict ends the session the same way** — the
   check's stderr, relayed as it stands, is all you report.

   Otherwise its verdict, its `Stamp:` and
   `Searched:` lines, its gap list and its `Needs:` and `Untested:`
   lists are what you report. Open with the
   verdict, so the user knows the size of the conversation before
   reading the detail. Relay the `Stamp:` and `Searched:` lines as they
   stand, then
   list the gaps as a numbered list, each gap once: a gap the rewrite
   repairs, per step 3, with the repair step 4 makes; a "Coverage" gap
   the rewrite does not repair with no answer, since its criterion is
   proposed only once the design is settled, per step 3; and each other
   gap with a **proposed default answer** — your best reading of what
   the issue intends, stated as a proposal. Say that the design gaps among them
   are put to the user one per turn, as step 3 raises them.

   An issue that is already `ready` still gets step 6: the status flip
   is the deliverable even when the body needs no edit.

3. **Settle the gaps one topic at a time.**

   **Before writing any record, read what an earlier session left
   open:**

   ```bash
   sdlc-decision pending --issue <ISSUE_REF>
   ```

   Exit 0 means no design gap from an earlier session waits on the
   user. Exit 4 names each one on stderr, by record and problem. On any
   other exit, relay its stderr verbatim and stop.

   **A "Purpose" gap is a design gap, put to the user before every other
   design gap of the issue, an earlier session's pending ones
   included.** For a missing purpose, the recommended
   option is a purpose you propose from the body's prose. A purpose
   goes into the body only as the user's answer to that decision says.

   **An earlier session's pending design gaps come next.** Put each
   record exit 4 named to the user again on that record, one record per
   turn, as `skills/lib/decision-record.md` says for a problem still
   open, and raise no new record for a gap it covers other than one
   that supersedes it. A record an earlier session wrote with several
   problems is put again whole.

   **A gap the rewrite repairs is not raised.** Each such gap is
   repaired in step 4's rewrite, as that step says, and listed in step
   7's report:

   - a gap line opening `mechanical:` — the section or sentence
     deleted, the heading added, or an `## Acceptance` section's list
     items moved;
   - an "Outcome, not method" gap;
   - a "Files affected" gap naming a section that states what the
     change does not affect, leaves unchanged or puts out of scope, per
     "A section that lists only paths" below — the section removed;
   - a "Coverage" gap on a sentence the rewrite takes out for another
     gap whatever the user answers, with no restatement in its place —
     that gap's repair is its repair.

   **A gap about an out-of-scope system is not raised.** A system is
   out of scope when this repository has no source or config for it:
   another repository, a remote backend, a third-party service. A gap
   whose repair lies in one is put to no one; step 4's rewrite states in
   one sentence what the change assumes of that system, and grooming
   continues. An "In-repo work only" gap is handled the same way: the
   out-of-repo work it names leaves the body for that assumption, with
   no decision record, and filing the work where it lands is step 5's
   offer, an approval rather than a decision. The one exception is the
   assumption sentence itself: it is an outside fact, and is settled as
   the paragraphs on `Needs:` and `Untested:` below settle one, because
   an assumption nobody tested or confirmed is what the purpose can fail
   on.

   **Each `Needs:` entry is an approval.** Ask the user for permission
   to run the command it names, or to install the tool it lacks, naming
   it. On a yes, run the command and read the statement true or false
   off its output; one it shows false is a "Purpose" gap. On a no,
   handle the statement as an `Untested:` entry. Never ask the user to
   run a command for you.

   **Each `Untested:` entry is a design gap** whose options are
   confirming the statement and correcting it.

   **No decision you raise offers an option whose `purpose` is
   `unmet`.** When no option of a problem you would raise is `holds`,
   raise no decision for it: the issue has a "Purpose" gap naming the
   problem instead, and stays not ready until the purpose or the design
   changes.

   **An "Acceptance criteria", "Coverage" or "Files affected" gap**
   that the rewrite does not repair is settled through the closing
   approval below, as the paragraphs on those sections say, and is not
   raised on a record of its own; a design decision those paragraphs
   find inside it is a design gap.

   **Every gap this step names no other handling for is a design gap,
   put to the user as a decision**
   per "Putting a decision to the user", one per turn: the turn's
   record holds exactly one design-gap problem, and the next design gap
   is raised only in a later turn, after the user answered this one.
   Each carries its problem, two to four options, one recommendation,
   and why. Where a decision is too open to enumerate, such as a name,
   the options are candidate proposals. The user may always answer in
   free text, which
   `sdlc-decision answer` stores as the pick `none` beside the reply
   verbatim, and a reply that reframes the topic is its answer. Reflect
   back what you hear in the user's own words, and move to the next
   topic once it is settled. Your proposed defaults are proposals; the
   user decides.

   **Look for the existing pattern before writing a design gap's
   record**, and fill its `existing-pattern` slot from that search, as
   `skills/lib/decision-record.md` says.

   **A contradicted repo statement is the user's to settle.** For a
   "No contradicted repo statement" gap on a policy claim, the user
   decides what happens to the statement, as a design gap whose options
   are the statement's fates that bar item names. Propose deleting a
   capability claim only with the test that showed it false and that
   test's verbatim output, as the option's `command:` evidence.

   **A "No prohibitions" gap is resolved by a restatement the user
   accepts.** Put it to the user as a design gap whose recommended
   option is your proposed restatement — the behavior that must still
   hold after the change. Step 4's rewrite puts the accepted
   restatement in place of the prohibition, and an acceptance criterion
   that tests that behavior joins the criteria written for the closing
   approval below.

   **A section that lists only paths** is one a "Files affected" gap
   line names by its heading. Read the heading and the section under it,
   and settle it by what the section states:

   - It states what the change affects or delivers: its paths join the
     files-affected list and its bullets the acceptance section their
     subject's file class names, each through the closing approval
     below, and step 4 removes the section.
   - It states what the change does not affect, leaves unchanged or
     puts out of scope: step 4's rewrite removes it, since the
     files-affected list is a floor and not a fence. A sentence in it
     that states a behavior which must still hold after the change is
     put to the user as a "No prohibitions" restatement instead, as
     above.

   **Rework the acceptance sections for the closing approval**, once
   every design gap has an answer. Rework them again, on that same
   condition, when a design gap raised since is answered or a later
   check reports a gap the closing approval settles. Work against the
   design prose as step 4 will write it: each answer and restatement in
   place, and each sentence the rewrite takes out gone. When the body
   has criteria, first split a bullet that bundles several checks one claim per
   bullet, split a bullet whose subject spans the two sections' classes
   one bullet per class, drop a bullet that restates the design prose
   without adding a checkable claim, and rewrite a bullet that names no
   artifact to name the file, section, or command it is about. Then,
   whether or not the body has criteria, add a candidate criterion for
   each commitment of that prose the resulting criteria, those joined
   by accepted restatements included, leave uncovered, as the
   "Coverage" bar item defines a commitment, and never past it: a
   commitment the design does not make is a design decision to settle
   first, not a criterion to invent. Write the criteria you added or
   reworked to a file under
   `<repo-root>/.claude/tmp/orchestrate-ready-<N>/` for the closing
   approval below, where `<repo-root>` is what
   `git rev-parse --show-toplevel` prints.
   Every list item of an `## Acceptance` section, written with `-`, `*`,
   a number or an indent, is a criterion the body already has: moving
   each into the section its subject's file class names is the
   mechanical repair step 4 makes, listed in step 7 and outside the
   closing approval, and a moved item joins that file only when one of
   the reworkings above changes it. Acceptance bullets
   under any heading other than the two acceptance sections and
   `## Acceptance` are criteria the body already has too, and each
   joins that file, so the closing approval settles it; step 4 takes it
   out from under its old heading.

   Write each agreed criterion into the acceptance section of
   `sdlc:orchestrate-readiness`'s grammar that its subject's file class
   names, and within that section into the sub-list that skill's
   sub-heading definitions name, so the writer and every reader agree
   by construction. Write every `### Mechanical` bullet in that skill's
   check-key vocabulary, never as a command; a criterion no key
   expresses goes under `### Semantic`. An issue that touches
   `plugins/<name>/` always gets `[version-bumped] <name>` as a
   mechanical criterion of the code and instruction Markdown section:
   every PR that changes a plugin bumps its version, and the generator
   makes a theorem of every criterion in that section.

   **Rework the files-affected section the same way.** Derive the
   list from the placement decisions settled with the user and from
   the tree: every path the design names or plainly has to touch,
   each tagged with one of the tags `sdlc:orchestrate-readiness`'s
   grammar defines for that section. A path the design does not reach
   is a design decision to settle, not a file to guess. When the body
   already has a list, check it against the design prose and the
   tree, and surface any path the prose reaches that the list omits
   and any bullet the check reported malformed. Write the tagged list
   to a file beside the criteria.

   **Have `theorem-assessor` assess the criteria** each time a rework
   writes them, before the closing approval and before step 4's
   rewrite. Read `skills/theorem-agents-interface/SKILL.md` →
   "The assessor briefs" for the criteria brief and the criteria form,
   and `agents/theorem-assessor.md` → "Output format" for the
   assessment the criteria brief gets back. Spawn
   `sdlc:theorem-assessor` on the criteria brief, with no `model` and
   no `effort` on the `Agent` call:

   ```text
   --issues #<N>
   --branch <default-issue-source-branch>

   Body:
   <the body as step 4 will write it, every agreed criterion in its acceptance sections>

   Criteria:
   <the criteria file's criteria, in the criteria form>

   Assess the criteria per your agent definition, and report the
   assessment back in the output format it defines, and nothing else.
   ```

   `<default-issue-source-branch>` is that field of
   `.issues/repo-config.md`, read with an inline parse of its
   front-matter line. An assessment that departs from the output format
   the brief asks for is one you ask the assessor to re-emit. Write the
   assessment to a file beside the criteria.

   **A change to what a criterion commits to edits the design.** A
   criterion rejected, a merge that drops a claim, and a rewrite that
   narrows or changes a claim each edit the design sentence the
   criterion was derived from, as the change's reason says: the
   commitment is removed, narrowed or restated. The reason is the
   user's when the user rules on the criterion, and the assessor's when
   its recommendation is applied with no ruling. A change of form only —
   a split, a move between `### Mechanical` and `### Semantic`, a
   rewrite that only names the artifact — leaves the design as it is. A
   criterion the user declines in the closing approval is a reject on
   the user's reason; when the decline gives no reason, put what to
   change about the commitment to the user as a design gap. Write each
   design edit — the sentence before and after, and the reason — to a
   file beside the criteria: step 4 writes the edits and the criteria
   into the body in the same rewrite, so the design and its criteria
   agree and the "Coverage" item passes, and step 7 lists them.

   **A rejected criterion stays rejected for the session.** No criterion
   rejected or declined in this session, by the user or by an applied
   recommendation, is proposed again in it. Across sessions the design
   edit step 4 lands is the only record of a reject: the commitment is
   gone, so no later session derives the criterion again. A session
   that ends before the rewrite lands records nothing, and a later
   session may propose the criterion again.

   **The closing approval** follows each assessment of a rework that
   raises no design gap, in the shape `ready-rewrite-approval` names,
   the one config key that governs the assessment:

   - `ask` — put the files written above — the criteria, each with the
     assessor's recommendation beside it, and the files-affected list —
     to the user as one decision before step 4 rewrites the body, citing
     each as its evidence, with adopting them as written and applying
     every recommendation among its options. The user rules on each
     criterion, and the rewrite follows the rulings.
   - `confirm` — apply every recommendation, its adds included, and the
     design edits they make, then put the whole draft body to the user
     as one decision: the criteria, the files-affected list, and each
     design edit with its sentence before and after and its reason. A
     yes rewrites the issue from the draft. A no falls back to `ask` for
     this issue, starting from the criteria as derived with the
     recommendations beside them. A reply that names corrections has
     them applied to the criteria it names, and every other criterion is
     then ruled on as under `ask`.
   - `auto` — apply every recommendation and the design edits they
     make, and ask nothing: step 4 rewrites the body once
     `sdlc-decision pending` exits 0 for the issue, and prints the
     criteria and the file list it wrote.

   **If any gap a check reported or this step raised, or the closing
   approval, is still unresolved when the conversation ends** — the
   user deferred it, answered around it, or stopped replying — the
   issue is **not**
   orchestrate-ready, and inventing the answer yourself is the failure
   this skill exists to prevent. Do not flip the status: skip step 6
   entirely, leave the status where it is, and skip any other step the
   conversation did not authorize (step 5's side-effect issues have no
   yes, and step 4's rewrite happens only if the user wants the settled
   decisions captured — a body rewritten around an open gap must not
   read as if the gap were closed). From here, no check returns a gap
   to this step: the check after step 4's rewrite only reports. Go to
   step 7 once the steps the conversation authorized are done.

4. **Rewrite the body in full.** Write the whole new body to a file
   under `<repo-root>/.claude/tmp/orchestrate-ready-<N>/` and
   full-replace with it:

   ```text
   /issue-update <N> --body-file <repo-root>/.claude/tmp/orchestrate-ready-<N>/body.md
   ```

   Integrate every decision **in place** — the body reads as one
   current spec written by someone who already knew the answers.
   Never append the decisions as an amendment section, and never
   leave superseded wording standing next to its replacement: an
   amendment layer is one of the gaps this skill exists to remove, so
   introducing one while resolving the others is self-defeating.

   The rewrite is also what enforces the readiness bar's exclusions,
   by removing rather than noting: every provenance sentence comes
   out, every sentence that fails
   "Outcome, not method" comes out and is restated as the outcome it
   was meant to produce, every mechanical gap is repaired, and a gap
   about an out-of-scope system becomes its one-sentence assumption.
   Each design gap is repaired as the user's answer to its decision
   says, and only so: a prohibition gives way to the accepted
   restatement, a reference the bar excludes comes out, with the
   facts the answer says the body needs from the referenced document
   restated in the body in the present tense, and a dependency the
   answer confirms is created with
   `/issue-set-blocked-by <blocked> <blocker>`. The purpose the user
   answered goes in as the `## Purpose` section. Each outside fact a
   test showed true, and each the user confirmed, goes into
   `## Outside facts`, and a corrected statement replaces the original in the body.
   Each design edit step 3 wrote replaces the sentence it edits. The agreed acceptance
   criteria, and each list item moved out of an `## Acceptance` section,
   whatever its marker, into the section its subject's file class names
   as a hyphen bullet, go in as the acceptance sections, each with its two
   grouped sub-lists and each omitted when no agreed criterion is in
   its class, and the agreed
   files-affected section goes in as its tagged list, both in the
   shape `sdlc:orchestrate-readiness`'s grammar spells. An acceptance
   bullet step 3 took from under any other heading leaves that heading,
   a section that lists only paths is removed as step 3 settled it, and
   a heading the move leaves with no content is removed.

   Then run the check again, with the same `--allow-status` names. When
   step 3 left the issue not orchestrate-ready, its verdict and gaps
   only feed step 7's report, and nothing goes back to step 3.
   Otherwise the rewrite loop ends when
   `/sdlc:orchestrate-readiness <N>` returns an empty gap list and
   `(none)` under both `Needs:` and `Untested:`, or returns `ready` with
   its `Stamp:` line reading `match`, which carries neither section; a
   gap or an entry it still reports goes back to step 3, which handles
   it as it handles any other. Either way, a `refused` verdict or a
   return with no verdict ends the session as step 2 says.

5. **Create side-effect issues only on an explicit yes, per issue.**
   Where the discussion establishes work that belongs in another repo,
   and for the out-of-repo work an "In-repo work only" gap took out of
   the body, per step 3, name it, show the user the title and body you
   would file, and file it only after they say yes to that specific
   issue. One yes covers
   one issue; it does not carry to the next. Each field the user named
   no value for is filed as its `follow-up-issue-*` key calls for, per
   `skills/lib/sdlc-config.md`, and a field that file makes a question
   of its own is a decision, per "Putting a decision to the user", with
   values the target accepts for the field as its options. The user can
   decline it. Skipping the type passes no `--type`, and the issue gets
   whatever type `/issue-create` resolves; skipping the assignee files
   the issue unassigned, passing `--no-assignee`.

   Write each side-effect issue's body to a file `<path>` under
   `<repo-root>/.claude/tmp/orchestrate-ready-<N>/` and file it:

   - **In this repo** → `/issue-create --title "…" --body-file <path>`.
   - **In another repo** →
     `/issue-create <owner>/<repo> --title "…" --body-file <path>`,
     which applies that repo's own repo-config, or files a plain issue
     and says so when it has none. This is a write outside the current
     repository, which is why the explicit per-issue yes is the gate
     rather than a formality.

   Link the new issue back with a real edge, in whichever direction
   the work actually runs:
   `/issue-set-blocked-by <blocked> <blocker>` when the new issue is a
   prerequisite of the groomed one,
   `/issue-set-blocks <blocker> <blocked>` when it is the other way
   round. **Never** a closing keyword in either body — a closing
   keyword auto-closes the referenced issue on merge, and one aimed at
   an issue outside a branch's own set is precisely what the
   closing-keyword rule forbids.

   A `/issue-set-blocked-by` that makes the groomed issue the blocked
   one changes what the check graded, so, unless step 3 left the issue
   not orchestrate-ready, run the check again after it, with the same
   `--allow-status` names, before step 6. Its verdict is then the final
   one: a gap it reports goes back to step 3, and a `refused` verdict or
   a return with no verdict ends the session as step 2 says.

6. **Write the stamp, set the status, then verify the write landed.**
   Skip this step whenever step 3 left the issue not orchestrate-ready
   or the check has not yet returned an empty gap list with `(none)`
   under both `Needs:` and `Untested:`, or `ready` with its `Stamp:`
   line reading `match` (see step 4) — the issue is not
   ready, no stamp is written and the status stays
   where it is. The flip is a
   Kanban visibility aid for humans, not part of readiness: it runs
   only after the check passes, and it is still skipped wherever the
   `status` slot reports unconfigured, or the user picks leaving the
   status where it is, per "Status resolution" below.
   Otherwise resolve the
   orchestrate-ready status name per that section, then run, directly
   before the stamp and the flip and whatever the check printed:

   ```bash
   sdlc-decision pending --issue <ISSUE_REF>
   ```

   A non-zero exit means a design gap still waits on the user's answer:
   write no stamp, set no status, and report the issue as not ready,
   naming each problem its stderr names. On exit 0, write the stamp
   from the final `ready` verdict, per `sdlc:orchestrate-readiness` →
   "Writing the stamp", unless its `Stamp:` line reads `match` — the
   stamp is written whether or not the flip below runs. When the stamp
   write leaves the issue not orchestrate-ready, the session ends
   here: set no status, and report the issue as not ready with the
   output the write relays, verbatim. Then, once the `Stamp:` line
   read `match` or the stamp write leaves the issue orchestrate-ready,
   and unless the flip is skipped:

   ```text
   /issue-set-status <N> <status-name>
   ```

   Re-read the issue live afterwards with `/issue-view <N>` and
   confirm the status row shows the value you set. A mutation
   reporting success is not evidence the intended value landed; only
   the re-read is. Do not claim the flip until you have seen it.

7. **Final report.** State: what changed in the body (the substantive
   changes, not a diff), each gap the rewrite repaired and its repair,
   each design sentence the rewrite edited because a criterion changed,
   with its text before and after and the reason, which
   side-effect issues you created and
   where, whether the stamp was written or left as it matched, the
   status you set and that you confirmed it by re-reading, and the
   issue URL. When step 6 was skipped because a gap or the closing
   approval is still open, say instead that the issue is not ready,
   name what is still open and, when step 4 rewrote the body, the gaps
   its check reported, and say the status is unchanged. When the
   stamp write left the issue not orchestrate-ready, say the issue is
   not ready, give the output the write relayed verbatim, and say the
   status is unchanged; never call that issue ready. When it was skipped only
   because the `status` slot reports unconfigured, say the issue is
   ready and that the repo has no status to flip, and when the user
   picked leaving the status where it is, say the issue is ready and
   the status unchanged on that pick. Either way, never
   report an unflipped status as a success.

## Status resolution

Ask the `issues` namespace which status options exist:

```text
/issue-field-options status
```

Apply this rule to the option names it reports — the indented lines
under the slot's first line, which carries only the kind and any
`(default: …)`:

- A `Ready` option exists → use it.
- Otherwise a `Todo` option exists → use it.
- Otherwise → put it to the user as a decision, per "Putting a
  decision to the user", with the configured options that could mean
  orchestrate-ready as its options, and use the pick. The user can
  decline it: skipping leaves the status where it is, and step 6 sets
  none.
- When no configured option could mean orchestrate-ready, there is
  nothing to choose: treat the slot as unconfigured, below.

If it reports the `status` slot as unconfigured, there is nothing to
flip: say so plainly, deliver the groomed body, and set no status
rather than inventing one. Step 6's pending check and stamp still run.

## Non-goals

- **Implements nothing.** No code edits, no branches, no PRs. The
  deliverable is an issue that an `issue-developer` can implement.
- **Does not set priority or size unasked.** You may flag a value that
  looks obviously wrong for what the issue turned out to be, as a
  decision per "Putting a decision to the user" with keeping it among
  its options, and change it only on the user's pick.
- **Never answers a design question silently.** An answer you invented
  and did not surface is indistinguishable, in the rewritten body,
  from one the user chose — and the implementer will build it either
  way. If a gap goes unresolved because the user did not settle it,
  the issue is not ready; say so and leave the status alone.
