# Agent instructions

## Skills

The owner's skills are on their computer, not in this repo. Before a task, check your session's skill list and run the one that fits, even if the owner doesn't name it.

| When | Skill |
|---|---|
| The owner says "catch up", or returns to an old thread | `catch-up` |
| Opening a pull request | `file-pr` |
| The owner asks you to watch a pull request | `babysit-pr` |
| An old pull request has to fit today's `main` | `modernize` |
| Writing any comment on GitHub | `leaving-pr-comments` |
| Looking over a screen or mockup before the owner sees it | `nudge` |

Run each skill as written, with these settings for this repo:

- **Ask the owner first** before a force push, closing a pull request or issue, or deleting a branch. Where a skill would rebase a pushed branch, merge `main` into it instead.
- `file-pr`: open finished work as ready for review. Use a draft only while work is unfinished.
- `babysit-pr`: run `pr-wait` with `--until green`, because the default waits for a review bot this repo doesn't have. This is the allowed way to wait for CI. If the pull request has no checks, don't start it: look once and report. Put its fixes in one push.
- `nudge` gives an opinion. It doesn't replace the owner's decision or an approved design.
- If a skill isn't in your list, follow this file and carry on.

## Writing

Before writing any prose (README, docs, comments, commit messages, PR descriptions, app text), read [docs/WRITING.md](docs/WRITING.md) and follow it. A README follows [docs/README_TEMPLATE.md](docs/README_TEMPLATE.md). Both files are copies from INFORMATION89/writing-guide; change them there, not here.
