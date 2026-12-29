---
name: learn-taste
description: Turn the owner's design corrections into rules or checks, with their why. Use only when the owner says "learn from this" or asks to save what they corrected.
---

# Learn taste

Every correction the owner makes to how something looks or moves is taste the agent didn't have. Unwritten, the next session repeats the mistake. Find those corrections, turn each one into a rule, and save it once the owner agrees. Change no app code.

## Rules

1. **Only the owner's taste.** Each rule traces back to something they said, edited or confirmed. Never add one because it seems like good practice.
2. **Never invent a why.** If they gave no reason, leave it out.
3. **Propose, then stop.** Save only what they approve.
4. **A check beats a sentence.** If matching code can find the mistake, propose a check too.
5. **Write for an agent that wasn't here.** Name the kind of component, the value, the token and the file.

## 1. Collect

Read this conversation from the first turn. Look for:

- a correction ("no, a soft shadow, not a border")
- a file the owner changed after you wrote it
- a repeated nudge ("smaller", "still too big", "ok"): keep where they landed, not the steps
- something they undid or rejected
- a choice they confirmed that a fresh agent might not repeat

Keep their exact words for each. Skip bugs, content for one screen, and misunderstandings of the task.

## 2. Filter

Would a fresh agent building a different screen in this repo make the same mistake? If not, skip it. If a rule already covers it, that rule failed: make it stricter instead of adding a second one. If it goes against an existing rule, show both and let the owner pick.

## 3. Word it

Pick the narrowest wording that would have prevented the mistake on the next screen.

- Too narrow: "The pricing card gets a shadow, not a border."
- Right: "Raised surfaces (cards, popovers, menus) use the raised shadow token, never a solid border."
- Too broad: "Never use borders."

Use the token names from this repo. Then read only the rule and picture the original task. If an agent could still get it wrong, add the value or the exception.

## 4. Propose

Five lines or fewer, in everyday words: one numbered line per rule, then one question asking which to save. If there are more than four, show the four that matter most. If nothing was corrected, say so in one line.

## 5. Save what they approve

- **A new or changed value** goes in the token file, with a note that it's the owner's pick.
- **A rule** goes in `docs/DECISIONS.md` as a new entry titled `Look: ...`, with their words on the `Owner:` line.
- **A check** goes in `scripts/check_rules.py`. If it flags code that's already there, say how many places and leave them alone.
