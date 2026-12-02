---
name: gh-push-identity-app
description: "Put one gh-cc-id App, from the App directory /gh-create-identity-app saved, into one 1Password vault as an API Credential item tagged gh-cc-id, so the people sharing that vault can pull it onto their machines. Updates the item when the vault already holds it."
---

# GH Push Identity App

Put one App into one 1Password vault. One run, one vault: an App shared
by several people is pushed once per vault. The App directory is left in
place.

Run `gh-cc-id-1password-push`, on `PATH`, by its bare name. On a non-zero
exit relay its stderr verbatim and stop. It never prompts; 1Password may
ask the user to unlock it.

## Arguments

```text
/gh-push-identity-app <app-dir> [--account=<a>] [--vault=<v>]
```

- `<app-dir>`: the App directory. Absent, stop and ask for it.
- `--account=<a>`: the URL, email or user ID of a 1Password account,
  passed as given; the script refuses one matching no account or more
  than one. Bare, with no value, stop: `--account needs a value`.
  Absent, run `gh-cc-id-1password-push --list-accounts`, show the lines
  it prints, each an account's user ID, URL and email, ask the user to
  pick, and pass the picked line's user ID.
- `--vault=<v>`: the name or ID of a vault of that account, passed as
  given; the script refuses one `op vault list` does not report, and a
  name more than one vault carries. Bare, stop: `--vault needs a value`.
  Absent, run `gh-cc-id-1password-push --account='<a>' --list-vaults`,
  show the lines it prints, each a vault's ID and name, ask the user to
  pick, and pass the picked line's ID.

## Steps

1. Run:

   ```bash
   gh-cc-id-1password-push --app-dir='<app-dir>' --account='<a>' --vault='<v>'
   ```

2. Report its stdout, which names the item and whether it was created or
   updated. The people sharing the vault write their config with
   `/gh-pull-identity-app`.

## Hard rule

Never read the App's private key or print key material.
