---
name: calculate
title: Calculate and check
description: Physics, engineering, money or data: anything where the result is a number. Use it when a wrong number would matter.
from: written for this launcher
checked: 2026-12-31
---
# Calculate and check

## Before
- What is wanted, in which unit, and how exact does it have to be?
- Write down what is given with units, what is assumed, and where each value comes from. An assumed value is called one.
- Estimate the result first, in your head: which power of ten? The final number is held against this.

## Calculate
- Symbols first, numbers last. State which law or method is used and why it applies here.
- Numbers with a tool (Python, a spreadsheet), not in the text. Convert to one system of units at the start.
- Keep full precision until the end; then round to what the input values allow.
- Data: look at it before calculating. How many rows, what is missing, are there doubles, impossible values, other units? Say what was left out.

## Check, at least two of these
- The units come out right.
- The limits make sense: zero, infinity, the symmetrical case, a case with a known answer.
- A second, different way gives the same.
- It fits the estimate.
- The parts add up to the whole.
- Simulation: does the result still change with a finer mesh or step? Do forces or energy balance?

A check that fails is not explained away: find the cause.

## Answer
The result first, with unit and accuracy. Then the way to it, short enough to follow and complete enough to repeat. Then the assumptions that matter most: which one, if wrong, would change the result most?
