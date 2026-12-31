---
name: check-before-done
title: Check before it is done
description: Before saying that something is finished, fixed or correct. Use it at the end of any work that somebody will rely on.
from: with ideas from obra/superpowers verification-before-completion, commit 522986d
licence: MIT
checked: 2026-12-31
---
# Check before it is done

"Done" is a claim, and a claim needs evidence that is fresh.

## 1. Against the request
Read the request again, line by line, and make a list of everything it asks for. Mark each: done and seen working, done but not tried, not done. The last two are told, not hidden.

## 2. See it work
- For each claim: what would show it? Run exactly that, now, and read all of the output.
- "Tests pass" needs the run with 0 failures. "The bug is gone" needs the original steps. "It looks right" needs a picture that was looked at. "The file is there" needs the file opened.
- A result from before the last change does not count.
- Another agent said it worked: check what it changed yourself.

## 3. Try to break it
Read it as somebody who did not make it:
- empty, very long, special characters (umlauts, spaces, quotes), twice in a row, no network, no permission
- what else uses what was changed?
- numbers: right order of size, units, do the parts add up to the whole?
- text: names, dates and links correct, nothing claimed that no source says?

Fix what matters. Do not polish what nobody asked for.

## 4. Say it plainly
What works and how that was seen. What was not tried and why. What the user has to do or decide. No "should work".
