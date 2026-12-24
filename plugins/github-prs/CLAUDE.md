# github-prs

`bin/lib/github-prs-common.sh` — read when writing or changing a verb.
  Kernel: report every failure through a catalogue entry; a verb's own
  exit statuses sit in 2–125; use no construct the ERR trap cannot see.

- No SKILL.md carries a `gh` procedure; the skill runs its script.
- `gp_try_gh`, which `gp_gh` calls through, adds `--hostname` to every
  `api` call, and `GH_HOST` is never exported.
- A body is read through `gp_read_body`, never through `gh`.
- A verb that changes a PR re-reads it and exits 3 when the change did
  not land.
- A body reaches `gh` by file path or on stdin, never as a command-line
  argument.
- No file in this plugin holds a reference grammar or a check on a host,
  owner or repository name; a reference is parsed by running
  `github-ref`.
- Every verb is GitHub-only; no other source-control backend is added.
- `pr-create` reads its two repo-config keys, `default-pr-target-branch`
  and `issue-link-prefix`, by an inline parse of those lines.
