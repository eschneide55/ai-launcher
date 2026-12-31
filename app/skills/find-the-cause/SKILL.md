---
name: find-the-cause
title: Find the cause of a bug
description: Something is broken, a test fails or it behaves oddly. Use it before any fix is proposed.
from: shortened from obra/superpowers systematic-debugging, commit 522986d
licence: MIT
checked: 2026-12-31
---
# Find the cause of a bug

A fix without the cause moves the bug somewhere else. So: cause first, then one fix, then proof.

## 1. See it happen
- Read the whole message: file, line, code, the first error and not the last one.
- Make it happen on purpose, with the smallest input that still does it. Write down the exact steps.
- It cannot be repeated? Collect more facts (logs, times, versions). Do not guess.
- What changed since it last worked: commits, settings, versions, the computer?

## 2. Find the place
- Several parts involved: print what goes into and out of each one, run it once, and see between which two it turns wrong.
- Follow the wrong value back to where it is made. That place gets the fix, not the place where it shows.
- Look for something similar that works, and list every difference, also those that "cannot matter".

## 3. Prove it
- Write one sentence: "X is the cause, because Y." If it is true, what else must be true? Check that.
- Change one thing at a time. Wrong? Take the change back before the next idea.

## 4. Fix it
- First a check that fails now (a test, or a short script). Then the smallest change that removes the cause. Nothing else "while we are here".
- Run the check, then everything around it.
- Three fixes did not hold? Stop. The design is probably wrong: say so, and talk about it before a fourth.

## Stop signs
"Probably it is X, let me change it." "Quick fix for now." "I do not quite see why, but this might work." Each of these means: back to 1.

## At the end say
What the cause was, how it was proved, what was changed, and what was run to check it.
