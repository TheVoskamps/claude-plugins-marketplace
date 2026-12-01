---
name: gh-pull-identity-app
description: "Write this machine's gh-cc-id config.yml from the gh-cc-id App items in a 1Password vault: each picked item becomes an identities entry with its App ID and its private key saved beside the config. Merges into an existing config, keeping every key it does not write."
---

# GH Pull Identity App

Write this machine's gh-cc-id `config.yml` from 1Password.

Run `gh-cc-id-1password-pull`, on `PATH`, by its bare name. On a non-zero
exit relay its stderr verbatim and stop; it has written nothing when it
refuses a selection. It never prompts; 1Password may ask the user to
unlock it.

## Arguments

```text
/gh-pull-identity-app [--account=<a>] [--vault=<v>] [--label=<X>]
```

- `--account=<a>`: the URL, email or user ID of a 1Password account,
  passed as given; the script refuses one matching no account or more
  than one. Bare, with no value, stop: `--account needs a value`.
  Absent, run `gh-cc-id-1password-pull --list-accounts`, show the lines
  it prints, each an account's URL and email, and ask the user to pick.
- `--vault=<v>`: the name or ID of a vault of that account, passed as
  given. Bare, stop: `--vault needs a value`. Absent, run
  `gh-cc-id-1password-pull --account='<a>' --list-vaults`, show the
  names it prints, and ask the user to pick.
- `--label=<X>`: selects every gh-cc-id item in the vault carrying that
  label. Bare, stop: `--label needs a value`. Absent, the user picks.

## Steps

1. Without `--label`, run
   `gh-cc-id-1password-pull --account='<a>' --vault='<v>' --list`, show
   the titles it prints, and ask the user to pick one or more.
2. Run, with `--label=<X>` or with one `--item=<title>` per pick:

   ```bash
   gh-cc-id-1password-pull --account='<a>' --vault='<v>' --label='<X>'
   gh-cc-id-1password-pull --account='<a>' --vault='<v>' --item='<title>'...
   ```

3. Report its stdout, which names each entry written, its key file, and
   the config's path.

## Hard rule

Never read a pulled key file or print key material.
