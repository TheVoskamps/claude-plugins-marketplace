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
An item's number is its priority, so the lowest number wins a conflict.

`$ARGUMENTS` is a numbered list when every non-blank line either opens
an item — a number, a period and a space, then text — or is indented
under the item above it, and the items are numbered 1, 2, 3 and on
with no gap. Refuse any other argument, an empty one included: say
that the skill takes the tenets as one numbered list, report no grade,
and stop.

To test tenets against what they inherit, put the inherited tenets
first in the list, in their own priority order, and the tenets under
test after them. The skill reads every item before a tenet as what
that tenet inherits.

## Process

1. Read `skills/lib/tenets-for-tenets.md`.
2. Name the program the tenets are scoped to: the repo this skill runs
   in and that repo's org, from the owner and name in:

   ```bash
   git remote get-url origin
   ```

   The Well-scoped test swaps in the nouns of an org, a repo or a
   component outside that program.
3. For each tenet, apply the test of every rule in the rules file's
   table that has one, and grade it pass or fail with the evidence the
   test produced: the opposite you stated, the halves you split and
   whether they sort, the clause you removed, the nouns you swapped in,
   the second design that satisfies it, or the choice it settles that
   nothing before it in the list settles. Grade no tenet on the Durable
   rule, which has no test. For the Memorable rule's short name, a
   tenet with none fails, and the evidence says it passes if it is an
   issue-level tenet.
4. Across the list, apply the leave-one-out test: for each tenet, name
   the decision it settles that no other tenet in the list settles, or
   report that you found none.
5. Across the list, apply the Well-ordered test: name each pair of
   tenets that can conflict, the one the numbers make win, and whether
   that is the winner the pair's wording means to have.

## Output

```text
Program: <org>/<repo>

1. <short name, or the tenet's first words>
   <rule>: <pass | fail> — <evidence>
   …
   Leave one out: <the decision it alone settles | none found>
…

Well-ordered:
  - <n> over <m>: <pass | fail> — <evidence>
```

Under `Well-ordered:`, a list with no pair that can conflict reads
`(no conflicting pair)`.
