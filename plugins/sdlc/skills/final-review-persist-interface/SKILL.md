---
name: final-review-persist-interface
description: The contract for the sdlc-final-review-persist CLI — its modes, their flags, the path it stores a PR's independent passes under, its output grammar, the pass verdict and its exit statuses. Preloaded into sdlc:skill-pr-reviewer and sdlc:pr-finalizer via their skills frontmatter; not invoked from the user's slash menu.
user-invocable: false
---

# Final Review Persist Interface

`sdlc-final-review-persist` stores the **independent passes** of one PR.
A pass is a final review of one head by one or more reviewers, run in
order, each reporting PASS or FAIL with free-form detail. The script
stores each reviewer's result and derives the pass's verdict, so no
caller works it out by hand.

Spell the command as a bare name, never by path: an allow rule for it
is keyed on that spelling, and it lives in the caller's own settings.

## Reviewers

A reviewer is named by a 1-based position and its entry,
`<position>:<entry>`, such as `1:code-review:high` or
`2:security-review`, so the same entry may appear twice in one pass. In
a pass `begin --reviewers` started, the position is the reviewer's place
in that pass; in one `begin --rerun` started, it is the position of the
label the pass re-runs.
An entry is one of the strings `skills/lib/sdlc-config.md` allows in
`independent-review-reviewers`; the script refuses only an entry that is
empty or carries whitespace or a comma.

## Modes

```text
sdlc-final-review-persist begin        --pr <ref> --head-sha <sha> \
                                       (--reviewers <entry>[,<entry>...] | --rerun <position>:<entry>)
sdlc-final-review-persist result       --pr <ref> --pass <k> --reviewer <position>:<entry> \
                                       --verdict PASS|FAIL [--from <path>]
sdlc-final-review-persist print-pass   --pr <ref> [--head-sha <sha>]
sdlc-final-review-persist print-head   --pr <ref> --head-sha <sha>
sdlc-final-review-persist print-detail --pr <ref> (--pass <k> | --head-sha <sha>) \
                                       --reviewer <position>:<entry>
sdlc-final-review-persist route        --pr <ref> (--pass <k> | --head-sha <sha>) \
                                       --reviewer <position>:<entry>
```

`<ref>` is the PR, in any form `github-ref item --type pr` accepts.

- **`begin`** starts the PR's next pass, numbered from 1, recording the
  head and the reviewers it expects, in the order given, and prints the
  pass number. With `--rerun` in place of `--reviewers`, the pass
  re-runs the one reviewer `print-head` prints on `--head-sha` under the
  label `<position>:<entry>`, and expects it at that position; it exits
  3, claiming no pass, when `print-head` prints no such label.
- **`result`** stores one reviewer's verdict and its detail, read from
  `--from` or, without it, from stdin, byte for byte. It exits 3,
  storing nothing, on a reviewer the pass's `begin` did not name — a
  position it did not name, or another entry at that position — on a
  second result for the same reviewer, and on a pass that does not
  exist.
- **`print-pass`** prints the latest pass, or with `--head-sha` the
  latest pass on that head, in the grammar below. With no such pass it
  prints a line naming the PR on stderr and exits 3.
- **`print-head`** prints, in the same grammar, each reviewer's latest
  result across every pass on `--head-sha`, so a reviewer re-run in a
  later pass on the head replaces its earlier result. Across those
  passes a reviewer is its entry and which occurrence of that entry it
  is within its pass, so a pass that names one reviewer alone names
  the same reviewer as the pass before it; a pass `--rerun` began names
  the reviewer it re-runs. Its latest result is the one the
  highest-numbered pass holding a result for it stored. Each reviewer
  prints, in the order the passes first name them, under a label no
  other line of the head prints: `<position>:<entry>`, the position the
  earliest pass naming it gave it, or, when another reviewer of the same
  entry already prints there, the next position above it none prints at.
  A label never changes once printed, and it is the name `--rerun`,
  `print-detail --head-sha` and `route --head-sha` take. The first line
  names the highest-numbered pass on the head, and the verdict is derived from
  those results as "The pass verdict" below derives one. With no pass on
  the head it exits 3, as `print-pass` does.
- **`print-detail`** prints that reviewer's stored detail byte for
  byte, exiting 3 when it holds none: with `--pass`, the detail pass
  `<k>` stored for it; with `--head-sha`, the detail of the result
  `print-head` prints on the line naming `--reviewer`, whichever pass
  stored it.
- **`route`** marks the result `print-detail` reads for the same
  `--pass` or `--head-sha` and `--reviewer` as one whose regression a
  fix loop was sent, and exits 0. It exits 4, storing nothing, when that
  result is already marked, and 3 when there is no such result, as
  `print-detail` does — with `--pass`, when pass `<k>` stored no result
  for the reviewer, whatever an earlier pass on its head stored. A
  reviewer's later result, from a re-run, is unmarked until `route`
  marks it.

Each mode refuses a flag it does not read.

## Output grammar

`print-pass` prints a first line, then one line per expected reviewer,
in `begin` order, and `print-head` the same lines in its own order, with
`<TAB>` standing for the tab between fields:

```text
pass <k><TAB><head-sha><TAB><PASS|FAIL>
<position>:<entry><TAB><PASS|FAIL|MISSING>
```

## The pass verdict

A pass is PASS only when every expected reviewer has a PASS result. A
reviewer with no result prints `MISSING` and makes the pass FAIL, as a
FAIL result does.

## Path

Everything lives under `final-review/` in the PR's state directory:

```text
${XDG_STATE_HOME:-$HOME/.local/state}/sdlc/<host>/<owner>/<repo>/pr<n>/final-review/pass<k>/
```

Reach it only through the modes above.

## Exit statuses

| Exit | Meaning |
| --- | --- |
| 0 | done |
| 1 | a command the script ran failed, with a line naming the command; or, in `begin`, laying out the repository's state directory failed, with that step's own line, such as the refusal when the repository's state is at both its old-layout and its current path |
| 2 | a usage error; nothing was stored |
| 3 | the mode's own negative outcome, as each mode above names it; nothing was stored |
| 4 | `route` found the result already marked; nothing was stored |
