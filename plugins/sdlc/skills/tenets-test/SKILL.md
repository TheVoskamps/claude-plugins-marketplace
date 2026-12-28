---
name: tenets-test
description: "Test a numbered list of tenets against sdlc's rules for writing a tenet: pass or fail per tenet and rule, with the evidence, plus the leave-one-out and Well-ordered tests across the list. Read-only."
---

# Tenets Test

Grade a list of tenets against the rules in `skills/lib/tenets-for-tenets.md`.
This skill reads no issue and no file but that rules file, and changes
no file and no remote state.

## Invocation

```text
/sdlc:tenets-test "<numbered list of tenets>"
```

One argument: the tenets as literal text, one tenet per numbered item.
An item opens a line with its number and a space, then text; any other
non-blank line is indented under the item above it.

Every number in the list takes one of two forms, and a list never mixes
them:

- **Level numbers**, `<level>.<n>`, with or without a closing period.
  The level is 0 for sdlc's base tenets, 1 for the org, 2 for the repo,
  3 for a component, and 4 and up for the issue level: the issues from
  the top of the parent chain down, the highest number being the issue
  itself. A lower level number is a level above. Every level, 0
  included, is graded and inherited only as far as the list gives it.
- **Bare numbers**, `<n>.`. The whole list is then one level, graded as
  a level other than the issue level.

On each level the items run 1, 2, 3 and on with no gap. The order of
the lines does not matter: sort the items by level, then by `<n>`. The
sorted order is the priority. An item that another item in the list
overrides, as the rules file defines it, is left out of steps 4 and 5.

Refuse any other argument, an empty one and one that mixes bare and
level numbers included: say that the skill takes the tenets as one
numbered list of bare or level numbers, report no grade, and stop.

## Process

1. Read `skills/lib/tenets-for-tenets.md`.
2. Name the program the tenets are scoped to: the repo this skill runs
   in and that repo's org, the owner and repo fields of the line this
   prints:

   ```bash
   github-ref origin
   ```

3. For each tenet, at the level its number names, apply the test of
   every rule in the rules file's table that has one but Well-ordered,
   as the rules file states it, and grade it pass or fail with the
   evidence the test produced.
4. Across the list, apply the rules file's leave-one-out test, naming
   for each tenet not left out the decision it alone settles, or
   reporting that you found none.
5. Across the list, apply the Well-ordered test, reading the sorted
   order as the priority.

Every grade is pass or fail.

## Output

```text
Program: <org>/<repo>

<number>. <short name, or the tenet's first words>
   <rule>: <pass | fail> — <evidence>
   …
   Leave one out: <the decision it alone settles | none found | overridden by <number>>
…

Well-ordered:
  - <number> over <number>: <pass | fail> — <evidence>
```

Tenets print in sorted order. Under an overridden tenet, the
`Leave one out:` line reads `overridden by <number>`, the number of the
item that overrides it. Under `Well-ordered:`, a list with no pair that can
conflict reads `(no conflicting pair)`.
