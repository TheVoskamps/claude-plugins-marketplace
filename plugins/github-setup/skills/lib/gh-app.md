# GitHub App resolver (`skills/lib/gh-app.md`)

This file is the single source of truth for how a skill resolves a
GitHub App to use for automated operations (workflow dispatch, branch
protection bypass, commit signing, etc.). It is **reference prose**,
not an executable script: a skill reads it and follows the patterns
documented here. Individual skill files reference this doc rather than
re-deriving the discovery, prompting, or verification logic inline.

The analogous libraries are the `/issues:repo-config` skill (repo-config
reader contract), the `/issues:user-config` skill (the per-user config
reader contract), and the `/issues:issue-view` skill (`/issue-*` shared
reference); this file plays the same role for GitHub App resolution.

## Find/verify and create-from-scratch

The resolver has these branches:

1. **Find/verify** (this file) -- detect an existing suitable App (or
   ask the user for a name), confirm it has the needed permissions and
   is installed on the target repo, and return the App identity for
   the caller to use.
2. **Create-from-scratch** -- provision a new App when none exists.
   This path is **not implemented here**. It is the domain of the
   `/gh-create-app` skill. The create branch points the user at
   `/gh-create-app`, which walks the UI-gated registration, installs
   the App, sets the secrets, verifies a minted token, and saves a
   metadata doc. See "Create-from-scratch path" below for the handoff.

This split lets `/gh-repo-setup-pr-automation` run against an
already-existing App without waiting for `/gh-create-app` to be
built.

## When to use this library

A skill that needs a GitHub App identity calls the find/verify
sequence documented below as part of its own setup flow. Typical
callers:

- `/repo-public-mirror-setup` -- would need an App to push to the
  mirror repo, as an alternative to a deploy key or for workflow
  dispatch. It does not call this library today: it uses the
  deploy-key flow instead — a write-enabled deploy key on the mirror
  plus the `PUBLIC_MIRROR_DEPLOY_KEY` secret on the source — and the
  App resolver is warranted only if a future variant pushes via an
  App.
- `/gh-repo-setup-pr-automation` -- needs an App to create PRs,
  approve, and merge on behalf of automation.
- `/gh-repo-setup-protection` -- would need an App identity to list as
  a bypass actor in branch-protection rulesets. It does not call this
  library today: the only `bypass_actors` entry its ruleset step
  asserts is the built-in **Repository admin** role, and it preserves
  whatever other entries the repo already carries. The App bypass
  actor the auto-merge workflow wants is added out of band.

The caller passes:

- **`required_permissions`** -- a map of permission scope to access
  level, such as the map under "Starter permission set" below. The
  verifier checks these against the App's declared permissions.
  Include every scope the automation's side effects and decision inputs
  need, not just the ones its direct API calls need.
- **`target_repo`** (optional) -- the `owner/repo` to verify
  installation on. Defaults to the current repo
  (`github-repo-view --json nameWithOwner --jq .nameWithOwner`).

## Starter permission set

The permission set of the PR-automation App — the one `/gh-create-app`
registers by default and `/gh-repo-setup-pr-automation` requires:

| Permission | Access | Why |
| --- | --- | --- |
| Pull requests | Read and write | open / approve / merge / label PRs, enable auto-merge, read PR and merge state |
| Contents | Read and write | push branches, create commits, force-push rebased PR branches |
| Issues | Read and write | close the issues a merged PR's `Closes #N` lines link |
| Workflows | Read and write | push a rebased PR branch whose commits change a file under `.github/workflows/` |
| Checks | Read-only | read a commit's check-run results before merging |
| Commit statuses | Read-only | read a commit's combined status before merging |
| Metadata | Read-only | mandatory; GitHub auto-selects it |

`Issues: write` covers a side effect of merging. Merging a PR whose
body carries a closing keyword closes the linked issues under the
*merging* token's authority, so an App holding only `Contents: write`
and `Pull requests: write` merges every PR and silently leaves its
linked issues open.

`Checks: read` and `Commit statuses: read` let the App see whether CI
passed: the `statusCheckRollup` GraphQL field the PR-automation
workflows gate on draws on both. Without them GraphQL answers HTTP 200
with a body-level `FORBIDDEN` error — `Resource not accessible by
integration` — which `gh api graphql` surfaces as a non-zero exit, the
first time a pass has an open PR to evaluate. The REST reads
(`GET /repos/{owner}/{repo}/commits/{ref}/check-runs`,
`GET /repos/{owner}/{repo}/commits/{ref}/status`) answer 403 instead.
Both are read-only, so they widen nothing on an App that already
writes Pull requests, Contents, and Issues.

`Workflows: write` covers rebasing a PR that changes a workflow file.
Rebasing a PR pushes its rebased head as the App, and GitHub refuses
any App push whose commits create or update a file under
`.github/workflows/` unless the App holds `workflows: write`; the
push fails with `refusing to allow a GitHub App to create or update
workflow`. Without it, a PR that edits a workflow cannot be rebased,
and under strict required status checks it stalls once it falls behind
its base.

As `required_permissions`:

```text
{ pull_requests: write, contents: write, issues: write,
  workflows: write, checks: read, statuses: read, metadata: read }
```

## Find/verify sequence

### Step 1: Discover candidate Apps

List GitHub Apps installed on the target repo's organization or user
account. The approach differs by owner type because the API
endpoints and auth models differ.

**Organization-owned repos** -- use the org installations endpoint
(works with the user's `gh` token when the user has `admin:read`
scope and is an org owner):

```bash
gh api "/orgs/__GH_ORG__/installations" --jq \
  '.installations[] |
   {id, app_slug, app_id, permissions}'
```

If the org endpoint returns a 404 (owner is a user account, not an
org), fall back to the **authenticated-user installations endpoint**:

```bash
gh api "/user/installations" --paginate --jq \
  '.installations[] |
   select(.account.login == "__GH_ORG__") |
   {id, app_slug, app_id, permissions}'
```

The `/user/installations` endpoint lists every GitHub App
installation the authenticated user has explicit permission to
access. The `select` filter narrows results to the target owner.
This endpoint works with the standard `gh` user token -- no App JWT
is needed.

> **Note:** there is no `/users/{username}/installations` endpoint
> in the GitHub REST API. The singular
> `/users/{username}/installation` exists but requires App JWT
> auth, which is not available at discovery time. The
> `/user/installations` endpoint above is the correct user-token
> alternative for personal accounts.

Parse the JSON output into a list of candidate installations.

If neither endpoint returns any installations, proceed to Step 3
(no candidates).

### Step 2: Filter by permissions

For each candidate, check that every entry in `required_permissions`
is satisfied:

```text
for each (scope, level) in required_permissions:
  candidate.permissions[scope] must be >= level
  ("read" < "write" < "admin" for comparison purposes)
```

Candidates that pass all checks are **suitable**. Keep track of which
candidates fail and why (the missing/insufficient permission) for the
report in Step 3.

### Step 3: Select or prompt

The cases are:

- **Exactly one suitable candidate** -- use it. Print the selection
  for the user:

  > Using GitHub App `<app_slug>` (ID `<app_id>`,
  > installation `<installation_id>`).

- **Multiple suitable candidates** -- present the list and ask the
  user to pick one:

  > Found multiple GitHub Apps with sufficient permissions:
  >
  > 1. `<app_slug_1>` (ID `<app_id_1>`)
  > 2. `<app_slug_2>` (ID `<app_id_2>`)
  >
  > Which App should this skill use?

  Use the user's choice for the rest of the flow.

- **No suitable candidates** -- sub-cases:

  - **Candidates exist but none have sufficient permissions** --
    report what was found and what was missing:

    > No installed GitHub App has sufficient permissions for this
    > skill. Required: `<required_permissions>`.
    >
    > Found Apps:
    > - `<app_slug>`: missing `<scope>: <level>` (has `<actual>`
    >   or not granted)
    >
    > Create a suitable App with `/gh-create-app`, or create one
    > manually and re-run this skill. Granting a scope to an
    > **existing** App takes two steps -- see "Granting a missing
    > permission to an existing App" below.

  - **No installations at all** -- report and point at the create
    path:

    > No GitHub Apps installed on `<org>`. Create one with
    > `/gh-create-app`, or create one manually and re-run this skill.

  In each sub-case, abort the calling skill. The user needs to
  create or reconfigure an App before the skill can proceed.

### Granting a missing permission to an existing App

Step 2 records an insufficient permission; the "missing permissions"
report is emitted by Step 3's "no suitable candidates" branch, or by
the permission check in the "User-supplied App name (skip discovery)"
path below. When either fires, the fix is **not** a `gh api` call, and
it is **not** finished when the App owner clicks Save. Tell the user
each of these steps, because a caller who does only the first re-runs
the skill and sees the identical failure:

1. **Change the declared permission in the UI.** GitHub exposes no
   REST endpoint for editing a registered App's permissions -- the
   only path is
   `Settings → Developer settings → GitHub Apps → <app> →
   Permissions & events`, setting the scope to the needed level and
   saving. (Same UI gate as App creation; see "Create-from-scratch
   path".)
2. **Have every installing account approve the new permission.**
   Per GitHub's "Modifying a GitHub App registration" docs, *adding*
   a repository or organization permission does not apply to
   existing installations until each account the App is installed on
   approves it; GitHub emails the request to the account's owners,
   and the App keeps running with its **old** grants until they
   accept. (The asymmetry is worth knowing: *removing* a permission
   takes effect immediately, with no approval.)

Until the installing account's approval lands, the installation's
`permissions` map -- what Step 1's discovery endpoints return, and
therefore what Step 2 filters on -- still shows the old level. That
makes this library's own check
the converge-time signal: re-run the calling skill after the approval
lands and the filter passes. A skill re-run that still reports the
same missing scope means the approval is outstanding, not that the
UI edit failed.

### Step 4: Verify installation on the target repo

Confirm the chosen App is installed on the specific target repo (not
just the org). The approach depends on the auth available.

**Preferred (user-token path)** -- query the authenticated user's
installations and check repository access. This works with the
standard `gh` token:

```bash
gh api "/user/installations/{installation_id}/repositories" \
  --paginate --jq \
  '.repositories[] |
   select(.full_name == "__GH_ORG__/__GH_REPO__") |
   .full_name'
```

Where `{installation_id}` is the `id` from the candidate selected in
Step 3. If the output is empty, the App is installed on the org but
not configured for this specific repo.

**Alternative (App JWT path)** -- if the skill has App JWT auth
available (e.g. after `/gh-create-app` provisions the App), it can
use the repo-specific endpoint:

```bash
gh api "/repos/__GH_ORG__/__GH_REPO__/installation" \
  --jq '{id: .id, app_id: .app_id, app_slug: .app_slug}'
```

> **Auth note:** this endpoint requires GitHub App JWT
> authentication. A standard `gh` CLI call (which uses a user
> token) returns 401. Only use this path when App JWT auth is
> available. For discovery flows using user tokens, use the
> preferred path above.

If the repo is not covered by the installation, report:

> GitHub App `<app_slug>` is installed on `<org>` but not configured
> for `<org>/<repo>`. Update the App's repository access settings to
> include this repo, then re-run the skill.

Abort the calling skill.

### Step 5: Return the resolved identity

Return to the caller:

```text
app_slug:        <app_slug>
app_id:          <app_id>
installation_id: <installation_id>
```

The caller uses these values to configure workflows, branch-protection
bypass actors, or any other integration that needs the App identity.

## User-supplied App name (skip discovery)

A skill may accept an App name as an explicit input (e.g.
`--app-name <slug>`). When provided, the skill skips the
multi-candidate discovery (Steps 1-3) and goes directly to
verification:

1. Look up the App by slug using the authenticated user's
   installations (works with the standard `gh` token):

   ```bash
   gh api "/user/installations" --paginate --jq \
     '.installations[] |
      select(.app_slug == "__APP_SLUG__") |
      {id, app_slug, app_id, permissions}'
   ```

   Where `__APP_SLUG__` is the user-supplied name (lowercase).
   If no matching installation is returned, abort:

   > No installation found for GitHub App `<slug>`. Verify the
   > App name and that it is installed on an account you have
   > access to.

2. Verify the App is installed on the target repo using the
   user-token path from Step 4:

   ```bash
   gh api "/user/installations/{installation_id}/repositories" \
     --paginate --jq \
     '.repositories[] |
      select(.full_name == "__GH_ORG__/__GH_REPO__") |
      .full_name'
   ```

   If the output is empty, the App exists but is not configured
   for this repo. Abort:

   > GitHub App `<slug>` is not configured for `<org>/<repo>`.
   > Update the App's repository access settings to include this
   > repo, then re-run the skill.

3. Check that the App's permissions satisfy `required_permissions`
   using the same logic as Step 2 of the find/verify sequence. If
   insufficient, abort with the same "missing permissions" report.

4. Return the resolved identity (Step 5).

## Placeholder values derived from an App

Read `skills/lib/payload-render.md` for the render contract. When a
resolved App identity is used in template rendering, the following
placeholders map to the resolved values:

| Placeholder | Source |
| --- | --- |
| `__APP_NAME__` | `app_slug` |
| `__APP_ID__` | `app_id` |

## Create-from-scratch path

The create path is owned by the `/gh-create-app` skill
(`skills/gh-create-app/SKILL.md`). This library does **not** create an
App itself — App creation is UI-gated by GitHub and involves
registration, private-key handling, and secret-setting that need a
dedicated skill with its own approval gates and halts.

The handoff works as follows:

- A skill that reaches the "no suitable candidates" branch in Step 3
  prints the pointer message shown there (which now names
  `/gh-create-app`) and aborts. The user runs `/gh-create-app`
  separately, then re-runs the original skill.
- `/gh-create-app` itself **calls this library's find/verify path
  first** (its Step 2) with the resolved `required_permissions` map.
  That makes the create skill idempotent: a suitable, already-installed
  App short-circuits registration and the skill offers to verify and
  refresh its metadata doc instead of creating a duplicate.
- After `/gh-create-app` registers and installs the App, it continues
  from this library's Step 4 (verify installation) and Step 5 (return
  the resolved identity) shape — App slug, App ID, installation ID —
  so downstream consumers see the same identity regardless of whether
  the App was found or freshly created.

Skills must not attempt to create a GitHub App programmatically from
this library; route users to `/gh-create-app`.

## Conventions for callers

When writing a skill that consumes this library:

- Open with a statement of which permissions the skill requires. A
  skill that requires the starter permission set names it rather than
  restating its scopes.
- Reference this file: "See `skills/lib/gh-app.md` for the
  find/verify sequence."
- Do not duplicate the find/verify logic inline -- reference the
  steps by number ("run Steps 1-5 from `skills/lib/gh-app.md`
  with `required_permissions = the starter permission set`").
- Do not invent alternative discovery mechanisms. If the `gh api`
  endpoints documented here are insufficient for a new use case,
  update this library rather than working around it in the caller.
