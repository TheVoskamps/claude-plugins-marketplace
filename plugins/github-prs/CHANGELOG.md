# github-prs changelog

## 0.16.0 — 2026-12-25

`/pr-abandon` now requires a reason, as `--reason "<text>"` or
`--reason-file <path>`, exactly one of them. Before, an abandoned issue
went back to Backlog with nothing to say why its PR was abandoned, so
whoever groomed it next could not tell what had to change. A call with
no reason, both flags or an empty reason exits 2 and changes nothing,
so every existing `/pr-abandon <PR>` call needs a reason added.

- The reason goes to the top of the body of each issue the PR closes,
  as an `## Abandoned` section between two marker lines that also names
  the PR. A section an earlier run left is replaced, and the rest of
  the body stays as it was.
- The reason is posted as a comment on the PR before the PR is closed,
  and the comment is read back. A comment that is not the reason exits
  3 with the PR still open.
- Stdout gains a line for each issue body written and one for the
  comment, with its URL.

## 0.15.0 — 2026-12-24

`/pr-abandon <PR>` now leaves nothing behind that stops the PR's issues
from being worked again. Before, it closed the PR and deleted the
remote branch only, so the local branch stayed and the issues stayed in
progress and assigned.

- It detaches the worktree that has the head branch checked out and
  deletes the local branch, commits that were never pushed included.
- It sets each issue the PR closes to `Backlog` and removes its
  assignees, by running the `issues` plugin's scripts. The plugin now
  requires `issues`.
- It acts only on an open PR of the current repository whose head
  branch is in that repository and is not the default branch. A PR that
  is closed, merged, from a fork or of another repository, or whose
  head is the default branch, is refused with exit 4 and nothing
  changes. Before, a closed PR was accepted, and a PR from a fork or on
  the default branch was closed with its branch kept.
- The remote branch is always deleted, including when another open PR
  uses it. No `Kept branch` or `already gone` line is printed any more.
- The PR closes after the local branch and the issues are dealt with,
  and the first command that fails ends the run. Until the PR is
  closed, the verb can be run again and finishes what is left.
- Stdout is one line for each thing the verb did.

## 0.14.2 — 2026-12-19

A failed lookup of the checkout's repository now shows `gh`'s error
above the verb's own line. Before, a verb that could not resolve the
current repository from `origin` exited 1 with its own line alone,
which named the lookup and not why it failed. The error comes from
`github-tools` 0.4.0, whose `github-ref` now prints it; no verb's
status or own line changes. Such a lookup of an `origin` on GitHub is
also retried twice, ten seconds apart, before the verb fails.

## 0.14.1 — 2026-12-09

The `gh auth token` call behind a PR-body read now names the
repository it is for, in `GH_REPO`. `gh` itself ignores `GH_REPO`
there, so nothing changes without a `gh` wrapper. A wrapper that picks
a credential per repository now gets the PR's repository, where it had
to assume the checkout's and was wrong for a PR in another org.

## 0.14.0 — 2026-12-04

A new verb, `/pr-abandon <PR>`, closes a pull request without merging
and deletes its head branch on the remote. Before, the plugin could not
close a PR it had not merged, and nothing deleted a PR's branch, so
abandoning one took both steps by hand.

- The verb reads the PR back after the close and the remote after the
  delete, and exits 3 when either change is not there. A close that did
  not land deletes no branch.
- It is safe to run more than once: a PR already closed is not closed
  again, and a branch already gone is reported rather than failed on.
- A merged PR is refused with exit 4 before anything is sent.
- The PR is closed and its head branch kept, with a
  `Kept branch <branch>: <reason>` line and exit 0, when the branch is
  in a fork, was in a fork that has since been deleted, is the
  repository's default branch, or is the head of another open PR. A
  deleted fork is named by its owner's login alone.
- No local branch is deleted or changed.

## 0.13.0 — 2026-12-03

- **`/pr-draft` retries a failed attempt.** When the `gh` call or the
  read-back fails, or the read-back still shows the PR ready, the verb
  waits 10 s and converts and reads back again, then waits a further
  30 s and tries a third time. Before, one passing GitHub error left
  the PR ready, and so mergeable, while its caller stopped. A failure a
  retry recovers from prints nothing, and a success still prints one
  line on stdout. Once the third attempt fails, the verb exits with the
  status and message that failure has with no retry: 1 for a failed
  command, 3 for a PR that still reads as ready.
- **`/pr-ready-to-merge` reports the draft flag.** Every report it
  prints for an open PR carries a `draft: true` or `draft: false` line
  directly under the state line, read in the same call as the merge
  fields. That line is what identifies a draft: a draft PR can report
  any `mergeStateStatus`, `BEHIND`, `DIRTY`, `CLEAN` and `UNSTABLE`
  included, so a draft lacking only its review looked like a ready PR
  lacking one. A caller that reads the report by line position finds
  `reviewDecision:` one line lower.

## 0.12.1 — 2026-11-30

Documentation only: `/pr-review-submit`'s skill text names
`sdlc:skill-pr-reviewer`, the reviewer of the `sdlc` plugin's
independent pass, as a second caller that posts reviews through it,
beside `sdlc:theorem-based-pr-reviewer`. No skill or script behaves
differently.

## 0.12.0 — 2026-11-29

The verbs no longer carry their own rules for what a PR reference looks
like or which repository a checkout is. Both come from `github-ref`, of
the new `github-tools` plugin, which this plugin now depends on and
which is installed and enabled with it.

- **The current repository is `origin`'s.** A verb given `N`, `#N` or a
  form without a host or owner, and `/pr-create` and `/pr-list`, used to
  act on whichever repository `gh` chose. In a fork with an `upstream`
  remote, or a checkout where `gh repo set-default` named another
  repository, that was not `origin`'s. Every verb now acts on the
  repository the `origin` remote names.
- An `origin` given as an ssh config alias resolves to the host the
  alias reaches, so a checkout cloned through one works.
- A PR can also be named `https://host/owner/repo#N`, and one `/` may
  stand before the `#` of any `<repository>#N` form.
- The closing-line recognizer behind `/pr-closing-issues` and
  `/pr-link-issue` accepts those forms too, so a body line such as
  `Closes https://host/owner/repo#12` naming the PR's own repository
  counts as closing.
- Names are checked by one rule under every locale. Under a UTF-8
  locale a reference holding a non-ASCII letter, such as `café#3`, used
  to be accepted and is now a usage error.
- An owner may carry one `_` and an alphanumeric suffix, as an
  enterprise-managed user's name does, and an owner ending in a hyphen
  is refused. A repository named `.` or `..` is refused.
- A verb that needs the current repository and cannot resolve it from
  `origin` exits 1 and says so, and one that reaches its `github-ref`
  call without `github-tools` enabled exits 1 naming the plugin.

## 0.11.4 — 2026-11-25

Documentation only: the README is now a user manual covering what each
skill does, how to invoke it, and what its output and exit statuses
mean. No skill or script behaves differently.

## 0.11.3 — 2026-11-22

Posting or updating a body that contains a literal `\u00XX` escape, such
as the six characters `\u0001`, no longer reports a false exit 3.
`/pr-comment`, `/pr-update`, `/pr-create` and `/pr-review-submit` wrote
such a body correctly and then reported that it did not land, so a
caller that retried `/pr-comment` left duplicate comments. `gh` rewrites
such an escape into caret notation on every read, `\u0001` reading back
as `\^A`, so the body the verb re-read never equalled the one it sent.

`/pr-link-issue` no longer rewrites such escapes in a PR body. It read
the existing body through `gh` and wrote it back with the closing lines
appended, which stored the caret notation in place of the escape.

These verbs now read a body from GitHub's REST API with `curl`, using
the token `gh auth token` prints for the PR's host, so they need `curl`
on `PATH`. A body read exits 1 when it fails, and names the URL when
the `curl` request fails or answers with anything other than a JSON
object.

## 0.11.2 — 2026-11-21

`/pr-merge-conflicts` no longer prunes other worktrees' registrations.
It ran a repo-wide `git worktree prune` before adding its throwaway
worktree, which dropped the registration of a worktree another agent
was creating at that moment, and that agent's git commands then died
with `fatal: failed to read …/commondir`. It now clears only its own
stale registration: the one at its own worktree path whose directory is
gone.

## 0.11.1 — 2026-10-28

Documentation only: text follows a change to `sdlc`'s review agents.

## 0.11.0 — 2026-10-11

`/pr-create` and `/pr-link-issue` reject a comma-separated issue list as
a usage error naming the token. Separate issues with spaces.

## 0.10.0 — 2026-10-08

Adds `/pr-files`, which lists every file a PR changes with its change
type, additions, deletions and path. It pages past the 100 files
`pr-view --json files` silently stops at. It takes over the changed-files
read `sdlc`'s reviewer assembled by hand.

Exit statuses change, so a caller that branches on them must update:

- Exit 1 is now a generic failure: any command that failed, with a line
  naming it. No tool's raw status reaches the caller.
- Exit 3 is now the verb's own negative outcome: a change that did not
  land, a PR that is not open, or a merge state still `UNKNOWN`.
- Bash's own 126, 127 and 128+N can still reach a caller.

## 0.9.2 — 2026-10-07

`/pr-link-issue` is idempotent when its script is called directly: it
appends a `Closes` line only for an issue the body does not already
close, and writes nothing when all are closed.

`/pr-closing-issues` now reports from the same recognizer, which is
stricter than GitHub's linker. A bare number, `GH-N`, a word between
keyword and reference, or a reference to another repository counts as
not closed, so a miss costs one extra line and never a missing one.

## 0.9.1 — 2026-10-07

A PR reference's repository part is validated per part, by what GitHub
allows an owner and a repository name and by DNS rules for a host. A
repository name may start with `-`, while an owner may not.

Some references accepted before are now refused: an owner holding `_`,
`.` or `--`, an over-length part, and a host holding `_` or with a `-`
at either end of a label.

## 0.9.0 — 2026-10-05

Every verb that takes a PR accepts a reference that may name the
repository: `N`, `#N`, `repo#N`, `owner/repo#N`, `host/owner/repo#N` or
the PR's URL. A malformed reference, an issue URL included, is a usage
error before any `gh` call.

- A reference naming a repository sends every call there.
- `/pr-view --ref` prints the canonical `host/owner/repo#N`, and the
  default dump opens with it. A fork PR prints its base repository.
- `/pr-merge-conflicts` works on another repository's PR without moving
  any `origin/*` ref.

## 0.8.2 — 2026-10-04

`gh api` calls now go to the checkout's host, so verbs that make them
work in a checkout on GitHub Enterprise instead of querying the wrong
host and failing.

`/pr-merge-conflicts` documents that a rebase inverts the side labels
its report shows: resolve a rebase stop by content, never by the label.

## 0.8.1 — 2026-10-03

Documentation only: the README notes one more use of the closing lines.

## 0.8.0 — 2026-09-27

Every verb now runs a bundled script that makes the `gh` call itself,
with one exit-status table across verbs, and every verb runs under
bash 3.2.

- New verbs take over the raw PR calls that `sdlc`, `git-tools` and
  `cc-tools` assembled themselves: `/pr-view` prints a PR or the fields
  you name, `/pr-update` replaces its body from a file, `/pr-comment`
  posts a comment from a file, and `/pr-list` lists the PRs for a branch.
- A verb that changes a PR re-reads it and reports a change that did not
  land.
- Bodies reach `gh` by file or on stdin, so the shell never reads them,
  and `/pr-review-submit` writes no scratch copy.
- `/pr-review-submit` no longer compares logins: it posts the verdict
  and falls back to a comment only when GitHub refuses it as self-review.

## 0.7.1 — 2026-09-21

Documentation only: text names the agents that now run the readiness
gate and watch the merge.

## 0.7.0 — 2026-09-19

Adds two read-only verbs for whether a PR can move forward. Neither
rebases, resolves or pushes.

- `/pr-ready-to-merge` reports `mergeable` and `mergeStateStatus`, with
  `reviewDecision` and the check rollup so a caller can tell what a
  `BLOCKED` is blocked on. It retries on an announced schedule while the
  state is `UNKNOWN`, and refuses a PR that is not open.
- `/pr-merge-conflicts` lists the conflicting files and hunks from a
  trial merge in a throwaway worktree, which it aborts and removes. It
  also clears a worktree an interrupted run left behind.

## 0.6.3 — 2026-09-17

Documentation only: one wording change in `/pr-ready`.

## 0.6.2 — 2026-09-11

Documentation only: text names the agents that now consume `/pr-diff`
and no longer cites documents outside the plugin.

## 0.6.1 — 2026-09-10

Documentation only: text describes what the reviewer now posts by file.

## 0.6.0 — 2026-08-26

`/pr-review-submit` takes the verdict as a named slot, so callers must
change: `--verdict approve`, `--verdict request_changes` or
`--verdict comment`.

- A missing, repeated or unrecognized verdict aborts without posting.
- An author's `request_changes` is now handled like `approve`: GitHub
  refuses both from a PR's own author, so each is posted as a comment
  rather than failing.
- The body opens with the verdict word on every post.
- The report states the review state GitHub actually created.

## 0.5.0 — 2026-08-24

`/pr-create` reads `.issues/repo-config.md` instead of
`.claude/rules/repo-config.md`. There is no fallback: a repo that has
not moved its file gets the abort naming `/repo-config`.

## 0.4.0 — 2026-08-22

`/pr-review-submit` accepts the body as `--body-file <path>`, for a body
whose backticks and `$` would not survive the shell. Supplying both
forms, or neither, aborts without posting. The caller's file is left
untouched.

## 0.3.3 — 2026-08-20

Documentation only: text names the renamed PR reviewer.

## 0.3.2 — 2026-08-13

Documentation only: text adds a new consumer of `/pr-diff`.

## 0.3.1 — 2026-08-11

Documentation only: text names the new review pipeline's agents.

## 0.3.0 — 2026-08-03

A PR can now close a batch of issues worked on one branch. A single
issue behaves as before.

- `/pr-create` and `/pr-link-issue` take several issues and write one
  `Closes` line each, since GitHub links only a reference with its own
  keyword.
- Which issues may be closed is settled against the branch's own set. A
  number outside it never gets a closing line and is named in the
  report; with no safe resolution, no PR opens and no body changes.
- `/pr-create` names a branch member left unclaimed in the PR body.
- New `/pr-closing-issues` reports which issues a PR body closes.
- The plugin now depends on `git-tools`.

## 0.2.1 — 2026-08-01

Documentation only: README table formatting.

## 0.2.0 — 2026-07-16

The plugin as added: GitHub-only skills for pull-request operations, so
callers stop assembling raw `gh pr` calls.

- `/pr-create` opens a draft PR against the configured base, with a
  closing keyword for the branch's own issue in the body.
- `/pr-diff` fetches a PR's full diff.
- `/pr-review-submit` posts one review carrying a verdict and a body.
- `/pr-ready` and `/pr-draft` flip a PR between draft and ready.
- `/pr-link-issue` ensures the PR body closes its own issue.
