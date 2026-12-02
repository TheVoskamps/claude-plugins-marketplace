---
name: gh-create-identity-app
description: "Register an org-owned GitHub App for Claude Code to act as, in the contributor or approver role, through GitHub's App manifest flow: build the manifest from the role's preset, have the user click through GitHub's Create page, install the App on the org, and with --enterprise move it to the org's enterprise. Saves the App's private key and identifiers in a local App directory. Run it from a checkout of a repository of the org that registers the App."
---

# GH Create Identity App

Register a new organization-owned GitHub App for one role, install it on
the org, and save its key and identifiers in an App directory. Every run
registers a new App; nothing checks for an earlier one. This skill never
reads or writes the gh-cc-id `config.yml`.

Every mechanical step is a script on `PATH`; run each by its bare name
with the values shown, and on a non-zero exit relay its stderr verbatim
and stop. No script prompts.

## Arguments

```text
/gh-create-identity-app --role=contributor|approver [--label=<X>] [--enterprise]
```

- `--role=<role>`: `contributor` or `approver`. With any other value,
  stop naming it. Bare, with no value, stop: `--role needs a value`.
  Absent, list `contributor` and `approver` and ask the user to pick.
- `--label=<X>`: a label for the App, used as given. Bare, with no
  value, stop: `--label needs a value`. Absent, the App has no label.
- `--enterprise`: takes no value. The App is moved to the enterprise
  that owns the org once it is installed.

Stop on any other argument, naming it.

## Steps

1. **Host and org.** Run `github-ref origin`. Its one line is
   `<host>|<org>|<repo>`. Then:

   ```bash
   gh-cc-id-owner-resolve <host> <org> [--enterprise]
   ```

   It stops on an owner that is not an organization: personal accounts
   are not supported. With `--enterprise` its stdout is the enterprise
   slug, `<enterprise>` below. `<prefix>` is `<enterprise>` under
   `--enterprise`, and `<org>` otherwise.

2. **Name.** Run
   `gh-cc-id-app-name --role=<role> --prefix=<prefix> [--label=<X>]`.
   Its stdout is `<name>`. It refuses a name over 34 characters, and
   this is before any file is written or browser step asked for.

3. **Register.** `<form>` is
   `<scratchpad>/gh-create-identity-app/<role>-form.html`, under the
   session's scratchpad directory. Start, with the Bash tool's
   `run_in_background`:

   ```bash
   gh-cc-id-app-register --host=<host> --org=<org> --role=<role> --name='<name>' --form='<form>' [--label=<X>] [--enterprise=<enterprise>]
   ```

   Once `<form>` exists, tell the user to open it in a browser, press
   **Continue to GitHub**, and press **Create GitHub App** on GitHub's
   page. A name GitHub refuses there can be changed there. Then wait for
   the background task to end; do not poll its output. Its stdout lines
   `app-dir`, `private-key`, `name`, `slug`, `app-id` and `client-id`
   are `<app-dir>`, `<key>`, the saved name, `<slug>`, the App ID and
   the client ID. The script stops listening after one hour.

4. **Install.** Send the user to
   `https://<host>/apps/<slug>/installations/new` to install the App on
   `<org>`. Start `gh-cc-id-app-installed --app-dir='<app-dir>'` with
   `run_in_background`, and wait for it to end. Exit 3 means the hour
   passed with the App not installed on `<org>`.

5. **Enterprise**, under `--enterprise` only, and only once step 4
   passed. Send the user to the App's **Advanced** settings,
   `https://<host>/organizations/<org>/settings/apps/<slug>/advanced`,
   to **Transfer ownership** to the enterprise `<enterprise>`. Start
   `gh-cc-id-app-owner --app-dir='<app-dir>'` with `run_in_background`,
   and wait for it to end. Installing the App on the enterprise's other
   orgs is the user's, from the App's page.

6. **Report** the App directory, the key's path, and the App's saved
   name, slug, App ID and client ID. The next step is
   `/gh-push-identity-app <app-dir>`.

## Hard rules

- Never read `<key>`, and never print key material, a client secret or
  a webhook secret.
- Never create, edit or read the gh-cc-id `config.yml`.
