---
name: orchestrate-groom
description: Assess whether an issue is specified well enough for /sdlc:orchestrate to run without mid-run escalation, talk its open design questions through with the human until the whole design has the human's yes, rewrite the body in place with that design, its acceptance criteria and its files-affected list, re-check it, write the readiness stamp once the check passes, and set its status to the repo's orchestrate-ready status where one is configured.
---

# Orchestrate Groom

You are grooming exactly one issue up to the bar `/sdlc:orchestrate`
needs, then flipping its status. That bar is
`sdlc:orchestrate-readiness`'s. Issues are filed at the tracker's
default backlog status; they reach the orchestrate-ready status once
they are sound enough that an
`issue-developer` can implement them without stopping to ask a
question the body should have answered.

Run this **in the main session**, not in a subagent. The whole point
is the conversation with the user: you surface what is open, the two of
you work the design out, and the user says when it is settled. A
subagent cannot ask, so it would have to
answer the open design questions itself — which is the exact failure
this skill exists to prevent.

Every read and write of the issue goes through an `issues:*` skill —
`/issue-view`, `/issue-update`, `/issue-set-status`, and the
relationship verbs. Never hand-roll a `gh api graphql` issue mutation
here: the skills read repo-config and emit the namespace's canonical
abort wording, and a raw call silently skips all of it.

## Resolve the sdlc config first

Before anything else — the questions "Invocation" below asks included —
read `skills/lib/sdlc-config.md` and resolve its three tiers per its
"Reading" section, once. An abort it calls for stops the run before
any question is asked or the issue is read. Print every key's resolved
value beside the tier it came from, one `<key>: <value> (<tier>)` line
per key, under an `sdlc config:` line. Throughout the rest of the run,
each key's name means its resolved value.

## Asking the user

Read `skills/lib/decisions.md` before the first turn that asks the user
something, and come to every design question's answer the way it says.
Kernel: open with the problem and the considerations, give one view or
none and never a set of options, and end a turn that asks on its
question.

## Invocation

```text
/sdlc:orchestrate-groom <issue>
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

`<N>` below is its number field.

Once the config is resolved, if
`$ARGUMENTS` is empty, ask which issue to groom before proceeding. If it
names more than one, list the issues named, say that picking none grooms
no issue and ends the session, and ask which single one to groom —
grooming is a conversation per issue, and interleaving two of them
loses track of which decision belongs to which.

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
   `--allow-status` names `orchestrate-groom-statuses` sets.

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
   `Searched:` lines and its gap list are what you report. Open with the
   verdict, so the user knows the size of the conversation before
   reading the detail. Relay the `Stamp:` and `Searched:` lines as they
   stand, then list every gap as a numbered list, an "Abandoned" gap
   first, with the section's reason. Beside each gap the rewrite
   repairs, per step 3, say the repair step 5 makes. Beside any other
   gap give no proposed answer. Say that the design questions among them
   are talked through one at a time, and that nothing changes before the
   user's yes to the whole design.

   An issue that is already `ready` goes to step 7: the status flip
   is the deliverable even when the body needs no edit.

3. **Talk the design through, and get a yes to the whole of it.**

   **An "Abandoned" gap comes before every other.** Put the reason in
   the `## Abandoned` section to the user first, as it stands, and raise
   nothing else until it is dealt with. It is dealt with once you and
   the user have talked through the change to the spec it calls for,
   each open point of that change being a design question as below, or
   the user said that this issue needs none. Step 5's rewrite then
   removes the section, its
   `<!-- github-prs:pr-abandon-reason -->` and
   `<!-- /github-prs:pr-abandon-reason -->` marker lines included. Until
   then every rewrite keeps the section and both markers as they are.

   **A gap the rewrite repairs is not raised.** Each such gap is
   repaired in step 5's rewrite, as that step says, and listed in step
   8's report:

   - a gap line opening `mechanical:` — the section or sentence
     deleted, the heading added, or an `## Acceptance` section's
     bullets moved;
   - an "Outcome, not method" gap;
   - a "Coverage" gap on a sentence the rewrite takes out for another
     gap whatever the user answers, with no restatement in its place —
     that gap's repair is its repair.

   **A gap about an out-of-scope system is not raised.** A system is
   out of scope when this repository has no source or config for it:
   another repository, a remote backend, a third-party service. A gap
   whose repair lies in one is put to no one; step 5's rewrite states in
   one sentence what the change assumes of that system, and grooming
   continues. An "In-repo work only" gap is handled the same way: the
   out-of-repo work it names leaves the body for that assumption, and
   filing the work where it lands is step 6's offer.

   **An "Acceptance criteria", "Coverage" or "Files affected" gap**
   that the rewrite does not repair waits for step 4, which writes the
   criteria and the list from the agreed design. An open decision
   inside one is a design question when it counts, by the test the
   check applies.

   **Every gap this step names no other handling for is a design
   question**, two of them needing a word here:

   - **A "No contradicted repo statement" gap** — the question is what
     happens to the statement, and the fates that bar item names are
     what the bar accepts. Say that a capability claim is false only
     when a test showed it, and show the test and its output.
   - **A "No prohibitions" gap** — the question is which behavior must
     still hold after the change. The answer goes in the design in place
     of the prohibition, and step 4 writes a criterion that tests it.

   **Talk the design questions through one at a time**, going on to the
   next when the user says this one is settled. No answer is final by
   itself: a later one can reopen it, and you say so when you see that
   it does. An answer changes nothing yet, and gets no yes of its own.

   **When no question is left, show the whole design** as it will read
   in the body, everything but its acceptance and files-affected
   sections, with every repair and assumption above in place, and say
   what in it is new. Ask whether the design as a whole is the one to
   write. You and the user go over it as one piece, and anything in it
   can be reopened; when the discussion changes it, show the whole of
   it again. The user's yes is to the whole, as last shown, and nothing
   is written to the issue before it. An issue that had only gaps the
   rewrite or step 4 settles gets this yes too.

4. **Write the criteria and the files-affected list from the agreed
   design.** When the body
   has criteria, first split a bullet that bundles several checks one claim per
   bullet, split a bullet whose subject spans the two sections' classes
   one bullet per class, drop a bullet that restates the design prose
   without adding a checkable claim, and rewrite a bullet that names no
   artifact to name the file, section, or command it is about. The
   bullets under any acceptance heading, the current grammar's or not,
   are criteria the body has. Then,
   whether or not the body has criteria, add a criterion for
   each commitment of the design the resulting criteria leave uncovered,
   as the "Coverage" bar item defines a commitment, and never past it: a
   commitment the design does not make is a design question to settle
   first, per step 3, not a criterion to invent.

   Write each criterion into the acceptance section of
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

   Derive the files-affected list from the placements the design
   settles and from the tree: every path the design names or plainly has
   to touch, each tagged with one of the tags
   `sdlc:orchestrate-readiness`'s grammar defines for that section. A
   path the design does not reach is a design question to settle, not a
   file to guess. When the body already has a list, check it against the
   design and the tree, and mend any bullet the check reported
   malformed.

   When `ready-rewrite-approval` is `ask`, show the user the criteria
   and the list, ask whether to write them, and rewrite only on a yes to
   them. When it is `auto`, go on without asking, and print both. That
   key never decides whether step 3's yes is waited for.

   **A commitment left with no criterion leaves the issue not ready.**
   When the user declines a criterion and
   leaves its commitment in the design with none covering it,
   that commitment stays open: step 8 names it, and the next grooming
   session proposes a criterion for it again. Nothing records a
   declined criterion across sessions.

5. **Rewrite the body in full**, with the design, the criteria and the
   list in one edit. Write the whole new body to a file
   under `<repo-root>/.claude/tmp/orchestrate-groom-<N>/`, where
   `<repo-root>` is what `git rev-parse --show-toplevel` prints, and
   full-replace with it:

   ```text
   /issue-update <N> --body-file <repo-root>/.claude/tmp/orchestrate-groom-<N>/body.md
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
   Each design question is repaired as the agreed design
   says, and only so: a prohibition gives way to the behavior that must
   still hold, a reference the bar excludes comes out, with the
   facts the body needs from the referenced document
   restated in the body in the present tense, and a dependency the
   design confirms is created with
   `/issue-set-blocked-by <blocked> <blocker>`. The
   criteria go in as the
   acceptance sections, each with its two
   grouped sub-lists and each omitted when no criterion is in
   its class, and the
   files-affected section goes in as its tagged list, both in the
   shape `sdlc:orchestrate-readiness`'s grammar spells. No acceptance
   bullet stays under any other heading, and a heading left with no
   content is removed.

   Then run the check again, with the same `--allow-status` names. A
   `refused` verdict or a return with no verdict ends
   the session as step 2 says. When the user declined a criterion, per
   step 4, its verdict and gaps only feed step 8's report. Otherwise
   settle each gap it reports, and rewrite and check again until the gap
   list is empty:

   - **A design question** goes back to step 3: talk it through, show
     the whole design again, and rewrite the issue again only on a new
     yes to it, through step 4.
   - **A gap that changes nothing in the design**, such as a missing
     criterion or a sentence the rewrite repairs, needs no new yes to
     the design: settle it by step 4 or by this step's repairs.

6. **Create side-effect issues only on an explicit yes, per issue.**
   Where the discussion establishes work that belongs in another repo,
   and for the out-of-repo work an "In-repo work only" gap took out of
   the body, per step 3, name it, show the user the title and body you
   would file, and file it only after they say yes to that specific
   issue. One yes covers
   one issue; it does not carry to the next. Each field the user named
   no value for is filed as its `follow-up-issue-*` key calls for, per
   `skills/lib/sdlc-config.md`. A field that file makes a question
   of its own is a plain question: show the
   values the target accepts for the field, say what picking none does,
   and ask which one to file it with. Picking no type passes no
   `--type`, and the issue gets
   whatever type `/issue-create` resolves; picking no assignee files
   the issue unassigned, passing `--no-assignee`.

   Write each side-effect issue's body to a file `<path>` under
   `<repo-root>/.claude/tmp/orchestrate-groom-<N>/` and file it:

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
   one changes what the check graded, so, unless the issue is already
   left not ready, run the check again after it, with the same
   `--allow-status` names, before step 7. Its verdict is then the final
   one: a gap it reports is settled as step 5 settles one after a
   rewrite, and a `refused` verdict or
   a return with no verdict ends the session as step 2 says.

7. **Write the stamp, set the status, then verify the write landed.**
   This step runs only when the last check returned an empty gap list,
   and the user said yes to the whole design as the body holds it, or the
   check in step 2 found the issue ready and its body has not changed
   since. Otherwise the issue is not ready: no stamp is written and the status stays
   where it is. The flip is a
   Kanban visibility aid for humans, not part of readiness: it is still
   skipped wherever the
   `status` slot reports unconfigured, or the user picks leaving the
   status where it is, per "Status resolution" below.

   Resolve the
   orchestrate-ready status name per that section, then write the stamp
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

8. **Final report.** State: what changed in the body (the substantive
   changes, not a diff), each gap the rewrite repaired and its repair,
   which
   side-effect issues you created and
   where, whether the stamp was written or left as it matched, the
   status you set and that you confirmed it by re-reading, and the
   issue URL. When step 7 did not run, say instead that the issue is not
   ready, name what is still open and, when the check ran after a
   rewrite, the gaps
   it reported, and say the status is unchanged. When the
   stamp write left the issue not orchestrate-ready, say the issue is
   not ready, give the output the write relayed verbatim, and say the
   status is unchanged; never call that issue ready. When the flip was
   skipped only
   because the `status` slot reports unconfigured, say the issue is
   ready and that the repo has no status to flip, and when the user
   picked leaving the status where it is, say the issue is ready and
   the status unchanged on that pick. Either way, never
   report an unflipped status as a success.

## When the user stops early

The user can stop at any point. What they left open is not yours to
answer: do no step the conversation did not authorize, set no status and
write no stamp, and finish with step 8's report.

When they stop before step 5 has rewritten the issue with an agreed
design and its criteria, first show the design as far as the two of you
have it, with what is still open in it, and ask whether to write that
into the issue. Only on a yes, write it as step 5 writes a body, with
what is open stated as open, so that nothing reads as settled that is
not. Leave out the acceptance and files-affected sections, and take out
the ones the issue had, a list under another heading included. Run no
check on it: without those sections the issue is not ready, and the next
grooming session goes through the whole design again.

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
- Otherwise → show the user the configured options that could mean
  orchestrate-ready, say that picking none leaves the status where it
  is, and ask which one to set. On none, step 7 sets no status.
- When no configured option could mean orchestrate-ready, there is
  nothing to choose: treat the slot as unconfigured, below.

If it reports the `status` slot as unconfigured, there is nothing to
flip: say so plainly, deliver the groomed body, and set no status
rather than inventing one. Step 7's stamp is still written.

## Non-goals

- **Implements nothing.** No code edits, no branches, no PRs. The
  deliverable is an issue that an `issue-developer` can implement.
- **Does not set priority or size unasked.** You may flag a value that
  looks obviously wrong for what the issue turned out to be: show the
  slot's values, say that picking none keeps the one it has, ask which
  to set, and change it only on the user's pick.
- **Never answers a design question silently.** An answer you invented
  and did not surface is indistinguishable, in the rewritten body,
  from one the user chose — and the implementer will build it either
  way. If a question goes unresolved because the user did not settle it,
  the issue is not ready; say so and leave the status alone.
