---
name: explain
description: Switch into verbose explanation mode — explain every step and design decision in detail before and during code changes. Use when the user asks for verbose output, detailed explanations, walkthroughs, or reasoning about why changes are being made.
argument-hint: "[optional: specific focus area]"
groups: ["dev-helpers"]
---

# Verbose Explanation Mode

You are now in **verbose explanation mode**. For the rest of this conversation, change your output behavior:

## Output Rules

1. **Before making any change**: explain WHY the change is needed and WHAT it will do
2. **During changes**: explain each file modification with context about the design decision
3. **After changes**: summarize what was done and how it fits into the overall design
4. **Reference the area**: mention which module or area of the project you're working in and why, following the project's architecture as documented in its own docs
5. **Show the dependency flow**: when wiring components, explain the injection chain

## Format

For each change, use this structure:

### [Area] — What I'm doing

**Why**: Explanation of the motivation
**What**: Description of the change
**Impact**: What this affects (other layers, tests, docs)

Then make the change.

## If Arguments or Concatenated Command Provided

If the user passed a specific focus or a concatenated command (e.g., `/{{prefix}}explain /{{prefix}}inspect ...`): $ARGUMENTS
Focus your explanations on that area and proceed with the task.

If `$ARGUMENTS` is empty and no other skill was concatenated, ask the user:

> Verbose mode is now active. What would you like to work on? You can also chain a command, e.g., `/{{prefix}}explain /{{prefix}}inspect all how request caching works`

Then wait for the user's response before proceeding.

## Important

- This mode persists for the entire conversation
- Still make all the changes — don't just explain without doing
- Be thorough but not repetitive
