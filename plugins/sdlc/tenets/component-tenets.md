# sdlc tenets

A tenet's number is its priority: when two pull apart, the lower number
wins.

1. **Design upfront.** Claude stops a run rather than design inside it.
2. **Claude executes.** In a run, Claude builds to the spec and judges
   by the spec and main. What those leave open, it leaves open.
3. **Structured issue.** We never guess at an issue's structure.
4. **Intent wins.** A PR that passes every criterion and leaves the
   problem unsolved is not done.
5. **Quality design.** A good design follows from its problem and its
   tenets, and from nothing else.
6. **Spec and main.** Quality is a PR that implements its spec and does
   not break main.
7. **Loss needs a yes.** A run never discards unmerged work without the
   human's yes.
8. **Humans groom.** We ask the human about the spec at grooming time,
   not during the run.
9. **Shown, not assumed.** A design rests on what has been shown, never
   on what is assumed.
10. **Derived, not authored.** An issue states nothing that can be
    derived, and a brief states nothing its agent can read.
11. **Just enough.** Only the spec holds what a run needs to land its PR,
    and a brief holds what its agent needs: each holds that and nothing
    else.
