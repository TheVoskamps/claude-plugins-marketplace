# Repo tenets

A tenet's number is its priority: when two pull apart, the lower number
wins.

1. **Trust, but verify.** Reported success is not success: a write is
   read back, and a test is shown to fail without the change.
2. **Fail loud.** A plugin checks what it needs before it acts, and when
   it cannot go on it stops and names why.
3. **Horses for courses.** A model does what needs judgment, creativity
   or interpretation, and deterministic code does the rest.
4. **Any user's Mac.** A plugin runs on a stock macOS, under any account
   and org, carrying nothing of its author's.
5. **One owner.** A behavior lives in one plugin, and every other plugin
   uses that plugin's skills and scripts for it.
