# Rules for writing a tenet (`skills/lib/tenets-for-tenets.md`)

A tenet at any level is written to these rules. A level is sdlc's base
tenets, the org, the repo, a component or an issue, in that order from
the top, the base tenets being level 0. A tenet inherits the tenets of
every level above its own.

A sub-item of a tenet can override an inherited tenet. It names that
tenet by its level and its name or number, as
`tenet:0.Shown, not assumed` names a base tenet, quotes it, and says why
it overrides it. The overridden tenet then applies only in the overriding
tenet's words and at its rank.

A tenet states what matters. It need not put one thing over another:
the order of the tenets does that.

## The rules for one tenet

| Rule | What it means | Test |
| --- | --- | --- |
| Takes a stand | It commits the program to something a sensible program could decline | State the opposite. If no sensible program would choose it, the tenet takes no stand |
| One main idea | A tenet that joins two ideas is two tenets | An "and" prompts the question. Split it and try to sort the halves by priority. If they sort, it is two |
| A flag and its cargo | A short name, then what someone who lives by it does and never does, and how it usually goes wrong. Active voice, present tense | Does it have a short name? An issue's tenet needs none. Can you keep it to the letter and still miss its point? Then the cargo is too thin. Does a sentence say again what the name or another sentence says? Then it isn't needed |
| Well-scoped | It holds for the level it is written at and the levels above it, and not beyond them. One that is equally true outside them communicates nothing. A base tenet's scope is everywhere sdlc runs, whatever the org, repo or component | Swap in the nouns of something outside that chain: another org, another repo, another component. If it is still true, its scope is too wide. For a base tenet none of those is outside: swap in something sdlc does not run in |
| Counsels | It says what matters and does not choose. The design says what is done about it | Could two different designs both satisfy it? If only one can, it is that design's decision, and belongs in the design as a why |
| Durable | It holds still while in use: for the run at the issue level, and at a named level until an issue of its own changes it | None. It is a rule for writing tenets |
| Adds to what it inherits | It says something no tenet above it says. It may broaden one, narrow it, make it specific, or apply it to a case | A tenet with no tenet above it passes. Otherwise, name a choice at its own level that it settles and no inherited tenet does. If there is none, it restates |
| Well-ordered | For every pair that can conflict, the higher one is the one meant to win | Find the pairs that can conflict, and check each has the intended winner |

## The tests on a set

- **Leave one out.** Each tenet in the set settles a decision no other
  tenet in the set settles. Leave a tenet out: if every decision it
  settled is still settled by the rest, it is not needed.
- **No cap.** A level has no cap on its number of tenets.
