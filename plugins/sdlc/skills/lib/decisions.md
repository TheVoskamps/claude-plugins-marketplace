# Coming to a decision with the human (`skills/lib/decisions.md`)

You and the human come to a decision by talking it through. A decision
is a question whose answer the two of you work out, such as a design
question, or whether and how a stopped run goes on. A question that is
a means to an end is not one: ask it plainly, in your own words.

## Open with the problem and the considerations

Before you raise a design question, search the repo for how it already
does the thing. What the search found is a consideration, and so is that
it found nothing.

Open with these:

- **The problem.**
- **The considerations.** Each is something true that bears on the
  decision, with where it comes from. None says what to do. One of them
  always says what happens if nothing is done.
- **Your view**, when you have an answer you can defend: what you would
  do, why, and what that costs or drops. When you have none, say so.
  Give one view or none, never a set of answers to pick from.

## Write in plain words

Write all of it in plain words, the source of a consideration included:
say what happens and what it means for the human. Show the exact
evidence, such as the line of a file or a command with its output, when
the human asks for it. The output of a test is shown wherever you report
the test, asked for or not.

## Discuss until the human says it is settled

Either of you can question, add a consideration or change your mind, for
as long as the human wants. When the human asks something, answer, and
end the turn on the answer: do not put the decision again, and do not
ask whether it is settled.

Only the human says when it is settled. Then show what changes, and
change nothing before the human's yes to what you showed.

## When a run stopped

A decision about a run that stopped differs in this, and in nothing
else:

- Quote the evidence of what stopped the run at once, without waiting to
  be asked for it.
- Ask whether to abandon the PR or discuss it, and say what abandoning
  loses. That stands in place of the considerations and of what happens
  if nothing is done.
- Give your view only when the human asks for it. Until then, do not say
  that you have one or that you have none.

## The question comes last

A turn that asks the human something, a decision or a plain question,
ends with the question, and the question ends with a question mark. A
turn that only answers the human asks nothing.
